// SPDX-License-Identifier: MPL-2.0

import Foundation

struct Contract: Codable {
    var start: Date
    var end: Date
    var initialKM: Double
    var allowance: Double
    var tolerance: Double
    var penaltyRate: Double

    var valid: Bool {
        start < end && abs(start.timeIntervalSince1970) < 1e11 && abs(end.timeIntervalSince1970) < 1e11
            && [initialKM, allowance, penaltyRate, tolerance].allSatisfy { (0...10_000_000).contains($0) }
            && allowance > 0
    }

    func estimate(at reading: Date, odometer: Double, calendar: Calendar = .current) -> Projection? {
        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.startOfDay(for: end)
        let date = calendar.startOfDay(for: reading)
        guard endDay > startDay, date >= startDay, date <= endDay, initialKM >= 0,
              odometer >= initialKM, allowance > 0, tolerance >= 0, penaltyRate >= 0 else { return nil }
        let total = calendar.dateComponents([.day], from: startDay, to: endDay).day!
        let elapsed = calendar.dateComponents([.day], from: startDay, to: date).day!
        let used = odometer - initialKM
        let remaining = allowance - used
        let forecast = elapsed > 0 ? used * Double(total) / Double(elapsed) : nil
        return Projection(used: used, remaining: remaining, daysLeft: total - elapsed,
                          target: allowance * Double(elapsed) / Double(total),
                          currentPenalty: max(0, -remaining - tolerance) * penaltyRate,
                          forecast: forecast,
                          forecastPenalty: forecast.map { max(0, $0 - allowance - tolerance) * penaltyRate })
    }
}

struct Projection {
    var used, remaining: Double
    var daysLeft: Int
    var target, currentPenalty: Double
    var forecast, forecastPenalty: Double?
}

enum FuelUnit: String {
    case litres = "L", gallons = "gal"
}

enum FuelPreference: String {
    case automatic, litres, gallons

    func resolved(in locale: Locale) -> FuelUnit {
        switch self {
        case .automatic: locale.region?.identifier == "US" ? .gallons : .litres
        case .litres: .litres
        case .gallons: .gallons
        }
    }
}

struct Rates: Codable {
    var electricity = 0.0
    var petrol = 0.0
    // Keep the existing backup key. This is fuel volume per 100 km in the selected unit.
    var litres = 7.0
    var efficiency = 90.0
    var isExample = false
    // Older backups used CHF, even on devices in other regions.
    var currencyCode: String? = Locale.current.currency?.identifier ?? "CHF"
    var currency: String { currencyCode ?? "CHF" }
    var needsSetup: Bool { isExample || electricity == 0 || petrol == 0 }

    func compare(kWh: Double, consumption: Double) -> Comparison? {
        guard !isExample, kWh > 0, consumption > 0, electricity >= 0, petrol > 0, litres > 0,
              efficiency > 0, efficiency <= 100 else { return nil }
        let km = kWh * efficiency / consumption
        let fuel = km / 100 * litres
        return Comparison(km: km, volume: fuel, electricCost: electricity * kWh, petrolCost: fuel * petrol)
    }
}

struct Comparison {
    var km, volume, electricCost, petrolCost: Double
    var savings: Double { petrolCost - electricCost }
}
