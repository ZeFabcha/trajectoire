// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import Charts

struct BatteryView: View {
    @Environment(\.distanceUnits) private var units
    let report: Report
    @EnvironmentObject var store: Store
    @State private var reference = ""

    // Navigation links build their destination eagerly. Keep the review out of
    // init so it runs only when this screen is actually displayed.
    var body: some View {
        let review = BatteryReview(report)
        return Screen(title: String(localized: "Battery and trends")) {
            Card(highlight: true) {
                Heading(text: String(localized: "Estimated usable capacity"), symbol: "battery.100percent")
                if let capacity = review.capacity {
                    BigNumber(value: capacity.fmt(1), unit: "kWh")
                    if let original = store.book.capacity {
                        Detail(name: String(localized: "Estimated relative capacity"), value: (capacity * 100 / original).pct(1))
                    }
                }
                Detail(name: String(localized: "Eligible trips"), value: review.estimates.count.formatted())
                Note(text: String(localized: "Median of 3 to 9 recent uninterrupted trips using at least 15 percentage points of charge. Temperature, terrain and rounding can affect the estimate. Manufacturer SoH is unavailable."))
                if !store.legacy {
                    AmountField(title: String(localized: "Usable capacity when new (kWh)"), text: $reference)
                    Button("Save") { store.book.capacity = reference.amount }
                        .disabled(!reference.isEmpty && !(1...500).contains(reference.amount ?? 0))
                }
            }
            if review.estimates.count >= 3 {
                Card {
                    Heading(text: String(localized: "Capacity per trip · kWh"), symbol: "chart.dots.scatter")
                    Chart(review.estimates) { point in
                        PointMark(x: .value(String(localized: "Date"), point.id.date), y: .value("kWh", point.value))
                            .foregroundStyle(Color.aqua)
                    }.frame(height: 155)
                }
            }
            Card {
                Heading(text: String(localized: "Battery use"), symbol: "bolt.fill")
                Detail(name: String(localized: "Observed charge cycles"), value: review.cycles.fmt(2))
                Detail(name: String(localized: "Peak below 50 kW"), value: review.slow.fmt(1) + " kWh")
                Detail(name: String(localized: "Peak of 50 kW or more"), value: review.fast.fmt(1) + " kWh")
                if review.observed > 0 {
                    Divider()
                    Detail(name: String(localized: "Time recorded"), value: review.observed.duration)
                    Detail(name: String(localized: "Below \(20.pct())"), value: review.low.duration)
                    Detail(name: String(localized: "Above \(80.pct())"), value: review.high.duration)
                }
                if review.parkedSeconds > 0 {
                    Detail(name: String(localized: "Net parked energy"), value: review.parked.fmt(2) + " kWh · " + review.parkedSeconds.duration)
                }
                Note(text: String(localized: "One cycle represents 100 percentage points of charge gained. Time intervals over five seconds without readings are excluded."))
            }
            Card {
                Heading(text: String(localized: "Range by season"), symbol: "leaf")
                ForEach(0..<4, id: \.self) { season in
                    let days = report.days.filter { (Calendar.current.component(.month, from: $0.id) % 12) / 3 == season }
                    let distance = days.reduce(0) { $0 + ($1.stats?.dischargeKM ?? 0) }
                    let drop = days.reduce(0) { $0 + ($1.stats?.discharge ?? 0) }
                    let labels = [String(localized: "Dec – Feb"), String(localized: "Mar – May"), String(localized: "Jun – Aug"), String(localized: "Sep – Nov")]
                    Detail(name: labels[season], value: drop >= 15 ? units.label(distance * 100 / drop) : "—")
                }
                Note(text: String(localized: "Projected full-charge range based on recorded trips with a combined drop of at least 15 percentage points."))
            }
            Card {
                Heading(text: String(localized: "Records and outliers"), symbol: "trophy")
                if let longest = report.trips.max(by: { $0.km < $1.km }) {
                    Detail(name: String(localized: "Longest trip"), value: units.label(longest.km) + " · " + longest.id.date.full)
                }
                if let peak = report.charges.max(by: { $0.peak < $1.peak }) {
                    Detail(name: String(localized: "Peak charging power"), value: peak.peak.fmt(1) + " kW · " + peak.id.date.full)
                }
                let unusual = report.anomalies
                Detail(name: String(localized: "Unusual days"), value: unusual.count.formatted())
                ForEach(unusual.reversed().prefix(10)) { day in
                    Detail(name: day.id.full, value: units.consumptionLabel(day.net * 100 / day.km), color: .apricot)
                }
                Note(text: String(localized: "Consumption more than \(30.pct()) above the median. Requires at least five reliable days of \(units.threshold(10)) or more."))
            }
        }
        .onAppear { reference = store.book.capacity.map { $0.formatted(.number.grouping(.never)) } ?? "" }
    }
}
