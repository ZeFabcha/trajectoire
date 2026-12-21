// SPDX-License-Identifier: MPL-2.0

import Foundation

enum DistancePreference: String {
    case automatic, kilometres, miles

    func resolved(in locale: Locale) -> DistanceUnits {
        switch self {
        case .automatic:
            let system = locale.measurementSystem
            return system == .us || system == .uk ? .miles : .kilometres
        case .kilometres: return .kilometres
        case .miles: return .miles
        }
    }
}

/// Storage, telemetry, and CSV use kilometres. Rates per distance use the inverse scale.
enum DistanceUnits: String, Codable {
    case kilometres = "km", miles = "mi"

    private var kmPerUnit: Double { self == .miles ? 1.609344 : 1 }
    var speed: String { self == .miles ? "mph" : "km/h" }
    var consumption: String { "kWh/100 " + rawValue }
    func distance(_ km: Double) -> Double { km / kmPerUnit }
    func kilometres(_ value: Double) -> Double { value * kmPerUnit }
    func rate(_ perKM: Double) -> Double { perKM * kmPerUnit }
    func perKM(_ value: Double) -> Double { value / kmPerUnit }

    func label(_ km: Double, digits: Int = 0) -> String {
        distance(km).formatted(.number.precision(.fractionLength(digits))) + " " + rawValue
    }

    func consumptionLabel(_ value: Double) -> String {
        rate(value).formatted(.number.precision(.fractionLength(1))) + " " + consumption
    }

    func axis(_ unit: String) -> (label: String, factor: Double) {
        switch unit {
        case "km": return (rawValue, distance(1))
        case "km/h": return (speed, distance(1))
        case "kWh/100 km": return (consumption, rate(1))
        default: return (unit, 1)
        }
    }
}
