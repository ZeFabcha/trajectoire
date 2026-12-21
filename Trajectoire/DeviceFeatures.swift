// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import LocalAuthentication
import UserNotifications
import AppIntents

enum DeviceAccess {
    static func authenticate() async throws -> Bool {
        let context = LAContext()
        return try await context.evaluatePolicy(.deviceOwnerAuthentication,
            localizedReason: String(localized: "Unlock your Trajectoire data"))
    }
}

struct AccessGate: View {
    @Environment(\.scenePhase) private var phase
    @AppStorage("privateAccess") private var enabled = false
    @State private var unlocked = false
    @State private var busy = false
    @State private var failure: String?
    @StateObject private var store = Store()

    var body: some View {
        Group {
            if !enabled || unlocked {
                RootView(store: store)
            } else {
                VStack(spacing: 22) {
                    Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(Color.aqua)
                    Text("Trajectoire").font(.title.bold())
                    Button("Unlock") {
                        busy = true
                        Task {
                            defer { busy = false }
                            do {
                                let result = try await DeviceAccess.authenticate()
                                unlocked = result && phase != .background
                            } catch { failure = error.localizedDescription }
                        }
                    }.disabled(busy).buttonStyle(.borderedProminent)
                    if let failure { Text(failure).foregroundStyle(Color.muted) }
                }.padding()
            }
        }
        .onChange(of: enabled) { _, active in unlocked = active }
        .onChange(of: phase) { _, state in
            if enabled && state == .background {
                store.showData = false
                store.showGarage = false
                unlocked = false
            }
        }
    }
}

@MainActor
final class DeviceUpdates {
    private var summaryInputs: SummaryInputs?
    private var summary: Snapshot?
    private var widget: WidgetSharing?
    private var schedule = ReminderSchedule()
    private var reminderTask: Task<Void, Never>?

    func refresh(_ store: Store, units: DistanceUnits, shareWidget: Bool, shareWatch: Bool,
                 reminders: Bool, interval: Int) {
        guard store.hasLoadedGarage else { return }
        let inputs = shareWidget || shareWatch ? SummaryInputs(store.vehicle, units: units) : nil
        if inputs != summaryInputs {
            summaryInputs = inputs
            summary = inputs.flatMap { store.vehicle.summary(units: units, calendar: $0.calendar) }
        }
        let desired: WidgetSharing = shareWidget ? .enabled(summary) : .disabled
        if widget != desired {
            do {
                try desired.apply()
                widget = desired
            } catch {
                widget = nil
                store.warn(String(localized: "The widget could not be updated. An earlier summary may still be visible. Trajectoire will retry at the next launch."))
            }
        }
        WatchDelivery.shared.publish(shareWatch ? summary?.watchSummary : nil)

        guard let upcoming = schedule.changes(for: store.garage, enabled: reminders, interval: interval) else { return }
        reminderTask?.cancel()
        reminderTask = Task { [weak store] in
            do {
                try await Task.sleep(for: .milliseconds(400))
                try await Reminders.refresh(upcoming)
            } catch is CancellationError { }
            catch {
                guard !Task.isCancelled else { return }
                self.schedule = ReminderSchedule()
                store?.error = error.localizedDescription
            }
        }
    }
}

