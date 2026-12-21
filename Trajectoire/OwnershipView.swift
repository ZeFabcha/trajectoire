// SPDX-License-Identifier: MPL-2.0

import SwiftUI

private extension Optional where Wrapped == Double {
    var field: String { self?.formatted(.number.grouping(.never).precision(.fractionLength(0...8))) ?? "" }
}

private struct OptionalAmount: View {
    let title: LocalizedStringKey
    @Binding var text: String
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("—", text: $text).labelsHidden().keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing).frame(maxWidth: 125)
                .foregroundStyle(text.isEmpty || text.amount != nil ? Color.aqua : Color.apricot)
        }
    }
}

struct TariffEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var home = ""
    @State private var night = ""
    @State private var office = ""
    @State private var station = ""
    @State private var start = 22
    @State private var end = 6
    @State private var supply = Supply.standard
    var body: some View {
        Form {
            Section {
                Picker("Default", selection: $supply) {
                    ForEach(Supply.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                OptionalAmount(title: "Home", text: $home)
                OptionalAmount(title: "Work", text: $office)
                OptionalAmount(title: "Public charger", text: $station)
            } header: { Text("Price in \(store.rates.currency)/kWh") } footer: {
                Text("Empty fields use the general rate. Changes also apply to past charges without a custom price.")
            }
            Section {
                OptionalAmount(title: "Price in \(store.rates.currency)/kWh", text: $night)
                Picker("Start", selection: $start) { ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) } }
                Picker("End", selection: $end) { ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) } }
            } header: { Text("Off-peak hours at home") } footer: {
                Text("Leave the price blank to disable off-peak hours. Rates use local time.")
            }
        }
        .navigationTitle("Locations and rates").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let b = store.book
            home = b.home.field; office = b.office.field; station = b.station.field; night = b.night.field
            start = b.nightStart; end = b.nightEnd; supply = b.defaultSupply
        }
        .toolbar {
            SaveToolbar(disabled: [home, office, station, night].contains { !$0.isEmpty && $0.amount == nil } || (!night.isEmpty && start == end)) {
                var b = store.book
                b.home = home.amount; b.office = office.amount; b.station = station.amount; b.night = night.amount
                b.nightStart = start; b.nightEnd = end; b.defaultSupply = supply
                store.book = b
                dismiss()
            }
        }
    }
}

