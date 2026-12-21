// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import Charts
import UniformTypeIdentifiers

extension Statement {
    var periodLabel: String {
        interval.start.formatted(daysInPeriod > 31 ? .dateTime.year() : .dateTime.month(.wide).year()).capitalized
    }
    var coverage: String { "\(observed) / \(daysInPeriod) " + String(localized: "days with readings") }
    var comparisonLabel: String {
        change.map { $0.pct(1, sign: true) } ?? "—"
    }
    func rows(in units: DistanceUnits) -> [(String, String)] {
        let costLabel = String(localized: "Total cost per \(units.rawValue)")
        let cost = hasPrices && period.km > 0 ? units.rate(allCosts / period.km).money(currency) : "—"
        var lines: [(String, String)] = [
            (String(localized: "Distance"), units.label(period.km, digits: 1)),
            (String(localized: "Consumption"), period.consumption.map(units.consumptionLabel) ?? "—"),
            (String(localized: "Change in consumption"), comparisonLabel),
            (String(localized: "Trips"), trips.count.formatted()),
            (String(localized: "Charging"), sessions.count.formatted() + " · " + kWh.fmt(1) + " kWh"),
            (String(localized: "Electricity"), hasPrices ? electricity.money(currency) : "—"),
            (String(localized: "Charging subscription"), (expenses[.subscription] ?? 0).money(currency)),
            (String(localized: "Other expenses"), (allCosts - chargingCost).money(currency)),
            (String(localized: "Equivalent petrol cost"), petrol?.money(currency) ?? "—"),
            (String(localized: "Estimated savings"), savings?.money(currency) ?? "—"),
            (String(localized: "Total cost"), hasPrices ? allCosts.money(currency) : "—"),
            (costLabel, cost)
        ]
        if let lease {
            lines += [
                (String(localized: "Difference from target"), units.label(lease.used - lease.target)),
                (String(localized: "Distance remaining"), units.label(lease.remaining)),
                (String(localized: "Projected distance"), lease.forecast.map { units.label($0) } ?? "—"),
                (String(localized: "Estimated fee"), lease.forecastPenalty?.money(currency) ?? "—")
            ]
        }
        return lines
    }
}

struct StatementLink: View {
    @Environment(\.distanceUnits) private var units
    let report: Report
    let current: Statement
    @State private var editing = false
    @EnvironmentObject private var store: Store
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        NavigationLink {
            StatementsView(report: report)
        } label: {
            Card {
                HStack(alignment: .firstTextBaseline) {
                    Heading(text: String(localized: "Monthly report"), symbol: "calendar")
                    Spacer()
                    Image(systemName: "chevron.forward").font(.subheadline.bold()).foregroundStyle(.tertiary)
                }
                MetricRow {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(current.periodLabel).font(.subheadline.weight(.medium)).foregroundStyle(Color.aqua)
                        BigNumber(value: units.distance(current.period.km).fmt(), unit: units.rawValue)
                    }.layoutPriority(1)
                    if !type.isAccessibilitySize && current.period.km > 0 {
                        DistanceTrend(days: current.period.days)
                            .frame(maxWidth: .infinity).frame(height: 66)
                    }
                }
                Divider()
                MetricRow {
                    Stat(title: String(localized: "Consumption"), value: current.period.consumption.map { units.rate($0).fmt(1) } ?? "—", unit: units.consumption)
                    // Without prices, the link below the card offers to set them.
                    Stat(title: String(localized: "Charging"), value: current.hasPrices ? current.chargingCost.money(current.currency) : "—")
                }
                if let savings = current.savings {
                    Detail(name: savings >= 0 ? String(localized: "Estimated savings") : String(localized: "Extra electricity cost"),
                           value: abs(savings).money(store.rates.currency), color: savings >= 0 ? .aqua : .apricot)
                }
                if let penalty = current.lease?.forecastPenalty, penalty > 0 {
                    Detail(name: String(localized: "Estimated fee"), value: penalty.money(store.rates.currency), color: .apricot)
                }
                Text(current.coverage).foregroundStyle(.secondary).font(.footnote)
            }
        }.buttonStyle(.plain)
        if store.rates.needsSetup && current.savings == nil {
            Button { editing = true } label: {
                Label("Estimated savings · set prices", systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
            }.sheet(isPresented: $editing) { RatesEditor(rates: store.rates, units: units) }
        }
    }
}

