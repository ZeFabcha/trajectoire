// SPDX-License-Identifier: MPL-2.0

import Foundation

enum Indicator: String, LocalizedLabel, CaseIterable, Codable {
    case missing = "Distance sans mesures"
    case distance = "Distance", consumption = "Consommation", net = "Énergie nette"
    case spent = "Énergie utilisée", regen = "Énergie récupérée", share = "Part récupérée"
    case charge = "Énergie rechargée", sessions = "Recharges", trips = "Trajets"
    case driving = "Temps de conduite", stopped = "Arrêts en conduite", braking = "Frein appuyé"
    case meanSpeed = "Vitesse moyenne", peak = "Vitesse maximale"
    case traction = "Puissance tirée", recovery = "Puissance récupérée"
    case soc = "Niveau de batterie", range = "Autonomie affichée"
    case projected = "Trajets extrapolés", indicated = "XPENG à pleine charge"
    case low = "Cellule la plus froide", high = "Cellule la plus chaude", spread = "Écart thermique"
    case minVolt = "Tension min.", maxVolt = "Tension max.", minAmp = "Courant min.", maxAmp = "Courant max."
    case parked = "Énergie en stationnement", parkedTime = "Stationnement observé", watts = "Puissance à l’arrêt"
    case fl = "Avant gauche", fr = "Avant droit", rl = "Arrière gauche", rr = "Arrière droit"
    case tyreGap = "Écart entre pneus", readings = "Relevés"

    // Saved charts written before December 2026 store the indicated range under its old name.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let value = Indicator(rawValue: raw == "XPENG à 100 %" ? Self.indicated.rawValue : raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown indicator \(raw)"))
        }
        self = value
    }

    var unit: String {
        switch self {
        case .missing, .distance, .range, .projected, .indicated: "km"
        case .consumption: "kWh/100 km"
        case .net, .spent, .regen, .charge, .parked: "kWh"
        case .share, .soc: "%"
        case .sessions, .trips, .readings: ""
        case .driving, .stopped, .braking, .parkedTime: "min"
        case .meanSpeed, .peak: "km/h"
        case .traction, .recovery: "kW"
        case .low, .high, .spread: "°C"
        case .minVolt, .maxVolt: "V"
        case .minAmp, .maxAmp: "A"
        case .watts: "W"
        case .fl, .fr, .rl, .rr, .tyreGap: "bar"
        }
    }

    func value(_ day: Day) -> Double? {
        guard let s = day.stats, s.observed else { return nil }
        switch self {
        case .missing: return s.missingKM
        case .distance: return day.km
        case .net: return day.net
        case .spent: return day.net + s.regen
        case .consumption: return day.km > 0 && s.reliable ? day.net * 100 / day.km : nil
        case .regen: return s.regen
        case .share: return s.reliable && day.net + s.regen > 0 ? s.regen * 100 / (day.net + s.regen) : nil
        case .charge: return day.charge
        case .sessions: return Double(s.sessions)
        case .trips: return Double(s.trips)
        case .driving: return Double(s.driving) / 60
        case .stopped: return Double(s.stopped) / 60
        case .braking: return s.brakeCoverage > 0 ? Double(s.braking) / 60 : nil
        case .meanSpeed: return s.speedSeconds > 0 ? s.speedIntegral / Double(s.speedSeconds) : nil
        case .peak: return s.peakSpeed
        case .traction: return s.maxPower
        case .recovery: return s.maxRegen
        case .soc: return day.soc
        case .range: return s.indicated
        case .projected: return s.reliable ? s.projectedRange : nil
        case .indicated: return s.displayedRange
        case .low: return s.minimum
        case .high: return s.maximum
        case .spread: return s.maxSpread
        case .minVolt: return s.minVolts
        case .maxVolt: return s.maxVolts
        case .minAmp: return s.minAmps
        case .maxAmp: return s.maxAmps
        case .parked: return s.parked > 0 ? s.parkedEnergy : nil
        case .parkedTime: return Double(s.parked) / 60
        case .watts: return s.parkingWatts
        case .fl, .fr, .rl, .rr, .tyreGap:
            guard s.tyres.count == 4 else { return nil }
            switch self {
            case .fl: return s.tyres[0]
            case .fr: return s.tyres[1]
            case .rl: return s.tyres[2]
            case .rr: return s.tyres[3]
            default: return s.tyres.max()! - s.tyres.min()!
            }
        case .readings: return Double(s.count)
        }
    }
}

struct Period {
    let days: [Day]
    var km: Double { days.reduce(0) { $0 + $1.km } }
    var net: Double { days.reduce(0) { $0 + $1.net } }
    var charged: Double { days.reduce(0) { $0 + $1.charge } }
    var regen: Double { days.reduce(0) { $0 + ($1.stats?.regen ?? 0) } }
    var observed: Int { days.filter { $0.stats?.observed == true }.count }
    private var usable: [Day] { days.filter { $0.km > 0 && ($0.stats?.reliable ?? true) } }
    var usableKM: Double { usable.reduce(0) { $0 + $1.km } }
    var consumption: Double? {
        let distance = usableKM
        return distance > 0 ? usable.reduce(0) { $0 + $1.net } * 100 / distance : nil
    }
}

extension Report {
    func period(_ from: Date, _ to: Date) -> Period {
        Period(days: days.filter { from <= $0.id && $0.id <= to })
    }
}
