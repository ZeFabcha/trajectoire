// SPDX-License-Identifier: MPL-2.0

import Foundation

func historyTests(_ folder: URL) throws {
    func zip(_ name: String) -> URL { folder.appendingPathComponent(name + ".zip") }
    let a = zip("01-start"), b = zip("02-continuation"), full = zip("03-complete")
    let sorted = zip("04-reversed"), other = zip("05-other-vehicle")
    let expected = try Telemetry.load(full)
    // The fixture spans midnight UTC, but stays within one local day in Zurich.
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(secondsFromGMT: 0)!
    var local = utc
    local.timeZone = TimeZone(identifier: "Europe/Zurich")!
    let data = try Telemetry.decode(full)
    var history = History()
    let digest = try Archive(url: full).digest
    let twoDays = try history.add(data, digest: digest, calendar: utc)
    precondition(twoDays.days.count == 2)
    history = History()
    let oneDay = try history.add(data, digest: digest, calendar: local)
    precondition(oneDay.days.count == 1)

    // Local midnight falls inside one UTC block. The DST Sunday is 23 hours long.
    let midnight = local.date(from: DateComponents(year: 2026, month: 3, day: 29))!
    let next = local.date(byAdding: .day, value: 1, to: midnight)!
    var sparse = Telemetry()
    for date in [midnight - 1, midnight, next - 1, next + 86400] {
        sparse.samples[Int(date.timeIntervalSince1970)] = Sample(odometer: 100, soc: 50)
    }
    history = History()
    let distinct = try history.add(sparse, digest: digest, calendar: local)
    let observed = try history.report(calendar: local).days.filter { $0.stats?.observed == true }
    precondition(distinct.days.count == 3 && distinct.days == Set(observed.map(\.id)))
    print("OK · Local midnight, UTC blocks, daylight saving time and missing days")

    // Local clocks jump from 01:59:59 to 03:00:00. Charging and driving
    // use the same hour lookup while consuming one ordered stream.
    let change = Int(midnight.timeIntervalSince1970) + 7200
    var crossing = Telemetry()
    for i in -3...3 {
        crossing.samples[change + i] = Sample(odometer: 12345, speed: 30, gear: 1, soc: 70)
    }
    for i in [3590, 3610] {
        crossing.samples[change + i] = Sample(odometer: 12345, speed: 0, gear: 4, charge: 36, soc: 70)
    }
    var timed = History()
    _ = try timed.add(crossing, digest: digest, calendar: local)
    let crossingReport = try timed.report(calendar: local)
    near(crossingReport.initialKM, 12345)
    near(crossingReport.distance, 0)
    precondition(crossingReport.distribution!.hours[1...3] == [2, 0, 4])
    near(crossingReport.charges.first?.hourly?[3], 0.1)
    near(crossingReport.charges.first?.hourly?[4], 0.1)
    do {
        _ = try Report.build(first: change, last: change + 1, calendar: local) { visit in
            visit(change + 1, Sample(odometer: 12345, soc: 70))
        }
        fatalError("Accepted a missing starting odometer")
    } catch HistoryError.damaged {}
    print("OK · Starting odometer and hourly driving and charging across a clock change")

    var library = Library()
    let first = try library.merge([a])
    precondition(first.added == 451 && first.skipped == 0)
    let copy = folder.appendingPathComponent("renamed.zip")
    try FileManager.default.copyItem(at: a, to: copy)
    let duplicate = try library.merge([copy])
    precondition(!duplicate.changed && duplicate.skipped == 451 && duplicate.days.isEmpty)
    let overlap = try library.merge([b])
    precondition(overlap.added == 450 && overlap.enriched == 331 && library.history.count == 901)
    let fill = try library.merge([full])
    precondition(fill.added == 0 && fill.enriched == 120 && fill.skipped == 781)
    let reordered = try library.merge([sorted])
    let conflict = try library.merge([zip("07-conflict")])
    precondition(!reordered.changed && !conflict.changed && library.history.imports.count == 3)
    let merged = try library.history.report()
    precondition(merged.trips.count == 1 && merged.charges.count == 1)
    near(merged.distance, 4)
    near(merged.used, 1.2)
    near(merged.charged, 1.5)
    precondition(merged.dailyCSV == expected.dailyCSV)
    precondition(merged.pressures == expected.pressures)
    var reverse = Library()
    let batch = try reverse.merge([b, a, full])
    precondition(!fill.days.isEmpty && batch.days == first.days.union(overlap.days).union(fill.days))
    precondition(batch.days == Set(merged.days.map(\.id)))
    let reversed = try reverse.history.report()
    precondition(merged.dailyCSV == reversed.dailyCSV)
    print("OK · Duplicates, renamed files, overlaps, missing fields, conflicts, reverse order and session boundaries")

    var atomic = Library()
    do { _ = try atomic.merge([a, other]); fatalError("Mixed vehicles") } catch HistoryError.vehicle {}
    do { _ = try atomic.merge([b, zip("08-invalid")]); fatalError("Partially accepted a batch") } catch ImportError.invalid {}
    do { _ = try atomic.merge([a], legacy: expected); fatalError("Overwrote the legacy report") } catch HistoryError.legacy {}
    precondition(atomic.history.isEmpty)
    _ = try atomic.merge([full], legacy: expected)
    _ = try atomic.merge([zip("06-next-year")])
    let long = try atomic.history.report()
    precondition(long.days.count > 366 && long.trips.count == 2 && long.charges.count == 2)
    near(long.charged, 3)
    print("OK · Vehicle isolation, atomic batches, migration and history over a year")

    precondition(library.contract == nil) // A new vehicle has no lease.
    library.contract = .original
    library.contract!.allowance = 80000
    library.rates.electricity = 0.22
    library.favorites = Data("[]".utf8)
    let bytes = try library.backup()
    precondition(bytes.range(of: Data("TEST-TRAJECTOIRE-A".utf8)) == nil)
    let dir = folder.appendingPathComponent("sandbox")
    let storage = LibraryStorage(directory: dir)
    try storage.commit(library)
    let (reopened, report) = try storage.read()
    precondition(report?.dailyCSV == expected.dailyCSV && reopened.history.count == 901)
    var damaged = bytes
    damaged[bytes.count / 2] ^= 0x01
    do { _ = try Library.decode(damaged); fatalError("Accepted a damaged backup") } catch HistoryError.damaged {}
    library.reset(all: false)
    try storage.commit(library)
    let (cleared, empty) = try storage.read()
    precondition(empty == nil && cleared.history.isEmpty && cleared.contract?.allowance == 80000 && !cleared.favorites.isEmpty)
    library.reset(all: true)
    try storage.commit(library)
    let (reset, noReport) = try storage.read()
    precondition(noReport == nil && reset.favorites.isEmpty && reset.contract == nil && reset.rates.electricity == 0)
    var restored = try Library.decode(bytes)
    let restoredReport = try restored.report()
    precondition(restoredReport?.dailyCSV == expected.dailyCSV && restored.rates.electricity == 0.22)
    let same = try restored.merge([full])
    precondition(!same.changed)
    print("OK · Isolated storage, integrity, CSV, both reset modes, restore and reimport")
}
