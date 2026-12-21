// SPDX-License-Identifier: MPL-2.0

import Foundation

extension Snapshot {
    var watchSummary: Snapshot {
        Snapshot(date: date, km: km, remaining: remaining, displayUnits: displayUnits)
    }

    // JSON key order can change between launches. An empty payload clears a
    // summary, whereas a missing payload means nothing has been published.
    static func matches(_ value: Snapshot?, data: Data?) -> Bool {
        guard let data else { return false }
        guard let value else { return data.isEmpty }
        return (try? JSONDecoder().decode(Snapshot.self, from: data)) == value
    }
}

// A sync timestamp or error does not change any library revision. Keep the
// selected vehicle separate from reminders, which cover the whole garage.
struct SummaryInputs: Equatable {
    let revision: UUID?
    let units: DistanceUnits
    let calendar: Calendar

    init(_ car: Vehicle, units: DistanceUnits, calendar: Calendar = .current) {
        revision = car.report == nil ? nil : car.revision
        self.units = units
        self.calendar = calendar
    }
}

extension Vehicle {
    func summary(units: DistanceUnits, calendar: Calendar = .current) -> Snapshot? {
        guard let report else { return nil }
        let month = Statement(report: report, library: library, date: report.end.date, calendar: calendar)
        let recent = report.days.suffix(7).map { $0.stats?.observed == false ? nil : $0.km }
        return Snapshot(date: report.end.date, km: month.period.km, remaining: month.lease?.remaining,
                        consumption: month.period.consumption,
                        dailyKM: Array(repeating: nil, count: 7 - recent.count) + recent, displayUnits: units)
    }
}

enum WidgetSharing: Equatable {
    case disabled
    case enabled(Snapshot?)

    func writeIfChanged(to url: URL) throws -> Bool {
        switch self {
        case .enabled(let summary):
            if Snapshot.matches(summary, data: try? Data(contentsOf: url)) { return false }
            // Empty means sharing is enabled but there is no active report.
            let data = try summary.map { try JSONEncoder().encode($0) } ?? Data()
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        case .disabled:
            guard FileManager.default.fileExists(atPath: url.path) else { return false }
            try LocalFiles.remove(url)
        }
        return true
    }
}

struct ReminderSchedule {
    private struct Inputs: Equatable {
        let revisions: [UUID]
        let interval: Int
        let calendar: Calendar
    }

    private var inputs: Inputs?
    private var plan = [Reminder]()

    // Nil leaves pending work alone. An empty plan cancels existing reminders.
    mutating func changes(for garage: Garage, enabled: Bool, interval: Int,
                          calendar: Calendar = .current) -> [Reminder]? {
        let next = enabled ? Inputs(revisions: garage.vehicles.map(\.revision),
                                    interval: interval, calendar: calendar) : nil
        guard next != inputs else { return nil }
        let calendarChanged = inputs?.calendar != next?.calendar
        inputs = next
        let upcoming = enabled ? Reminder.plan(garage, interval: interval, calendar: calendar) : []
        guard calendarChanged || plan != upcoming else { return nil }
        plan = upcoming
        return upcoming
    }
}

struct Reminder: Equatable {
    let identifier: String
    let body: String
    // Nil means an immediate alert. Resolve it only when actually scheduling.
    let date: Date?

    var repeatsDaily = false

    func triggerComponents(now: Date, calendar: Calendar) -> DateComponents {
        // Only a time of day makes iOS repeat the request without a relaunch.
        if repeatsDaily, let date {
            return calendar.dateComponents([.hour, .minute, .second], from: date)
        }
        let due = max(date ?? now, now.addingTimeInterval(8))
        return calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: due)
    }

    static func plan(_ garage: Garage, interval: Int, calendar: Calendar = .current) -> [Reminder] {
        var result = [Reminder]()
        func add(_ key: String, _ body: String, _ date: Date? = nil, daily: Bool = false) {
            result.append(Reminder(identifier: "trajectory." + key, body: body, date: date, repeatsDaily: daily))
        }
        for car in garage.known where !car.unavailable {
            guard let report = car.report else { continue }
            let prefix = car.id.uuidString
            let reminder = ImportReminder(history: car.library.history, fallback: report.end.date,
                                          interval: interval, calendar: calendar)
            add(prefix + ".export", String(localized: "Remember to import a new XPENG export."), reminder.date, daily: reminder.delay == 1)
            if let p = car.library.contract?.estimate(at: report.end.date, odometer: report.odometer, calendar: calendar),
               (p.forecastPenalty ?? 0) > 0 {
                add(prefix + ".lease", String(localized: "The latest reading suggests you may exceed your lease allowance."))
            }
            for entry in car.library.book.expenses {
                let id = prefix + entry.id.uuidString
                if let date = entry.dueDate {
                    add(id + ".date", String(localized: "Service is due. Check your logbook."), calendar.startOfDay(for: date).addingTimeInterval(9 * 3600))
                }
                if let threshold = entry.dueKM, report.odometer >= threshold {
                    add(id + ".km", String(localized: "The odometer has reached a mileage reminder in your logbook."))
                }
            }
        }
        return result
    }
}
