// SPDX-License-Identifier: MPL-2.0

import SwiftUI

struct AmountField: View {
    var title: String
    @Binding var text: String
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title, text: $text).labelsHidden().keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing).foregroundStyle(text.amount == nil ? Color.apricot : .aqua)
                .frame(maxWidth: 110)
        }
    }
}

struct ConfigureRatesButton: View {
    @Environment(\.distanceUnits) private var units
    @EnvironmentObject private var store: Store
    @State private var editing = false

    var body: some View {
        Button { editing = true } label: {
            Label("Set prices", systemImage: "slider.horizontal.3")
        }.sheet(isPresented: $editing) { RatesEditor(rates: store.rates, units: units) }
    }
}

struct RatesEditor: View {
    @Environment(\.fuelUnit) private var fuelUnit
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: Store
    @State private var currency: String
    private static let currencies = Locale.Currency.isoCurrencies.map(\.identifier).sorted()
    @State private var electricity: String
    @State private var petrol: String
    @State private var volume: String
    @State private var efficiency: String

    private let units: DistanceUnits
    private let originalVolume: Double

    init(rates: Rates, units: DistanceUnits) {
        self.units = units
        originalVolume = rates.litres
        _currency = State(initialValue: rates.currency)
        _electricity = State(initialValue: rates.electricity.formatted(.number.grouping(.never).precision(.fractionLength(0...12))))
        _petrol = State(initialValue: rates.petrol.formatted(.number.grouping(.never).precision(.fractionLength(0...12))))
        _volume = State(initialValue: units.rateInput(rates.litres))
        _efficiency = State(initialValue: rates.efficiency.formatted(.number.grouping(.never).precision(.fractionLength(0...12))))
    }

    private var valid: Rates? {
        guard let kwh = electricity.amount, let fuel = petrol.amount,
              let consumption = units.storedRate(volume, original: originalVolume), consumption > 0,
              let e = efficiency.amount, e > 0, e <= 100 else { return nil }
        return Rates(electricity: kwh, petrol: fuel, litres: consumption, efficiency: e, currencyCode: currency)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Currency", selection: $currency) {
                        ForEach(Self.currencies, id: \.self) { code in
                            Text(code + " · " + (Locale.current.localizedString(forCurrencyCode: code) ?? code)).tag(code)
                        }
                    }.pickerStyle(.navigationLink)
                } footer: {
                    Text("This currency applies to all amounts for this vehicle. Existing values will not be converted.")
                }
                Section {
                    AmountField(title: currency + "/kWh", text: $electricity)
                    AmountField(title: String(localized: "Efficiency (%)"), text: $efficiency)
                } header: { Text("Electricity") } footer: {
                    Text("Share of charging energy available for driving, above \(0.pct()) and up to \(100.pct()). Set to \(100.pct()) to ignore losses.")
                }
                Section("Petrol car") {
                    AmountField(title: fuelUnit == .litres
                                ? String(localized: "Litres/100 \(units.rawValue)")
                                : String(localized: "Gallons/100 \(units.rawValue)"), text: $volume)
                    AmountField(title: fuelUnit == .litres
                                ? String(localized: "\(currency)/litre")
                                : String(localized: "\(currency)/gallon"), text: $petrol)
                }
                Section {
                    Text("The general rate fills in missing prices. Entered bills take priority.")
                    Text("A general price of zero means no price has been set. For a free charge, select Free in the session.")
                }.font(.footnote)
            }
            .navigationTitle("Rates").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SaveToolbar(disabled: valid == nil, cancel: { dismiss() }) {
                    if let valid { store.rates = valid; dismiss() }
                }
            }
        }
    }
}

struct LeaseView: View {
    @Environment(\.distanceUnits) private var units
    let report: Report
    @EnvironmentObject var store: Store
    @State private var editing = false

    var body: some View {
        if let contract = store.contract {
            LeaseDetails(report: report, contract: contract)
        } else {
            // Without a lease, nothing on this tab or elsewhere estimates mileage or fees.
            ContentUnavailableView {
                Label("Lease tracking", systemImage: "gauge.with.dots.needle.50percent")
            } description: {
                Text("Check your remaining mileage and plan a trip.")
            } actions: {
                Button("Set up lease") { editing = true }.buttonStyle(.borderedProminent)
            }
            .background(Color.ink.ignoresSafeArea())
            .navigationTitle("Lease").navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $editing) { ContractEditor(contract: nil, units: units) }
        }
    }
}

