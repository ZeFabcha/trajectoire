// SPDX-License-Identifier: MPL-2.0

import Foundation

// What driving at a lower cruising speed would have changed, based on the
// driver's own average consumption near each speed.
struct SpeedComparison {
    let slow, fast: Double
    let distance: Double
    let slowRate, fastRate: Double
    // Positive when the lower speed would have used less energy.
    var energySaved: Double { distance * (fastRate - slowRate) / 100 }
    var extraSeconds: Double { distance * 3600 / slow - distance * 3600 / fast }
}

extension Distribution {
    static let cruiseBands = 21

    static func cruiseBand(_ speed: Double) -> Int {
        Int((speed / 10).rounded())
    }

    // Both bands need enough distance with power readings to give a stable average.
    func compare(slow: Double, fast: Double, minimum: Double = 10) -> SpeedComparison? {
        let a = Self.cruiseBand(slow), b = Self.cruiseBand(fast)
        guard let cruise, a >= 1, a < b, b < cruise.count - 1 else { return nil }
        let low = cruise[a], high = cruise[b]
        guard low.distance >= minimum, high.distance >= minimum,
              let slowRate = low.consumption, let fastRate = high.consumption else { return nil }
        return SpeedComparison(slow: Double(a * 10), fast: Double(b * 10), distance: high.distance,
                               slowRate: slowRate, fastRate: fastRate)
    }
}

struct ChargeWindow: Equatable {
    let start, end: Int
    let minutes: Double
    let energy: Double
    var averagePower: Double { minutes > 0 ? energy * 60 / minutes : 0 }
}

// The battery range where the driver's own fast charges add a given amount the quickest.
struct FastChargeProfile {
    let sessions: Int
    let threshold: Double
    let kWhPerPoint: Double
    let power: [Int: Double]

    // Keep sessions that reached at least 70% of the best peak, and 50 kW or more,
    // so slower chargers do not drag the curve down.
    init?(_ charges: [Session]) {
        guard let best = charges.map(\.peak).max(), best >= 50 else { return nil }
        let threshold = max(50, best * 0.7)
        let fast = charges.filter { $0.peak >= threshold }
        var energy = 0.0, points = 0.0
        for session in fast {
            guard let a = session.startLevel, let b = session.endLevel, b - a >= 10 else { continue }
            energy += session.energy
            points += b - a
        }
        guard points > 0, energy > 0 else { return nil }
        var groups = [Int: [Double]]()
        for session in fast {
            for (level, power) in session.chargeByLevel where power >= 1 {
                groups[Int(level), default: []].append(power)
            }
        }
        var curve = groups.mapValues { $0.reduce(0, +) / Double($0.count) }
        // Readings arrive about every 30 seconds, so a fast charge skips some levels.
        // Fill short gaps between two recorded levels, but never extrapolate.
        let levels = curve.keys.sorted()
        for (a, b) in zip(levels, levels.dropFirst()) where b - a > 1 && b - a <= 5 {
            for level in (a + 1)..<b {
                let t = Double(level - a) / Double(b - a)
                curve[level] = curve[a]! + (curve[b]! - curve[a]!) * t
            }
        }
        guard !curve.isEmpty else { return nil }
        self.sessions = fast.count
        self.threshold = threshold
        self.kWhPerPoint = energy / points
        self.power = curve
    }

    func bestWindow(adding span: Int) -> ChargeWindow? {
        guard span > 0, let low = power.keys.min(), let high = power.keys.max() else { return nil }
        var best: ChargeWindow?
        var start = low
        while start + span <= high + 1 {
            var minutes = 0.0
            var complete = true
            for level in start..<(start + span) {
                guard let kW = power[level] else { complete = false; break }
                minutes += kWhPerPoint * 60 / kW
            }
            if complete, minutes < best?.minutes ?? .infinity {
                best = ChargeWindow(start: start, end: start + span, minutes: minutes, energy: kWhPerPoint * Double(span))
            }
            start += 1
        }
        return best
    }
}
