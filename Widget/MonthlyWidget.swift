// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import WidgetKit

private struct Entry: TimelineEntry {
    var date = Date()
    var snapshot: Snapshot?
    var awaitingImport = false
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(snapshot: Snapshot(date: Date(), km: 678, remaining: 46300, consumption: 18.2, dailyKM: [45, 0, 80, 30, nil, 70, 51]))
    }
    func read() -> Entry {
        guard let url = Snapshot.file, let data = try? Data(contentsOf: url) else { return Entry() }
        guard let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            return Entry(awaitingImport: true)
        }
        return Entry(snapshot: snapshot)
    }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : read())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [read()], policy: .never))
    }
}

private struct Summary: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        Group {
            if let item = entry.snapshot {
                if family == .systemMedium {
                    MediumSummary(item: item).privacySensitive()
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Image(systemName: "car.side.fill")
                            Text(item.date.formatted(.dateTime.day().month(.abbreviated))).font(.caption)
                        }.foregroundStyle(family == .accessoryRectangular ? Color.primary : Color.accentColor)
                            .widgetAccentable()
                        if family == .systemSmall { Spacer(minLength: 0) }
                        Text(item.units.label(item.km))
                            .font(family == .accessoryRectangular ? .headline : .title.bold()).lineLimit(1).minimumScaleFactor(0.7)
                        if family != .accessoryRectangular {
                            Text("Monthly distance").font(.caption)
                        }
                    }.privacySensitive()
                }
            } else if entry.awaitingImport {
                Label("Import data in Trajectoire", systemImage: "tray.and.arrow.down").font(.caption)
            } else {
                Label("Enable the widget in Settings", systemImage: "car.side.fill").font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Color(uiColor: .secondarySystemGroupedBackground) }
    }
}

private struct MediumSummary: View {
    let item: Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(item.date.formatted(.dateTime.day().month(.abbreviated)), systemImage: "car.side.fill")
                .font(.caption.bold()).foregroundStyle(Color.accentColor).widgetAccentable()
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.units.label(item.km)).font(.title2.bold())
                    Text("Monthly distance").font(.caption)
                    if let rate = item.consumption {
                        Text(item.units.consumptionLabel(rate)).font(.caption.bold())
                    }
                }
                Spacer(minLength: 0)
                if let km = item.dailyKM {
                    VStack(alignment: .trailing, spacing: 4) {
                        let peak = max(1, km.compactMap { $0 }.max() ?? 1)
                        HStack(alignment: .bottom, spacing: 5) {
                            ForEach(km.indices, id: \.self) { i in
                                Capsule().fill(km[i] == nil ? Color.secondary.opacity(0.3) : Color.accentColor)
                                    .frame(width: 8, height: max(3, 38 * (km[i] ?? 0) / peak))
                            }
                        }.accessibilityHidden(true)
                        Text("Last 7 days").font(.caption2)
                    }
                }
            }
            if let remaining = item.remaining {
                Divider()
                HStack {
                    Text("Lease balance")
                    Spacer()
                    Text(item.units.label(remaining)).bold()
                }.font(.caption)
            }
        }.lineLimit(1).minimumScaleFactor(0.7).monospacedDigit()
    }
}

@main
struct MonthlyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Trajectoire.Monthly", provider: Provider()) { Summary(entry: $0) }
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
            .configurationDisplayName("Monthly report")
            .description("Latest reading for the active vehicle.")
    }
}
