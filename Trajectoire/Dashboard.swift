// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import Charts

private enum Metric: String, LocalizedLabel, CaseIterable {
    case distance = "Distance", energy = "Driving", charge = "Charge", battery = "Battery"
    var unit: String {
        switch self {
        case .distance: "km"
        case .energy, .charge: "kWh"
        case .battery: "%"
        }
    }
    var color: Color {
        switch self {
        case .distance, .charge: .aqua
        case .energy: .sky
        case .battery: .apricot
        }
    }
    func value(_ day: Day) -> Double? {
        switch self {
        case .distance: day.km
        case .energy: day.net
        case .charge: day.charge
        case .battery: day.soc
        }
    }
}

struct Dashboard: View {
    @Environment(\.distanceUnits) private var units
    @EnvironmentObject private var store: Store
    let report: Report
    @State private var dates: DateSelection
    @AppStorage("dashboardLayout") private var layout = Data()
    @Binding var editing: Bool

    init(report: Report, editing: Binding<Bool>) {
        self.report = report
        _editing = editing
        _dates = State(initialValue: DateSelection(report))
    }

    @Environment(\.dynamicTypeSize) private var type
    // Symbols differ in height. A shared frame keeps the tile texts aligned.
    @ScaledMetric(relativeTo: .title3) private var symbolSize = 28.0

    var body: some View {
        let month = store.statement(report, date: report.end.date)
        GeometryReader { bounds in
            let wide = bounds.size.width >= 760 && type < .xxLarge
            let panels = PanelLayout.read(layout, defaults: Panel.dashboard).visible
                .filter { $0 != .costs || !store.legacy }
            let filtered = report.filtered(dates.range())
            let compactTitle = store.vehicle.title.count > 16 || type.isAccessibilitySize
            Screen(title: compactTitle ? String(localized: "Overview") : store.vehicle.title, largeTitle: true) {
                if compactTitle {
                    Label(store.vehicle.title, systemImage: "car.side.fill")
                        .font(.headline).foregroundStyle(Color.aqua).fixedSize(horizontal: false, vertical: true)
                }
                if panels.isEmpty {
                    Button("Customise cards") { editing = true }
                }
                let columns = Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: wide ? 2 : 1)
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(groups(panels), id: \.self) { group in
                        VStack(spacing: 12) {
                            if group.first == .statement { StatementLink(report: report, current: month) }
                            let others = group.filter { $0 != .statement }
                            if !others.isEmpty {
                                MetricRow {
                                    ForEach(others, id: \.self) { item in
                                        panel(item, month: month, filtered: filtered)
                                    }
                                }
                            }
                        }
                    }
                }
                if panels.contains(.history), filtered != nil { chartHint }
            }
        }
        .sheet(isPresented: $editing) { PanelEditor(data: $layout, defaults: Panel.dashboard) }
    }

    // Adjacent shortcuts fit on one row below the statement, in the chosen order.
    private func groups(_ panels: [Panel]) -> [[Panel]] {
        var groups = [[Panel]]()
        for panel in panels {
            if (panel == .battery || panel == .costs),
               let previous = groups.last?.last, [.statement, .battery, .costs].contains(previous) {
                groups[groups.count - 1].append(panel)
            } else {
                groups.append([panel])
            }
        }
        return groups
    }

    @ViewBuilder private func panel(_ panel: Panel, month: Statement, filtered: Report?) -> some View {
        switch panel {
        case .battery:
            NavigationLink { BatteryView(report: report) } label: {
                shortcut("Battery", symbol: "battery.75percent", tint: .aqua,
                         value: report.level?.pct() ?? "—", detail: report.end.date.short)
            }.buttonStyle(.plain)
        case .costs:
            NavigationLink { ExpenseList(report: report) } label: {
                shortcut("Total cost", symbol: "creditcard.fill", tint: .sky,
                         value: month.hasPrices ? month.allCosts.money(month.currency) : "—", detail: month.periodLabel)
            }.accessibilityHint("Logbook and expenses").buttonStyle(.plain)
        case .latest: latest
        case .energy, .history:
            if let filtered {
                PeriodPanel(report: filtered, panel: panel, dates: $dates)
            } else {
                Card {
                    Heading(text: panel.displayName, symbol: "calendar")
                    PeriodPicker(selection: $dates)
                    Text("No readings in this period")
                }
            }
        default: EmptyView()
        }
    }

    private var chartHint: some View {
        Note(text: String(localized: "Drag across the chart to view a day. Distance comes from the odometer. Energy is estimated from available readings. A day without readings could mean the car was parked or data was missing."))
    }

    private func shortcut(_ title: LocalizedStringKey, symbol: String, tint: Color,
                          value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: symbol).font(.title3).foregroundStyle(tint)
                    .frame(height: symbolSize)
                Spacer()
                Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
            }.accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Text(value).font(.system(.title2, design: .rounded, weight: .bold))
                .lineLimit(type >= .xxLarge ? nil : 1).minimumScaleFactor(0.68)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .background(Color.panel, in: .rect(cornerRadius: 22, style: .continuous))
            .accessibilityElement(children: .combine)
    }

    private var latest: some View {
        Card {
            Heading(text: String(localized: "Latest reading"), symbol: "car.side.fill")
            Note(text: String(localized: "\(report.end.date.full) at \(report.end.date.time)"))
            MetricRow {
                Stat(title: String(localized: "Odometer"), value: units.label(report.odometer))
                Stat(title: String(localized: "Battery"), value: report.level?.pct() ?? "—", color: .aqua)
                Stat(title: String(localized: "Range"), value: report.range.map { units.label($0) } ?? "—")
            }
            if let temp = report.temperature { Detail(name: String(localized: "Warmest cell"), value: temp.fmt() + " °C") }
            if report.pressures.count == 4 {
                Divider()
                Detail(name: String(localized: "Front tyres · L / R"), value: report.pressures.prefix(2).map { $0.fmt(2) }.joined(separator: " / ") + " bar")
                Detail(name: String(localized: "Rear tyres · L / R"), value: report.pressures.suffix(2).map { $0.fmt(2) }.joined(separator: " / ") + " bar")
            }
        }
    }

}

