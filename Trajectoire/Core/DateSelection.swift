// SPDX-License-Identifier: MPL-2.0

import Foundation

extension Distribution {
    mutating func add(_ other: Distribution) {
        for i in speeds.indices {
            speeds[i].seconds += other.speeds[i].seconds
            speeds[i].distance += other.speeds[i].distance
            speeds[i].energy += other.speeds[i].energy
        }
        if let bands = other.cruise {
            var merged = cruise ?? Array(repeating: Band(), count: bands.count)
            for i in merged.indices where i < bands.count {
                merged[i].seconds += bands[i].seconds
                merged[i].distance += bands[i].distance
                merged[i].energy += bands[i].energy
            }
            cruise = merged
        }
        for i in pedal.indices { pedal[i] += other.pedal[i] }
        for i in hours.indices { hours[i] += other.hours[i] }
        brakes += other.brakes
        brakeCoverage += other.brakeCoverage
        reverse += other.reverse
    }
}

enum DateScope: String, CaseIterable, LocalizedLabel {
    case all = "All history"
    case month = "This month"
    case recent = "Last 30 days"
    case custom = "Custom period"
}

struct DateSelection: Equatable {
    var scope = DateScope.all
    var first: Date
    var last: Date

    init(_ report: Report, calendar: Calendar = .current) {
        first = calendar.startOfDay(for: report.start.date)
        last = calendar.startOfDay(for: report.end.date)
    }

    func range(now: Date = .now, calendar: Calendar = .current) -> ClosedRange<Date>? {
        let today = calendar.startOfDay(for: now)
        switch scope {
        case .all: return nil
        case .month: return calendar.dateInterval(of: .month, for: now)!.start...today
        case .recent: return calendar.date(byAdding: .day, value: -29, to: today)!...today
        case .custom: return calendar.startOfDay(for: first)...calendar.startOfDay(for: max(first, last))
        }
    }
}

extension Report {
    // Keep the original session (including its invoice anchor) on its start day.
    // Energy and driving metrics use only the daily measurements in the range.
    func filtered(_ range: ClosedRange<Date>?, calendar: Calendar = .current) -> Report? {
        guard let range else { return self }
        let slice = days.filter { range.contains($0.id) }
        guard let first = slice.first, let last = slice.last,
              slice.contains(where: { $0.stats?.observed ?? true }) else { return nil }
        let from = Int(first.id.timeIntervalSince1970)
        let until = Int(calendar.date(byAdding: .day, value: 1, to: last.id)!.timeIntervalSince1970)
        let initial = initialKM + days.prefix { $0.id < first.id }.reduce(0) { $0 + $1.km }
        var summary = distribution.map { _ in Distribution() }
        for day in slice {
            if let value = day.stats?.distribution { summary?.add(value) }
        }
        return Report(start: max(start, from), end: min(end, until - 1), initialKM: initial,
                      odometer: initial + Period(days: slice).km, level: slice.last(where: { $0.soc != nil })?.soc,
                      range: nil, temperature: nil, pressures: [], days: slice,
                      trips: trips.filter { (from..<until).contains($0.id) },
                      charges: charges.filter { (from..<until).contains($0.id) }, distribution: summary)
    }
}

struct ImportReminder {
    let suggestedDays: Int
    let delay: Int
    let date: Date

    init(history: History, fallback: Date, interval: Int, calendar: Calendar = .current) {
        let latest = history.imports.filter { $0.fromDrive != true }.max { $0.imported < $1.imported }
        let days = latest.map {
            let start = calendar.startOfDay(for: $0.first.date)
            let end = calendar.startOfDay(for: $0.last.date)
            return 1 + (calendar.dateComponents([.day], from: start, to: end).day ?? 0)
        } ?? 28
        suggestedDays = min(365, max(1, days))
        delay = (1...365).contains(interval) ? interval : suggestedDays
        let receipt = latest?.imported ?? history.imports.map(\.imported).max() ?? fallback
        date = calendar.date(byAdding: .day, value: delay, to: receipt)!
    }
}
