// SPDX-License-Identifier: MPL-2.0

import SwiftUI

extension EnvironmentValues {
    @Entry var charts = ChartCollection()
}

extension Store {
    @discardableResult
    func editCharts(_ edit: (inout ChartCollection) -> Void) -> Bool {
        do {
            var charts = try ChartCollection.read(favorites)
            edit(&charts)
            let data = try JSONEncoder().encode(charts)
            guard data.count <= 4 << 20 else { throw HistoryError.space }
            favorites = data
            return favorites == data
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}

struct ChartStar: View {
    @EnvironmentObject private var store: Store
    @Environment(\.charts) private var charts
    let chart: FavoriteChart
    let title: String
    let onAdd: (() -> Void)?

    init(_ chart: FavoriteChart, title: String, onAdd: (() -> Void)? = nil) {
        self.chart = chart
        self.title = title
        self.onAdd = onAdd
    }

    var body: some View {
        let selected = onAdd == nil && charts.order.contains(chart)
        Button {
            if let onAdd { onAdd() }
            else { store.editCharts { $0.toggle(chart) } }
        } label: {
            Image(systemName: selected ? "star.fill" : "star")
                .font(.body.weight(.medium))
                .foregroundStyle(selected ? Color.gold : Color.muted)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -10).padding(.trailing, -8)
        .accessibilityLabel(selected ? Text("Remove \(title) from favourites") : Text("Add \(title) to favourites"))
    }
}

struct FavoriteCharts: View {
    @Environment(\.charts) private var charts
    let report: Report
    let distribution: Distribution
    let periods: ComparisonPeriods

    var body: some View {
        if charts.order.isEmpty {
            ContentUnavailableView("No favourite charts yet", systemImage: "star",
                                   description: Text("Tap the star on a chart to find it here."))
        } else {
            ForEach(charts.order, id: \.self) { item in
                switch item {
                case .standard(let chart):
                    StandardPlot(chart: chart, report: report, distribution: distribution)
                case .charging(let chart):
                    ChargingPlot(chart: chart, visible: report.charges.reversed(), consumption: report.consumption)
                case .comparison(let metric):
                    ComparisonPlot(metric: metric, a: report.period(periods.beginA, periods.endA),
                                   b: report.period(periods.beginB, periods.endB), showDates: true)
                case .custom(let id):
                    if let recipe = charts.recipes.first(where: { $0.id == id }) {
                        PlotCard(recipe.chart(report.days), star: ChartStar(item, title: recipe.name))
                    }
                }
            }
        }
    }
}

struct FavoriteEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var charts: ChartCollection

    private func title(_ chart: FavoriteChart) -> String {
        switch chart {
        case .standard(let item): item.displayName
        case .charging(let item): item.displayName
        case .comparison(let metric): String(localized: "Compare · \(metric.displayName)")
        case .custom(let id): charts.recipes.first { $0.id == id }?.name ?? "—"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(charts.order, id: \.self) { chart in
                        Text(title(chart))
                    }.onMove { from, to in charts.order.move(fromOffsets: from, toOffset: to) }
                } footer: {
                    Text("Drag the handles to reorder your charts.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder favourites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SaveToolbar(disabled: false, cancel: { dismiss() }) {
                    if store.editCharts({ $0.order = charts.order }) { dismiss() }
                }
            }
        }
    }
}
