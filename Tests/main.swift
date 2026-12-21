// SPDX-License-Identifier: MPL-2.0

import Foundation

func near(_ value: Double?, _ expected: Double, _ epsilon: Double = 0.001) {
    precondition(abs((value ?? .infinity) - expected) < epsilon, "Unexpected result for \(expected)")
}

for region in ["fr_CH", "en_GB", "en_CA", "fr_FR", "und"] {
    precondition(FuelPreference.automatic.resolved(in: Locale(identifier: region)) == .litres)
}
precondition(FuelPreference.automatic.resolved(in: Locale(identifier: "en_US")) == .gallons)
precondition(FuelPreference.automatic.resolved(in: Locale(identifier: "fr_US")) == .gallons)
precondition(FuelPreference.litres.resolved(in: Locale(identifier: "en_US")) == .litres)
precondition(FuelPreference.gallons.resolved(in: Locale(identifier: "fr_CH")) == .gallons)

let miles = DistanceUnits.miles
let metric = DistanceUnits.kilometres
precondition(DistancePreference.automatic.resolved(in: Locale(identifier: "fr_CH")) == metric)
precondition(DistancePreference.automatic.resolved(in: Locale(identifier: "en_US")) == miles)
precondition(DistancePreference.automatic.resolved(in: Locale(identifier: "en_GB")) == miles)
precondition(DistancePreference.kilometres.resolved(in: Locale(identifier: "en_US")) == metric)
precondition(DistancePreference.miles.resolved(in: Locale(identifier: "fr_CH")) == miles)
near(miles.distance(160.9344), 100)
near(miles.rate(20), 32.18688)
near(miles.distance(-16.09344), -10)
near(miles.storedDistance("12,5", original: nil), 20.1168)
precondition(miles.storedDistance("9999999", original: nil) == nil)
precondition(miles.storedDistance("", original: nil) == nil)
near(miles.storedRate("0.50", original: 0), 0.3106856)
for unit in [miles, metric] {
    near(unit.distance(780) * unit.rate(0.27), 780 * 0.27)
    near(unit.distance(780) * unit.rate(21.43589743589745) / 100, 167.2)
    near(unit.perKM(unit.rate(7.5)), 7.5)
    near(unit.kilometres(unit.distance(60000)), 60000)
    for value in [0.0, 0.12345678, 189.985141, 60000.0, 10000000.0] {
        precondition(unit.storedDistance(unit.input(value), original: value) == value)
        precondition(unit.storedRate(unit.rateInput(value), original: value) == value)
    }
}
precondition(miles.axis("km/h").label == "mph" && miles.axis("kWh/100 km").label == "kWh/100 mi")
near(miles.axis("km/h").factor * 120, 74.56454)
near(miles.axis("kWh/100 km").factor * 18, 28.968192)
near(miles.axis("kW").factor, 1)
let legacySummary = try JSONDecoder().decode(Snapshot.self, from: Data(#"{"date":0,"km":360}"#.utf8))
precondition(legacySummary.units == metric)
let legacyIndicators = try JSONDecoder().decode([Indicator].self, from: Data(#"["XPENG à 100 %","Distance"]"#.utf8))
precondition(legacyIndicators == [.indicated, .distance])
let roundTrip = try JSONDecoder().decode([Indicator].self, from: JSONEncoder().encode(Indicator.allCases))
precondition(roundTrip == Indicator.allCases)
// Older versions saved recipes as a bare array. Equal names must remain independent.
do {
    let first = Recipe(title: "Distance", y: .distance)
    let second = Recipe(title: "Distance", y: .range)
    var charts = try ChartCollection.read(JSONEncoder().encode([first, second]))
    precondition(charts.order.isEmpty && charts.recipes == [first, second])
    charts.toggle(.custom(first.id))
    charts.toggle(.charging(.average))
    charts.toggle(.standard(.distance))
    charts.toggle(.comparison(.distance))
    charts.toggle(.custom(second.id))
    charts.toggle(.custom(second.id))
    charts.order.swapAt(0, 2)
    var library = Library()
    library.favorites = try JSONEncoder().encode(charts)
    let restored = try Library.decode(library.backup())
    var saved = try ChartCollection.read(restored.favorites)
    precondition(saved.order == [.standard(.distance), .charging(.average), .custom(first.id), .comparison(.distance)])
    precondition(saved.recipes == charts.recipes)
    saved.delete(first.id)
    precondition(saved.recipes == [second] && !saved.order.contains(.custom(first.id)))
    saved.order += [.standard(.distance), .custom(first.id)]
    let clean = try ChartCollection.read(JSONEncoder().encode(saved))
    precondition(clean.order == [.standard(.distance), .charging(.average), .comparison(.distance)])
    print("OK · Chart migration, stars, ordering, backup, deletion and duplicate titles")
}
let widget = Snapshot(date: .now, km: 360, remaining: -10, consumption: 18, displayUnits: .miles)
let decoded = try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(widget))
precondition(decoded.units == miles && decoded.km == 360 && decoded.consumption == 18)
near(decoded.units.distance(decoded.km), 223.6936)
print("OK · Regional units, speed, consumption, cost and lossless distance inputs")

var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(identifier: "Europe/Zurich")!
func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
    cal.date(from: DateComponents(year: year, month: month, day: day))!
}

let start = date(2026, 8, 1)
let end = date(2030, 8, 1)
var contract = Contract(start: start, end: end, initialKM: 0, allowance: 60000, tolerance: 0, penaltyRate: 0.27)
let status = contract.estimate(at: date(2026, 12, 14), odometer: 4977, calendar: cal)!
near(status.remaining, 55023)
near(status.forecast, 53862.2)
near(status.forecastPenalty, 0)
near(status.currentPenalty, 0)
near(status.target, 5544.14784)
precondition(status.daysLeft == 1326)
precondition(contract.estimate(at: start, odometer: 0, calendar: cal)!.forecast == nil)
precondition(contract.estimate(at: date(2026, 6, 1), odometer: 0, calendar: cal) == nil)
contract.initialKM = 100
contract.tolerance = 500
let exceeded = contract.estimate(at: end, odometer: 61600, calendar: cal)!
near(exceeded.currentPenalty, 270)
near(exceeded.forecastPenalty, 270)
near(exceeded.remaining, -1500)
precondition(contract.valid && !Contract(start: end, end: start, initialKM: 0, allowance: 1, tolerance: 0, penaltyRate: 0).valid)
precondition(!Contract(start: start, end: end, initialKM: 0, allowance: 0, tolerance: 0, penaltyRate: 0).valid)

// A corrupt odometer value must not hide the readings that follow it.
func drive(_ odometers: [Int: Double], seconds: Int = 600) throws -> Report {
    var telemetry = Telemetry()
    for i in 0..<seconds {
        var sample = Sample()
        sample.odometer = odometers[i] ?? 10_000 + Double(i) / 60
        sample.soc = 80; sample.speed = 60; sample.gear = 1; sample.power = 15
        telemetry.samples[1_790_000_000 + i] = sample
    }
    return try telemetry.report()
}
near(try drive([:]).distance, 599.0 / 60)
let spiked = try drive([100: 1_999_999, 300: 50_000])
near(spiked.distance, 599.0 / 60)
near(spiked.odometer, 10_000 + 599.0 / 60)
// A genuine jump after a long gap without readings is kept.
var gap = Telemetry()
for (offset, km) in [(0, 10_000.0), (1, 10_000.0), (6 * 3600, 11_200.0), (6 * 3600 + 1, 11_200.0)] {
    var sample = Sample()
    sample.odometer = km; sample.soc = 80
    gap.samples[1_790_000_000 + offset] = sample
}
near(try gap.report().distance, 1200)
print("OK · Lease validation and odometer outliers")

precondition(Rates().compare(kWh: 50, consumption: 20) == nil)
let rates = Rates(electricity: 0.30, petrol: 1.80)
let result = rates.compare(kWh: 50, consumption: 20)!
near(result.km, 225)
near(result.electricCost, 15)
near(result.volume, 15.75)
near(result.petrolCost, 28.35)
near(result.savings, 13.35)
precondition(rates.compare(kWh: 50, consumption: 0) == nil)
precondition(Rates(efficiency: 101).compare(kWh: 20, consumption: 10) == nil)

let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try Data(repeating: 0, count: 120).write(to: tmp)
defer { try? FileManager.default.removeItem(at: tmp) }
do { _ = try Archive(url: tmp); fatalError("Accepted an invalid ZIP") } catch ImportError.invalid {}

var stream = Telemetry()
let t = 1_780_000_000
stream.samples[t] = Sample(odometer: 10, speed: 30, gear: 1, soc: 90, power: 36)
stream.samples[t+1] = Sample(odometer: 11, speed: 30, gear: 1, soc: 90, power: 36)
stream.samples[t+15] = Sample(odometer: 11, speed: 30, gear: 1, soc: 90, power: 36)
for i in [30, 150, 5000, 5120] {
    stream.samples[t+i] = Sample(odometer: 11, speed: 0, gear: 4, charge: 9, soc: 90)
}
let summary = try stream.report(calendar: cal)
near(summary.used, 0.01)
near(summary.charged, 0.6)
precondition(summary.charges.count == 2 && summary.trips.count == 1)
print("OK · Leasing, energy, missing data and invalid ZIP")


// An odometer jump must remain in distance but cannot imply a driving speed or a reliable consumption.
var sparse = Telemetry()
sparse.samples[t] = Sample(odometer: 10, speed: 15, gear: 1, soc: 90, power: 35)
sparse.samples[t+600] = Sample(odometer: 17, speed: 30, gear: 1, soc: 88, power: 30)
sparse.samples[t+601] = Sample(odometer: 17, speed: 40, gear: 1, soc: 88, power: 30)
let incomplete = try sparse.report(calendar: cal)
near(incomplete.distance, 7)
near(incomplete.averageSpeed, 35)
near(Indicator.missing.value(incomplete.days[0]), 7)
precondition(incomplete.consumption == nil && Indicator.consumption.value(incomplete.days[0]) == nil)
precondition(incomplete.trips[0].estimated)

// Parking requires contiguous measurements, gear P and no charging.
var parking = Telemetry()
for i in [0, 5, 200, 205] {
    parking.samples[t+i] = Sample(odometer: 10, speed: 0, gear: 4, charge: 0, soc: 90, power: 0.36)
}
let idle = try parking.report(calendar: cal)
near(idle.days.first?.stats?.parkedEnergy, 0.001, 0.000001)
near(Indicator.watts.value(idle.days[0]), 360)
precondition(idle.days[0].stats?.parked == 10)
precondition(Indicator.meanSpeed.value(idle.days[0]) == nil)
precondition(Indicator.fl.value(idle.days[0]) == nil)

var wheels = TyreReadings()
wheels.add(SIMD4<Float>(210,220,230,240))
wheels.add(SIMD4<Float>(230,240,250,260))
near(wheels.medians()[0], 2.2)
var bin = Distribution()
var driving = Sample(odometer: 10, speed: 60, gear: 1, soc: 90, power: 12)
driving.signals[Channel.throttle.rawValue] = 100
driving.signals[Channel.brake.rawValue] = 1
for _ in 0..<120 { bin.record(driving, previous: driving, dt: 1, hour: 10) }
near(bin.speeds[3].consumption, 20)
precondition(bin.pedal[5] == 120 && bin.brakes == 120 && bin.hours[10] == 120)
let raw = try JSONEncoder().encode(summary)
var old = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
old.removeValue(forKey: "distribution")
old["days"] = (old["days"] as! [[String: Any]]).map { $0.filter { $0.key != "stats" } }
let legacy = try JSONDecoder().decode(Report.self, from: JSONSerialization.data(withJSONObject: old))
precondition(legacy.distribution == nil && legacy.days[0].stats == nil)
near(legacy.consumption, 1)
print("OK · Coverage, parking, pressure, speed, pedals and legacy format")

// Only the website navigation is omitted in the app. Compare every character and link.
for path in ["docs/privacy.md", "docs/fr/privacy.md"] {
    let markdown = try String(contentsOfFile: path, encoding: .utf8)
    let blocks = try PrivacyPolicy(markdown: markdown).blocks
    var sections = markdown.components(separatedBy: "\n\n")
    precondition(sections.remove(at: 1).contains("](index.md)"))
    let expected = try AttributedString(markdown: sections.joined(separator: "\n\n"))
    let rendered = blocks.map { String($0.text.characters) }.joined()
    precondition(rendered == String(expected.characters), path)
    let links = blocks.flatMap { $0.text.runs.compactMap(\.link) }
    precondition(links == expected.runs.compactMap(\.link) && links.allSatisfy { $0.scheme == "https" }, path)
    precondition(blocks.first?.style == .heading(1) && blocks.contains { $0.style == .bullet }, path)
}
print("OK · Offline privacy policies in English and French")

if let folder = ProcessInfo.processInfo.environment["TRAJECTOIRE_FIXTURES"] {
    try historyTests(URL(fileURLWithPath: folder))
    try driveTests(URL(fileURLWithPath: folder))
    try garageTests(URL(fileURLWithPath: folder))
    try statementTests(URL(fileURLWithPath: folder))
    try monthlyExample(URL(fileURLWithPath: folder).appendingPathComponent("12-reports.zip"))
}
if CommandLine.arguments.count >= 2 {
    let report = try Telemetry.load(URL(fileURLWithPath: CommandLine.arguments[1]))
    var book = Library()
    let url = URL(fileURLWithPath: CommandLine.arguments[1])
    let result = try book.merge([url, url], legacy: report)
    precondition(result.added == result.skipped && book.history.imports.count == 1)
    let backup = try book.backup()
    let rebuilt = try Library.decode(backup).history.report()
    precondition(rebuilt.dailyCSV == report.dailyCSV)
    print("OK · Duplicate import, backup and restore", book.history.count, "unique readings,", backup.count, "bytes")
    let data = try JSONEncoder().encode(report)
    let saved = try JSONDecoder().decode(Report.self, from: data)
    near(saved.distance, saved.days.reduce(0) { $0 + $1.km })
    near(saved.charged, saved.days.reduce(0) { $0 + $1.charge })
    let period = saved.period(saved.days[0].id, saved.days.last!.id)
    near(period.km, saved.distance)
    precondition(saved.distribution != nil)
    for day in saved.days {
        for item in Indicator.allCases {
            if let value = item.value(day) { precondition(value.isFinite) }
        }
        if let speed = Indicator.meanSpeed.value(day), let peak = Indicator.peak.value(day) {
            precondition(speed <= peak + 0.01 || cal.startOfDay(for: day.id) == day.id && saved.trips.contains { $0.id.date < day.id && $0.end.date >= day.id })
        }
    }
    print(Indicator.allCases.count, "metrics,", period.usableKM, "km used to calculate consumption", saved.consumption as Any)
    print("OK · Import and backup", saved.distance, "km,", saved.trips.count, "trips,", saved.charges.count, "charges,", saved.charged, "kWh")
}

do {
    var cruise = Distribution()
    func drive(_ speed: Double, _ kW: Double, seconds: Int) {
        var p = Sample()
        p.speed = speed
        p.gear = 1
        p.power = kW
        for _ in 0..<seconds { cruise.record(p, previous: p, dt: 1, hour: 12) }
    }
    drive(100, 15, seconds: 3600)
    drive(120, 22, seconds: 3600)
    drive(104, 15.6, seconds: 60)
    precondition(Distribution.cruiseBand(104) == 10 && Distribution.cruiseBand(105) == 11 && Distribution.cruiseBand(95) == 10)
    let speed = cruise.compare(slow: 100, fast: 120)!
    near(speed.distance, 120)
    near(speed.slowRate, 15)
    near(speed.fastRate, 22 * 100 / 120.0)
    near(speed.energySaved, 4)
    near(speed.extraSeconds, 720)
    precondition(cruise.compare(slow: 120, fast: 100) == nil && cruise.compare(slow: 100, fast: 130) == nil)
    var merged = Distribution()
    merged.add(cruise)
    near(merged.compare(slow: 100, fast: 120)?.energySaved, 4)

    func charge(peak: Double, from start: Int, to end: Int, power: (Int) -> Double) -> Session {
        var session = Session(id: 1_800_000_000, end: 1_800_003_600, firstKM: 0, lastKM: 0,
                              startLevel: Double(start), endLevel: Double(end), energy: Double(end - start) * 0.8, peak: peak)
        session.trace = (start..<end).map { level in
            var p = Sample()
            p.soc = Double(level)
            p.charge = power(level)
            return Trace(1_800_000_000 + level * 30, p)
        }
        return session
    }
    let fast = charge(peak: 150, from: 10, to: 80) { $0 < 50 ? 150 : 150 - Double($0 - 50) * 3 }
    let slow = charge(peak: 40, from: 20, to: 60) { _ in 40 }
    let profile = FastChargeProfile([fast, slow])!
    precondition(profile.sessions == 1)
    near(profile.kWhPerPoint, 0.8)
    let window = profile.bestWindow(adding: 30)!
    precondition(window.start == 10 && window.end == 40)
    near(window.minutes, 9.6)
    near(window.averagePower, 150)
    precondition(profile.bestWindow(adding: 80) == nil)
    precondition(FastChargeProfile([slow]) == nil)
    print("OK · Cruising speed comparison and fast-charging window")
}