private struct LeaseDetails: View {
    @Environment(\.distanceUnits) private var units
    let report: Report
    let contract: Contract
    @EnvironmentObject var store: Store
    @State private var editing = false

    @AppStorage("leasingLayout") private var layout = Data()
    @State private var arranging = false

    private func mileage(_ projection: Projection) -> Plot {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: contract.start)
        func offset(_ date: Date) -> Double {
            Double(calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? 0)
        }
        var odometer = report.initialKM
        var actual = [Reading]()
        for day in report.days {
            odometer += day.km
            if day.stats?.observed != false, let value = contract.estimate(at: day.id, odometer: odometer) {
                actual.append(Reading(x: offset(day.id), y: value.used))
            }
        }
        let end = offset(contract.end)
        let target = [Reading(x: 0, y: 0), Reading(x: end, y: contract.allowance)]
        var lines = [Series(String(localized: "Driven"), actual), Series(String(localized: "Pro rata"), target)]
        if let forecast = projection.forecast, projection.daysLeft > 0 {
            let last = Reading(x: offset(report.end.date), y: projection.used)
            lines.append(Series(String(localized: "Forecast"), [last, Reading(x: end, y: forecast)], dashed: true))
        }
        return Plot(title: String(localized: "Lease mileage tracking"), unit: "km", style: .line, axis: .contract(start),
                    series: lines, note: start.full + " – " + contract.end.full + " · " + units.label(contract.allowance))
    }

    @ViewBuilder private func panel(_ panel: Panel, _ p: Projection) -> some View {
        switch panel {
        case .balance:
            Card(highlight: true) {
                Heading(text: p.remaining >= 0 ? String(localized: "Distance remaining") : String(localized: "Excess distance"), symbol: "road.lanes")
                BigNumber(value: units.distance(abs(p.remaining)).fmt(), unit: units.rawValue)
                GeometryReader { box in
                    Capsule().fill(Color(uiColor: .tertiarySystemFill))
                    Capsule().fill((p.remaining < 0 ? Color.apricot : Color.aqua).gradient).frame(width: box.size.width * min(1, p.used / contract.allowance))
                    Rectangle().fill(.primary).frame(width: 2, height: 18)
                        .offset(x: (box.size.width - 2) * p.target / contract.allowance, y: -4)
                }.frame(height: 10).padding(.vertical, 5).accessibilityHidden(true)
                Detail(name: String(localized: "Driven"), value: units.distance(p.used).fmt() + " / " + units.label(contract.allowance))
                Detail(name: String(localized: "Pro rata allowance"), value: units.label(p.target))
                Detail(name: p.used > p.target ? String(localized: "Ahead of allowance") : String(localized: "Below allowance"), value: units.label(abs(p.used - p.target)), color: p.used > p.target ? .apricot : .aqua)
                Note(text: String(localized: "As of \(report.end.date.full)") + " · " + String(localized: "\(p.daysLeft) days left"))
            }
        case .forecast:
            Card {
                Heading(text: String(localized: "End-of-lease forecast"), symbol: "chart.line.uptrend.xyaxis")
                if let forecast = p.forecast, let fee = p.forecastPenalty {
                    MetricRow {
                        Stat(title: String(localized: "Projected distance"), value: units.label(forecast))
                        Stat(title: String(localized: "Estimated fee"), value: fee.money(store.rates.currency), color: fee > 0 ? .apricot : .aqua)
                    }
                    Detail(name: forecast > contract.allowance ? String(localized: "Projected excess") : String(localized: "Projected headroom"), value: units.label(abs(forecast - contract.allowance)))
                }
                if p.daysLeft > 0 {
                    Detail(name: String(localized: "Average monthly allowance left"), value: String(localized: "\(units.label(max(0, p.remaining) / Double(p.daysLeft) * 365.25 / 12))/month"))
                }
                Detail(name: String(localized: "Fee at current mileage"), value: p.currentPenalty.money(store.rates.currency))
                Note(text: String(localized: "Projection based on your average daily distance since the lease began. Estimated charges apply only to distance above the total allowance plus any grace allowance."))
            }
        case .planner:
            if p.daysLeft > 0 { LeasePlanner(projection: p, contract: contract) }
        case .pace: PlotCard(mileage(p))
        default: EmptyView()
        }
    }

    var body: some View {
        let projection = contract.estimate(at: report.end.date, odometer: report.odometer)
        let panels = PanelLayout.read(layout, defaults: Panel.lease).visible
        Screen(title: String(localized: "Lease"), largeTitle: true) {
            if projection == nil {
                Note(text: String(localized: "The latest reading falls outside the lease period or below the initial odometer reading. Check the dates and mileage."))
            }
            if !panels.contains(.contract) {
                Detail(name: contract.end.full, value: units.label(contract.allowance))
            }
            ForEach(panels, id: \.self) { item in
                if item == .contract {
                    terms
                } else if let projection {
                    panel(item, projection)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { arranging = true } label: { Label("Customise cards", systemImage: "slider.horizontal.3") }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { editing = true } label: { Label("Edit lease", systemImage: "pencil") }
            }
        }
        .sheet(isPresented: $arranging) { PanelEditor(data: $layout, defaults: Panel.lease) }
        .sheet(isPresented: $editing) { ContractEditor(contract: contract, units: units) }
    }

    private var terms: some View {
        Card {
            Heading(text: String(localized: "Lease agreement"), symbol: "doc.text")
            Detail(name: String(localized: "Start"), value: contract.start.full)
            Detail(name: String(localized: "End"), value: contract.end.full)
            Detail(name: String(localized: "Initial odometer"), value: units.label(contract.initialKM))
            Detail(name: String(localized: "Total allowance"), value: units.label(contract.allowance))
            Detail(name: String(localized: "Grace allowance"), value: units.label(contract.tolerance))
            Detail(name: String(localized: "Per extra \(units.rawValue)"), value: units.rate(contract.penaltyRate).money(store.rates.currency))
        }
    }
}

