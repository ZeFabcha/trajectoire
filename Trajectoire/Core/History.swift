// SPDX-License-Identifier: MPL-2.0

import Foundation
import CryptoKit
import zlib

enum HistoryError: String, LocalizedLabel, LocalizedError {
    case vehicle = "This vehicle does not match your history. No readings were added."
    case legacy = "Import the ZIP from your previous report first to preserve its data. The current file does not cover that report."
    case rollback = "The garage could not be saved. Some temporary vehicle files could not be deleted."
    case damaged = "Invalid or incompatible backup. Your existing data has been kept."
    case space = "This backup exceeds the supported file size."
    var errorDescription: String? { displayName }
}

struct ImportRecord: Codable, Identifiable {
    var id: Data
    var imported: Date
    var fromDrive: Bool? = nil
    var first, last, added, enriched, skipped: Int
}

struct ImportSummary {
    var added = 0, enriched = 0, skipped = 0
    var days = Set<Date>()
    var changed: Bool { added + enriched > 0 }

    mutating func merge(_ other: ImportSummary) {
        added += other.added
        enriched += other.enriched
        skipped += other.skipped
        days.formUnion(other.days)
    }

    @discardableResult
    mutating func insert(_ sample: Sample, at time: Int, into rows: inout [Int: Sample]) -> Bool {
        if var existing = rows[time] {
            guard existing.complete(with: sample) else { skipped += 1; return false }
            rows[time] = existing
            enriched += 1
        } else {
            rows[time] = sample
            added += 1
        }
        return true
    }

    var message: String {
        let dates = String(localized: "Days imported · \(days.count)") + "\n"
        if !changed { return dates + String(localized: "All readings are already in your history. Nothing has changed.") }
        return dates
            + String(localized: "New readings · \(added)") + "\n"
            + String(localized: "Readings updated · \(enriched)") + "\n"
            + String(localized: "Duplicates skipped · \(skipped)")
    }
}

extension Sample {
    // Conflicting values keep their first valid reading. Missing sensors can be added later.
    mutating func complete(with other: Sample) -> Bool {
        var changed = false
        if odometer < 0 && other.odometer >= 0 { odometer = other.odometer; changed = true }
        if speed < 0 && other.speed >= 0 { speed = other.speed; changed = true }
        if gear < 0 && other.gear >= 0 { gear = other.gear; changed = true }
        if charge < 0 && other.charge >= 0 { charge = other.charge; changed = true }
        if soc < 0 && other.soc >= 0 { soc = other.soc; changed = true }
        if range < 0 && other.range >= 0 { range = other.range; changed = true }
        if power == nil && other.power != nil { power = other.power; changed = true }
        if temperature == nil && other.temperature != nil { temperature = other.temperature; changed = true }
        for i in 0..<16 where signals[i].isNaN && other.signals[i].isFinite {
            signals[i] = other.signals[i]
            changed = true
        }
        for i in 0..<4 where tyres[i].isNaN && other.tyres[i].isFinite {
            tyres[i] = other.tyres[i]
            changed = true
        }
        return changed
    }
}

// Version 1 stores 29 little-endian IEEE-754 doubles per reading. One bounded zlib
// stream per UTC day lets the report consume years of data without a giant dictionary.
private struct Block: Codable {
    let count: Int
    let data: Data
    static let width = 29

    init(_ rows: [Int: Sample]) throws {
        count = rows.count
        var raw = [Double]()
        raw.reserveCapacity(count * Self.width)
        for t in rows.keys.sorted() {
            let p = rows[t]!
            raw.append(contentsOf: [Double(t), p.odometer, p.speed, p.gear, p.charge, p.soc,
                                    p.range, p.power ?? .nan, p.temperature ?? .nan])
            for i in 0..<16 { raw.append(Double(p.signals[i])) }
            for i in 0..<4 { raw.append(Double(p.tyres[i])) }
        }
        var length = compressBound(UInt(raw.count * 8))
        var buffer = Data(count: Int(length))
        let status = raw.withUnsafeBytes { src in
            buffer.withUnsafeMutableBytes { dst in
                compress2(dst.bindMemory(to: UInt8.self).baseAddress, &length,
                          src.bindMemory(to: UInt8.self).baseAddress, UInt(src.count), Z_BEST_SPEED)
            }
        }
        guard status == Z_OK else { throw HistoryError.damaged }
        buffer.count = Int(length)
        data = buffer
    }

