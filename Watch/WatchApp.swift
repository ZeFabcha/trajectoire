// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import WatchConnectivity

final class WatchStore: NSObject, ObservableObject, WCSessionDelegate {
    @Published var latest: Snapshot?

    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func receive(_ context: [String: Any]) {
        guard let bytes = context["snapshot"] as? Data else { return }
        let value = try? JSONDecoder().decode(Snapshot.self, from: bytes)
        DispatchQueue.main.async { self.latest = value }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        receive(session.receivedApplicationContext)
    }
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }
}

@main
struct TrajectoireWatch: App {
    @StateObject private var store = WatchStore()
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if let summary = store.latest {
                        Text(summary.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Monthly distance").font(.caption)
                            Text(summary.units.label(summary.km))
                                .font(.system(.title2, design: .rounded, weight: .bold))
                                .foregroundStyle(.mint).minimumScaleFactor(0.7)
                        }.accessibilityElement(children: .combine)
                        if let balance = summary.remaining {
                            Divider()
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Lease balance").font(.caption).foregroundStyle(.secondary)
                                Text(summary.units.label(balance))
                                    .font(.system(.headline, design: .rounded))
                                    .foregroundStyle(balance < 0 ? .orange : .primary)
                            }.accessibilityElement(children: .combine)
                        }
                    } else {
                        Label("Trajectoire", systemImage: "car.side.fill").font(.headline).foregroundStyle(.mint)
                        Text("Turn on Apple Watch sharing in Settings on your iPhone.").font(.footnote)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).privacySensitive()
            }
        }
    }
}
