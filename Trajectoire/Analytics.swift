// SPDX-License-Identifier: MPL-2.0

import SwiftUI

enum SectionKind: String, LocalizedLabel, CaseIterable {
    case energy = "Energy", drive = "Driving", battery = "Battery", charge = "Charging"
    case tyres = "Tyres", parked = "Parking", activity = "Activity"

    var icon: String {
        switch self {
        case .energy: "bolt.fill"
        case .drive: "steeringwheel"
        case .battery: "battery.75percent"
        case .charge: "powerplug.fill"
        case .tyres: "tirepressure"
        case .parked: "parkingsign.circle.fill"
        case .activity: "calendar"
        }
    }
}

struct Analytics: View {
    @Environment(\.distanceUnits) private var units
    @EnvironmentObject private var store: Store
    @State private var editingFavorites = false
    private enum ContentID: Hashable {
        case charts(ClosedRange<Int>)
        case comparison(ClosedRange<Int>)
    }

    let report: Report
    var reimport: () -> Void
    @State private var current = SectionKind.energy
    private enum Tool { case charts, favorites, compare, create }
    @State private var tool = Tool.charts
    @State private var dates: DateSelection
    @State private var comparisonMetric = Indicator.consumption
    @State private var comparisonPeriods: [ClosedRange<Int>: ComparisonPeriods] = [:]

    init(report: Report, reimport: @escaping () -> Void) {
        self.report = report
        self.reimport = reimport
        _dates = State(initialValue: DateSelection(report))
    }

    var body: some View {
        let charts = (try? ChartCollection.read(store.favorites)) ?? ChartCollection()
        Group {
            if report.distribution != nil {
                List {
                    PeriodFilter(selection: $dates)
                    Section {
                        Picker("Tools", selection: $tool) {
                            Text("Charts").tag(Tool.charts)
                            Text("Favourites").tag(Tool.favorites)
                            Text("Compare").tag(Tool.compare)
                            Text("Create").tag(Tool.create)
                        }
                        .adaptivePicker()
                        .padding(.top, 12) // Keep the segmented control clear of the section’s rounded corners.
                        if let filtered = report.filtered(dates.range()), let distribution = filtered.distribution {
                            let interval = filtered.start...filtered.end
                            switch tool {
                            case .compare:
                                // Keep each set of dates within the bounds of its own filter.
                                CompareView(report: filtered, dates: dates, metric: $comparisonMetric, periods: Binding(
                                    get: { comparisonPeriods[interval] ?? ComparisonPeriods(days: filtered.days) },
                                    set: { comparisonPeriods[interval] = $0 }
                                )).id(ContentID.comparison(interval))
                            case .create: Composer(days: filtered.days)
                            case .favorites:
                                FavoriteCharts(report: filtered, distribution: distribution,
                                               periods: comparisonPeriods[interval] ?? ComparisonPeriods(days: filtered.days))
                                    .id(ContentID.charts(interval))
                            case .charts:
                                Card {
                                    HStack {
                                        Heading(text: String(localized: "Summary"), symbol: "chart.bar.fill", tint: .sky)
                                        Spacer()
                                        Label("Drag to explore", systemImage: "hand.draw")
                                            .font(.caption).foregroundStyle(Color.muted)
                                    }
                                    PeriodSummary(selection: dates, report: report)
                                    MetricRow {
                                        if current == .charge {
                                            Stat(title: String(localized: "Charges"), value: filtered.charges.count.formatted())
                                            Stat(title: String(localized: "Energy charged"), value: filtered.charged.fmt(1), unit: "kWh")
                                        } else {
                                            Stat(title: String(localized: "Distance"), value: units.distance(filtered.distance).fmt(), unit: units.rawValue)
                                            Stat(title: String(localized: "Trips"), value: filtered.trips.count.formatted())
                                        }
                                    }
                                }
                                OverviewCharts(report: filtered, distribution: distribution, category: current)
                                    .id(ContentID.charts(interval))
                            }
                        } else {
                            ContentUnavailableView("No readings in this period", systemImage: "calendar")
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 18, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .buttonStyle(.borderless)
                }
                .listStyle(.insetGrouped).listSectionSpacing(24)
                .id(current).tint(.aqua)
            } else {
                ContentUnavailableView {
                    Label("Updated analytics", systemImage: "chart.xyaxis.line")
                } description: {
                    Text("This report was created in an earlier version. Import the ZIP again to generate the new charts. Your settings will be kept.")
                } actions: {
                    Button("Choose ZIP", action: reimport).buttonStyle(.borderedProminent)
                }
            }
        }.background(Color.ink.ignoresSafeArea())
            .environment(\.charts, charts)
            .sheet(isPresented: $editingFavorites) { FavoriteEditor(charts: charts) }
            .navigationTitle("Analytics").navigationBarTitleDisplayMode(.large)
            .toolbar {
                if tool == .favorites, charts.order.count > 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { editingFavorites = true } label: {
                            Label("Reorder favourites", systemImage: "arrow.up.arrow.down")
                        }
                    }
                }
                if tool == .charts, report.distribution != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Category", selection: $current) {
                                ForEach(SectionKind.allCases, id: \.self) { item in
                                    Label(item.displayName, systemImage: item.icon).tag(item)
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: current.icon)
                                Text(current.displayName).lineLimit(1)
                                Image(systemName: "chevron.down").font(.caption.bold())
                            }
                        }.accessibilityLabel("Category").accessibilityValue(current.displayName)
                    }
                }
            }
    }
}