    func read(day: Int, _ consume: (Int, Sample) -> Void) throws {
        guard (1...86400).contains(count) else { throw HistoryError.damaged }
        var raw = [Double](repeating: 0, count: count * Self.width)
        var length = UInt(raw.count * 8)
        let status = raw.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { src in
                uncompress(dst.bindMemory(to: UInt8.self).baseAddress, &length,
                           src.bindMemory(to: UInt8.self).baseAddress, UInt(src.count))
            }
        }
        guard status == Z_OK && length == raw.count * 8 else { throw HistoryError.damaged }
        var prior = 0
        for i in stride(from: 0, to: raw.count, by: Self.width) {
            guard let time = Int(exactly: raw[i]), (1_000_000_000...4_000_000_000).contains(time),
                  time / 86400 == day, time > prior else { throw HistoryError.damaged }
            prior = time
            var p = Sample(odometer: raw[i+1], speed: raw[i+2], gear: raw[i+3],
                           charge: raw[i+4], soc: raw[i+5], range: raw[i+6])
            guard (-1...2_000_000).contains(p.odometer), (-1...254).contains(p.speed),
                  (-1...4).contains(p.gear), (-1...1000).contains(p.charge),
                  (-1...100).contains(p.soc), (-1...1500).contains(p.range),
                  raw[i+7].isNaN || abs(raw[i+7]) <= 1500,
                  raw[i+8].isNaN || (-39...100).contains(raw[i+8]) else { throw HistoryError.damaged }
            if raw[i+7].isFinite { p.power = raw[i+7] }
            if raw[i+8].isFinite { p.temperature = raw[i+8] }
            for j in 0..<16 {
                let v = raw[i+9+j]
                guard v.isNaN || abs(v) <= 25000 else { throw HistoryError.damaged }
                p.signals[j] = Float(v)
            }
            guard p.signals[0].isNaN || (0...100).contains(p.signals[0]) else { throw HistoryError.damaged }
            for j in 0..<4 {
                let v = raw[i+25+j]
                guard v.isNaN || (1...600).contains(v) else { throw HistoryError.damaged }
                p.tyres[j] = Float(v)
            }
            consume(time, p)
        }
    }
}

struct History: Codable {
    private(set) var vehicle: Data?
    private var blocks = [Int: Block]()
    private(set) var imports = [ImportRecord]()
    var isEmpty: Bool { imports.isEmpty && blocks.isEmpty && vehicle == nil }
    var count: Int { blocks.values.reduce(0) { $0 + $1.count } }

    mutating func add(_ url: URL, legacy: Report? = nil) throws -> ImportSummary {
        let archive = try Archive(url: url)
        return try add(Telemetry.decode(archive), digest: archive.digest, legacy: legacy)
    }

