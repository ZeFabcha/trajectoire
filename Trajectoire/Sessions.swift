// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import Charts

extension Session {
    var levels: String {
        guard let a = startLevel, let b = endLevel else { return "—" }
        return a.pct() + " → " + b.pct()
    }
}

struct SessionsView: View {
    @Environment(\.distanceUnits) private var units
    let report: Report
    let charging: Bool
    @EnvironmentObject var store: Store
    @State private var editing = false
    @Environment(\.dynamicTypeSize) private var type

    @State private var dates: DateSelection

    init(report: Report, charging: Bool) {
        self.report = report
        self.charging = charging
        _dates = State(initialValue: DateSelection(report))
    }

    private func price(_ sessions: [Session]) -> String {
        guard let total = store.book.total(sessions, rates: store.rates) else {
            return String(localized: "Prices required")
        }
        if total == 0 && !sessions.isEmpty { return String(localized: "Free") }
        let estimated = sessions.contains {
            let bill = store.book.invoice($0)
            return bill.supply != .free && bill.total == nil
        }
        return (estimated ? "≈ " : "") + total.money(store.rates.currency)
    }

    private func sessionLink(_ item: Session) -> some View {
        NavigationLink {
            SessionView(session: item, charging: charging, consumption: report.consumption)
        } label: { row(item) }
    }

    var body: some View {
        let filtered = report.filtered(dates.range())
        let sessions = (charging ? filtered?.charges : filtered?.trips) ?? []
        let groups = Dictionary(grouping: sessions) { session in
            let date = session.id.date
            return charging ? Calendar.current.startOfDay(for: date) : Calendar.current.dateInterval(of: .month, for: date)!.start
        }
        List {
            PeriodFilter(selection: $dates)
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    Heading(text: charging ? String(localized: "Energy charged") : String(localized: "Distance driven"),
                            symbol: charging ? "bolt.fill" : "road.lanes", tint: charging ? .aqua : .sky)
                    PeriodSummary(selection: dates, report: report)
                    if charging {
                        BigNumber(value: (filtered?.charged ?? 0).fmt(1), unit: "kWh")
                        Detail(name: String(localized: "Charging cost"), value: price(sessions))
                        if store.rates.needsSetup {
                            Button("Set prices") { editing = true }.buttonStyle(.borderless)
                        }
                    } else {
                        BigNumber(value: units.distance(filtered?.tripDistance ?? 0).fmt(), unit: units.rawValue)
                        if let filtered, !sessions.isEmpty {
                            MetricRow {
                                Stat(title: String(localized: "Duration"), value: filtered.drivingTime.duration)
                                Stat(title: String(localized: "Average speed"), value: filtered.averageSpeed.map { units.distance($0).fmt(1) + " " + units.speed } ?? "—")
                            }
                        }
                    }
                }.padding(.vertical, 8)
            }
            if charging {
                Section {
                    Button { editing = true } label: { Label("Rates and consumption", systemImage: "slider.horizontal.3") }
                    if !store.legacy {
                        NavigationLink { TariffEditor() } label: { Label("Locations and rates", systemImage: "clock.badge") }
                        NavigationLink { ExpenseList(report: report) } label: { Label("Logbook and expenses", systemImage: "wrench.and.screwdriver") }
                    }
                } footer: {
                    if !sessions.isEmpty { Text("Select a charging session to compare electricity and petrol costs for the same distance.") }
                }
            }
            if sessions.isEmpty {
                Text("No sessions detected in this period.").foregroundStyle(.secondary)
            }
            if charging {
                ForEach(groups.keys.sorted(by: >), id: \.self) { day in
                    let charges = groups[day] ?? []
                    Section {
                        ForEach(charges) { item in sessionLink(item) }
                    } header: {
                        MetricRow {
                            Text(day.full)
                            if charges.count > 1 { Text(price(charges)).monospacedDigit() }
                        }
                    }
                }
                if !sessions.isEmpty {
                    Text("≈ Estimated from your prices. Entering an invoice replaces the estimate.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                ForEach(groups.keys.sorted(by: >), id: \.self) { start in
                    Section(start.formatted(.dateTime.month(.wide).year()).capitalized) {
                        ForEach(groups[start] ?? []) { item in sessionLink(item) }
                    }
                }
            }
        }.listStyle(.insetGrouped).tint(.aqua)
            .navigationTitle(charging ? String(localized: "Charging") : String(localized: "Trips"))
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $editing) { RatesEditor(rates: store.rates, units: units) }
    }

    private func row(_ item: Session) -> some View {
        let tint: Color = charging ? .aqua : .sky
        let stacked = type >= .xxLarge
        return HStack(spacing: 12) {
            if type < .xLarge {
                Image(systemName: charging ? "bolt.fill" : "car.side.fill")
                    .foregroundStyle(tint).frame(width: 36, height: 36)
                    .background(tint.opacity(0.11), in: Circle()).accessibilityHidden(true)
            }
            MetricRow {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.id.date.short + " · " + item.id.date.time).font(.body.weight(.medium))
                    Text(item.seconds.duration).font(.subheadline).foregroundStyle(.secondary)
                }
                if !stacked { Spacer(minLength: 0) }
                VStack(alignment: stacked ? .leading : .trailing, spacing: 4) {
                    Text(charging ? item.energy.fmt(1) + " kWh" : units.label(item.km))
                        .font(.system(.body, design: .rounded, weight: .semibold)).foregroundStyle(tint)
                    if charging { Text(price([item])).font(.subheadline.weight(.medium)) }
                    Text(charging ? item.levels : item.energy.fmt(2) + " kWh").font(.subheadline).foregroundStyle(.secondary)
                }.monospacedDigit()
            }
        }.padding(.vertical, 6).accessibilityElement(children: .combine)
    }
}