struct OverviewCharts: View {
    let report: Report
    let distribution: Distribution
    let category: SectionKind

    @ViewBuilder var body: some View {
        switch category {
        case .energy:
            charts([.consumption, .spent, .share, .power, .temperature, .balance])
        case .drive:
            charts([.speeds, .speedRate])
            SpeedCostCard(distribution: distribution, charges: report.charges)
            charts([.speed, .accelerator, .brake, .driving])
            Note(text: String(localized: "Open a trip to explore steering, acceleration, pedal inputs, motor torque and motor speed."))
        case .battery:
            charts([.temperatures, .spread, .projected, .range, .voltage, .current, .soc])
        case .tyres:
            charts([.pressure, .gap, .front, .rear])
        case .parked:
            let seconds = report.days.reduce(0) { $0 + ($1.stats?.parked ?? 0) }
            let energy = report.days.reduce(0) { $0 + ($1.stats?.parkedEnergy ?? 0) }
            Card(highlight: true) {
                Heading(text: String(localized: "When not charging"), symbol: "parkingsign.circle.fill")
                MetricRow {
                    Stat(title: String(localized: "Net energy"), value: seconds > 0 ? energy.fmt(2) + " kWh" : "—", color: .aqua)
                    Stat(title: String(localized: "Time recorded"), value: seconds > 0 ? seconds.duration : "—")
                }
                Note(text: String(localized: "Only readings in P taken at most 5 seconds apart are included. Standby periods without readings are excluded."))
            }
            charts([.parked, .watts, .parkedTime])
        case .activity:
            charts([.hours, .trips, .distance, .sessions, .missing, .readings])
        case .charge:
            ChargeCharts(charges: report.charges, consumption: report.consumption)
        }
    }

    private func charts(_ items: [StandardChart]) -> some View {
        ForEach(items, id: \.self) { chart in
            StandardPlot(chart: chart, report: report, distribution: distribution)
        }
    }
}

struct StandardPlot: View {
    @Environment(\.distanceUnits) private var units
    let chart: StandardChart
    let report: Report
    let distribution: Distribution

    var body: some View {
        PlotCard(plot, star: ChartStar(.standard(chart), title: chart.displayName))
    }

