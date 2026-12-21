// SPDX-License-Identifier: MPL-2.0

import Foundation
import CryptoKit

extension Contract {
    // A sample contract for tests and previews. A new vehicle has no lease until the user enters one.
    static var original: Contract {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2026, month: 8, day: 1))!
        return Contract(start: start, end: calendar.date(byAdding: .month, value: 48, to: start)!,
                        initialKM: 0, allowance: 60_000, tolerance: 0, penaltyRate: 0.27)
    }
}

struct Library: Codable {
    private struct Envelope: Codable {
        let version: Int
        let digest: Data
        let payload: Data
    }

    var name: String?
    var model: String?
    var vinSuffix: String?
    var history = History()
    // Nil until the user enters a lease. Backups from earlier versions always include one.
    var contract: Contract?
    var rates = Rates()
    var favorites = Data()
    var ownership: Ownership?

    mutating func reset(all: Bool) {
        if all { self = Library() }
        else { history = History(); ownership?.invoices.removeAll() }
    }

    // Changes are committed by the caller only if every archive succeeds.
    mutating func merge(_ urls: [URL], legacy: Report? = nil) throws -> ImportSummary {
        var next = self
        var summary = ImportSummary()
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let archive = try Archive(url: url)
            let incoming = try Telemetry.decode(archive)
            let delta = try next.history.add(incoming, digest: archive.digest, legacy: legacy)
            next.vinSuffix = incoming.vinSuffix
            summary.merge(delta)
        }
        self = next
        return summary
    }

    func backup() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let body = try encoder.encode(self)
        let data = try encoder.encode(Envelope(version: 1, digest: Data(SHA256.hash(data: body)), payload: body))
        guard data.count <= 256 << 20 else { throw HistoryError.space }
        return data
    }

    static func read(_ url: URL) throws -> Library {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 256 << 20
        else { throw HistoryError.space }
        return try decode(Data(contentsOf: url, options: .mappedIfSafe))
    }

    static func decode(_ bytes: Data) throws -> Library {
        let decoder = PropertyListDecoder()
        guard let envelope = try? decoder.decode(Envelope.self, from: bytes), envelope.version == 1,
              envelope.digest == Data(SHA256.hash(data: envelope.payload)),
              var library = try? decoder.decode(Library.self, from: envelope.payload) else { throw HistoryError.damaged }
        let r = library.rates
        guard library.vinSuffix.map(Telemetry.validSuffix) ?? true,
              library.book.valid, (library.name?.count ?? 0) <= 60, (library.model?.count ?? 0) <= 60,
              library.contract?.valid ?? true,
              [r.electricity, r.petrol, r.litres].allSatisfy({ (0...10_000_000).contains($0) }),
              r.efficiency > 0, r.efficiency <= 100, r.litres > 0,
              library.favorites.count <= 4 << 20 else { throw HistoryError.damaged }
        if library.rates.isExample {
            library.rates = Rates(currencyCode: r.currency)
        }
        guard r.currency.utf8.count == 3, r.currency.utf8.allSatisfy({ (65...90).contains($0) }) else {
            throw HistoryError.damaged
        }
        return library
    }

    func report() throws -> Report? {
        if history.imports.isEmpty {
            guard history.isEmpty else { throw HistoryError.damaged }
            return nil
        }
        return try history.report()
    }
}

extension Report {
    var dailyCSV: Data {
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "yyyy-MM-dd"
        let columns = Indicator.allCases
        var csv = "\u{FEFF}Date;" + columns.map { $0.displayName + ($0.unit.isEmpty ? "" : " (" + $0.unit + ")") }.joined(separator: ";") + "\r\n"
        for day in days {
            let values = columns.map { column -> String in
                let value: Double?
                if day.stats == nil {
                    switch column {
                    case .distance: value = day.km
                    case .charge: value = day.charge
                    case .net: value = day.net
                    case .soc: value = day.soc
                    default: value = nil
                    }
                } else { value = column.value(day) }
                return value.map { String(format: "%.6g", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? ""
            }
            csv += date.string(from: day.id) + ";" + values.joined(separator: ";") + "\r\n"
        }
        return Data(csv.utf8)
    }
}

struct LibraryStorage {
    let directory: URL
    var file: URL { directory.appending(path: "Trajectoire.plist") }

    func read() throws -> (Library, Report?) {
        if FileManager.default.fileExists(atPath: file.path) {
            let library = try Library.read(file)
            return (library, try library.report())
        }
        func old<T: Decodable>(_ name: String) throws -> T? {
            let path = directory.appending(path: name + ".json")
            guard FileManager.default.fileExists(atPath: path.path) else { return nil }
            return try JSONDecoder().decode(T.self, from: Data(contentsOf: path))
        }
        var library = Library()
        library.contract = try old("contract")
        library.rates = try old("rates") ?? Rates()
        if library.rates.isExample { library.rates = Rates(currencyCode: library.rates.currency) }
        library.favorites = UserDefaults.standard.data(forKey: "customPlots") ?? Data()
        return (library, try old("report"))
    }

    func prepareDirectory() throws {
        var folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
    }

    func commit(_ library: Library) throws {
        try prepareDirectory()
        let data = try library.backup()
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        // The macOS command-line test runner has no iOS data protection entitlement.
        try data.write(to: file, options: .atomic)
        #endif
        for name in Self.legacyFiles {
            try LocalFiles.remove(directory.appending(path: name))
        }
        clearLegacyPreferences()
    }

    static let legacyFiles = ["report.json", "rates.json", "contract.json", "ownership.json"]

    func clearLegacyPreferences() {
        if directory == URL.applicationSupportDirectory {
            UserDefaults.standard.removeObject(forKey: "customPlots")
        }
    }
}