struct ChargeEditor: View {
    let session: Session
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var supply = Supply.standard
    @State private var unit = ""
    @State private var total = ""
    private var draft: Invoice {
        supply == .free ? Invoice(supply: .free) : Invoice(supply: supply, unit: unit.amount, total: total.amount)
    }
    var body: some View {
        Form {
            Section {
                Picker("Location or rate", selection: $supply) {
                    ForEach(Supply.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                if supply != .free {
                    OptionalAmount(title: "\(store.rates.currency)/kWh", text: $unit)
                    OptionalAmount(title: "Invoice in \(store.rates.currency)", text: $total)
                }
                LabeledContent("Applied cost", value: store.book.cost(session, rates: store.rates, override: draft)?.money(store.rates.currency) ?? String(localized: "Prices required"))
            } footer: { Text("The invoice takes precedence over the unit price. Leave both fields blank to use the location rate.") }
            Button("Reset to default rate") {
                store.book.set(nil, for: session)
                dismiss()
            }
        }
        .navigationTitle("Charging price").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let bill = store.book.invoice(session)
            supply = bill.supply; total = bill.total.field; unit = bill.unit.field
        }
        .toolbar {
            SaveToolbar(disabled: supply != .free && [unit, total].contains { !$0.isEmpty && $0.amount == nil }) {
                store.book.set(draft, for: session)
                dismiss()
            }
        }
    }
}

struct ExpenseList: View {
    @Environment(\.distanceUnits) private var units
    let report: Report
    @EnvironmentObject var store: Store
    @State private var editing: Expense?
    var body: some View {
        Screen(title: String(localized: "Logbook and expenses")) {
            if store.book.expenses.isEmpty {
                ContentUnavailableView {
                    Label("Empty logbook", systemImage: "wrench.and.screwdriver")
                } description: {
                    Text("Add a service, tyre change or bill. The amounts appear in your monthly and annual reports.")
                }
            }
            ForEach(store.book.expenses.sorted { $0.date > $1.date }) { item in
                Button { editing = item } label: {
                    Card {
                        HStack {
                            Heading(text: item.kind.displayName, symbol: "doc.text")
                            Spacer()
                            Text(item.amount.money(store.rates.currency)).bold()
                        }
                        Text(item.date.full + (item.monthly ? " · " + String(localized: "Monthly") : "")).foregroundStyle(Color.muted)
                        if !item.note.isEmpty { Text(item.note) }
                        if let km = item.mileage {
                            Detail(name: String(localized: "Odometer"), value: units.label(km))
                            if item.kind == .summer || item.kind == .winter {
                                let next = store.book.expenses.filter { ($0.kind == .summer || $0.kind == .winter) && $0.date > item.date }.min { $0.date < $1.date }
                                if let until = next?.mileage ?? (next == nil && report.end.date >= item.date ? report.odometer : nil), until >= km {
                                    Detail(name: String(localized: "Distance on these tyres"), value: units.label(until - km))
                                }
                            }
                        }
                        if let due = item.dueDate {
                            Detail(name: String(localized: "Due date"), value: due.full, color: due < Date() ? .apricot : .aqua)
                        }
                        if let due = item.dueKM {
                            Detail(name: String(localized: "Next service"), value: units.label(due), color: due <= report.odometer ? .apricot : .aqua)
                            Detail(name: String(localized: "Remaining at last reading"), value: units.label(due - report.odometer))
                        }
                    }
                }.buttonStyle(.plain)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = Expense() } label: {
                    Label("Add expense or service", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editing) { item in ExpenseEditor(original: item, units: units) }
    }
}

private struct ExpenseEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var item: Expense
    @State private var amount: String
    @State private var km: String
    @State private var due: String
    @State private var remove = false

    private let units: DistanceUnits

    init(original: Expense, units: DistanceUnits) {
        self.units = units
        _item = State(initialValue: original)
        _amount = State(initialValue: Optional(original.amount).field)
        _km = State(initialValue: original.mileage.map(units.input) ?? "")
        _due = State(initialValue: original.dueKM.map(units.input) ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Category", selection: $item.kind) {
                        ForEach(ExpenseKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    DatePicker("Date", selection: $item.date, displayedComponents: .date)
                    AmountField(title: String(localized: "Amount in \(store.rates.currency)"), text: $amount)
                    TextField("Note", text: $item.note, axis: .vertical)
                    OptionalAmount(title: "Odometer in \(units.rawValue)", text: $km)
                    Toggle("Monthly", isOn: $item.monthly)
                    if item.monthly {
                        Toggle("Last monthly payment", isOn: Binding(get: { item.until != nil }, set: { item.until = $0 ? item.date : nil }))
                        if item.until != nil {
                            DatePicker("End", selection: Binding(get: { item.until ?? item.date }, set: { item.until = $0 }), in: item.date..., displayedComponents: .date)
                        }
                    }
                }
                Section("Reminders") {
                    Toggle("Due date", isOn: Binding(get: { item.dueDate != nil }, set: { item.dueDate = $0 ? Date() : nil }))
                    if item.dueDate != nil {
                        DatePicker("Date", selection: Binding(get: { item.dueDate ?? Date() }, set: { item.dueDate = $0 }), displayedComponents: .date)
                    }
                    OptionalAmount(title: "Due at \(units.rawValue)", text: $due)
                }
                if store.book.expenses.contains(where: { $0.id == item.id }) {
                    Button("Delete", role: .destructive) { remove = true }
                }
            }
            .navigationTitle("Logbook and expenses").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SaveToolbar(disabled: amount.amount == nil || item.note.count > 240 || (item.monthly && (item.until ?? item.date) < item.date)
                               || (!km.isEmpty && units.storedDistance(km, original: item.mileage) == nil)
                               || (!due.isEmpty && units.storedDistance(due, original: item.dueKM) == nil), cancel: { dismiss() }) {
                    guard let price = amount.amount else { return }
                    item.amount = price
                    item.mileage = units.storedDistance(km, original: item.mileage)
                    item.dueKM = units.storedDistance(due, original: item.dueKM)
                    if !item.monthly { item.until = nil }
                    var book = store.book
                    book.expenses.removeAll { $0.id == item.id }
                    book.expenses.append(item)
                    store.book = book
                    dismiss()
                }
            }
            .alert("Delete this entry?", isPresented: $remove) {
                Button("Delete", role: .destructive) { store.book.expenses.removeAll { $0.id == item.id }; dismiss() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

struct LeasePlanner: View {
    @Environment(\.distanceUnits) private var units
    @EnvironmentObject private var store: Store
    let projection: Projection
    let contract: Contract
    @State private var travel = "0"
    var body: some View {
        Card {
            Heading(text: String(localized: "Simulate a trip"), symbol: "road.lanes")
            if let day = projection.budget(days: 1), let week = projection.budget(days: 7), let month = projection.budget(days: 365.25/12) {
                MetricRow {
                    Stat(title: String(localized: "By day"), value: units.label(day, digits: 1))
                    Stat(title: String(localized: "Per week"), value: units.label(week))
                    Stat(title: String(localized: "Per month"), value: units.label(month))
                }
                AmountField(title: String(localized: "Trip in \(units.rawValue)"), text: $travel)
                    .onChange(of: units) { old, new in
                        if let value = travel.amount { travel = new.input(old.kilometres(value)) }
                    }
                    .toolbar {
                        ToolbarItem(placement: .keyboard) {
                            Button("Done") { Keyboard.dismiss() }
                        }
                    }
                if let km = travel.amount.map(units.kilometres) {
                    Detail(name: String(localized: "Allowance after trip"), value: units.label(projection.remaining - km))
                    ForEach([80, 100, 120], id: \.self) { rate in
                        if let result = projection.scenario(contract: contract, factor: Double(rate) / 100, extra: km) {
                            Detail(name: rate == 80 ? String(localized: "Lower mileage") : rate == 120 ? String(localized: "Higher mileage") : String(localized: "Current pace"),
                                   value: units.label(result.distance) + " · " + result.fee.money(store.rates.currency), color: result.fee > 0 ? .apricot : .aqua)
                            if rate == 100, let reserve = result.provision {
                                Detail(name: String(localized: "Monthly reserve"), value: reserve.money(store.rates.currency))
                            }
                        }
                    }
                    Note(text: String(localized: "Scenarios adjust your future pace by \((-20.0).pct(sign: true)), \(0.pct()) or \(20.0.pct(sign: true)) and add the trip once. Your contract stays unchanged."))
                }
            }
        }
    }
}
