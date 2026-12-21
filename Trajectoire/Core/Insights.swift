// SPDX-License-Identifier: MPL-2.0

import Foundation

// Stable positions in the compact session samples stored on the phone.
enum Channel: Int, CaseIterable {
    case throttle, brake, wheel, turnRate, longitudinal, lateral
    case frontRPM, rearRPM, frontTorque, rearTorque, frontTemp, rearTemp
    case cold, volts, amps, hot, soc, range, power, speed, input

    var csv: (String, ClosedRange<Double>)? {
        switch self {
        case .throttle: ("ldcu_accpedalsig", 0...100)
        case .brake: ("ldcu_brkpedalst", 0...1)
        case .wheel: ("eps_steeringangle", -900...900)
        case .turnRate: ("eps_steeringanglespd", -1500...1500)
        case .longitudinal: ("esp_vehlongaccel", -2...2)
        case .lateral: ("esp_vehlateralaccel", -2...2)
        case .frontRPM: ("ipuf_actrotspd", -25000...25000)
        case .rearRPM: ("ipur_actrotspd", -25000...25000)
        case .frontTorque: ("ipuf_acttorq", -1200...1200)
        case .rearTorque: ("ipur_acttorq", -1200...1200)
        case .frontTemp: ("ipuf_rotoracttemp", -39...200)
        case .rearTemp: ("ipur_rotoracttemp", -39...200)
        case .cold: ("bms_batttempmin_gb", -39...100)
        default: nil
        }
    }
}

struct Trace: Codable {
    let time: Int
    let values: [Float?]

    init(_ time: Int, _ sample: Sample) {
        self.time = time
        values = Channel.allCases.map { sample[$0].map { Float(($0 * 1000).rounded() / 1000) } }
    }

    subscript(_ key: Channel) -> Double? {
        guard values.indices.contains(key.rawValue) else { return nil }
        return values[key.rawValue].map(Double.init)
    }
}

extension Sample {
    subscript(_ channel: Channel) -> Double? {
        switch channel {
        case .power: return power
        case .hot: return temperature
        case .speed: return speed >= 0 ? speed : nil
        case .range: return range >= 0 ? range : nil
        case .soc: return soc >= 0 ? soc : nil
        case .input: return charge >= 0 ? charge : nil
        default:
            let v = signals[channel.rawValue]
            return v.isFinite ? Double(v) : nil
        }
    }

    var parked: Bool { gear == 4 && !driving && charge == 0 }
}

struct Band: Codable {
    var seconds = 0
    var distance = 0.0
    var energy = 0.0
    var consumption: Double? { distance >= 1 ? energy * 100 / distance : nil }
}

struct Distribution: Codable {
    var speeds = Array(repeating: Band(), count: 8)
    // 10 km/h bands centred on each multiple of 10, for comparing two cruising speeds.
    var cruise: [Band]? = Array(repeating: Band(), count: Distribution.cruiseBands)
    var pedal = Array(repeating: 0, count: 6)
    var hours = Array(repeating: 0, count: 24)
    var brakes = 0
    var brakeCoverage = 0
    var reverse = 0

    mutating func record(_ p: Sample, previous: Sample, dt: Int, hour: Int) {
        guard p.driving && previous.driving && dt > 0 && dt <= 5 else { return }
        hours[hour] += dt
        if p.gear == 3 { reverse += dt }
        if let value = p[.throttle] {
            pedal[Int(ceil(value / 20))] += dt
        }
        if let value = p[.brake] {
            brakeCoverage += dt
            if value == 1 { brakes += dt }
        }
        guard p.speed >= 0 && previous.speed >= 0 else { return }
        let speed = (p.speed + previous.speed) / 2
        let index = speed == 0 ? 0 : min(7, Int(ceil(speed / 20)))
        let centre = min(Distribution.cruiseBands - 1, Distribution.cruiseBand(speed))
        if cruise == nil { cruise = Array(repeating: Band(), count: Distribution.cruiseBands) }
        speeds[index].seconds += dt
        cruise![centre].seconds += dt
        if let a = previous.power, let b = p.power {
            let km = speed * Double(dt) / 3600
            let kWh = (a + b) * Double(dt) / 7200
            speeds[index].distance += km
            speeds[index].energy += kWh
            cruise![centre].distance += km
            cruise![centre].energy += kWh
        }
    }
}