@MainActor
enum Reminders {
    static func refresh(_ plan: [Reminder]) async throws {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests()
        try Task.checkCancellation()
        let calendar = Calendar.current
        let now = Date()
        let upcoming = plan.map { item in
            let content = UNMutableNotificationContent()
            content.title = "Trajectoire"
            content.body = item.body
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: item.triggerComponents(now: now, calendar: calendar),
                                                        repeats: item.repeatsDaily)
            return UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)
        }
        // Suppress repeats for an already signalled condition until it clears.
        let defaults = UserDefaults.standard
        let previous = Set(defaults.stringArray(forKey: "signalled") ?? [])
        var fired = previous
        let active = Set(upcoming.map(\.identifier))
        fired.formIntersection(active)
        let pending = Dictionary(uniqueKeysWithValues: old.map { ($0.identifier, $0) })
        let obsolete = pending.keys.filter { $0.hasPrefix("trajectory.") && !active.contains($0) }
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }
        func triggerDate(_ request: UNNotificationRequest) -> Date {
            (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? now
        }
        for request in upcoming.sorted(by: { triggerDate($0) < triggerDate($1) }).prefix(60) {
            try Task.checkCancellation()
            let next = triggerDate(request)
            let due = request.trigger?.repeats == false && next.timeIntervalSince(now) < 10
            if !due { fired.remove(request.identifier) }
            if due && fired.contains(request.identifier) { continue }
            if let existing = pending[request.identifier], existing.content.body == request.content.body,
               existing.content.title == request.content.title, existing.trigger?.repeats == request.trigger?.repeats {
                let scheduled = triggerDate(existing)
                if due && scheduled > now && scheduled.timeIntervalSince(now) < 10 {
                    fired.insert(request.identifier)
                    continue
                }
                if scheduled == next { continue }
            }
            try await center.add(request)
            if due { fired.insert(request.identifier) }
        }
        if fired != previous {
            defaults.set(Array(fired), forKey: "signalled")
        }
    }
}

struct DeviceSettings: View {
    @EnvironmentObject private var store: Store
    @AppStorage("importDays") private var importDays = 0
    @AppStorage("privateAccess") private var locked = false
    @AppStorage("watchSharing") private var watchSharing = false
    @AppStorage("widgetSharing") private var sharing = false
    @AppStorage("localReminders") private var reminders = false
    @State private var failure: String?
    var body: some View {
        Section {
            Toggle("Share with Apple Watch", isOn: $watchSharing)
            Toggle("Share with widget", isOn: $sharing)
            if sharing {
                Text("The widget shows daily distances for the last seven days, monthly distance and consumption, and the lease balance.").font(.footnote).foregroundStyle(Color.muted)
            }
            Toggle("App lock", isOn: Binding(get: { locked }, set: { value in
                Task {
                    do { if try await DeviceAccess.authenticate() { locked = value } }
                    catch { failure = error.localizedDescription }
                }
            }))
            Toggle("Local reminders", isOn: Binding(get: { reminders }, set: { value in
                guard value else { reminders = false; return }
                Task {
                    do {
                        reminders = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                        failure = reminders ? nil : String(localized: "Allow notifications in Trajectoire settings.")
                    } catch { failure = error.localizedDescription }
                }
            }))
            if reminders {
                let plan = ImportReminder(history: store.library.history, fallback: store.report?.end.date ?? .now, interval: importDays)
                Toggle("Match last export length", isOn: Binding(get: { importDays == 0 }, set: {
                    importDays = $0 ? 0 : plan.suggestedDays
                }))
                if importDays > 0 {
                    Stepper("Days after import · \(importDays)", value: $importDays, in: 1...365)
                }
                if store.report != nil {
                    if plan.date > Date() {
                        LabeledContent("Next import", value: plan.date.full + " · " + plan.date.time)
                    } else {
                        LabeledContent("Import due", value: plan.date.full)
                    }
                    if importDays == 0 {
                        Text("Days in the last export · \(plan.suggestedDays)").font(.footnote)
                    }
                }
            }
            if let failure { Text(failure).foregroundStyle(Color.apricot) }
        } header: { Text("On this device") } footer: {
            Text("Use Face ID, Touch ID or your passcode when returning to the app. The interval starts at each vehicle’s last import. Automatic mode uses the number of days in that vehicle’s last export. With a one-day interval, the reminder repeats daily until the next import. Service and lease alerts are separate.")
        }
    }
}

struct ShowStatementIntent: AppIntent {
    static var title: LocalizedStringResource = "Open monthly report"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(true, forKey: "openStatement")
        return .result()
    }
}

struct TrajectoireShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShowStatementIntent(),
                    phrases: ["Open my monthly report in \(.applicationName)"],
                    shortTitle: "Monthly report", systemImageName: "calendar")
    }
}

import WidgetKit

extension WidgetSharing {
    func apply() throws {
        guard let url = Snapshot.file else {
            if self == .disabled { return }
            throw CocoaError(.fileNoSuchFile)
        }
        if try writeIfChanged(to: url) {
            WidgetCenter.shared.reloadTimelines(ofKind: "Trajectoire.Monthly")
        }
    }
}