    mutating func add(_ incoming: Telemetry, digest: Data, legacy: Report? = nil, calendar: Calendar = .current) throws -> ImportSummary {
        if let vehicle, incoming.vehicleID != vehicle { throw HistoryError.vehicle }
        if let record = imports.first(where: { $0.id == digest }) {
            return ImportSummary(skipped: record.added + record.enriched + record.skipped)
        }
        let timed = incoming.samples.lazy.filter { $0.value.odometer >= 0 }.map(\.key)
        guard let first = timed.min(), let last = timed.max(), last > first,
              last - first <= 366 * 86400, incoming.samples.contains(where: {
                  $0.key >= first && $0.key <= last && $0.value.soc >= 0
              }) else { throw ImportError.data }
        if imports.isEmpty, let legacy {
            guard first <= legacy.start, last >= legacy.end,
                  incoming.samples[legacy.start]?.odometer == legacy.initialKM,
                  incoming.samples[legacy.end]?.odometer == legacy.odometer else { throw HistoryError.legacy }
        }
        var updated = blocks
        var result = ImportSummary()
        for (day, times) in Dictionary(grouping: incoming.samples.keys, by: { $0 / 86400 }) {
            var rows = [Int: Sample]()
            try blocks[day]?.read(day: day) { rows[$0] = $1 }
            let prior = result.added + result.enriched
            // Storage blocks are UTC. Cache the local day intervals within this
            // block so a calendar lookup is needed only once per local date.
            var counted = [Range<Date>]()
            for time in times {
                guard result.insert(incoming.samples[time]!, at: time, into: &rows),
                      !counted.contains(where: { $0.contains(time.date) }),
                      let span = calendar.dateInterval(of: .day, for: time.date) else { continue }
                counted.append(span.start..<span.end)
                result.days.insert(span.start)
            }
            if result.added + result.enriched > prior { updated[day] = try Block(rows) }
        }
        if result.changed {
            vehicle = incoming.vehicleID
            blocks = updated
            imports.append(ImportRecord(id: digest, imported: Date(), first: first, last: last,
                                        added: result.added, enriched: result.enriched, skipped: result.skipped))
        }
        return result
    }

    // Each device may import a different set of overlapping ZIPs. A reconciliation
    // is one journal entry, counting only the rows actually added on this device.
    mutating func combine(_ remote: History) throws -> Bool {
        guard !remote.isEmpty else { return false }
        if isEmpty { self = remote; return true }
        guard vehicle == remote.vehicle else { throw HistoryError.vehicle }
        var updated = blocks
        var delta = ImportSummary()
        for (day, incoming) in remote.blocks {
            guard let block = blocks[day] else {
                updated[day] = incoming
                delta.added += incoming.count
                continue
            }
            if block.data == incoming.data {
                delta.skipped += block.count
                continue
            }
            var rows = [Int: Sample]()
            try block.read(day: day) { rows[$0] = $1 }
            let prior = delta.added + delta.enriched
            try incoming.read(day: day) { delta.insert($1, at: $0, into: &rows) }
            if delta.added + delta.enriched > prior { updated[day] = try Block(rows) }
        }
        guard delta.changed else { return false }
        guard let first = remote.imports.map(\.first).min(),
              let last = remote.imports.map(\.last).max() else { throw HistoryError.damaged }
        var digest = SHA256()
        for entry in imports + remote.imports { digest.update(data: entry.id) }
        imports.append(ImportRecord(id: Data(digest.finalize()), imported: Date(), fromDrive: true,
                                    first: first, last: last, added: delta.added,
                                    enriched: delta.enriched, skipped: delta.skipped))
        blocks = updated
        return true
    }

    func report(calendar: Calendar = .current) throws -> Report {
        guard vehicle?.count == 32, let start = imports.map(\.first).min(),
              let end = imports.map(\.last).max(), start < end,
              (1_000_000_000...4_000_000_000).contains(start), end <= 4_000_000_000,
              Set(imports.map(\.id)).count == imports.count,
              imports.allSatisfy({
                let limit = $0.fromDrive == true ? 3_000_000_001 : 1_000_000
                return $0.first < $0.last && (0...limit).contains($0.added)
                && (0...limit).contains($0.enriched) && (0...limit).contains($0.skipped)
                && $0.added + $0.enriched > 0 && $0.id.count == 32 })
        else { throw HistoryError.damaged }
        var foundEnd = false
        let report = try Report.build(first: start, last: end, calendar: calendar) { visit in
            for day in blocks.keys.sorted() {
                try blocks[day]!.read(day: day) { time, p in
                    if time == end && p.odometer >= 0 { foundEnd = true }
                    if start <= time && time <= end { visit(time, p) }
                }
            }
        }
        guard foundEnd, imports.reduce(0, { $0 + $1.added }) == count else { throw HistoryError.damaged }
        return report
    }
}
