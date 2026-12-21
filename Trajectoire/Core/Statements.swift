// SPDX-License-Identifier: MPL-2.0

import Foundation

struct Statement {
    let interval: DateInterval
    let period: Period
    let sessions: [Session]
    let trips: [Session]
    let daysInPeriod: Int
    let billedThrough: Date
    let currency: String
    let hasPrices: Bool
    let electricity: Double
    let expenses: [ExpenseKind: Double]
    let petrol: Double?
    let lease: Projection?
    let asOf: Date?
    let previousConsumption: Double?
    let previousKM: Double?
    let observed: Int
    let missingKM: Double
    var allCosts: Double { electricity + expenses.values.reduce(0, +) }
    var chargingCost: Double { electricity + (expenses[.subscription] ?? 0) }
    var savings: Double? { hasPrices ? petrol.map { $0 - chargingCost } : nil }
    var kWh: Double { sessions.reduce(0) { $0 + $1.energy } }
    var change: Double? {
        guard let rate = period.consumption, let previousConsumption, previousConsumption > 0 else { return nil }
        return (rate / previousConsumption - 1) * 100
    }

    init(report: Report, library: Library, date: Date, annual: Bool = false, calendar: Calendar = .current) {
        let unit: Calendar.Component = annual ? .year : .month
        let span = calendar.dateInterval(of: unit, for: date)!
        interval = span
        daysInPeriod = calendar.dateComponents([.day], from: span.start, to: span.end).day!
        func inPeriod(_ date: Date) -> Bool { date >= span.start && date < span.end }
        let days = report.days.filter { inPeriod($0.id) }
        period = Period(days: days)
        let actual = days.filter { $0.stats?.observed ?? true }
        observed = actual.count
        missingKM = days.reduce(0) { $0 + ($1.stats?.missingKM ?? 0) }
        let priorStart = calendar.date(byAdding: unit, value: -1, to: span.start)!
        let prior = Period(days: report.days.filter { $0.id >= priorStart && $0.id < span.start })
        previousKM = prior.observed > 0 ? prior.km : nil
        previousConsumption = prior.consumption
        sessions = report.charges.filter { inPeriod($0.id.date) }
        trips = report.trips.filter { inPeriod($0.id.date) }
        currency = library.rates.currency
        let amount = library.book.total(sessions, rates: library.rates)
        hasPrices = amount != nil
        electricity = amount ?? 0
        // An annual report stops at the last month represented by readings
        // or recorded bills. Do not project recurring fees into unobserved months.
        let lastEntry = max(report.end.date, library.book.expenses.map(\.date).max() ?? report.end.date)
        let limit = calendar.dateInterval(of: .month, for: lastEntry)!.end
        let bills = DateInterval(start: span.start, end: min(span.end, max(span.start, limit)))
        billedThrough = bills.end.addingTimeInterval(-1)
        var totals = [ExpenseKind: Double]()
        for expense in library.book.expenses {
            let cost = expense.cost(in: bills, calendar: calendar)
            if cost > 0 { totals[expense.kind, default: 0] += cost }
        }
        expenses = totals
        let energy = sessions.reduce(0) { $0 + $1.energy }
        petrol = period.consumption.flatMap { library.rates.compare(kWh: energy, consumption: $0)?.petrolCost }
        asOf = actual.last?.id
        if let last = actual.last {
            let km = report.initialKM + report.days.prefix(while: { $0.id <= last.id }).reduce(0) { $0 + $1.km }
            lease = library.contract?.estimate(at: last.id, odometer: km, calendar: calendar)
        } else { lease = nil }
    }
}

extension Report {
    func months(calendar: Calendar = .current) -> [Date] {
        let start = calendar.dateInterval(of: .month, for: self.start.date)!.start
        let end = calendar.dateInterval(of: .month, for: self.end.date)!.start
        let n = calendar.dateComponents([.month], from: start, to: end).month ?? 0
        return (0...max(0, n)).compactMap { calendar.date(byAdding: .month, value: -$0, to: end) }
    }

    var anomalies: [Day] {
        let reliable = days.filter { $0.stats?.reliable == true && $0.km >= 10 && $0.net > 0 }
        guard reliable.count >= 5 else { return [] }
        let values = reliable.map { $0.net / $0.km }.sorted()
        let threshold = values[values.count / 2] * 1.3
        return reliable.filter { $0.net / $0.km > threshold }
    }
}

struct BatteryReview {
    var low = 0, high = 0, observed = 0
    var parked = 0.0
    var parkedSeconds = 0
    var fast = 0.0, slow = 0.0
    var estimates = [Point]()
    var cycles = 0.0
    var capacity: Double? {
        guard estimates.count >= 3 else { return nil }
        let values = estimates.suffix(9).map(\.value).sorted()
        return (values[(values.count - 1) / 2] + values[values.count / 2]) / 2
    }

    init(_ report: Report) {
        for day in report.days {
            guard let stats = day.stats else { continue }
            low += stats.below20 ?? 0
            high += stats.above80 ?? 0
            observed += stats.socSeconds ?? 0
            parked += stats.parkedEnergy
            parkedSeconds += stats.parked
        }
        for s in report.charges {
            if s.peak >= 50 { fast += s.energy } else { slow += s.energy }
            if let start = s.startLevel, let end = s.endLevel { cycles += max(0, end - start) / 100 }
        }
        for s in report.trips.reversed() {
            guard !s.estimated, let a = s.startLevel, let b = s.endLevel, a - b >= 15, s.energy > 0 else { continue }
            let capacity = s.energy * 100 / (a - b)
            if (10...250).contains(capacity) { estimates.append(Point(id: s.id, value: capacity)) }
        }
    }
}