    private var plot: Plot {
        let days = report.days
        let title = chart.displayName
        switch chart {
        case .consumption:
            return .daily(title, [.consumption], days, .bar, String(localized: "Weighted average of \(report.consumption.map(units.consumptionLabel) ?? "—") over \(units.label(Period(days: days).usableKM)). Days with incomplete data are excluded."))
        case .spent:
            return .daily(title, [.spent, .regen], days, .bar)
        case .share:
            return .daily(title, [.share], days, .bar, String(localized: "Recovered energy divided by energy used before regeneration."))
        case .power:
            return .daily(title, [.traction, .recovery], days, .dot)
        case .temperature:
            return temperaturePlot
        case .balance:
            return .daily(title, [.net, .charge], days, .bar)
        case .speeds, .speedRate:
            return speedPlot
        case .speed:
            return .daily(title, [.meanSpeed, .peak], days, .dot)
        case .accelerator:
            return bars(title, ["0", "1–20", "21–40", "41–60", "61–80", "81+"],
                        distribution.pedal.map { Double($0) / 60 }, "min", String(localized: "Driving time by accelerator pedal position, as a percentage of full travel."))
        case .brake:
            return .daily(title, [.braking], days, .bar, String(localized: "The brake pedal was pressed for \(distribution.brakes.duration) out of \(distribution.brakeCoverage.duration) of recorded driving time."))
        case .driving:
            return .daily(title, [.driving, .stopped], days, .bar, String(localized: "Driving time includes stops with a gear engaged."))
        case .temperatures:
            return .daily(title, [.low, .high], days, .line, String(localized: "Daily minimum and maximum temperatures, including while parked and charging."))
        case .spread:
            return .daily(title, [.spread], days, .bar, String(localized: "Largest temperature difference between cells measured at the same time each day."))
        case .projected:
            return .daily(title, [.projected, .indicated], days, .dot, String(localized: "Daily trip distance extrapolated to full charge when the total battery drop reaches 5 percentage points. The last displayed range is also scaled to \(100.pct()). Rounding can affect the estimates."))
        case .range:
            return .daily(title, [.range], days)
        case .voltage:
            return .daily(title, [.minVolt, .maxVolt], days)
        case .current:
            return .daily(title, [.minAmp, .maxAmp], days, .line, String(localized: "Negative current indicates charging or regenerative braking."))
        case .soc:
            return .daily(title, [.soc], days)
        case .pressure:
            return .daily(title, [.fl, .fr, .rl, .rr], days, .line, String(localized: "Daily median of valid readings for each wheel."))
        case .gap:
            return .daily(title, [.tyreGap], days, .bar, String(localized: "Difference between the highest and lowest median tyre pressures."))
        case .front:
            return .daily(title, [.fl, .fr], days)
        case .rear:
            return .daily(title, [.rl, .rr], days)
        case .parked:
            return .daily(title, [.parked], days, .bar)
        case .watts:
            return .daily(title, [.watts], days, .bar)
        case .parkedTime:
            return .daily(title, [.parkedTime], days, .bar)
        case .hours:
            return bars(title, (0..<24).map { String(localized: "\($0):00") }, distribution.hours.map { Double($0) / 60 }, "min", String(localized: "Total time by local hour for the period."))
        case .trips:
            return .daily(title, [.trips], days, .bar)
        case .distance:
            return .daily(title, [.distance], days, .bar)
        case .sessions:
            return .daily(title, [.sessions], days, .bar)
        case .missing:
            return .daily(title, [.missing], days, .bar, String(localized: "Odometer increases of more than \(units.threshold(1)) during gaps longer than 5 seconds. These distances still count towards your lease."))
        case .readings:
            return .daily(title, [.readings], days, .bar, String(localized: "Unique timestamps after duplicate removal. Days without data are left blank."))
        }
    }

    private var temperaturePlot: Plot {
        let values = report.trips.compactMap { trip -> Reading? in
            let temps = (trip.trace ?? []).compactMap { $0[.hot] }
            guard trip.km >= 5, !temps.isEmpty, trip.km * 3600 <= trip.peak * Double(trip.seconds) else { return nil }
            return Reading(x: temps.reduce(0,+) / Double(temps.count), y: trip.energy * 100 / trip.km,
                           detail: String(localized: "\(trip.id.date.short) at \(trip.id.date.time)"))
        }
        return Plot(title: chart.displayName, unit: "kWh/100 km", style: .dot,
                    axis: .number("°C"), series: [Series(String(localized: "Consumption"), values)],
                    note: String(localized: "One point per trip of at least \(units.threshold(5)). The horizontal axis shows the average temperature of the warmest battery cell. Outside air temperature is excluded."))
    }