private struct PeriodPanel: View {
    @Environment(\.distanceUnits) private var units
    let report: Report
    let panel: Panel
    @Binding var dates: DateSelection
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var metric = Metric.distance
    @State private var selection: Date?
    private var selected: Day? {
        guard let selection else { return nil }
        return report.days.first { Calendar.current.isDate($0.id, inSameDayAs: selection) }
    }
    private var total: Double? {
        switch metric {
        case .distance: report.distance
        case .energy: report.used
        case .charge: Period(days: report.days).charged
        case .battery: report.level
        }
    }
    private var drivingTime: Int {
        if dates.scope == .all || report.distribution == nil { return report.drivingTime }
        return report.days.reduce(0) { $0 + ($1.stats?.driving ?? 0) }
    }

    private var display: String {
        let value = selected == nil ? total : selected.flatMap { metric.value($0) }
        return value.map { ($0 * units.axis(metric.unit).factor).fmt(metric.unit == "kWh" ? 1 : 0) } ?? "—"
    }

    var body: some View {
        Group {
            if panel == .history { activity } else { energy }
        }.onChange(of: dates) { _, _ in selection = nil }
    }

    @ViewBuilder private var activity: some View {
        if report.distribution == nil {
            Note(text: String(localized: "Open Analytics to import your ZIP again and see the new charts."))
        }
        Card {
            Heading(text: String(localized: "History"), symbol: "chart.bar.fill", tint: .sky)
            PeriodPicker(selection: $dates, report: report)
            Picker("Metric", selection: $metric) {
                ForEach(Metric.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }.adaptivePicker()
            VStack(alignment: .leading, spacing: 1) {
                Text(selected?.id.full ?? (metric == .battery ? String(localized: "Last known level") : String(localized: "Period total")))
                    .font(.subheadline).foregroundStyle(Color.muted)
                BigNumber(value: display, unit: units.axis(metric.unit).label)
            }
            history
            MetricRow {
                Stat(title: String(localized: "Trips"), value: report.trips.count.formatted())
                Stat(title: String(localized: "Time driving"), value: drivingTime.duration)
                Stat(title: String(localized: "Charges"), value: report.charges.count.formatted())
            }
        }
    }

    private var energy: some View {
        Card {
            Heading(text: String(localized: "Driving energy"), symbol: "bolt.car.fill")
            PeriodPicker(selection: $dates, report: report)
            MetricRow {
                Stat(title: String(localized: "Net consumption"), value: report.consumption.map { units.rate($0).fmt(1) } ?? "—", unit: units.consumption, color: .aqua)
                Stat(title: String(localized: "Regeneration"), value: (report.distribution == nil ? report.regenerated : Period(days: report.days).regen).fmt(1) + " kWh")
            }
            let coverage = Period(days: report.days).usableKM
            if report.distribution != nil && coverage < report.distance {
                Note(text: String(localized: "Average over \(units.label(coverage)). Days with incomplete readings are excluded from the consumption calculation."))
            }
            Detail(name: String(localized: "Net energy"), value: report.used.fmt(1) + " kWh")
            Detail(name: String(localized: "Energy charged"), value: Period(days: report.days).charged.fmt(1) + " kWh")
        }
    }

    private var historyTicks: [Date] {
        let step = max(1, (report.days.count + 3) / 4)
        return stride(from: 0, to: report.days.count, by: step).map { report.days[$0].id }
    }

    private var history: some View {
        Chart {
            ForEach(report.days) { day in
                if let value = metric.value(day) {
                    if metric == .battery {
                        LineMark(x: .value(String(localized: "Day"), day.id, unit: .day), y: .value(String(localized: "Level"), value))
                            .foregroundStyle(metric.color).symbol(.circle).symbolSize(15)
                    } else {
                        BarMark(x: .value(String(localized: "Day"), day.id, unit: .day), y: .value(units.axis(metric.unit).label, value * units.axis(metric.unit).factor))
                            .foregroundStyle(metric.color.gradient).cornerRadius(3)
                            .opacity(selected == nil || selected?.id == day.id ? 1 : 0.32)
                    }
                }
            }
            if let selected {
                RuleMark(x: .value(String(localized: "Day"), selected.id, unit: .day)).foregroundStyle(.secondary)
            }
        }
        .chartXAxis {
            AxisMarks(values: historyTicks) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: true)
            }
        }
        .chartXSelection(value: $selection)
        .frame(height: sizeClass == .regular ? 236 : 158)
    }
}