struct DailyStats: Codable {
    var distribution: Distribution?
    var below20, above80, socSeconds, gaps: Int?
    var count = 0
    var speedSeconds = 0
    var speedIntegral = 0.0
    var missingKM = 0.0
    var powerSeconds = 0
    var reliable: Bool {
        missingKM == 0 && driving > 0 && Double(powerSeconds) >= 0.9 * Double(driving)
    }
    var regen = 0.0, parkedEnergy = 0.0
    var driving = 0, parked = 0, stopped = 0, braking = 0, brakeCoverage = 0
    var trips = 0, sessions = 0
    var peakSpeed: Double?, maxPower: Double?, maxRegen: Double?
    var minimum: Double?, maximum: Double?, maxSpread: Double?
    var minVolts: Double?, maxVolts: Double?, minAmps: Double?, maxAmps: Double?
    var tyres = [Double]()
    var indicated: Double?, pairedSOC: Double?
    var discharge = 0.0, dischargeKM = 0.0
    var projectedRange: Double? { discharge >= 5 ? dischargeKM * 100 / discharge : nil }
    var displayedRange: Double? {
        guard let indicated, let pairedSOC, pairedSOC >= 5 else { return nil }
        return indicated * 100 / pairedSOC
    }
    var observed: Bool { count > 0 }
    var parkingWatts: Double? { parked > 0 ? parkedEnergy * 3_600_000 / Double(parked) : nil }

    mutating func read(_ p: Sample, previous: Sample, dt: Int) {
        count += 1
        if dt > 3600 { gaps = (gaps ?? 0) + 1 }
        if dt > 0 && dt <= 5 && p.soc >= 0 && previous.soc >= 0 {
            socSeconds = (socSeconds ?? 0) + dt
            if previous.soc < 20 { below20 = (below20 ?? 0) + dt }
            if previous.soc > 80 { above80 = (above80 ?? 0) + dt }
        }
        if p.range >= 0 && p.soc >= 0 { indicated = p.range; pairedSOC = p.soc }
        if let low = p[.cold] {
            minimum = min(minimum ?? low, low)
            if let high = p.temperature, high >= low {
                maxSpread = max(maxSpread ?? 0, high - low)
            }
        }
        if let high = p.temperature { maximum = max(maximum ?? high, high) }
        if let v = p[.volts] {
            minVolts = min(minVolts ?? v, v)
            maxVolts = max(maxVolts ?? v, v)
        }
        if let a = p[.amps] {
            minAmps = min(minAmps ?? a, a)
            maxAmps = max(maxAmps ?? a, a)
        }
        if p.driving {
            if p.speed >= 0 { peakSpeed = max(peakSpeed ?? 0, p.speed) }
            if let kw = p.power {
                maxPower = max(maxPower ?? 0, kw)
                maxRegen = max(maxRegen ?? 0, -kw)
            }
            if previous.driving && dt <= 5 {
                driving += dt
                if p.power != nil && previous.power != nil { powerSeconds += dt }
                if p.speed >= 0 && previous.speed >= 0 {
                    speedSeconds += dt
                    speedIntegral += (p.speed + previous.speed) * Double(dt) / 2
                }
                if p.speed == 0 { stopped += dt }
                if let brake = p[.brake] {
                    brakeCoverage += dt
                    if brake == 1 { braking += dt }
                }
            }
        } else if p.parked && previous.parked && dt <= 5,
                  let kw = p.power, let before = previous.power {
            parked += dt
            parkedEnergy += (kw + before) * Double(dt) / 7200
        }
    }
}

struct TyreReadings {
    private var readings = Array(repeating: [Float](), count: 4)

    mutating func add(_ values: SIMD4<Float>) {
        for index in 0..<4 where values[index].isFinite {
            readings[index].append(values[index])
        }
    }
    func medians() -> [Double] {
        guard readings.allSatisfy({ !$0.isEmpty }) else { return [] }
        return readings.map { wheel in
            let sorted = wheel.sorted()
            return Double(sorted[(wheel.count - 1) / 2] + sorted[wheel.count / 2]) / 200
        }
    }
}

extension Session {
    mutating func collect(_ time: Int, _ sample: Sample, every step: Int) {
        if trace == nil { trace = [] }
        if time - (trace?.last?.time ?? 0) >= step {
            trace?.append(Trace(time, sample))
        }
    }

    // Mean observed power for each whole percentage of charge.
    var chargeByLevel: [(level: Double, power: Double)] {
        var groups = [Int: [Double]]()
        for point in trace ?? [] {
            if let level = point[.soc], let power = point[.input], power > 0 {
                groups[Int(level), default: []].append(power)
            }
        }
        return groups.keys.sorted().map { level in
            let powers = groups[level]!
            return (Double(level), powers.reduce(0,+) / Double(powers.count))
        }
    }
}
