// SPDX-License-Identifier: MPL-2.0

import Foundation
import CryptoKit

struct Sample {
    var odometer = -1.0, speed = -1.0, gear = -1.0
    var charge = -1.0, soc = -1.0, range = -1.0
    var power: Double?
    var temperature: Double?
    var signals = SIMD16<Float>(repeating: .nan)
    var tyres = SIMD4<Float>(repeating: .nan)
    var driving: Bool { gear == 1 || gear == 2 || gear == 3 || speed > 0 }
}

struct Telemetry {
    var samples = [Int: Sample]()
    var pressures = [Double]()
    private var tyreTime = 0
    private var vin = [UInt8]()

    var vinSuffix: String? {
        guard vin.count > 4 else { return nil }
        return String(bytes: vin.suffix(4), encoding: .ascii).flatMap { Self.validSuffix($0) ? $0 : nil }
    }

    static func validSuffix(_ suffix: String) -> Bool {
        suffix.utf8.count == 4 && suffix.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
        }
    }

    var vehicleID: Data { Data(SHA256.hash(data: Data(vin))) }

    static func load(_ url: URL) throws -> Report {
        try decode(url).report()
    }

    static func decode(_ url: URL) throws -> Telemetry {
        try decode(Archive(url: url))
    }

    static func decode(_ archive: Archive) throws -> Telemetry {
        let groups = try vehicles(in: archive)
        guard groups.count == 1 else { throw ImportError.mixed }
        return groups[0]
    }

    static func vehicles(in archive: Archive) throws -> [Telemetry] {
        var batch = Batch()
        for key in ["operation", "power_energy", "status"] {
            try archive.forEachCSV(key) { try batch.parse($0, key: key) }
        }
        guard !batch.groups.isEmpty else { throw ImportError.data }
        return batch.groups
    }

    // Keep the raw identifiers in memory only, and route rows before using the
    // timestamp as a key. Multiple vehicles may report at the very same second.
    private struct Batch {
        var groups = [Telemetry]()
        var index = [Data: Int]()
        var current = 0
        var count = 0

        // Numeric Data Act CSV. Column positions are resolved once from the header.
        mutating func parse(_ csv: Data, key: String) throws {
            let required: [String]
            switch key {
            case "operation": required = ["cdcu_totalodometer", "esp_vehspd", "ldcu_currentgearlev"]
            case "power_energy":
                required = ["ldcu_chrgpwr", "ldcu_bms_soc_disp", "bms_battvolt", "bms_battcurr",
                            "ldcu_dstbatdisp_dynamic", "bms_batttempmax_gb"]
            default: required = ["ldcu_tpmsprfl", "ldcu_tpmsprfr", "ldcu_tpmsprrl", "ldcu_tpmsprrr"]
            }
            try csv.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                let bytes = raw.bindMemory(to: UInt8.self)
                guard let end = bytes.firstIndex(of: 10), end < 8192 else { throw ImportError.columns }
                let header = String(decoding: bytes[..<end], as: UTF8.self)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}\r"))
                    .replacingOccurrences(of: "\"", with: "").split(separator: ",", omittingEmptySubsequences: false)
                let cols = try (["vin", "timer"] + required).map { name in
                    guard let index = header.firstIndex(of: Substring(name)) else { throw ImportError.columns }
                    return index
                }
                let optional = Channel.allCases.compactMap { channel -> (Channel, Int, ClosedRange<Double>)? in
                    guard let (field, range) = channel.csv, let index = header.firstIndex(of: Substring(field)) else { return nil }
                    return (channel, index, range)
                }
                var fields = Array(repeating: 0..<0, count: header.count)
                var start = end + 1, column = 0
                for i in start...bytes.count {
                    if i < bytes.count && bytes[i] != 44 && bytes[i] != 10 { continue }
                    if column < fields.count {
                        var a = start, b = i
                        if b > a && bytes[b-1] == 13 { b -= 1 }
                        if b-a >= 2 && bytes[a] == 34 && bytes[b-1] == 34 { a += 1; b -= 1 }
                        fields[column] = a..<b
                    }
                    column += 1
                    start = i + 1
                    if i < bytes.count && bytes[i] == 44 { continue }
                    defer { column = 0 }
                    guard column == fields.count else { continue }
                    let vehicle = bytes[fields[cols[0]]]
                    guard !vehicle.isEmpty, vehicle.count <= 64 else { throw ImportError.data }
                    if groups.isEmpty || !vehicle.elementsEqual(groups[current].vin) {
                        let key = Data(vehicle)
                        if let position = index[key] {
                            current = position
                        } else {
                            guard groups.count < 128 else { throw ImportError.size }
                            current = groups.count
                            index[key] = current
                            groups.append(Telemetry(vin: Array(vehicle)))
                        }
                    }
                    func read(_ column: Int, _ valid: ClosedRange<Double>) -> Double? {
                        let field = fields[column]
                        guard !field.isEmpty, field.count < 40,
                              let value = Double(String(decoding: bytes[field], as: UTF8.self)),
                              valid.contains(value) else { return nil }
                        return value
                    }
                    func number(_ index: Int, _ valid: ClosedRange<Double>) -> Double? {
                        read(cols[index], valid)
                    }
                    guard let stamp = number(1, 1_000_000_000...4_000_000_000) else { continue }
                    let time = Int(stamp)
                    var point = groups[current].samples[time] ?? Sample()
                    if key == "status" {
                        for i in 0..<4 {
                            if let kPa = number(i + 2, 1...600) { point.tyres[i] = Float(kPa) }
                        }
                        if time > groups[current].tyreTime && (0..<4).allSatisfy({ point.tyres[$0].isFinite }) {
                            groups[current].pressures = (0..<4).map { Double(point.tyres[$0]) / 100 }
                            groups[current].tyreTime = time
                        }
                        if groups[current].samples[time] != nil { groups[current].samples[time] = point }
                        continue
                    }
                    for (channel, index, valid) in optional {
                        if let value = read(index, valid) { point.signals[channel.rawValue] = Float(value) }
                    }
                    if key == "operation" {
                        if let km = number(2, 0...2_000_000) { point.odometer = km }
                        if let speed = number(3, 0...254) { point.speed = speed }
                        if let gear = number(4, 1...4) { point.gear = gear }
                    } else {
                        if let power = number(2, 0...1000) { point.charge = power }
                        if let level = number(3, 0...100) { point.soc = level }
                        if let volts = number(4, 100...1000), let amps = number(5, -1500...1500) {
                            point.signals[Channel.volts.rawValue] = Float(volts)
                            point.signals[Channel.amps.rawValue] = Float(amps)
                            point.power = volts * amps / 1000
                        }
                        if let range = number(6, 0...1500) { point.range = range }
                        if let temp = number(7, -39...100) { point.temperature = temp }
                    }
                    if groups[current].samples.updateValue(point, forKey: time) == nil {
                        count += 1
                        guard count <= 1_000_000 else { throw ImportError.size }
                    }
                }
            }
        }
    }
}
