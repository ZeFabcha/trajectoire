// SPDX-License-Identifier: MPL-2.0

import Foundation

enum PlotStyle: String, LocalizedLabel, CaseIterable, Codable {
    case line = "Courbe", bar = "Barres", dot = "Points"
}

struct Recipe: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var y = Indicator.consumption
    var x = Indicator.meanSpeed
    var style = PlotStyle.bar
    var correlation = false

    var name: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? y.displayName + (correlation ? " × " + x.displayName : "") : trimmed
    }
}

// These keys stay the same across languages, units and date filters.
enum StandardChart: String, LocalizedLabel, CaseIterable, Codable {
    case consumption = "Daily consumption"
    case spent = "Energy used and recovered"
    case share = "Share recovered"
    case power = "Peak power"
    case temperature = "Consumption and temperature"
    case balance = "Daily energy balance"
    case speeds = "Speed distribution"
    case speedRate = "Consumption by speed"
    case speed = "Daily speed"
    case accelerator = "Accelerator position"
    case brake = "Brake use"
    case driving = "Time behind the wheel"
    case temperatures = "Battery temperatures"
    case spread = "Cell temperature spread"
    case projected = "Range at full charge"
    case range = "Remaining range"
    case voltage = "Battery pack voltage"
    case current = "Battery pack current"
    case soc = "End-of-day battery level"
    case pressure = "Tyre pressures"
    case gap = "Tyre pressure difference"
    case front = "Front axle"
    case rear = "Rear axle"
    case parked = "Parked energy use"
    case watts = "Average power"
    case parkedTime = "Recorded duration"
    case hours = "Driving by hour"
    case trips = "Departures per day"
    case distance = "Distance driven"
    case sessions = "Charging sessions started"
    case missing = "Distance without readings"
    case readings = "Data coverage"
}

enum ChargingChart: String, LocalizedLabel, CaseIterable, Codable {
    case curves = "Charging curves"
    case average = "Average curve"
    case energy = "Energy per charge"
    case battery = "Battery level"
    case power = "Power per session"
    case duration = "Duration per session"
    case cost = "Cost for the same distance"
}

enum FavoriteChart: Codable, Hashable {
    case standard(StandardChart)
    case charging(ChargingChart)
    case comparison(Indicator)
    case custom(UUID)
}

struct ChartCollection: Codable {
    var recipes = [Recipe]()
    var order = [FavoriteChart]()

    static func read(_ data: Data) throws -> Self {
        if data.isEmpty { return Self() }
        let decoder = JSONDecoder()
        // Earlier backups contain only the array shown under My charts.
        if let recipes = try? decoder.decode([Recipe].self, from: data) {
            return Self(recipes: recipes)
        }
        var result = try decoder.decode(Self.self, from: data)
        let known = Set(result.recipes.map(\.id))
        var seen = Set<FavoriteChart>()
        result.order = result.order.filter { chart in
            if case .custom(let id) = chart, !known.contains(id) { return false }
            return seen.insert(chart).inserted
        }
        return result
    }

    mutating func toggle(_ chart: FavoriteChart) {
        if let index = order.firstIndex(of: chart) { order.remove(at: index) }
        else { order.append(chart) }
    }

    mutating func delete(_ id: UUID) {
        recipes.removeAll { $0.id == id }
        order.removeAll { $0 == .custom(id) }
    }
}
