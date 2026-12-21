// SPDX-License-Identifier: MPL-2.0

import SwiftUI

struct ChargeCharts: View {
    let charges: [Session]
    let consumption: Double?
    @EnvironmentObject var store: Store
    @State private var hidden = Set<Int>()
    private var visible: [Session] { charges.reversed().filter { !hidden.contains($0.id) } }

    var body: some View {
        if charges.isEmpty {
            Note(text: String(localized: "No charging sessions detected in this period."))
        } else {
            DisclosureGroup("Select charges (\(visible.count)/\(charges.count))") {
                ForEach(charges) { charge in
                    Toggle(isOn: Binding(get: { !hidden.contains(charge.id) }, set: { show in
                        if show { hidden.remove(charge.id) } else { hidden.insert(charge.id) }
                    })) {
                        Text(charge.id.date.short + " · " + charge.id.date.time + " · " + charge.levels).font(.subheadline)
                    }.disabled(visible.count == 1 && !hidden.contains(charge.id))
                }
            }.padding(14).background(Color.panel, in: .rect(cornerRadius: 16))
            plots([.curves, .average])
            FastChargeCard(charges: visible, consumption: consumption)
            plots([.energy, .battery, .power, .duration])
            if consumption != nil, store.rates.petrol > 0 { plots([.cost]) }
            if visible.contains(where: \.estimated) {
                Note(text: String(localized: "At least one selected charge is incomplete or has gaps in its readings."))
            }
        }
    }

    private func plots(_ items: [ChargingChart]) -> some View {
        let selected = visible
        return ForEach(items, id: \.self) { chart in
            ChargingPlot(chart: chart, visible: selected, consumption: consumption)
        }
    }
}

struct ChargingPlot: View {
    @EnvironmentObject private var store: Store
    let chart: ChargingChart
    let visible: [Session]
    let consumption: Double?

    var body: some View {
        PlotCard(plot, star: ChartStar(.charging(chart), title: chart.displayName))
    }

    private var plot: Plot {
        let title = chart.displayName
        switch chart {
        case .curves:
            return Plot(title: title, unit: "kW", style: .line, axis: .number("%"),
                        series: visible.map { charge in
                Series(charge.id.date.short + " · " + charge.id.date.time,
                       charge.chargeByLevel.map { Reading(x: $0.level, y: $0.power) })
            }, note: String(localized: "Average charging power at each battery level. Hide sessions to compare individual curves."))
        case .average:
            return Plot(title: title, unit: "kW", style: .line, axis: .number("%"),
                        series: [Series(String(localized: "Average"), averageCurve)],
                        note: String(localized: "Each selected session counts once per battery level recorded."))
        case .energy:
            return bars("kWh", [values(String(localized: "Charged")) { $0.energy }])
        case .battery:
            return bars("%", [values(String(localized: "Start")) { $0.startLevel }, values(String(localized: "End")) { $0.endLevel }])
        case .power:
            return bars("kW", [
                values(String(localized: "Average")) { $0.seconds > 0 ? $0.energy * 3600 / Double($0.seconds) : nil },
                values(String(localized: "Peak")) { $0.peak }
            ])
        case .duration:
            return bars("min", [values(String(localized: "Duration")) { Double($0.seconds) / 60 }])
        case .cost:
            let rates = store.rates
            guard let consumption, rates.petrol > 0 else { return bars(rates.currency, []) }
            return bars(rates.currency, [
                values(String(localized: "Electricity")) { store.book.cost($0, rates: rates) },
                values(String(localized: "Petrol")) { rates.compare(kWh: $0.energy, consumption: consumption)?.petrolCost }
            ], String(localized: "Based on the rates and charging efficiency set under Charging."))
        }
    }

    private var averageCurve: [Reading] {
        let grouped = Dictionary(grouping: visible.flatMap(\.chargeByLevel), by: \.level)
        return grouped.keys.sorted().map { x in
            let points = grouped[x]!
            return Reading(x: x, y: points.map(\.power).reduce(0,+) / Double(points.count),
                           detail: String(localized: "\(points.count) sessions"))
        }
    }

    private func values(_ name: String, _ field: (Session) -> Double?) -> Series {
        Series(name, visible.enumerated().compactMap { i, charge in
            field(charge).map { Reading(x: Double(i), y: $0, detail: charge.id.date.time) }
        })
    }

    private func bars(_ unit: String, _ series: [Series], _ note: String = "") -> Plot {
        Plot(title: chart.displayName, unit: unit, style: .bar, axis: .labels(visible.map { $0.id.date.short }),
             series: series, note: note)
    }
}

struct DetailCharts: View {
    let session: Session
    let charging: Bool
    @State private var page = 0
    private var trace: [Trace] { session.trace ?? [] }

