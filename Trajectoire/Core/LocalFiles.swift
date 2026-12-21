// SPDX-License-Identifier: MPL-2.0

import Foundation

enum LocalFiles {
    enum Cleanup { case complete, pending }

    static func matches(_ name: String, prefix: String, suffix: String) -> Bool {
        guard name.hasPrefix(prefix), name.hasSuffix(suffix),
              let id = UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(suffix.count))) else { return false }
        return name == prefix + id.uuidString + suffix
    }

    // Never recursively remove a directory or follow a link during cleanup.
    static func remove(_ url: URL) throws {
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw CocoaError(.fileWriteUnknown)
            }
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            // Another cleanup or the system already removed it.
        }
    }

    private static let downloadPrefix = "Trajectoire-Portal-"

    // Older builds could leave private, temporary portal downloads behind.
    // This migration never scans Files or the browser’s Downloads folder.
    static let startupDownloads = clearDownloads(in: FileManager.default.temporaryDirectory)

    static func clearDownloads(in directory: URL) -> Cleanup {
        cleanup(in: directory) { matches($0, prefix: downloadPrefix, suffix: ".zip") }
    }

    // A single locked file must not prevent removal of the others.
    static func cleanup(in directory: URL, using removeFile: (URL) throws -> Void = remove,
                        matching shouldRemove: (String) -> Bool) -> Cleanup {
        var result = Cleanup.complete
        do {
            for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) where shouldRemove(name) {
                do { try removeFile(directory.appending(path: name)) }
                catch { result = .pending }
            }
        } catch { return .pending }
        return result
    }
}