// The small chart is a visual summary of the mileage already announced above.
private struct DistanceTrend: View {
    @Environment(\.distanceUnits) private var units
    let days: [Day]
    private var totals: [Double] {
        var km = 0.0
        return [0] + days.map { km += $0.km; return units.distance(km) }
    }
    var body: some View {
        let points = totals
        Chart {
            ForEach(points.indices, id: \.self) { index in
                AreaMark(x: .value("Day", index), y: .value(units.rawValue, points[index]))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [.aqua.opacity(0.3), .aqua.opacity(0.01)],
                                                     startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Day", index), y: .value(units.rawValue, points[index]))
                    .interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .foregroundStyle(Color.aqua)
            }
            PointMark(x: .value("Day", days.count), y: .value(units.rawValue, points.last ?? 0))
                .symbolSize(48).foregroundStyle(Color.aqua)
        }.chartXAxis(.hidden).chartYAxis(.hidden).padding(5).accessibilityHidden(true)
    }
}

private extension View {
    @ViewBuilder func periodBar<Bar: View>(@ViewBuilder bar: () -> Bar) -> some View {
        if #available(iOS 26, *) {
            safeAreaBar(edge: .top, spacing: 0) {
                bar().padding(.vertical, 8).frame(maxWidth: .infinity)
            }
        } else {
            safeAreaInset(edge: .top, spacing: 0) {
                bar().padding(.vertical, 8).frame(maxWidth: .infinity).background(.bar)
            }
        }
    }
}

// The three controls share a single navigation surface. The statement can
// scroll underneath while the selected period and adjacent dates stay available.
private struct PeriodNavigator: View {
    let dates: [Date]
    let start: Date
    let annual: Bool
    @Binding var date: Date
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let index = dates.firstIndex(of: start) ?? 0
        let row = HStack(spacing: 4) {
            step("Previous period", symbol: "chevron.backward", index: index + 1)
            Menu {
                Picker("Period", selection: Binding(get: { start }, set: { date = $0 })) {
                    ForEach(dates, id: \.self) { d in
                        Text(label(d)).tag(d)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(label(start)).font(.headline).lineLimit(2).multilineTextAlignment(.center)
                        .minimumScaleFactor(0.75)
                    Image(systemName: "chevron.down").font(.caption.bold())
                }.frame(minWidth: 130, minHeight: 44).contentShape(Rectangle())
            }.accessibilityLabel("Period").accessibilityValue(label(start))
            step("Next period", symbol: "chevron.forward", index: index - 1)
        }
        .buttonStyle(.plain).tint(.primary).padding(.horizontal, 5)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        if #available(iOS 26, *) {
            row.glassEffect(.regular, in: .capsule)
        } else {
            row.background(Color.panel, in: Capsule())
        }
    }

    private func label(_ date: Date) -> String {
        let month: Date.FormatStyle.Symbol.Month = type.isAccessibilitySize ? .abbreviated : .wide
        return date.formatted(annual ? .dateTime.year() : .dateTime.month(month).year()).capitalized
    }

    private func step(_ title: LocalizedStringKey, symbol: String, index: Int) -> some View {
        Button {
            if dates.indices.contains(index) { date = dates[index] }
        } label: {
            Image(systemName: symbol).font(.headline).frame(width: 44, height: 44).contentShape(Circle())
        }.disabled(!dates.indices.contains(index)).accessibilityLabel(title)
    }
}

struct StatementsView: View {
    @Environment(\.distanceUnits) private var units
    @EnvironmentObject private var store: Store
    let report: Report
    @State private var date: Date
    @State private var annual = false
    @State private var pdf: PDFReport?
    @State private var exporting = false

    init(report: Report) {
        self.report = report
        _date = State(initialValue: report.end.date)
    }

    private var dates: [Date] {
        let calendar = Calendar.current
        let expenses = store.book.expenses
        let minDate = min(report.start.date, expenses.map(\.date).min() ?? report.start.date)
        let maxDate = max(report.end.date, expenses.map(\.date).max() ?? report.end.date)
        let unit: Calendar.Component = annual ? .year : .month
        let first = calendar.dateInterval(of: unit, for: minDate)!.start
        let last = calendar.dateInterval(of: unit, for: maxDate)!.start
        let count = calendar.dateComponents([unit], from: first, to: last).value(for: unit) ?? 0
        return (0...min(2400, max(0, count))).compactMap { calendar.date(byAdding: unit, value: -$0, to: last) }
    }

