// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import Charts

struct Reading {
    let x: Double
    let y: Double
    var detail: String = ""
}

struct Series {
    var name: String
    var points: [Reading]
    var dashed: Bool
    init(_ name: String, _ points: [Reading], dashed: Bool = false) {
        self.dashed = dashed
        self.name = name
        self.points = points
    }
}

enum Horizontal {
    case contract(Date), days([Day]), labels([String]), elapsed(Int), number(String), relative
    func label(_ x: Double, detail: Bool = false) -> String {
        let i = Int(x.rounded())
        switch self {
        case .contract(let start):
            guard let date = Calendar.current.date(byAdding: .day, value: i, to: start) else { return "" }
            return detail ? date.full : date.formatted(.dateTime.month(.abbreviated).year(.twoDigits))
        case .days(let days):
            guard days.indices.contains(i) else { return "" }
            return detail ? days[i].id.full : days[i].id.short
        case .labels(let labels): return labels.indices.contains(i) ? labels[i] : ""
        case .elapsed(let start):
            let date = (start + i).date
            return detail ? date.formatted(.dateTime.hour().minute().second()) : date.time
        case .number(let unit): return x.fmt(x.rounded() == x ? 0 : (unit == "g" || unit == "bar" ? 2 : 1)) + (unit.isEmpty ? "" : " " + unit)
        case .relative: return String(localized: "D\(i + 1)")
        }
    }

    func ticks(from minX: Double, to maxX: Double) -> [Double] {
        switch self {
        case .labels(let items) where items.count <= 8: return items.indices.map(Double.init)
        case .contract: return [minX, (maxX / 2).rounded(), maxX].reduce(into: []) {
            if $0.last != $1 { $0.append($1) }
        }
        case .number:
            if minX == maxX { return [minX] }
            // Round steps (1, 2 or 5 × 10ⁿ) give labels such as 60, 70, 80 %.
            let raw = (maxX - minX) / 3
            let magnitude = pow(10, floor(log10(raw)))
            let step = [1.0, 2, 5, 10].map { $0 * magnitude }.first { $0 >= raw } ?? raw
            let ticks = stride(from: (minX / step).rounded(.up) * step, through: maxX + step * 1e-9, by: step)
                .map { ($0 / step).rounded() * step }
            return ticks.count >= 2 ? ticks : [minX, maxX]
        case .elapsed:
            if minX == maxX { return [minX] }
            return (0...3).map { minX + Double($0) * (maxX - minX) / 3 }
        default:
            // Four evenly spaced whole positions, always including the last one.
            let low = Int(minX), high = Int(maxX)
            return (0...3).map { Double(low + Int((Double($0 * (high - low)) / 3).rounded())) }
                .reduce(into: []) { if $0.last != $1 { $0.append($1) } }
        }
    }
}

struct Plot {
    var title: String
    var unit: String
    var style: PlotStyle
    var axis: Horizontal
    var series: [Series]
    var note: String = ""
    var precision: Int {
        if unit == "bar" || unit == "kWh" || unit == "g" { return 2 }
        return unit.isEmpty || unit == String(localized: "rpm") ? 0 : 1
    }

    static func daily(_ title: String, _ metrics: [Indicator], _ days: [Day],
                      _ style: PlotStyle = .line, _ note: String = "") -> Plot {
        let lines = metrics.map { metric in
            Series(metric.displayName, days.indices.compactMap { i in
                metric.value(days[i]).map { Reading(x: Double(i), y: $0) }
            })
        }
        return Plot(title: title, unit: metrics.first?.unit ?? "", style: style,
                    axis: .days(days), series: lines, note: note)
    }
}

private struct MarkValue: Identifiable {
    let id: Int
    let line: Int
    let value: Reading
    let group: String
}

struct PlotCard: View {
    @Environment(\.distanceUnits) private var units
    private let source: Plot
    private let star: ChartStar?

    init(_ plot: Plot, star: ChartStar? = nil) {
        source = plot
        self.star = star
    }