    private var speedPlot: Plot {
        let limits = (1...6).map { units.distance(Double($0 * 20)).fmt(units == .miles ? 1 : 0) }
        let labels = ["0"] + limits.map { "≤" + $0 } + [">" + limits[5]]
        if chart == .speeds {
            return bars(chart.displayName, labels, distribution.speeds.map { Double($0.seconds) / 60 }, "min", String(localized: "Speed bands in \(units.speed) labelled by upper limit. The first bar shows time stopped."))
        }
        let points = distribution.speeds.indices.dropFirst().compactMap { i -> Reading? in
            let band = distribution.speeds[i]
            guard let value = band.consumption else { return nil }
            return Reading(x: Double(i-1), y: value, detail: units.label(band.distance, digits: 1))
        }
        return Plot(title: chart.displayName, unit: "kWh/100 km", style: .bar,
                    axis: .labels(Array(labels.dropFirst())), series: [Series(String(localized: "Consumption"), points)],
                    note: String(localized: "Speed bands with at least \(units.threshold(1)) recorded. Distance is calculated from speed over the time between readings."))
    }

    private func bars(_ title: String, _ labels: [String], _ values: [Double], _ unit: String, _ note: String) -> Plot {
        let points = values.indices.map { Reading(x: Double($0), y: values[$0]) }
        return Plot(title: title, unit: unit, style: .bar, axis: .labels(labels),
                    series: [Series(title, points)], note: note)
    }
}

// Compare two cruising speeds using the driver's own consumption near each one.
struct SpeedCostCard: View {
    @Environment(\.distanceUnits) private var units
    @EnvironmentObject var store: Store
    let distribution: Distribution
    let charges: [Session]
    @AppStorage("speedCompareSlow") private var slow = 100
    @AppStorage("speedCompareFast") private var fast = 120

    private func speed(_ kmh: Int) -> String {
        units.distance(Double(kmh)).fmt() + " " + units.speed
    }

    // Average price per kWh charged in the period, or the general rate.
    private var pricePerKWh: Double? {
        let kWh = charges.reduce(0) { $0 + $1.energy }
        if kWh > 0, let total = store.book.total(charges, rates: store.rates) { return total / kWh }
        let rates = store.rates
        return rates.isExample || rates.electricity == 0 ? nil : rates.electricity
    }

    var body: some View {
        Card {
            Heading(text: String(localized: "Cost of driving faster"), symbol: "gauge.with.dots.needle.67percent")
            Stepper(value: Binding(get: { slow }, set: { slow = $0; if fast <= $0 { fast = $0 + 10 } }), in: 30...180, step: 10) {
                Detail(name: String(localized: "Lower speed"), value: speed(slow))
            }
            Stepper(value: Binding(get: { fast }, set: { fast = $0; if slow >= $0 { slow = $0 - 10 } }), in: 40...190, step: 10) {
                Detail(name: String(localized: "Higher speed"), value: speed(fast))
            }
            Divider()
            if let result = distribution.compare(slow: Double(slow), fast: Double(fast)) {
                Detail(name: String(localized: "Consumption at \(speed(slow))"), value: units.consumptionLabel(result.slowRate))
                Detail(name: String(localized: "Consumption at \(speed(fast))"), value: units.consumptionLabel(result.fastRate))
                Detail(name: String(localized: "Distance driven at \(speed(fast))"), value: units.label(result.distance))
                let saved = result.energySaved
                let cost = pricePerKWh.map { " · ≈ " + (abs(saved) * $0).money(store.rates.currency) } ?? ""
                Detail(name: saved >= 0 ? String(localized: "Energy saved at \(speed(slow))") : String(localized: "Extra energy at \(speed(slow))"),
                       value: abs(saved).fmt(1) + " kWh" + cost, color: saved >= 0 ? .aqua : .apricot)
                Detail(name: String(localized: "Extra driving time"), value: Int(result.extraSeconds.rounded()).duration)
                Note(text: String(localized: "What the distance driven at the higher speed would have taken at the lower one. Each speed uses your average consumption within 5 km/h of it, so wind, slopes, heating and traffic are included. Costs use your average price per kWh charged in this period."))
            } else {
                Note(text: String(localized: "Not enough driving near \(speed(slow)) and \(speed(fast)) in this period. Each speed needs at least \(units.threshold(10)) with power readings."))
            }
        }
    }
}
