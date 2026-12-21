// SPDX-License-Identifier: MPL-2.0

import Foundation

func statementTests(_ root: URL) throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 21, minute: 59, second: 58))!
    let from = Int(date.timeIntervalSince1970)
    var sample = Telemetry()
    for second in 0...4 {
        sample.samples[from + second] = Sample(odometer: 400, speed: 0, gear: 4, charge: 180, soc: 15)
    }
    let report = try sample.report(calendar: calendar)
    let charge = report.charges[0]
    near(charge.hourly?[21], 0.1)
    near(charge.hourly?[22], 0.1)
    let battery = BatteryReview(report)
    precondition(battery.low == 4 && battery.high == 0 && battery.capacity == nil)
    var library = Library()
    precondition(library.rates.electricity == 0 && library.rates.petrol == 0)
    precondition(library.book.cost(charge, rates: library.rates) == nil)
    var unknown = library
    unknown.rates.petrol = 1.8
    precondition(unknown.comparison(charge, consumption: 20) == nil)
    unknown.book.set(Invoice(supply: .free), for: charge)
    near(unknown.comparison(charge, consumption: 20)?.electricCost, 0)
    unknown.rates.currencyCode = "EUR"
    let restored = try Library.decode(unknown.backup())
    precondition(restored.rates.currency == "EUR")
    unknown.rates = Rates(electricity: 0.30, petrol: 1.8, isExample: true, currencyCode: nil)
    let migrated = try Library.decode(unknown.backup())
    precondition(migrated.rates.currency == "CHF" && migrated.rates.electricity == 0 && migrated.rates.petrol == 0)
    unknown.rates.isExample = false
    let retained = try Library.decode(unknown.backup())
    precondition(retained.rates.currency == "CHF" && retained.rates.electricity == 0.30)
    library.book.home = 0.40
    library.book.night = 0.20
    library.book.defaultSupply = .home
    near(library.book.cost(charge, rates: library.rates), 0.06)
    library.book.set(Invoice(supply: .station, unit: 0.50, total: 2), for: charge)
    near(library.book.cost(charge, rates: library.rates), 2)
    var expanded = charge
    expanded.id -= 30
    near(library.book.cost(expanded, rates: library.rates), 2)
    library.book.set(Invoice(supply: .free), for: expanded)
    near(library.book.cost(expanded, rates: library.rates), 0)
    library.book.set(nil, for: expanded)
    precondition(library.book.invoices.isEmpty)
    let decoded = try Library.decode(library.backup())
    near(decoded.book.home, 0.40)
    var invalid = library
    invalid.book.home = -2
    do { _ = try Library.decode(invalid.backup()); fatalError("Accepted a negative rate") } catch HistoryError.damaged {}
    print("OK · Off-peak rates, hourly energy, invoice priority, extended sessions and free charging")

    let multi = try Telemetry.decode(root.appendingPathComponent("03-complete.zip")).report(calendar: calendar)
    let dec = calendar.date(byAdding: .day, value: 2, to: date)!
    let jan = calendar.date(byAdding: .month, value: 1, to: dec)!
    library.book.expenses = [
        Expense(kind: .lease, date: date, amount: 375, monthly: true, until: jan),
        Expense(kind: .subscription, date: dec, amount: 5, monthly: true),
        Expense(kind: .winter, date: dec, amount: 100)
    ]
    library.book.set(Invoice(supply: .office, total: 8), for: multi.charges[0])
    let november = Statement(report: multi, library: library, date: date, calendar: calendar)
    let december = Statement(report: multi, library: library, date: dec, calendar: calendar)
    let year = Statement(report: multi, library: library, date: dec, annual: true, calendar: calendar)
    let next = Statement(report: multi, library: library, date: jan, annual: true, calendar: calendar)
    near(november.allCosts, 375)
    near(december.allCosts, 488)
    near(year.allCosts, november.allCosts + december.allCosts)
    near(next.allCosts, 0)
    var extended = library
    extended.book.expenses.append(Expense(kind: .service, date: jan, amount: 10))
    let january = Statement(report: multi, library: extended, date: jan, annual: true, calendar: calendar)
    near(january.allCosts, 390)
    near(year.period.km, 4)
    near(december.chargingCost, 13)
    precondition(multi.months(calendar: calendar).count == 2)
    precondition(november.sessions.isEmpty && december.sessions.count == 1 && november.trips.count == 1)
    precondition(november.observed == 1 && december.observed == 1 && next.observed == 0)
    near(december.previousKM, november.period.km)
    let snap = try Library.decode(library.backup())
    precondition(snap.book.expenses.count == 3 && snap.book.invoices.count == 1)
    print("OK · Month and year boundaries, inclusive end dates, costs and subscriptions")

    let p = Projection(used: 30_000, remaining: 30_000, daysLeft: 1000, target: 30_000, currentPenalty: 0, forecast: 60_000, forecastPenalty: 0)
    near(p.budget(days: 7), 210)
    near(p.scenario(contract: .original, factor: 1, extra: 1500)?.fee, 405)
    near(p.scenario(contract: .original, factor: 0.8, extra: 1500)?.fee, 0)
    near(p.scenario(contract: .original, factor: 1.2, extra: 0)?.distance, 66000)
    var synthetic = multi
    synthetic.trips = [15.0,16,17].enumerated().map { i, energy in
        Session(id: from + i, end: from + i + 1, firstKM: 0, lastKM: 100, startLevel: 85, endLevel: 65, energy: energy)
    }
    near(BatteryReview(synthetic).capacity, 80)
    synthetic.trips[0].estimated = true
    precondition(BatteryReview(synthetic).capacity == nil)
    print("OK · Lease reserves, trip simulation, median capacity and minimum sample size")

    var saved = Library()
    _ = try saved.merge([root.appendingPathComponent("03-complete.zip")])
    let cloud = DriveFolder(url: root.appendingPathComponent("billing"))
    try FileManager.default.createDirectory(at: cloud.url, withIntermediateDirectories: true)
    let first = try cloud.exchange(saved, fresh: false, link: DriveLink(name: "demo", bookmark: Data()))
    saved.book = library.book
    let second = try cloud.exchange(saved, fresh: false, link: first.link)
    precondition(second.link.copies.count == 2 && second.link.copies[0].timestamp != nil)
    let key = saved.history.vehicle!
    let old = try cloud.version(second.link.copies[0], device: first.link.device, expected: key)
    let current = try cloud.version(second.link.copies[1], device: first.link.device, expected: key)
    precondition(old.ownership == nil && current.book.expenses.count == 3)
    do { _ = try cloud.version(second.link.copies[1], device: first.link.device, expected: Data()); fatalError("Accepted the wrong vehicle") } catch HistoryError.vehicle {}
    print("OK · Simulated iCloud Drive versions, logbook preservation and vehicle checks")
}

