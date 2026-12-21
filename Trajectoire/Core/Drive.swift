// SPDX-License-Identifier: MPL-2.0

import Foundation
import CryptoKit

enum DriveError: String, LocalizedError, LocalizedLabel {
    case inUse = "This folder is already linked to another vehicle. Choose a separate folder."
    case access = "Folder access lost. Disconnect the folder and select it again in Files."
    case pending = "Download pending. Open the file in Files or try again in a moment."
    case unsafe = "Unexpected sync file. Check the folder contents."
    case missing = "Folder not found. Check iCloud Drive or choose another folder."
    var errorDescription: String? { displayName }
}

// This state stays on the device. Never include access to the selected folder in a backup.
struct DriveLink: Codable {
    let name: String
    let bookmark: Data
    var device = UUID()
    var checked: Date?
    var saved: Date?
    var fingerprint: Data?
    var seen = [UUID: String]()
    var copies = [Copy]()

    struct Copy: Codable {
        let name: String
        let digest: Data
        var timestamp: Date? {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = TimeZone(secondsFromGMT: 0)
            format.dateFormat = "yyyyMMddHHmmssSSS"
            return format.date(from: String(name.dropFirst(12).prefix(17)))
        }
    }

    func version(_ copy: Copy, expected: Data) throws -> Library {
        var stale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale),
              !stale, folder.startAccessingSecurityScopedResource() else { throw DriveError.access }
        defer { folder.stopAccessingSecurityScopedResource() }
        return try DriveFolder(url: folder).version(copy, device: device, expected: expected)
    }

    static func connect(_ folder: URL) throws -> DriveLink {
        guard folder.startAccessingSecurityScopedResource() else { throw DriveError.access }
        defer { folder.stopAccessingSecurityScopedResource() }
        let bookmark = try folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        return DriveLink(name: folder.lastPathComponent, bookmark: bookmark)
    }

    func sync(_ local: Library, fresh: Bool, expected: Data? = nil) throws -> DriveResult {
        var stale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale),
              !stale, folder.startAccessingSecurityScopedResource() else { throw DriveError.access }
        defer { folder.stopAccessingSecurityScopedResource() }
        return try DriveFolder(url: folder).exchange(local, fresh: fresh, link: self, expected: expected)
    }
}

struct DriveResult {
    let link: DriveLink
    let library: Library
    let changed: Bool
    let report: Report?
}

private extension Library {
    // No need to compress or re-upload an unchanged history. Every change to
    // the sample blocks appends a journal entry, including cloud merges.
    func fingerprint() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var hash = SHA256()
        hash.update(data: try encoder.encode([name, model, vinSuffix]))
        hash.update(data: try encoder.encode(contract))
        hash.update(data: try encoder.encode(rates))
        hash.update(data: try encoder.encode(history.imports))
        hash.update(data: favorites)
        hash.update(data: try encoder.encode(ownership))
        return Data(hash.finalize())
    }
}

struct DriveFolder {
    let url: URL

    // Immutable, per-installation names prevent two offline writers from
    // overwriting each other. Only consider files with our exact naming scheme.
    private func owner(of name: String) -> UUID? {
        guard name.hasPrefix("Trajectoire-"), name.hasSuffix(".plist") else { return nil }
        let body = name.dropFirst("Trajectoire-".count).dropLast(6)
        guard body.count == 54, body.prefix(17).allSatisfy({ $0.isASCII && $0.isNumber }),
              body.dropFirst(17).first == "-" else { return nil }
        return UUID(uuidString: String(body.suffix(36)))
    }

