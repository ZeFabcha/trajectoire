// SPDX-License-Identifier: MPL-2.0

import Foundation
import zlib
import CryptoKit

enum ImportError: String, LocalizedLabel, LocalizedError {
    case invalid = "The ZIP is unreadable or damaged. Select the original ZIP from XPENG."
    case unsupported = "This archive is encrypted or uses an unsupported compression method."
    case size = "This archive is too large. Use an XPENG export covering 30 days or less."
    case missing = "The ZIP must include the XPENG driving and energy files."
    case columns = "The CSV format does not match an XPENG Data Act export."
    case mixed = "This export contains multiple vehicles. Select an export for one vehicle."
    case data = "Not enough valid odometer and battery readings for this period."
    var errorDescription: String? { displayName }
}

/// Reads only the requested CSV into memory. Never writes archive paths to disk.
struct Archive {
    private struct Entry {
        var offset, size, packed, method: Int
        var checksum: UInt32
    }

    private let bytes: Data
    var digest: Data { Data(SHA256.hash(data: bytes)) }
    private var entries = [String: [Entry]]()

    init(url: URL) throws {
        guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 64 << 20 else {
            throw ImportError.size
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        bytes = data
        guard data.count >= 22 else { throw ImportError.invalid }
        guard let end = stride(from: data.count - 22, through: max(0, data.count - 65557), by: -1)
            .first(where: { data.uint32($0) == 0x06054b50 && $0 + 22 + data.uint16($0 + 20) == data.count })
        else { throw ImportError.invalid }
        var i = data.uint32(end + 16)
        var totalSize = 0
        for _ in 0..<data.uint16(end + 10) {
            guard i + 46 <= end, data.uint32(i) == 0x02014b50 else { throw ImportError.invalid }
            let nameEnd = i + 46 + data.uint16(i + 28)
            guard nameEnd <= end else { throw ImportError.invalid }
            let name = String(decoding: data[(i + 46)..<nameEnd], as: UTF8.self).lowercased()
            defer { i = nameEnd + data.uint16(i + 30) + data.uint16(i + 32) }
            guard !name.contains("__macosx"),
                  let key = ["operation", "power_energy", "status"].first(where: {
                      name.hasSuffix("driving_\($0)_di.csv")
                  }) else { continue }
            guard data.uint16(i + 8) & 1 == 0 else { throw ImportError.unsupported }
            let local = data.uint32(i + 42)
            guard local + 30 <= i, data.uint32(local) == 0x04034b50 else { throw ImportError.invalid }
            let offset = local + 30 + data.uint16(local + 26) + data.uint16(local + 28)
            let size = data.uint32(i + 24), packed = data.uint32(i + 20)
            totalSize += size
            guard size <= 128 << 20, totalSize <= 384 << 20 else { throw ImportError.size }
            guard size > 0, offset + packed <= i else { throw ImportError.invalid }
            entries[key, default: []].append(Entry(offset: offset, size: size, packed: packed, method: data.uint16(i + 10),
                                 checksum: UInt32(data.uint32(i + 16))))
        }
        guard entries["operation"] != nil, entries["power_energy"] != nil else { throw ImportError.missing }
    }

    func forEachCSV(_ key: String, _ consume: (Data) throws -> Void) throws {
        for entry in entries[key] ?? [] { try consume(read(entry)) }
    }

    private func read(_ e: Entry) throws -> Data {
        let result: Data
        switch e.method {
        case 0:
            guard e.size == e.packed else { throw ImportError.invalid }
            result = bytes.subdata(in: e.offset..<(e.offset + e.size))
        case 8:
            var buffer = Data(count: e.size)
            try bytes.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
                try buffer.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) in
                    var stream = z_stream()
                    guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
                    else { throw ImportError.invalid }
                    defer { inflateEnd(&stream) }
                    stream.next_in = UnsafeMutablePointer(mutating: src.bindMemory(to: UInt8.self).baseAddress! + e.offset)
                    stream.avail_in = UInt32(e.packed)
                    stream.next_out = dst.bindMemory(to: UInt8.self).baseAddress!
                    stream.avail_out = UInt32(e.size)
                    guard inflate(&stream, Z_FINISH) == Z_STREAM_END, stream.total_out == e.size
                    else { throw ImportError.invalid }
                }
            }
            result = buffer
        default: throw ImportError.unsupported
        }
        let sum = result.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32(e.size)) }
        guard sum == e.checksum else { throw ImportError.invalid }
        return result
    }
}

private extension Data {
    func uint16(_ i: Int) -> Int { Int(self[i]) | Int(self[i+1]) << 8 }
    func uint32(_ i: Int) -> Int { uint16(i) | uint16(i+2) << 16 }
}

// Only held in memory until the import confirmation is dismissed.
struct ImportedZIP {
    let url: URL
    let digest: Data

    func deleteOriginal() throws {
        guard url.isFileURL, url.pathExtension.lowercased() == "zip" else { throw ImportError.invalid }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        var error: NSError?
        var deletion: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &error) { file in
            deletion = Result {
                let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true,
                      try Archive(url: file).digest == digest else { throw ImportError.invalid }
                try LocalFiles.remove(file)
            }
        }
        if let error { throw error }
        guard let deletion else { throw CocoaError(.fileWriteUnknown) }
        try deletion.get()
    }
}
