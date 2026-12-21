// SPDX-License-Identifier: MPL-2.0

import Foundation

extension Int {
    var date: Date { Date(timeIntervalSince1970: Double(self)) }
}

struct Day: Codable, Identifiable {
    var id: Date
    var stats: DailyStats?
    var km = 0.0
    var net = 0.0
    var charge = 0.0
    var soc: Double?
}

struct Point: Codable, Identifiable {
    var id: Int
    var value: Double
}

struct Session: Codable, Identifiable {
    var id: Int
    var end: Int
    var firstKM: Double
    var lastKM: Double
    var startLevel: Double?
    var endLevel: Double?
    var energy = 0.0
    var regen = 0.0
    var peak = 0.0
    var hourly: [Int: Double]?
    var estimated = false
    var trace: [Trace]?
    var curve = [Point]()
    var km: Double { max(0, lastKM - firstKM) }
    var seconds: Int { end - id }

    mutating func record(time: Int, value: Double, sample: Sample, km: Double) {
        end = time
        lastKM = km
        if sample.soc >= 0 {
            if startLevel == nil { startLevel = sample.soc }
            endLevel = sample.soc
        }
        peak = max(value, peak)
        if time - (curve.last?.id ?? 0) >= 30 {
            curve.append(Point(id: time, value: value))
        }
    }
}

struct Report: Codable {
    var start, end: Int
    var initialKM, odometer: Double
    var level, range, temperature: Double?
    var pressures: [Double]
    var days: [Day]
    var trips, charges: [Session]
    var distribution: Distribution?
    var distance: Double { odometer - initialKM }
    // The trip list counts each trip in full on its departure day, even across midnight.
    var tripDistance: Double { trips.reduce(0) { $0 + $1.km } }
    var charged: Double { charges.reduce(0) { $0 + $1.energy } }
    var used: Double { days.reduce(0) { $0 + $1.net } }
    var consumption: Double? {
        if distribution == nil { return distance > 0 && used > 0 ? used * 100 / distance : nil }
        guard let rate = Period(days: days).consumption, rate > 0 else { return nil }
        return rate
    }
    var averageSpeed: Double? {
        let seconds = days.reduce(0) { $0 + ($1.stats?.speedSeconds ?? 0) }
        if seconds > 0 { return days.reduce(0) { $0 + ($1.stats?.speedIntegral ?? 0) } / Double(seconds) }
        return distribution == nil && drivingTime > 0 ? distance * 3600 / Double(drivingTime) : nil
    }
    var regenerated: Double { trips.reduce(0) { $0 + $1.regen } }
    var drivingTime: Int { trips.reduce(0) { $0 + $1.seconds } }
}

extension Telemetry {
    func report(calendar: Calendar = .current) throws -> Report {
        let times = samples.keys.sorted()
        guard let first = times.first(where: { samples[$0]!.odometer >= 0 }),
              let last = times.last(where: { samples[$0]!.odometer >= 0 }),
              last > first else { throw ImportError.data }
        return try Report.build(first: first, last: last, calendar: calendar) { visit in
            for time in times where first <= time && time <= last { visit(time, samples[time]!) }
        }
    }
}

extension Report {
    // Two kilometres of rounding margin, plus 300 km/h over the elapsed time.
    static func maximumJump(seconds: Int) -> Double {
        2 + Double(max(0, seconds)) * 300 / 3600
    }

