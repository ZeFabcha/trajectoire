// SPDX-License-Identifier: MPL-2.0

import Foundation

struct Vehicle: Identifiable {
    let id: UUID
    var key: Data?
    var library: Library { didSet { revision = UUID() } }
    var report: Report?
    var link: DriveLink?
    var syncError: String?
    var unavailable = false
    private(set) var revision: UUID

    init(id: UUID = UUID(), key: Data? = nil, library: Library = Library(),
         report: Report? = nil, link: DriveLink? = nil, revision: UUID = UUID()) {
        self.id = id
        self.key = key ?? library.history.vehicle
        self.library = library
        self.report = report
        self.link = link
        self.revision = revision
    }

    var maskedVIN: String? { library.vinSuffix.map { "*****" + $0 } }
    var garageName: String { library.name ?? library.model ?? "XPENG" }
    var garageLabel: String { garageName + (maskedVIN.map { " · " + $0 } ?? "") }
    var code: String { key?.prefix(4).map { String(format: "%02X", $0) }.joined() ?? "" }
    // Prefer the VIN suffix that My garage also shows. The fingerprint code
    // only identifies vehicles whose exports carry no usable VIN.
    private var reference: String { library.vinSuffix ?? code }
    var title: String {
        if let name = library.name, !name.isEmpty { return name }
        return (library.model ?? "XPENG") + (reference.isEmpty ? "" : " · " + reference)
    }
    var identifiedTitle: String {
        library.name == nil || reference.isEmpty ? title : title + " · " + reference
    }

    var legacy: Bool { report != nil && library.history.isEmpty }

    mutating func rename(_ name: String, model: String) {
        func clean(_ value: String) -> String? {
            let result = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
            return result.isEmpty ? nil : result
        }
        library.name = clean(name)
        library.model = clean(model)
    }

    mutating func disconnect() {
        link = nil
        syncError = nil
    }
}

struct Garage {
    var vehicles = [Vehicle()]
    var active = 0
    var current: Vehicle {
        get { vehicles[active] }
        set { vehicles[active] = newValue }
    }
    var known: [Vehicle] { vehicles.filter { $0.key != nil } }

    mutating func select(_ id: UUID) {
        if let position = vehicles.firstIndex(where: { $0.id == id }) { active = position }
    }

    private mutating func index(for key: Data) -> Int {
        if let i = vehicles.firstIndex(where: { $0.key == key }) { return i }
        if vehicles.count == 1 && current.key == nil {
            vehicles[0].key = key
            return 0
        }
        vehicles.append(Vehicle(key: key))
        return vehicles.count - 1
    }

    // Prepare the entire batch in memory. Never publish a partially valid import.
    mutating func merge(_ urls: [URL]) throws -> (message: String, files: [ImportedZIP]) {
        var files = [ImportedZIP]()
        var next = self
        var summaries = [Int: ImportSummary]()
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let archive = try Archive(url: url)
            let digest = archive.digest
            files.append(ImportedZIP(url: url, digest: digest))
            for telemetry in try Telemetry.vehicles(in: archive) {
                let index = next.index(for: telemetry.vehicleID)
                var vehicle = next.vehicles[index]
                guard !vehicle.unavailable else { throw HistoryError.damaged }
                let delta = try vehicle.library.history.add(telemetry, digest: digest,
                                                           legacy: vehicle.legacy ? vehicle.report : nil)
                if delta.changed || vehicle.library.vinSuffix != telemetry.vinSuffix {
                    vehicle.library.vinSuffix = telemetry.vinSuffix
                    next.vehicles[index] = vehicle
                }
                summaries[index, default: ImportSummary()].merge(delta)
            }
        }
        var messages = [String]()
        for index in summaries.keys.sorted() {
            guard let summary = summaries[index] else { continue }
            if summary.changed {
                let report = try next.vehicles[index].library.report()
                next.vehicles[index].report = report
            }
            messages.append(next.vehicles[index].title + "\n" + summary.message)
        }
        if summaries.count == 1, let only = summaries.keys.first { next.active = only }
        self = next
        return (messages.joined(separator: "\n\n"), files)
    }

    // Restore by identity, never by whichever dashboard happened to be open.
    mutating func restore(_ library: Library) throws {
        guard let key = library.history.vehicle, let report = try library.report() else { throw HistoryError.damaged }
        let position = index(for: key)
        active = position
        vehicles[position].unavailable = false
        var restored = library
        restored.vinSuffix = library.vinSuffix ?? vehicles[position].library.vinSuffix
        vehicles[position].library = restored
        vehicles[position].report = report
        vehicles[position].disconnect()
    }

    mutating func remove(_ id: UUID) {
        guard let index = vehicles.firstIndex(where: { $0.id == id }) else { return }
        vehicles.remove(at: index)
        if vehicles.isEmpty { vehicles = [Vehicle()] }
        active = index < active ? active - 1 : min(active, vehicles.count - 1)
    }

    mutating func reset(all: Bool) {
        if all {
            remove(current.id)
        } else {
            current.library.reset(all: false)
            current.report = nil
            current.disconnect()
        }
    }

    mutating func connect(_ link: DriveLink, folder: URL) throws {
        guard !current.unavailable else { throw HistoryError.damaged }
        for other in vehicles where other.id != current.id {
            guard let previous = other.link else { continue }
            var stale = false
            let location = try? URL(resolvingBookmarkData: previous.bookmark, bookmarkDataIsStale: &stale)
            if previous.bookmark == link.bookmark || location?.standardizedFileURL.path == folder.standardizedFileURL.path {
                throw DriveError.inUse
            }
        }
        current.link = link
        current.syncError = nil
    }

    mutating func accept(_ result: DriveResult, for id: UUID) throws {
        guard let i = vehicles.firstIndex(where: { $0.id == id }),
              !vehicles[i].unavailable, vehicles[i].link?.device == result.link.device else { return }
        if result.changed {
            guard let key = result.library.history.vehicle,
                  vehicles[i].key == nil || vehicles[i].key == key,
                  !vehicles.contains(where: { $0.id != id && $0.key == key }) else { throw HistoryError.vehicle }
            vehicles[i].key = key
            vehicles[i].library = result.library
            vehicles[i].report = result.report
        }
        vehicles[i].link = result.link
        vehicles[i].syncError = nil
    }
}