    var body: some View {
        let statement = store.statement(report, date: date, annual: annual)
        let choices = dates
        Screen(title: String(localized: "Reports")) {
            Picker("Period", selection: $annual) {
                Text("Month").tag(false)
                Text("Year").tag(true)
            }.adaptivePicker()
            mileage(statement)
            costs(statement)
            if !annual { trend }
            if let lease = statement.lease, let last = statement.asOf {
                Card {
                    Heading(text: String(localized: "Lease"), symbol: "gauge.with.dots.needle.50percent")
                    Note(text: String(localized: "As of \(last.full)"))
                    Detail(name: String(localized: "Difference from target"), value: units.label(lease.used - lease.target), color: lease.used > lease.target ? .apricot : .aqua)
                    Detail(name: String(localized: "Distance remaining"), value: units.label(lease.remaining))
                    if let projected = lease.forecast, let penalty = lease.forecastPenalty {
                        Detail(name: String(localized: "Projected distance"), value: units.label(projected))
                        Detail(name: String(localized: "Estimated fee"), value: penalty.money(store.rates.currency))
                    }
                }
            }
            if !annual { CoverageGrid(statement: statement) }
            NavigationLink { BatteryView(report: report) } label: { Label("Battery and trends", systemImage: "battery.75percent") }
            NavigationLink { ExpenseList(report: report) } label: { Label("Logbook and expenses", systemImage: "wrench.and.screwdriver") }
                .disabled(store.legacy)
        }
        .periodBar {
            PeriodNavigator(dates: choices, start: statement.interval.start, annual: annual, date: $date)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    pdf = PDFReport(statement: statement, units: units, title: store.vehicle.title, needsSetup: !statement.hasPrices || store.rates.petrol == 0)
                    exporting = true
                } label: { Label("Export report as PDF", systemImage: "square.and.arrow.up") }
            }
        }
        .fileExporter(isPresented: $exporting, document: pdf, contentType: .pdf, defaultFilename: "Trajectoire-" + statement.periodLabel) { result in
            if case .failure(let e) = result { store.error = e.localizedDescription }
            pdf = nil
        }
    }

    @ViewBuilder private var trend: some View {
        let dates = Array(report.months().prefix(12).reversed())
        if dates.count > 1 {
            let periods = dates.map { store.statement(report, date: $0) }
            Card {
                Heading(text: String(localized: "Monthly costs"), symbol: "chart.bar.fill")
                Chart(periods, id: \.interval.start) { month in
                    if month.hasPrices {
                        BarMark(x: .value(String(localized: "Month"), month.interval.start, unit: .month), y: .value(month.currency, month.chargingCost))
                            .foregroundStyle(Color.aqua)
                    }
                    BarMark(x: .value(String(localized: "Month"), month.interval.start, unit: .month), y: .value(month.currency, max(0, month.allCosts - month.chargingCost)))
                        .foregroundStyle(Color.sky.opacity(0.65))
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
                    }
                }
                .frame(height: 140)
                MetricRow {
                    Label("Charging", systemImage: "circle.fill").foregroundStyle(Color.aqua)
                    Label("Other expenses", systemImage: "circle.fill").foregroundStyle(Color.sky)
                }.font(.caption)
                let savings = periods.compactMap(\.savings)
                if !savings.isEmpty {
                    Detail(name: String(localized: "Cumulative savings"), value: savings.reduce(0, +).money(store.rates.currency))
                }
                Note(text: String(localized: "Up to the last twelve months of recorded history. Savings exclude months without a valid comparison.") + " " +
                     (dates.first ?? date).formatted(.dateTime.month().year()) + " – " + (dates.last ?? date).formatted(.dateTime.month().year()))
            }
        }
    }

    private func mileage(_ s: Statement) -> some View {
        Card(highlight: true) {
            Heading(text: s.coverage, symbol: "calendar.badge.clock")
            if s.observed == 0 { Text("No readings") }
            else {
                BigNumber(value: units.distance(s.period.km).fmt(1), unit: units.rawValue)
                MetricRow {
                    Stat(title: String(localized: "Trips"), value: s.trips.count.formatted())
                    Stat(title: String(localized: "Consumption"), value: s.period.consumption.map { units.rate($0).fmt(1) } ?? "—", unit: units.consumption, color: .aqua)
                }
                if let prior = s.previousKM {
                    Divider()
                    Detail(name: annual ? String(localized: "Previous year") : String(localized: "Previous month"), value: units.label(prior, digits: 1))
                    Detail(name: String(localized: "Change in consumption"), value: s.comparisonLabel)
                }
                if s.missingKM > 0 {
                    Detail(name: String(localized: "Mileage without readings"), value: units.label(s.missingKM), color: .apricot)
                }
                Note(text: String(localized: "Distance follows the odometer. Averages and comparisons use reliable days from each period, which may be incomplete."))
            }
        }
    }

    private func costs(_ s: Statement) -> some View {
        Card {
            Heading(text: String(localized: "Total cost"), symbol: "creditcard.fill")
            BigNumber(value: s.hasPrices ? s.allCosts.money(s.currency) : "—", unit: "")
            if annual { Detail(name: String(localized: "Last month included"), value: s.billedThrough.formatted(.dateTime.month(.wide).year())) }
            Detail(name: String(localized: "Charging"), value: s.sessions.count.formatted() + " · " + s.kWh.fmt(1) + " kWh")
            Detail(name: String(localized: "Electricity"), value: s.hasPrices ? s.electricity.money(s.currency) : String(localized: "Prices required"))
            ForEach(ExpenseKind.allCases, id: \.self) { kind in
                if let cost = s.expenses[kind] { Detail(name: kind.displayName, value: cost.money(s.currency)) }
            }
            if s.hasPrices && s.period.km > 0 {
                Detail(name: String(localized: "Charging per 100 \(units.rawValue)"), value: units.rate(s.chargingCost * 100 / s.period.km).money(s.currency))
                Detail(name: String(localized: "Total cost per \(units.rawValue)"), value: units.rate(s.allCosts / s.period.km).money(s.currency))
            }
            Divider()
            if let petrol = s.petrol, let savings = s.savings {
                Detail(name: String(localized: "Equivalent petrol cost"), value: petrol.money(s.currency))
                Detail(name: savings >= 0 ? String(localized: "Estimated savings") : String(localized: "Extra electricity cost"),
                       value: abs(savings).money(s.currency), color: savings >= 0 ? .aqua : .apricot)
            }
            if !s.hasPrices || store.rates.petrol == 0 { ConfigureRatesButton() }
            Note(text: String(localized: "Charges are counted when they start. Savings use equivalent driving distance and deduct subscriptions. Total cost includes recorded expenses."))
        }
    }
}

