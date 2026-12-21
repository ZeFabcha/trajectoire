// SPDX-License-Identifier: MPL-2.0

import Foundation
import WatchConnectivity

final class WatchDelivery: NSObject, WCSessionDelegate {
    static let shared = WatchDelivery()
    private var latest: Snapshot?
    private var needsDelivery = UserDefaults.standard.bool(forKey: "watchHasCopy")
    private var activating = false

    func publish(_ value: Snapshot?) {
        guard latest != value || needsDelivery, WCSession.isSupported() else { return }
        latest = value
        needsDelivery = true
        let session = WCSession.default
        if session.delegate == nil { session.delegate = self }
        if session.activationState == .activated { send() }
        else if !activating {
            activating = true
            session.activate()
        }
    }

    private func send() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        do {
            // The session belongs to the currently paired watch. Check its
            // actual context even after a relaunch or a change of watch.
            if !Snapshot.matches(latest, data: session.applicationContext["snapshot"] as? Data) {
                let bytes = try latest.map { try JSONEncoder().encode($0) } ?? Data()
                try session.updateApplicationContext(["snapshot": bytes])
            }
            needsDelivery = false
            let defaults = UserDefaults.standard
            if defaults.bool(forKey: "watchHasCopy") != (latest != nil) {
                defaults.set(latest != nil, forKey: "watchHasCopy")
            }
        } catch { needsDelivery = true }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async { self.activating = false; self.send() }
    }
    func sessionWatchStateDidChange(_ session: WCSession) { DispatchQueue.main.async { self.send() } }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