struct SessionView: View {
    @Environment(\.distanceUnits) private var units
    let session: Session
    let charging: Bool
    let consumption: Double?
    @EnvironmentObject var store: Store
    @State private var editing = false
    var unit: String { charging ? "kW" : units.speed }
    var body: some View {
        Screen(title: charging ? String(localized: "Charge") : String(localized: "Trip")) {
            Card(highlight: true) {
                Text(session.id.date.full + " · " + session.id.date.time).font(.headline)
                BigNumber(value: charging ? session.energy.fmt(2) : units.distance(session.km).fmt(), unit: charging ? "kWh" : units.rawValue)
                MetricRow {
                    Stat(title: String(localized: "Duration"), value: session.seconds.duration)
                    Stat(title: String(localized: "Battery"), value: session.levels)
                }
                if session.estimated { Note(text: String(localized: "Some readings are missing or fall outside the export period. Energy estimates may be less accurate.")) }
            }
            if charging {
                if !store.legacy {
                    NavigationLink { ChargeEditor(session: session) } label: {
                        Card {
                            Heading(text: String(localized: "Charging price"), symbol: "pencil")
                            Detail(name: store.book.invoice(session).supply.displayName, value: store.book.cost(session, rates: store.rates)?.money(store.rates.currency) ?? String(localized: "Prices required"), color: .aqua)
                        }
                    }.buttonStyle(.plain)
                }
                if let consumption, let estimate = store.library.comparison(session, consumption: consumption) {
                    ComparisonCard(comparison: estimate, rates: store.rates, consumption: consumption) { editing = true }
                } else if store.rates.needsSetup {
                    ConfigureRatesButton()
                } else {
                    Note(text: String(localized: "This comparison requires a measurable average consumption for the period."))
                }
            }
            Card {
                Heading(text: charging ? String(localized: "Charging power") : String(localized: "Speed"), symbol: "waveform.path.ecg")
                Chart(session.curve) { point in
                    LineMark(x: .value(String(localized: "Time"), point.id.date), y: .value(unit, charging ? point.value : units.distance(point.value)))
                        .foregroundStyle(Color.aqua)
                    AreaMark(x: .value(String(localized: "Time"), point.id.date), y: .value(unit, charging ? point.value : units.distance(point.value)))
                        .foregroundStyle(LinearGradient(colors: [.aqua.opacity(0.3), .aqua.opacity(0)], startPoint: .top, endPoint: .bottom))
                }.chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.hour().minute()) }
                }.frame(height: 140)
                Detail(name: "Maximum", value: (charging ? session.peak : units.distance(session.peak)).fmt(1) + " " + unit)
                Detail(name: String(localized: "Starting odometer"), value: units.label(session.firstKM))
                if !charging {
                    Detail(name: String(localized: "Net energy"), value: session.energy.fmt(2) + " kWh")
                    Detail(name: String(localized: "Regeneration"), value: session.regen.fmt(2) + " kWh")
                    if session.km > 0 && !session.estimated {
                        Detail(name: String(localized: "Consumption"), value: units.consumptionLabel(session.energy * 100 / session.km))
                    }
                    Note(text: String(localized: "The odometer rounds to the nearest kilometre. On a descent, recovered energy can exceed energy used."))
                }
            }
            DetailCharts(session: session, charging: charging)
        }.sheet(isPresented: $editing) { RatesEditor(rates: store.rates, units: units) }
    }
}

struct ComparisonCard: View {
    @Environment(\.fuelUnit) private var fuelUnit
    @Environment(\.distanceUnits) private var units
    let comparison: Comparison
    let rates: Rates
    let consumption: Double
    let edit: () -> Void

    var body: some View {
        Card {
            HStack {
                Heading(text: String(localized: "Electricity or petrol"), symbol: "fuelpump.fill")
                Spacer()
                Button(action: edit) { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Edit rates")
            }
            Text(String(localized: "For about \(units.label(comparison.km))")).font(.subheadline).foregroundStyle(Color.muted)
            costBar(String(localized: "Electricity"), cost: comparison.electricCost, color: .aqua)
            costBar(String(localized: "Petrol · \(comparison.volume.fmt(1)) \(fuelUnit.rawValue)"), cost: comparison.petrolCost, color: .apricot)
            Divider()
            Detail(name: comparison.savings >= 0 ? String(localized: "Estimated savings") : String(localized: "Extra electricity cost"), value: abs(comparison.savings).money(rates.currency), color: comparison.savings >= 0 ? .aqua : .apricot)
            let priceUnit = rates.currency + "/" + fuelUnit.rawValue
            let volumeRate = units.rate(rates.litres).fmt(1) + " " + fuelUnit.rawValue + "/100 " + units.rawValue
            Note(text: String(localized: "Distance based on \(units.consumptionLabel(consumption)) and \(rates.efficiency.pct(1)) efficiency. Petrol at \(rates.petrol.fmt(2)) \(priceUnit) and \(volumeRate)."))
        }
    }

    private func costBar(_ name: String, cost: Double, color: Color) -> some View {
        VStack(spacing: 7) {
            Detail(name: name, value: cost.money(rates.currency))
            GeometryReader { geo in
                Capsule().fill(Color(uiColor: .tertiarySystemFill))
                Capsule().fill(color).frame(width: geo.size.width * cost / max(0.01, comparison.petrolCost, comparison.electricCost))
            }.frame(height: 9)
        }
    }
}