private struct CoverageGrid: View {
    let statement: Statement
    private var days: [Date] {
        (0..<statement.daysInPeriod).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: statement.interval.start) }
    }
    var body: some View {
        let cal = Calendar.current
        let pad = (cal.component(.weekday, from: statement.interval.start) - cal.firstWeekday + 7) % 7
        Card {
            Heading(text: String(localized: "Data coverage"), symbol: "calendar")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(0..<7, id: \.self) { index in
                    Text(cal.veryShortStandaloneWeekdaySymbols[(index + cal.firstWeekday - 1) % 7]).foregroundStyle(Color.muted)
                }
                ForEach(0..<pad, id: \.self) { _ in Color.clear.frame(height: 1) }
                ForEach(days, id: \.self) { date in
                    let stats = statement.period.days.first { $0.id == date }?.stats
                    let gap = (stats?.missingKM ?? 0) > 0 || (stats?.gaps ?? 0) > 0
                    let observed = stats?.observed == true
                    let tint: Color = observed ? (gap ? .apricot : .aqua) : .muted
                    let status = !observed ? String(localized: "No readings") :
                        (gap ? String(localized: "Incomplete readings") : String(localized: "Readings available"))
                    Text(date.formatted(.dateTime.day())).font(.caption.bold()).foregroundStyle(tint)
                        .lineLimit(1).minimumScaleFactor(0.6).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(tint.opacity(observed ? 0.13 : 0), in: .rect(cornerRadius: 8))
                        .overlay(alignment: .bottom) {
                            if observed && gap { Capsule().fill(tint).frame(width: 12, height: 3).padding(.bottom, 3) }
                        }
                        .accessibilityLabel(date.full).accessibilityValue(status)
                }
            }
            Note(text: String(localized: "Shaded dates have readings. A dash indicates a gap of over an hour or an odometer jump. Long stops can be normal."))
        }
    }
}

struct PDFReport: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    let data: Data
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }

    init(statement: Statement, units: DistanceUnits, title: String, needsSetup: Bool) {
        data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { context in
            context.beginPage()
            func line(_ text: String, _ at: CGFloat, _ size: CGFloat, right: Bool = false, accent: Bool = false) {
                let paragraph = NSMutableParagraphStyle()
                paragraph.alignment = right ? .right : .left
                paragraph.lineBreakMode = .byTruncatingTail
                let color = accent ? UIColor(red: 0, green: 0.42, blue: 0.37, alpha: 1) : UIColor.black
                (text as NSString).draw(in: CGRect(x: 42, y: at, width: 511, height: size * 1.5),
                    withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: accent ? .bold : .regular), .foregroundColor: color, .paragraphStyle: paragraph])
            }
            line("TRAJECTOIRE", 40, 14, accent: true)
            line(statement.periodLabel, 69, 27, accent: true)
            line(title, 116, 16)
            line(statement.coverage, 145, 12)
            for (i, pair) in statement.rows(in: units).enumerated() {
                let y = CGFloat(190 + 33 * i)
                line(pair.0, y, 13)
                line(pair.1, y, 13, right: true, accent: true)
            }
            if statement.daysInPeriod > 31 { line(String(localized: "Last month included") + " · " + statement.billedThrough.formatted(.dateTime.month(.wide).year()), 712, 11) }
            if needsSetup { line(String(localized: "Prices needed"), 735, 12) }
            if let date = statement.asOf { line(String(localized: "As of \(date.full)"), 762, 12) }
            line(String(localized: "Totals use available data. Partial months can skew the comparison."), 788, 10)
        }
    }
}