    var body: some View {
        PlotContent(source.converted(to: units), star: star)
    }
}

private extension Plot {
    func converted(to units: DistanceUnits) -> Plot {
        guard units == .miles else { return self }
        let y = units.axis(unit)
        var xFactor = 1.0
        var result = self
        if case .number(let xUnit) = axis {
            let x = units.axis(xUnit)
            result.axis = .number(x.label)
            xFactor = x.factor
        }
        guard xFactor != 1 || y.factor != 1 else { return self }
        result.unit = y.label
        result.series = series.map { line in
            let points = line.points.map { Reading(x: $0.x * xFactor, y: $0.y * y.factor, detail: $0.detail) }
            return Series(line.name, points, dashed: line.dashed)
        }
        return result
    }
}

private struct PlotContent: View {
    let plot: Plot
    private let marks: [MarkValue]
    private let ticks: [Double]
    private let domain: ClosedRange<Double>
    private let vertical: ClosedRange<Double>
    private let names: [String]
    private let colors: [Color] = [.aqua, .apricot, .sky, .pink, .purple, .brown, .indigo, .gray]
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @Environment(\.dynamicTypeSize) private var type

    private func stroke(for series: Int) -> StrokeStyle {
        let patterns: [[CGFloat]] = [[], [7, 4], [2, 3], [8, 3, 2, 3], [10, 3], [3, 6], [9, 3, 4, 3], [5, 2]]
        return StrokeStyle(lineWidth: 2, lineJoin: .round,
                           dash: plot.series[series].dashed ? [3, 4] : differentiate ? patterns[series % patterns.count] : [])
    }
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selected: Double?

    let star: ChartStar?

    init(_ plot: Plot, star: ChartStar?) {
        self.star = star
        self.plot = plot
        var data: [MarkValue] = []
        for (index, series) in plot.series.enumerated() {
            var segment = 0
            var previous: Double?
            for point in series.points {
                if case .days = plot.axis, let previous, point.x - previous > 1 { segment += 1 }
                if case .relative = plot.axis, let previous, point.x - previous > 1 { segment += 1 }
                if case .elapsed = plot.axis, let previous, point.x - previous > 60 { segment += 1 }
                data.append(MarkValue(id: data.count, line: index, value: point, group: "\(index)-\(segment)"))
                previous = point.x
            }
        }
        marks = data
        names = plot.series.map(\.name)
        var x0 = data.map(\.value.x).min() ?? 0
        var x1 = data.map(\.value.x).max() ?? 1
        if case .labels(let names) = plot.axis { x0 = 0; x1 = Double(max(0, names.count - 1)) }
        if case .relative = plot.axis { x0 = 0 }
        if case .days(let days) = plot.axis { x0 = 0; x1 = Double(max(0, days.count - 1)) }
        let dx = plot.style == .bar || x0 == x1 ? 0.55 : (x1 - x0) * 0.03
        domain = (x0 - dx)...(x1 + dx)
        ticks = plot.axis.ticks(from: x0, to: x1)
        let low = data.map(\.value.y).min() ?? 0
        let high = data.map(\.value.y).max() ?? 1
        let margin = max((high - low) * 0.12, abs(high) * 0.01, 0.01)
        let bottom = plot.style == .bar ? min(0, low) : low - margin
        vertical = bottom...(plot.style == .bar ? max(0, high) + margin : high + margin)
    }

