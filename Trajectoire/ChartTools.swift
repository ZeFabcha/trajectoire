// SPDX-License-Identifier: MPL-2.0

import SwiftUI

private struct MetricMenu: View {
    let title: String
    @Binding var selection: Indicator
    var body: some View {
        LabeledContent(title) {
            Picker(title, selection: $selection) {
                ForEach(Indicator.allCases, id: \.self) { item in
                    Text(item.displayName).tag(item)
                }
            }.labelsHidden().pickerStyle(.menu)
        }
    }
}

struct ComparisonPeriods {
    var beginA, endA, beginB, endB: Date

    init(days: [Day]) {
        let length = max(1, days.count / 2)
        beginA = days[0].id
        endA = days[length - 1].id
        beginB = days[days.count - length].id
        endB = days[days.count - 1].id
    }
}

struct CompareView: View {
    @Environment(\.distanceUnits) private var units
    let report: Report
    let dates: DateSelection
    @Binding var metric: Indicator
    @Binding var periods: ComparisonPeriods

    var body: some View {
        let a = report.period(periods.beginA, periods.endA)
        let b = report.period(periods.beginB, periods.endB)
        Card {
            Heading(text: String(localized: "Summary"), symbol: "chart.bar.fill", tint: .sky)
            PeriodSummary(selection: dates, report: report)
            Divider()
            periodRow("A", .aqua, $periods.beginA, $periods.endA)
            periodRow("B", .apricot, $periods.beginB, $periods.endB)
            MetricMenu(title: String(localized: "Metric"), selection: $metric)
            Divider()
            Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 12) {
                row(String(localized: "Period"), "A", "B")
                row(String(localized: "Days with data"), "\(a.observed)/\(a.days.count)", "\(b.observed)/\(b.days.count)")
                row(String(localized: "Distance") + " · " + units.rawValue, units.distance(a.km).fmt(), units.distance(b.km).fmt())
                row(String(localized: "Distance analysed"), units.label(a.usableKM), units.label(b.usableKM))
                row(units.consumption, a.consumption.map { units.rate($0).fmt(1) } ?? "—", b.consumption.map { units.rate($0).fmt(1) } ?? "—")
                row(String(localized: "Driving · kWh"), a.net.fmt(1), b.net.fmt(1))
                row(String(localized: "Recovered · kWh"), a.regen.fmt(1), b.regen.fmt(1))
                row(String(localized: "Charged · kWh"), a.charged.fmt(1), b.charged.fmt(1))
            }.font(.subheadline.monospacedDigit())
            if let first = a.consumption, let second = b.consumption, first > 0 {
                let change = (second - first) * 100 / first
                Detail(name: String(localized: "Change in consumption"), value: change.pct(1, sign: true))
            }
            if periods.endA >= periods.beginB && periods.beginA <= periods.endB {
                Note(text: String(localized: "The two periods overlap."))
            }
        }
        ComparisonPlot(metric: metric, a: a, b: b)
    }

    private func row(_ title: String, _ a: String, _ b: String) -> some View {
        GridRow {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Text(a).foregroundStyle(Color.aqua)
            Text(b).foregroundStyle(Color.apricot)
        }
    }

    private func periodRow(_ name: String, _ color: Color, _ begin: Binding<Date>, _ end: Binding<Date>) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.headline).foregroundStyle(color)
            Spacer()
            DatePicker(String(localized: "Start \(name)"), selection: begin, in: report.days[0].id...end.wrappedValue, displayedComponents: .date)
            Text("–")
            DatePicker(String(localized: "End \(name)"), selection: end, in: begin.wrappedValue...report.days.last!.id, displayedComponents: .date)
        }.labelsHidden().font(.caption).tint(color)
    }
}

struct ComparisonPlot: View {
    let metric: Indicator
    let a: Period
    let b: Period
    var showDates = false

    var body: some View {
        PlotCard(Plot(title: metric.displayName, unit: metric.unit, style: .line, axis: .relative,
                      series: [line(String(localized: "Period A"), a), line(String(localized: "Period B"), b)],
                      note: String(localized: "D1 is the first day of each period. Days without readings are left blank.")),
                 star: ChartStar(.comparison(metric), title: metric.displayName))
    }

    private func line(_ name: String, _ period: Period) -> Series {
        var label = name
        if showDates, let first = period.days.first, let last = period.days.last {
            label += " · " + first.id.short + " – " + last.id.short
        }
        return Series(label, period.days.enumerated().compactMap { i, day in
            metric.value(day).map { Reading(x: Double(i), y: $0) }
        })
    }
}

extension Recipe {
    func chart(_ days: [Day]) -> Plot {
        if !correlation { return .daily(name, [y], days, style) }
        let points = days.compactMap { day -> Reading? in
            guard let a = x.value(day), let b = y.value(day) else { return nil }
            return Reading(x: a, y: b, detail: day.id.full)
        }
        return Plot(title: name, unit: y.unit, style: .dot, axis: .number(x.unit),
                    series: [Series(y.displayName, points)], note: String(localized: "Horizontal axis · \(x.displayName). One point per day with both readings available."))
    }
}

struct Composer: View {
    let days: [Day]
    @EnvironmentObject private var archive: Store
    @State private var recipe = Recipe()
    @Environment(\.charts) private var charts

    private func save(favorite: Bool) {
        var copy = recipe
        copy.id = UUID()
        if archive.editCharts({ charts in
            charts.recipes.insert(copy, at: 0)
            if favorite { charts.toggle(.custom(copy.id)) }
        }) { recipe = copy }
    }

    var body: some View {
        let plot = recipe.chart(days)
        Card {
            TextField("Chart name (optional)", text: $recipe.title).textFieldStyle(.roundedBorder)
            Picker("Horizontal axis", selection: $recipe.correlation) {
                Text("By day").tag(false)
                Text("Compare two metrics").tag(true)
            }.adaptivePicker()
            if recipe.correlation { MetricMenu(title: String(localized: "X-axis"), selection: $recipe.x) }
            MetricMenu(title: recipe.correlation ? String(localized: "Y-axis") : String(localized: "Metric"), selection: $recipe.y)
            if !recipe.correlation {
                Picker("Style", selection: $recipe.style) {
                    ForEach(PlotStyle.allCases, id: \.self) { style in Text(style.displayName).tag(style) }
                }.adaptivePicker()
            }
            Button {
                save(favorite: false)
            } label: {
                Label("Save this chart", systemImage: "bookmark")
            }.disabled(plot.series.allSatisfy { $0.points.isEmpty })
        }
        if charts.recipes.contains(recipe) {
            PlotCard(plot, star: ChartStar(.custom(recipe.id), title: recipe.name))
        } else {
            // Starring a draft saves a copy without modifying its source.
            PlotCard(plot, star: ChartStar(.custom(recipe.id), title: recipe.name) { save(favorite: true) })
        }
        if !charts.recipes.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Heading(text: String(localized: "My charts"), symbol: "bookmark.fill")
                ForEach(charts.recipes) { item in
                    HStack {
                        Button { recipe = item } label: {
                            Text(item.name).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ChartStar(.custom(item.id), title: item.name)
                        Button(role: .destructive) {
                            if archive.editCharts({ $0.delete(item.id) }), recipe.id == item.id {
                                recipe = Recipe()
                            }
                        } label: {
                            Image(systemName: "trash").padding(8)
                        }.accessibilityLabel(String(localized: "Delete \(item.name)"))
                    }.padding(12).background(Color.panel, in: .rect(cornerRadius: 16))
                }
                Note(text: String(localized: "Select a chart to recalculate it for the selected period."))
            }
        }
    }
}