    private func filename(_ date: Date, device: UUID) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "yyyyMMddHHmmssSSS"
        return "Trajectoire-" + format.string(from: date) + "-" + device.uuidString + ".plist"
    }

    // Coordinate only the actual file operations. Report construction and
    // compression must not hold a File Provider lock.
    private func coordinate<T>(_ item: URL, writing: NSFileCoordinator.WritingOptions? = nil,
                               _ action: (URL) throws -> T) throws -> T {
        let coordinator = NSFileCoordinator()
        var error: NSError?
        var result: Result<T, Error>?
        func perform(_ file: URL) { result = Result { try action(file) } }
        if let writing {
            coordinator.coordinate(writingItemAt: item, options: writing, error: &error, byAccessor: perform)
        } else {
            coordinator.coordinate(readingItemAt: item, options: .withoutChanges, error: &error, byAccessor: perform)
        }
        if let error { throw error }
        guard let result else { throw DriveError.missing }
        return try result.get()
    }

    private func bytes(_ file: URL) throws -> Data {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw DriveError.unsafe }
        guard let size = values.fileSize, size <= 256 << 20 else { throw HistoryError.space }
        return try Data(contentsOf: file)
    }

    func version(_ copy: DriveLink.Copy, device: UUID, expected: Data) throws -> Library {
        guard owner(of: copy.name) == device else { throw DriveError.unsafe }
        let backup = try read(copy.name, digest: copy.digest)
        guard backup.history.vehicle == expected else { throw HistoryError.vehicle }
        return backup
    }

    private func read(_ name: String, digest: Data? = nil) throws -> Library {
        let file = url.appendingPathComponent(name)
        if let info = try? file.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
           info.ubiquitousItemDownloadingStatus == .notDownloaded {
            try FileManager.default.startDownloadingUbiquitousItem(at: file)
            throw DriveError.pending
        }
        let data = try coordinate(file) { try bytes($0) }
        if let digest, digest != Data(SHA256.hash(data: data)) { throw HistoryError.damaged }
        let library = try Library.decode(data)
        guard !library.history.isEmpty else { throw HistoryError.damaged }
        _ = try library.report()
        return library
    }

    func exchange(_ local: Library, fresh: Bool, link current: DriveLink, expected: Data? = nil, now: Date = Date()) throws -> DriveResult {
        var link = current
        if let expected, let id = local.history.vehicle, id != expected { throw HistoryError.vehicle }
        let names = try coordinate(url) { folder in
            try FileManager.default.contentsOfDirectory(atPath: folder.path).map { name in
                if name.hasPrefix("."), name.hasSuffix(".icloud") { return String(name.dropFirst().dropLast(7)) }
                return name
            }
        }
        var latest = [UUID: String]()
        for name in names {
            guard let id = owner(of: name) else { continue }
            latest[id] = max(name, latest[id] ?? "")
        }
        var library = local
        var changed = false
        for (id, name) in latest.sorted(by: { $0.value > $1.value }) where id != link.device {
            guard name > (link.seen[id] ?? "") else { continue }
            try Task.checkCancellation()
            let remote = try read(name)
            if let expected, remote.history.vehicle != expected { throw HistoryError.vehicle }
            if fresh && library.history.isEmpty {
                library = remote
                changed = true
            } else if try library.history.combine(remote.history) {
                changed = true
            }
            if library.vinSuffix == nil, let suffix = remote.vinSuffix {
                library.vinSuffix = suffix
                changed = true
            }
            link.seen[id] = name
        }
        let report = changed ? try library.report() : nil
        let fingerprint = try library.fingerprint()
        if !library.history.isEmpty && (link.fingerprint != fingerprint || latest[link.device] != link.copies.last?.name) {
            let stamp = max(now, (link.saved ?? .distantPast).addingTimeInterval(0.01))
            let name = filename(stamp, device: link.device)
            let data = try library.backup()
            let digest = Data(SHA256.hash(data: data))
            try Task.checkCancellation()
            try coordinate(url.appendingPathComponent(name), writing: []) { file in
                guard !FileManager.default.fileExists(atPath: file.path) else { throw DriveError.unsafe }
                try data.write(to: file, options: .atomic)
            }
            let written = try coordinate(url.appendingPathComponent(name)) { file in
                Data(SHA256.hash(data: try bytes(file)))
            }
            guard written == digest else { throw HistoryError.damaged }
            link.copies.append(.init(name: name, digest: digest))
            link.saved = stamp
            link.fingerprint = fingerprint
        }
        // Restrict rotation to verified files written by this link. Never touch
        // a manual export, another device's files or a modified copy.
        while link.copies.count > 3 && !Task.isCancelled {
            let old = link.copies[0]
            guard owner(of: old.name) == link.device else { throw DriveError.unsafe }
            if names.contains(old.name) {
                do {
                    try coordinate(url.appendingPathComponent(old.name), writing: .forDeleting) { file in
                        guard Data(SHA256.hash(data: try bytes(file))) == old.digest else { return }
                        try FileManager.default.removeItem(at: file)
                    }
                } catch { break } // Retry cleanup without invalidating a successful backup.
            }
            link.copies.removeFirst()
        }
        link.checked = now
        return DriveResult(link: link, library: library, changed: changed, report: report)
    }
}

extension LibraryStorage {
    var linkFile: URL { directory.appending(path: "DriveLink.plist") }

    func readLink() throws -> DriveLink? {
        guard FileManager.default.fileExists(atPath: linkFile.path) else { return nil }
        return try PropertyListDecoder().decode(DriveLink.self, from: Data(contentsOf: linkFile))
    }

    func saveLink(_ link: DriveLink?) throws {
        guard let link else {
            try LocalFiles.remove(linkFile)
            return
        }
        try prepareDirectory()
        let data = try PropertyListEncoder().encode(link)
        #if os(iOS)
        try data.write(to: linkFile, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: linkFile, options: .atomic)
        #endif
    }
}