    // One ordered stream keeps trips and charges intact across ZIP and day boundaries.
    static func build(first: Int, last: Int, calendar: Calendar,
                      stream: (_ visit: (Int, Sample) -> Void) throws -> Void) throws -> Report {
        guard last > first else { throw ImportError.data }
        var pressures = [Double]()
        var initial: Double?
        var km = 0.0
        var level: Double?, range: Double?, temp: Double?
        var days = [Day(id: calendar.startOfDay(for: first.date))]
        var stats = DailyStats()
        var tyres = TyreReadings()
        var distribution = Distribution()
        func finishDay() {
            stats.tyres = tyres.medians()
            if let daily = stats.distribution { distribution.add(daily) }
            days[days.count - 1].stats = stats
            tyres = TyreReadings()
            stats = DailyStats()
        }
        var tomorrow = calendar.date(byAdding: .day, value: 1, to: days[0].id)!
        var trips = [Session](), charges = [Session]()
        var trip: Session?, charge: Session?
        var pendingCharge = [Int: Double]()
        var hourly = [Int: Double]()
        var hourEnd = 0, hour = 0
        var previous = Sample(), previousTime = first
        var odometerTime = first

        // Driving readings and charge intervals advance in time. Resolve the local
        // hour once per boundary, including timezone and daylight-saving changes.
        func updateHour(at time: Int) {
            guard time >= hourEnd else { return }
            hour = calendar.component(.hour, from: time.date)
            hourEnd = max(time + 1, Int(calendar.dateInterval(of: .hour, for: time.date)!.end.timeIntervalSince1970))
        }

        func finishTrip() {
            if let s = trip, s.km > 0 || (s.peak >= 5 && s.seconds >= 30) { trips.append(s) }
            trip = nil
        }
        func finishCharge() {
            if var s = charge, s.energy > 0.05 {
                s.estimated = s.estimated || s.id == first || s.end == last
                s.hourly = hourly
                charges.append(s)
                for (day, kWh) in pendingCharge { days[day].charge += kWh }
            }
            hourly.removeAll(keepingCapacity: true)
            pendingCharge.removeAll(keepingCapacity: true)
            charge = nil
        }

        try stream { time, p in
            // Read the starting odometer in this pass so the first compressed
            // day does not have to be decompressed and validated twice.
            if initial == nil {
                guard time == first, p.odometer >= 0 else { return }
                initial = p.odometer
                km = p.odometer
            }
            if (0..<4).allSatisfy({ p.tyres[$0].isFinite }) {
                pressures = (0..<4).map { Double(p.tyres[$0]) / 100 }
            }
            while time.date >= tomorrow {
                finishDay()
                days.append(Day(id: tomorrow))
                tomorrow = calendar.date(byAdding: .day, value: 1, to: tomorrow)!
            }
            let index = days.count - 1
            let before = km
            // Ignore a reading that implies more than 300 km/h since the last accepted one.
            // A single corrupt value would otherwise hide every later, correct reading.
            if p.odometer >= km && p.odometer - km <= Self.maximumJump(seconds: time - odometerTime) {
                days[index].km += p.odometer - km
                km = p.odometer
                odometerTime = time
            }
            if p.soc >= 0 { days[index].soc = p.soc; level = p.soc }
            if p.range >= 0 { range = p.range }
            if let t = p.temperature { temp = t }
            let dt = time - previousTime
            let gap = dt > 5 && km - before > 1
            if gap { stats.missingKM += km - before }
            stats.read(p, previous: previous, dt: dt)
            tyres.add(p.tyres)
            if p.driving {
                if stats.distribution == nil { stats.distribution = Distribution() }
                updateHour(at: time)
                stats.distribution?.record(p, previous: previous, dt: dt, hour: hour)
            }
            let charging = p.charge >= 0.1 && !p.driving
            if let s = charge, p.driving || time - s.end > 1200 || km != s.lastKM { finishCharge() }
            if let s = trip, charging || time - s.end > 180 { finishTrip() }

            if charging {
                if charge == nil { charge = Session(id: time, end: time, firstKM: km, lastKM: km) }
                // Interpolate only between observed positive powers at the same odometer.
                if previous.charge >= 0.1 && charge!.end == previousTime {
                    let energy = (previous.charge + p.charge) * Double(dt) / 7200
                    charge!.energy += energy
                    // Apportion measured energy across local tariff boundaries.
                    var cursor = previousTime
                    while cursor < time {
                        updateHour(at: cursor)
                        let next = min(hourEnd, time)
                        hourly[hour, default: 0] += energy * Double(next - cursor) / Double(dt)
                        cursor = next
                    }
                    pendingCharge[index, default: 0] += energy
                    if dt > 10 { charge!.estimated = true }
                }
                charge!.collect(time, p, every: 30)
                charge!.record(time: time, value: p.charge, sample: p, km: km)
            } else if p.driving {
                if trip == nil { trip = Session(id: time, end: time, firstKM: before, lastKM: km) }
                if gap { trip!.estimated = true }
                if previous.driving && dt <= 5, let a = previous.power, let b = p.power {
                    let energy = (a + b) * Double(dt) / 7200
                    trip!.energy += energy
                    trip!.regen += max(0, -energy)
                    days[index].net += energy
                    stats.regen += max(0, -energy)
                } else if trip!.id != time && previous.driving { trip!.estimated = true }
                trip!.collect(time, p, every: 5)
                trip!.record(time: time, value: max(0, p.speed), sample: p, km: km)
            }
            previous = p
            previousTime = time
        }
        guard let initial else { throw HistoryError.damaged }
        finishTrip()
        finishCharge()
        finishDay()
        let indices = Dictionary(uniqueKeysWithValues: days.indices.map { (days[$0].id, $0) })
        for s in trips {
            guard let i = indices[calendar.startOfDay(for: s.id.date)] else { continue }
            days[i].stats?.trips += 1
            if let a = s.startLevel, let b = s.endLevel {
                days[i].stats?.discharge += a - b
                days[i].stats?.dischargeKM += s.km
            }
        }
        for s in charges {
            if let i = indices[calendar.startOfDay(for: s.id.date)] { days[i].stats?.sessions += 1 }
        }
        guard level != nil else { throw ImportError.data }
        return Report(start: first, end: last, initialKM: initial, odometer: km,
                      level: level, range: range, temperature: temp, pressures: pressures,
                      days: days, trips: trips.reversed(), charges: charges.reversed(), distribution: distribution)
    }
}
