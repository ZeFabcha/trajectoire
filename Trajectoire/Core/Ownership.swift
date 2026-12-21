// SPDX-License-Identifier: MPL-2.0

import Foundation

enum Supply: String, LocalizedLabel, Codable, CaseIterable {
    case standard = "Tarif général"
    case home = "Domicile"
    case office = "Travail"
    case station = "Borne publique"
    case free = "Gratuit"
}

struct Invoice: Codable {
    var supply = Supply.standard
    var unit: Double?
    var total: Double?
}

enum ExpenseKind: String, LocalizedLabel, Codable, CaseIterable {
    case service = "Entretien"
    case summer = "Pneus été"
    case winter = "Pneus hiver"
    case insurance = "Assurance"
    case tax = "Taxes"
    case lease = "Mensualité de leasing"
    case subscription = "Abonnement de recharge"
    case other = "Autre"
}

struct Expense: Identifiable, Codable {
    var id = UUID()
    var kind = ExpenseKind.service
    var date = Date()
    var note = ""
    var amount = 0.0
    var monthly = false
    var until: Date?
    var mileage: Double?
    var dueDate: Date?
    var dueKM: Double?

    // Bill once in the calendar month of each instalment, including its first month.
    func cost(in interval: DateInterval, calendar: Calendar) -> Double {
        guard interval.duration > 0, date < interval.end else { return 0 }
        if !monthly { return date >= interval.start ? amount : 0 }
        let first = calendar.dateInterval(of: .month, for: max(date, interval.start))!.start
        let last = min(interval.end, until.map { calendar.dateInterval(of: .month, for: $0)!.end } ?? interval.end)
        return amount * Double(max(0, calendar.dateComponents([.month], from: first, to: last).month ?? 0))
    }
}

struct Ownership: Codable {
    var home: Double?
    var office: Double?
    var station: Double?
    var night: Double?
    var nightStart = 22, nightEnd = 6
    var defaultSupply = Supply.standard
    var capacity: Double?
    var invoices = [Int: Invoice]()
    var expenses = [Expense]()

    var valid: Bool {
        func amount(_ n: Double?) -> Bool { n.map { (0...10_000_000).contains($0) } ?? true }
        func date(_ d: Date?) -> Bool { d.map { abs($0.timeIntervalSince1970) < 1e11 } ?? true }
        return [home, office, station, night].allSatisfy(amount) && (0...23).contains(nightStart)
            && (0...23).contains(nightEnd) && (capacity.map { (1...500).contains($0) } ?? true)
            && invoices.allSatisfy { (1_000_000_000...4_000_000_000).contains($0.key) && amount($0.value.unit) && amount($0.value.total) }
            && Set(expenses.map(\.id)).count == expenses.count
            && expenses.allSatisfy { item in
                amount(item.amount) && amount(item.mileage) && amount(item.dueKM) && item.note.count <= 240
                    && date(item.date) && date(item.dueDate) && date(item.until) && (item.until ?? item.date) >= item.date
            }
    }

    // Anchors within the session survive an earlier start after an overlapping import.
    func invoice(_ session: Session) -> Invoice {
        if let exact = invoices[session.id] { return exact }
        if let key = invoices.keys.filter({ session.id...session.end ~= $0 }).min(), let match = invoices[key] { return match }
        return Invoice(supply: defaultSupply)
    }

    mutating func set(_ invoice: Invoice?, for session: Session) {
        invoices = invoices.filter { !(session.id...session.end).contains($0.key) }
        invoices[session.id] = invoice
    }

    func cost(_ session: Session, rates: Rates, override: Invoice? = nil) -> Double? {
        let item = override ?? invoice(session)
        if item.supply == .free { return 0 }
        if let value = item.total { return value }
        if let value = item.unit { return value * session.energy }
        // Zero in the general settings is unconfigured. An explicit free session
        // or a local tariff of zero is a known price.
        let base: Double? = rates.isExample || rates.electricity == 0 ? nil : rates.electricity
        switch item.supply {
        case .home:
            let day = home ?? base
            guard let night, let parts = session.hourly, !parts.isEmpty, nightStart != nightEnd else {
                return day.map { session.energy * $0 }
            }
            var sum = 0.0
            for (h, energy) in parts where energy > 0 {
                let cheap = nightStart < nightEnd ? (nightStart..<nightEnd).contains(h) : h >= nightStart || h < nightEnd
                guard let price = cheap ? night : day else { return nil }
                sum += energy * price
            }
            return sum
        case .office: return (office ?? base).map { session.energy * $0 }
        case .station: return (station ?? base).map { session.energy * $0 }
        default: return base.map { session.energy * $0 }
        }
    }

    func total(_ sessions: [Session], rates: Rates) -> Double? {
        var total = 0.0
        for session in sessions {
            guard let amount = cost(session, rates: rates) else { return nil }
            total += amount
        }
        return total
    }
}

extension Library {
    var book: Ownership {
        get { ownership ?? Ownership() }
        set { ownership = newValue }
    }

    func comparison(_ session: Session, consumption: Double) -> Comparison? {
        guard var result = rates.compare(kWh: session.energy, consumption: consumption) else { return nil }
        guard let cost = book.cost(session, rates: rates) else { return nil }
        result.electricCost = cost
        return result
    }
}

struct LeaseScenario {
    let distance: Double
    let fee: Double
    let provision: Double?
}

extension Projection {
    func scenario(contract: Contract, factor: Double, extra: Double) -> LeaseScenario? {
        guard let forecast else { return nil }
        let distance = used + max(0, forecast - used) * factor + (daysLeft > 0 ? extra : 0)
        let fee = max(0, distance - contract.allowance - contract.tolerance) * contract.penaltyRate
        return LeaseScenario(distance: distance, fee: fee, provision: daysLeft > 0 ? fee / max(1, Double(daysLeft) * 12 / 365.25) : nil)
    }
    func budget(days: Double) -> Double? {
        daysLeft > 0 ? max(0, remaining) * min(1, days / Double(daysLeft)) : nil
    }
}
