// SPDX-License-Identifier: MPL-2.0

import SwiftUI

struct GarageView: View {
    @Environment(\.distanceUnits) private var units
    @EnvironmentObject private var store: Store
    @State private var editing: Vehicle?
    @State private var removing: Vehicle?
    let openDashboard: () -> Void
    let showData: () -> Void
    enum Source { case portal, zip, backup }
    let add: (Source) -> Void
    @State private var choosing = false

    var body: some View {
        Screen(title: String(localized: "My garage")) {
            if store.garage.known.isEmpty {
                ContentUnavailableView {
                    Label("Your first vehicle", systemImage: "car.2.fill")
                } description: {
                    Text("Import an XPENG export to create the vehicle profile automatically.")
                }
            } else {
                if store.garage.known.count > 1 { overview }
                ForEach(store.garage.known) { car in
                    vehicleCard(car)
                }
            }
            Button { choosing = true } label: {
                Label("Add a vehicle", systemImage: "plus.circle.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 7)
            }.buttonStyle(.borderedProminent)
            .confirmationDialog("Add a vehicle", isPresented: $choosing, titleVisibility: .visible) {
                Button("Open XPENG portal") { add(.portal) }
                Button("Import ZIP files") { add(.zip) }
                Button("Restore backup") { add(.backup) }
                Button("Cancel", role: .cancel) {}
            }
            if store.garage.known.contains(where: { $0.maskedVIN == nil && !$0.unavailable }) {
                Note(text: String(localized: "Import the original ZIP again to show the last four characters of a missing VIN."))
            }
        }
        .disabled(store.progress != nil)
        .alert("Remove this vehicle?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
               presenting: removing) { car in
            Button("Cancel", role: .cancel) {}
            Button("Remove this vehicle", role: .destructive) {
                Task { await store.apply(.remove(car.id)) }
            }
        } message: { car in
            Text(car.garageLabel + "\n" + String(localized: "This vehicle’s data will be removed from this iPhone. Other vehicles and backups will be kept."))
        }
        .sheet(item: $editing) { car in
            VehicleEditor(car: car) { name, model in store.rename(car.id, name: name, model: model) }
        }
    }

    private var overview: some View {
        let reports = store.garage.vehicles.compactMap(\.report)
        let savings = store.garage.vehicles.compactMap { car -> Double? in
            guard let report = car.report, let consumption = report.consumption,
                  !car.library.rates.isExample else { return nil }
            guard let comparison = car.library.rates.compare(kWh: report.charged, consumption: consumption) else { return nil }
            guard let cost = car.library.book.total(report.charges, rates: car.library.rates) else { return nil }
            return comparison.petrolCost - cost
        }
        return Card {
            Heading(text: String(localized: "All vehicles"), symbol: "car.2.fill")
            MetricRow {
                Stat(title: String(localized: "Distance"), value: units.label(reports.reduce(0) { $0 + $1.distance }), color: .aqua)
                Stat(title: String(localized: "Energy charged"), value: reports.reduce(0) { $0 + $1.charged }.fmt(1) + " kWh", color: .sky)
            }
            let currencies = Set(store.garage.vehicles.filter { $0.report != nil }.map { $0.library.rates.currency })
            if let currency = currencies.first, currencies.count == 1, savings.count == reports.count {
                let total = savings.reduce(0, +)
                Detail(name: total >= 0 ? String(localized: "Estimated savings") : String(localized: "Extra electricity cost"),
                       value: abs(total).money(currency), color: total >= 0 ? .aqua : .apricot)
            }
            Note(text: String(localized: "Totals across all imported periods."))
        }
    }

    private func vehicleCard(_ car: Vehicle) -> some View {
        let selected = store.vehicle.id == car.id
        return Card(highlight: selected) {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "car.side.fill")
                    .font(.title2).foregroundStyle(selected ? Color.aqua : Color.muted)
                VStack(alignment: .leading, spacing: 5) {
                    Text(car.garageName).font(.headline).lineLimit(2)
                    if car.library.name != nil {
                        Text(car.library.model ?? "XPENG")
                            .font(.caption).foregroundStyle(Color.muted)
                    }
                }
                Spacer()
                Button { editing = car } label: {
                    Image(systemName: "pencil").frame(width: 44, height: 44).background(Color(uiColor: .tertiarySystemFill), in: Circle())
                }.accessibilityLabel("Edit vehicle").disabled(car.unavailable)
            }
            LabeledContent("VIN", value: car.maskedVIN ?? "—").font(.subheadline.monospaced())
            if let report = car.report {
                MetricRow {
                    Stat(title: String(localized: "Distance"), value: units.label(report.distance, digits: 1))
                    Stat(title: String(localized: "Consumption"), value: report.consumption.map { units.rate($0).fmt(1) } ?? "—", unit: units.consumption)
                }
                Detail(name: String(localized: "Odometer"), value: units.label(report.odometer))
            } else if car.unavailable {
                Text("File unavailable. Restore a backup for this vehicle.").foregroundStyle(Color.apricot)
            } else {
                Text("No readings").font(.subheadline).foregroundStyle(Color.muted)
            }
            HStack {
                if car.syncError != nil {
                    Label("Check folder", systemImage: "exclamationmark.icloud").foregroundStyle(Color.apricot)
                } else if let link = car.link {
                    Label(link.name, systemImage: "icloud").foregroundStyle(Color.muted)
                } else {
                    Label("On this iPhone", systemImage: "iphone").foregroundStyle(Color.muted)
                }
                Spacer()
                Button(role: .destructive) { removing = car } label: {
                    Image(systemName: "trash").frame(width: 44, height: 44)
                }.accessibilityLabel("Remove this vehicle")
                Button {
                    store.select(car.id)
                    if car.report != nil { openDashboard() } else { showData() }
                } label: {
                    Label(selected ? String(localized: "Active") : String(localized: "Select"), systemImage: "chevron.right")
                        .labelStyle(.titleAndIcon).font(.subheadline.bold()).padding(.vertical, 6)
                }
            }.font(.footnote)
        }
    }
}

private struct VehicleEditor: View {
    @Environment(\.dismiss) private var dismiss
    let car: Vehicle
    let save: (String, String) -> Void
    @State private var name: String
    @State private var model: String

    init(car: Vehicle, save: @escaping (String, String) -> Void) {
        self.car = car
        self.save = save
        _name = State(initialValue: car.library.name ?? "")
        _model = State(initialValue: car.library.model ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Vehicle name", text: $name)
                    TextField("Model", text: $model)
                    LabeledContent("VIN", value: car.maskedVIN ?? "—")
                } footer: { Text("Name and model are optional. They do not affect vehicle detection.") }
            }
            .navigationTitle("Edit vehicle").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SaveToolbar(disabled: name.count > 60 || model.count > 60, cancel: { dismiss() }) {
                    save(name, model); dismiss()
                }
            }
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}