    var body: some View {
        if !trace.isEmpty {
            Picker("Data", selection: $page) {
                Text("Battery").tag(0)
                Text("Electricity").tag(1)
                if !charging {
                    Text("Driving").tag(2)
                    Text("Motors").tag(3)
                }
            }.adaptivePicker()
            switch page {
            case 1:
                curve(String(localized: "Voltage"), "V", [(.volts, "Pack")])
                curve(String(localized: "Current"), "A", [(.amps, "Pack")])
                curve(String(localized: "Battery power"), "kW", [(.power, String(localized: "Net power"))], String(localized: "Negative values indicate energy flowing into the battery."))
            case 2:
                curve(String(localized: "Accelerator pedal"), "%", [(.throttle, "Position")])
                curve(String(localized: "Brake"), "", [(.brake, String(localized: "Brake"))], String(localized: "1 = pressed, 0 = released. Very brief presses may be missing from the chart."))
                curve(String(localized: "Acceleration"), "g", [(.longitudinal, String(localized: "Longitudinal")), (.lateral, String(localized: "Lateral"))])
                PlotCard(Plot(title: String(localized: "Combined acceleration"), unit: "g", style: .dot, axis: .number("g"),
                              series: [Series(String(localized: "Longitudinal"), trace.compactMap { p in
                    guard let x = p[.lateral], let y = p[.longitudinal] else { return nil }
                    return Reading(x: x, y: y, detail: p.time.date.time)
                })], note: String(localized: "The horizontal axis shows lateral acceleration and the vertical axis shows longitudinal acceleration.")))
                curve(String(localized: "Steering angle"), "°", [(.wheel, "Angle")])
                curve(String(localized: "Steering wheel rotation"), "°/s", [(.turnRate, String(localized: "Speed"))])
            case 3:
                curve(String(localized: "Motor speed"), String(localized: "rpm"), [(.frontRPM, String(localized: "Front")), (.rearRPM, String(localized: "Rear"))])
                curve(String(localized: "Motor torque"), "N·m", [(.frontTorque, String(localized: "Front")), (.rearTorque, String(localized: "Rear"))])
                curve(String(localized: "Rotor temperatures"), "°C", [(.frontTemp, String(localized: "Front")), (.rearTemp, String(localized: "Rear"))],
                      String(localized: "Sensors that read zero throughout the session are hidden."))
            default:
                if charging {
                    PlotCard(Plot(title: String(localized: "Power by battery level"), unit: "kW", style: .line, axis: .number("%"),
                                  series: [Series(String(localized: "Power"), session.chargeByLevel.map { Reading(x: $0.level, y: $0.power) })]))
                }
                curve(String(localized: "Battery level"), "%", [(.soc, String(localized: "Battery"))])
                curve(String(localized: "Cell temperature"), "°C", [(.cold, "Minimum"), (.hot, "Maximum")])
                curve(String(localized: "Indicated range"), "km", [(.range, String(localized: "Range"))])
            }
            Note(text: charging ? String(localized: "Curves are sampled roughly every 30 seconds.") : String(localized: "Curves are sampled roughly every 5 seconds."))
        }
    }

    private func curve(_ title: String, _ unit: String, _ channels: [(Channel, String)], _ note: String = "") -> some View {
        let series = channels.compactMap { channel, name -> Series? in
            let values = trace.compactMap { point in
                point[channel].map { Reading(x: Double(point.time - session.id), y: $0) }
            }
            if (channel == .rearTemp || channel == .frontTemp) && values.allSatisfy({ $0.y == 0 }) { return nil }
            return values.isEmpty ? nil : Series(name, values)
        }
        return PlotCard(Plot(title: title, unit: unit, style: .line, axis: .elapsed(session.id), series: series, note: note))
    }
}

// The battery range where the selected fast charges add a chosen amount the quickest.
struct FastChargeCard: View {
    @Environment(\.distanceUnits) private var units
    let charges: [Session]
    let consumption: Double?
    @AppStorage("fastChargeSpan") private var span = 50

    var body: some View {
        let profile = FastChargeProfile(charges)
        Card {
            Heading(text: String(localized: "Best fast-charging window"), symbol: "bolt.badge.clock")
            Stepper(value: $span, in: 10...80, step: 5) {
                Detail(name: String(localized: "Charge to add"), value: span.pct())
            }
            Divider()
            if let profile, let window = profile.bestWindow(adding: span) {
                Detail(name: String(localized: "Arrive at"), value: window.start.pct(), color: .aqua)
                Detail(name: String(localized: "Leave at"), value: window.end.pct(), color: .aqua)
                Detail(name: String(localized: "Charging time"), value: Int((window.minutes * 60).rounded()).duration)
                Detail(name: String(localized: "Average power"), value: window.averagePower.fmt() + " kW")
                if let consumption, consumption > 0 {
                    Detail(name: String(localized: "Range added"), value: units.label(window.energy * 100 / consumption))
                }
                Note(text: String(localized: "Based on \(String(localized: "\(profile.sessions) charges")) that peaked at \(profile.threshold.fmt()) kW or more. Each battery level uses the average power recorded, so the charger and battery temperature affect the result. Levels outside your recorded charges are not estimated."))
            } else {
                Note(text: String(localized: "Not enough fast-charging data to cover \(span.pct()). Select more charges of 50 kW or more, or choose a smaller amount."))
            }
        }
    }
}