    private var focus: Reading? {
        guard let selected else { return nil }
        return marks.min { abs($0.value.x - selected) < abs($1.value.x - selected) }?.value
    }

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(plot.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(plot.unit).font(.caption.bold()).foregroundStyle(Color.muted)
                star
            }
            if marks.isEmpty {
                Label("No usable readings", systemImage: "chart.xyaxis.line").foregroundStyle(Color.muted).font(.subheadline)
            } else {
                graph
                if let focused = focus {
                    Text(plot.axis.label(focused.x, detail: true) + (focused.detail.isEmpty ? "" : " · " + focused.detail))
                        .font(.caption.bold()).foregroundStyle(Color.aqua)
                }
                if names.count > 1 || selected != nil {
                    let x = focus?.x
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 240 : 135), alignment: .leading)], alignment: .leading, spacing: 8) {
                        ForEach(names.indices, id: \.self) { index in
                            HStack(spacing: 6) {
                                if (differentiate || plot.series[index].dashed) && plot.style == .line {
                                    Path { path in
                                        path.move(to: CGPoint(x: 0, y: 4))
                                        path.addLine(to: CGPoint(x: 32, y: 4))
                                    }.stroke(colors[index % colors.count], style: stroke(for: index))
                                        .frame(width: 32, height: 8).accessibilityHidden(true)
                                } else {
                                    Circle().fill(colors[index % colors.count]).frame(width: 8, height: 8)
                                }
                                Text(names[index])
                                if let x {
                                    let value = plot.series[index].points.first { $0.x == x }
                                    Text(value?.y.fmt(plot.precision) ?? "—").fontWeight(.bold)
                                }
                            }.font(.caption)
                        }
                    }
                }
                if !plot.note.isEmpty { Note(text: plot.note) }
            }
        }
    }

    private func anchor(_ x: Double) -> UnitPoint {
        if case .labels(let labels) = plot.axis, labels.count <= 8 { return .top }
        if x == ticks.first { return .topLeading }
        return x == ticks.last ? .topTrailing : .top
    }

    private var graph: some View {
        Chart {
            ForEach(marks) { mark in
                let color = colors[mark.line % colors.count]
                let x = mark.value.x
                let y = mark.value.y
                switch plot.style {
                case .bar:
                    let width = 0.80 / Double(names.count)
                    let left = x - 0.40 + Double(mark.line) * width
                    RectangleMark(xStart: .value(String(localized: "Start"), left), xEnd: .value(String(localized: "End"), left + width * 0.92),
                                  yStart: .value("Baseline", 0.0), yEnd: .value(names[mark.line], y))
                        .foregroundStyle(color.gradient).cornerRadius(names.count == 1 ? 2 : 1)
                        .accessibilityLabel(plot.axis.label(x, detail: true) + " " + names[mark.line])
                        .accessibilityValue(y.fmt(plot.precision) + " " + plot.unit)
                case .line:
                    LineMark(x: .value(String(localized: "Axis"), x), y: .value(names[mark.line], y), series: .value(String(localized: "Series"), mark.group))
                        .foregroundStyle(color).lineStyle(stroke(for: mark.line))
                        .accessibilityLabel(plot.axis.label(x, detail: true) + " " + names[mark.line])
                        .accessibilityValue(y.fmt(plot.precision) + " " + plot.unit)
                    if marks.count < 180 || plot.series[mark.line].points.count == 1 {
                        PointMark(x: .value(String(localized: "Axis"), x), y: .value(names[mark.line], y))
                            .foregroundStyle(color).symbolSize(14)
                    }
                case .dot:
                    PointMark(x: .value(String(localized: "Axis"), x), y: .value(names[mark.line], y))
                        .foregroundStyle(color.opacity(0.82)).symbolSize(36)
                        .accessibilityLabel(plot.axis.label(x, detail: true) + " " + names[mark.line])
                        .accessibilityValue(y.fmt(plot.precision) + " " + plot.unit)
                }
            }
            if let focused = focus {
                RuleMark(x: .value(String(localized: "Selection"), focused.x)).foregroundStyle(.primary.opacity(0.7))
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: vertical)
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                if let x = value.as(Double.self) {
                    AxisValueLabel(anchor: anchor(x)) {
                        Text(plot.axis.label(x)).font(.caption2)
                    }
                }
            }
        }
        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) }
        .chartXSelection(value: $selected)
        .frame(height: sizeClass == .regular ? 285 : 172)
    }
}