func monthlyExample(_ url: URL) throws {
    var library = Library()
    let imported = try library.merge([url])
    let report = try library.history.report()
    let incomplete = Statement(report: report, library: library, date: report.end.date)
    precondition(!incomplete.hasPrices && incomplete.savings == nil)
    var dates = DateSelection(report)
    library.rates = Rates(electricity: 0.27, petrol: 1.8, litres: 7, efficiency: 90, isExample: false)
    library.book.set(Invoice(supply: .station, total: 7.8), for: report.charges[0])
    // Every session is a 60 km trip and a 16 kWh charge, except the 140 km motorway
    // trip and the 35.67 kWh fast charge on 5 November.
    func checkSessions(_ filtered: Report, count: Int, cost: Double, roadTrip: Bool = false) {
        precondition(filtered.trips.count == count && filtered.charges.count == count)
        near(filtered.tripDistance, Double(count) * 60 + (roadTrip ? 80 : 0))
        near(filtered.charged, Double(count) * 16 + (roadTrip ? 19.66527 : 0), 0.01)
        near(library.book.total(filtered.charges, rates: library.rates), cost)
    }
    precondition(dates.range() == nil)
    checkSessions(report.filtered(dates.range())!, count: 14, cost: 69.27, roadTrip: true)
    // The sample covers the default speed comparison and fast-charging window.
    near(report.distribution?.compare(slow: 100, fast: 120)?.energySaved, 0.7 * (28 - 23), 0.05)
    precondition(FastChargeProfile(report.charges)?.bestWindow(adding: 50)?.start == 20)
    dates.scope = .month
    let calendar = Calendar.current
    let end = report.end.date
    let decemberReport = report.filtered(dates.range(now: end))!
    near(decemberReport.distance, 360)
    checkSessions(decemberReport, count: 6, cost: 29.40)
    precondition(decemberReport.drivingTime == 6 * 3600)
    near(decemberReport.consumption, 20)
    let novemberDates = dates.first...calendar.date(byAdding: .day, value: -1, to: decemberReport.days[0].id)!
    let novemberReport = report.filtered(novemberDates)!
    near(novemberReport.distance, 560)
    precondition(decemberReport.trips.count + novemberReport.trips.count == report.trips.count)
    precondition(decemberReport.charges.count + novemberReport.charges.count == report.charges.count)
    var distribution = decemberReport.distribution!
    distribution.add(novemberReport.distribution!)
    precondition(distribution.hours == report.distribution!.hours && distribution.pedal == report.distribution!.pedal)
    precondition(distribution.speeds.map(\.seconds) == report.distribution!.speeds.map(\.seconds))
    dates.scope = .recent
    let rolling = dates.range(now: end)!
    precondition(calendar.dateComponents([.day], from: rolling.lowerBound, to: rolling.upperBound).day == 29)
    checkSessions(report.filtered(rolling)!, count: 9, cost: 42.36)
    precondition(report.filtered(dates.range(now: calendar.date(byAdding: .year, value: 1, to: end)!)) == nil)
    dates.scope = .custom
    // Both endpoints are included. The invoice on the last day is outside this range.
    var custom = dates
    custom.first = calendar.date(byAdding: .day, value: -26, to: dates.last)!
    custom.last = calendar.date(byAdding: .day, value: -3, to: dates.last)!
    checkSessions(report.filtered(custom.range())!, count: 8, cost: 34.56)
    dates.first = dates.last
    precondition(report.filtered(dates.range())?.days.count == 1)
    checkSessions(report.filtered(dates.range())!, count: 1, cost: 7.80)
    // Sessions crossing midnight belong in full to their start day.
    var overnight = report
    let midnight = Int(decemberReport.days[0].id.timeIntervalSince1970)
    overnight.trips = [Session(id: midnight - 60, end: midnight + 60, firstKM: 100, lastKM: 102)]
    overnight.charges = [Session(id: midnight - 60, end: midnight + 60, firstKM: 100, lastKM: 100, energy: 1)]
    let before = overnight.filtered(novemberDates)!
    let after = overnight.filtered(decemberReport.days[0].id...dates.last)!
    near(before.tripDistance, 2)
    near(after.tripDistance, 0)
    near(before.charged, 1)
    near(after.charged, 0)
    let receipt = library.history.imports.last!.imported
    let reminder = ImportReminder(history: library.history, fallback: end, interval: 7)
    precondition(reminder.date == calendar.date(byAdding: .day, value: 7, to: receipt))
    let auto = ImportReminder(history: library.history, fallback: end, interval: 0)
    precondition(auto.suggestedDays == report.days.count)
    precondition(auto.date == calendar.date(byAdding: .day, value: report.days.count, to: receipt))
    print("OK · Periods, distributions, currencies, legacy rates, missing prices, free charging and reminders")
    library.book.expenses = [Expense(kind: .lease, date: report.start.date, amount: 395, monthly: true),
                             Expense(kind: .winter, date: report.end.date, amount: 90)]
    let december = Statement(report: report, library: library, date: report.end.date)
    let november = Statement(report: report, library: library, date: report.start.date)
    let year = Statement(report: report, library: library, date: report.end.date, annual: true)
    precondition(december.observed == 6 && december.daysInPeriod == 31)
    precondition(november.observed == 8 && november.daysInPeriod == 30)
    precondition(imported.days.count == year.observed && year.observed == 14)
    print("OK · 14 imported dates, November 8/30, December 6/31")
    near(december.electricity, 29.4)
    near(december.savings, 25.032)
    near(december.allCosts, 514.4)
    near(december.period.km, 360)
    near(december.period.consumption, 20)
    near(november.period.km, 560)
    // November: seven 60 km trips at 13.6 kWh and the 140 km motorway trip at 35.69 kWh.
    near(november.period.consumption, 23.3737, 0.01)
    near(december.change, -14.4337, 0.01)
    near(year.allCosts, november.allCosts + december.allCosts)
    near(year.period.km, 920)
    near(BatteryReview(report).capacity, 60)
    // Without a lease, reports show no balance or fee. A saved lease brings them back.
    precondition(library.contract == nil && december.lease == nil && year.lease == nil)
    var leased = library
    leased.contract = Contract(start: report.start.date, end: report.start.date.addingTimeInterval(4 * 365 * 86400),
                               initialKM: report.initialKM, allowance: 60000, tolerance: 0, penaltyRate: 0.27)
    let withLease = Statement(report: report, library: leased, date: report.end.date)
    near(withLease.lease?.used, 920)
    let reread = try Library.decode(leased.backup())
    let unleased = try Library.decode(library.backup())
    precondition(reread.contract?.allowance == 60000 && unleased.contract == nil)
    let again = try library.merge([url])
    precondition(!again.changed && library.book.invoices.count == 1 && library.book.expenses.count == 2)
    let test = try Library.decode(library.backup())
    near(Statement(report: report, library: test, date: report.end.date).allCosts, 514.4)
    print("OK · Two months, 920 km, CHF 514.40 total, CHF 25.03 savings and reimport")
}