struct GarageStorage {
    // A cleanup must never see a new revision before its index is published.
    private static let writeLock = NSLock()
    let directory: URL
    var removeFile: (URL) throws -> Void = LocalFiles.remove
    var old: LibraryStorage { LibraryStorage(directory: directory) }
    var manifest: URL { directory.appending(path: "Garage.plist") }

    private struct Entry: Codable {
        let id: UUID
        let key: Data?
        let revision: UUID
        let link: DriveLink?
    }

    private struct Index: Codable {
        let version: Int
        let active: Int
        let entries: [Entry]
    }

    private func file(_ revision: UUID) -> URL {
        directory.appending(path: "Vehicle-" + revision.uuidString + ".plist")
    }

    private func index() throws -> Index? {
        guard FileManager.default.fileExists(atPath: manifest.path) else { return nil }
        let index = try PropertyListDecoder().decode(Index.self, from: Data(contentsOf: manifest))
        let cars = index.entries
        guard index.version == 1, cars.indices.contains(index.active),
              Set(cars.map(\.id)).count == cars.count,
              Set(cars.map(\.revision)).count == cars.count,
              Set(cars.map(\.key)).count == cars.count,
              cars.allSatisfy({ $0.key?.count == 32 || (cars.count == 1 && $0.key == nil) })
        else { throw HistoryError.damaged }
        return index
    }

    func read() throws -> Garage {
        guard let index = try index() else {
            let (library, report) = try old.read()
            var car = Vehicle(library: library, report: report)
            do { car.link = try old.readLink() }
            catch { car.syncError = DriveError.access.localizedDescription }
            return Garage(vehicles: [car])
        }
        let cars = index.entries.map { entry in
            do {
                let library = try Library.read(file(entry.revision))
                guard library.history.isEmpty || entry.key == library.history.vehicle else { throw HistoryError.damaged }
                return Vehicle(id: entry.id, key: entry.key, library: library, report: try library.report(),
                               link: entry.link, revision: entry.revision)
            } catch {
                // Preserve the original revision on disk. Only explicit removal
                // or a verified restore for this VIN may replace the unreadable file.
                var car = Vehicle(id: entry.id, key: entry.key, link: entry.link, revision: entry.revision)
                car.unavailable = true
                return car
            }
        }
        return Garage(vehicles: cars, active: index.active)
    }

    // Reconcile against the committed index after an interruption. A missing
    // or unreadable index never authorises deleting a vehicle or legacy file.
    func retryCleanup() throws -> LocalFiles.Cleanup {
        Self.writeLock.lock()
        defer { Self.writeLock.unlock() }
        guard let current = try index() else { return .complete }
        return cleanup(current)
    }

    private func cleanup(_ index: Index) -> LocalFiles.Cleanup {
        let active = Set(index.entries.map { file($0.revision).lastPathComponent })
        let legacy = LibraryStorage.legacyFiles + [old.file.lastPathComponent, old.linkFile.lastPathComponent]
        old.clearLegacyPreferences()
        return LocalFiles.cleanup(in: directory, using: removeFile) { name in
            !active.contains(name) && (legacy.contains(name) || LocalFiles.matches(name, prefix: "Vehicle-", suffix: ".plist"))
        }
    }

    // Write new immutable libraries first. A single atomic index switch commits
    // every vehicle, the selected tab's identity and the local folder authorizations.
    @discardableResult
    func commit(_ garage: Garage) throws -> LocalFiles.Cleanup {
        Self.writeLock.lock()
        defer { Self.writeLock.unlock() }
        guard !garage.current.legacy else { throw HistoryError.legacy }
        let previous = try index()
        try old.prepareDirectory()
        guard garage.vehicles.indices.contains(garage.active),
              Set(garage.vehicles.map(\.key)).count == garage.vehicles.count,
              garage.vehicles.allSatisfy({ $0.key != nil || garage.vehicles.count == 1 }) else { throw HistoryError.damaged }
        let entries = garage.vehicles.map { Entry(id: $0.id, key: $0.key, revision: $0.revision, link: $0.link) }
        let existing = Set(previous?.entries.map(\.revision) ?? [])
        let next = Index(version: 1, active: garage.active, entries: entries)
        var created = [URL]()
        let options: Data.WritingOptions
        #if os(iOS)
        options = [.atomic, .completeFileProtection]
        #else
        options = .atomic
        #endif
        do {
            for car in garage.vehicles where !existing.contains(car.revision) {
                guard !car.unavailable, car.library.history.isEmpty || car.library.history.vehicle == car.key else { throw HistoryError.vehicle }
                let target = file(car.revision)
                try car.library.backup().write(to: target, options: options)
                created.append(target)
            }
            try PropertyListEncoder().encode(next).write(to: manifest, options: options)
        } catch {
            var failed = false
            for target in created {
                do { try removeFile(target) }
                catch { failed = true }
            }
            if failed { throw HistoryError.rollback }
            throw error
        }
        // A failed deletion must not roll back the in-memory garage after the
        // new index is already on disk.
        return cleanup(next)
    }
}