struct ContractEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: Store
    @State private var start: Date
    @State private var end: Date
    @State private var initial: String
    @State private var allowance: String
    @State private var tolerance: String
    @State private var rate: String
    @State private var removing = false

    private let units: DistanceUnits
    private let original: Contract?

    // A new lease starts today with empty amounts, so no sample contract is saved by accident.
    init(contract: Contract?, units: DistanceUnits) {
        self.units = units
        original = contract
        let today = Calendar.current.startOfDay(for: .now)
        _start = State(initialValue: contract?.start ?? today)
        _end = State(initialValue: contract?.end ?? Calendar.current.date(byAdding: .year, value: 3, to: today)!)
        _initial = State(initialValue: contract.map { units.input($0.initialKM) } ?? "")
        _allowance = State(initialValue: contract.map { units.input($0.allowance) } ?? "")
        _tolerance = State(initialValue: units.input(contract?.tolerance ?? 0))
        _rate = State(initialValue: contract.map { units.rateInput($0.penaltyRate) } ?? "")
    }

    private var valid: Contract? {
        let fee = original.map { units.storedRate(rate, original: $0.penaltyRate) } ?? rate.amount.map(units.perKM)
        guard Calendar.current.startOfDay(for: start) < Calendar.current.startOfDay(for: end),
              let km = units.storedDistance(initial, original: original?.initialKM),
              let total = units.storedDistance(allowance, original: original?.allowance), total > 0,
              let extra = units.storedDistance(tolerance, original: original?.tolerance),
              let fee else { return nil }
        let contract = Contract(start: start, end: end, initialKM: km, allowance: total, tolerance: extra, penaltyRate: fee)
        return contract.valid ? contract : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Start", selection: $start, displayedComponents: .date)
                DatePicker("End", selection: $end, displayedComponents: .date)
                Section("Full lease distance (\(units.rawValue))") {
                    AmountField(title: String(localized: "Initial odometer"), text: $initial)
                    AmountField(title: String(localized: "Total allowance"), text: $allowance)
                    AmountField(title: String(localized: "Grace allowance"), text: $tolerance)
                    AmountField(title: String(localized: "\(store.rates.currency)/extra \(units.rawValue)"), text: $rate)
                }
                if valid == nil { Text("Check the dates and amounts. Use a positive allowance.").foregroundStyle(Color.apricot) }
                if original != nil && !store.legacy {
                    Button("Delete", role: .destructive) { removing = true }
                }
            }
            .navigationTitle("Lease agreement").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SaveToolbar(disabled: valid == nil, cancel: { dismiss() }) {
                    if let valid { store.contract = valid; dismiss() }
                }
            }
            .alert("Delete this entry?", isPresented: $removing) {
                Button("Delete", role: .destructive) { store.contract = nil; dismiss() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}
