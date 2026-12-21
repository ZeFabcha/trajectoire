// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import UniformTypeIdentifiers

@main
struct TrajectoireApp: App {
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("distancePreference") private var distance = DistancePreference.automatic
    @AppStorage("fuelPreference") private var fuel = FuelPreference.automatic
    @Environment(\.locale) private var locale

    var body: some Scene {
        WindowGroup {
            AccessGate()
                .environment(\.distanceUnits, distance.resolved(in: locale))
                .environment(\.fuelUnit, fuel.resolved(in: locale))
                .preferredColorScheme(appearance.scheme)
        }
    }
}

// Sync progress lives apart from the store: only the sync screen observes it,
// so starting or finishing a background job does not redraw every tab.
@MainActor final class SyncActivity: ObservableObject {
    @Published fileprivate(set) var vehicles = Set<UUID>()
}

@MainActor final class Store: ObservableObject {
    @Published private(set) var garage = Garage()
    @Published var error: String?
    @Published var progress: String?
    struct Summary {
        var message: String
        var files: [ImportedZIP] = []
    }
    @Published var summary: Summary?
    @Published var showData = false
    @Published var showGarage = false
    @Published private(set) var loadFailed = false
    @Published private(set) var cleanupPending = false
    let activity = SyncActivity()
    private var workers = [UUID: Task<DriveResult, Error>]() {
        didSet { activity.vehicles = Set(workers.keys) }
    }
    let devices = DeviceUpdates()
    private(set) var hasLoadedGarage = false
    private var started = false
    private struct StatementKey: Hashable {
        let revision: UUID, start: Int, end: Int, days: Int, period: Date, annual: Bool
    }
    private var statements = [StatementKey: Statement]()
    private let storage = GarageStorage(directory: .applicationSupportDirectory)
    var vehicle: Vehicle { garage.current }
    var report: Report? { vehicle.report }
    var library: Library { vehicle.library }
    var drive: DriveLink? { vehicle.link }
    var driveError: String? { vehicle.syncError }
    var syncing: Bool { workers[vehicle.id] != nil }

    /// A statement for the current vehicle's report. Views ask for the same
    /// periods on every redraw, so keep them until the library or report changes.
    func statement(_ report: Report, date: Date, annual: Bool = false) -> Statement {
        let calendar = Calendar.current
        let period = calendar.dateInterval(of: annual ? .year : .month, for: date)?.start ?? date
        let key = StatementKey(revision: vehicle.revision, start: report.start, end: report.end,
                               days: report.days.count, period: period, annual: annual)
        if let cached = statements[key] { return cached }
        if statements.count >= 64 || statements.keys.contains(where: {
            $0.revision != key.revision || $0.start != key.start || $0.end != key.end || $0.days != key.days
        }) { statements.removeAll() }
        let value = Statement(report: report, library: library, date: date, annual: annual, calendar: calendar)
        statements[key] = value
        return value
    }
    var hasSavedData: Bool { vehicle.key != nil || legacy }
    var legacy: Bool { vehicle.legacy }

    var contract: Contract? {
        get { library.contract }
        set {
            // A report from before merged imports keeps its lease file. Only a full history can remove it.
            guard newValue != nil || !legacy else { return }
            update(\.contract, newValue, legacyName: "contract")
        }
    }
    var rates: Rates {
        get { library.rates }
        set { update(\.rates, newValue, legacyName: "rates") }
    }
    var book: Ownership {
        get { library.book }
        set {
            guard !legacy, newValue.valid else { return }
            update(\.book, newValue, legacyName: "ownership")
        }
    }
    var favorites: Data {
        get { library.favorites }
        set { update(\.favorites, newValue, legacyName: "customPlots") }
    }

    private func update<T: Encodable>(_ path: WritableKeyPath<Library, T>, _ value: T, legacyName: String) {
        guard progress == nil, !loadFailed else { return }
        var copy = garage
        copy.current.library[keyPath: path] = value
        do {
            if legacy {
                if legacyName == "customPlots" { UserDefaults.standard.set(copy.current.library.favorites, forKey: legacyName) }
                else {
                    try JSONEncoder().encode(value).write(to: storage.directory.appending(path: legacyName + ".json"),
                                                        options: [.atomic, .completeFileProtection])
                }
                garage = copy
            } else { try save(copy) }
            Keyboard.dismiss()
            sync()
        } catch { self.error = error.localizedDescription }
    }

    func warn(_ warning: String) {
        if let error { self.error = error + "\n\n" + warning }
        else if summary != nil { summary?.message += "\n\n" + warning }
        else { error = warning }
    }

    private var downloadWarning: String {
        String(localized: "A temporary XPENG ZIP could not be deleted. Trajectoire will retry at the next launch.")
    }

    var cleanupWarning: String {
        String(localized: "Some old garage files could not be deleted. Try again in My data. Trajectoire also retries when it starts.")
    }

    private func save(_ next: Garage) throws {
        let cleanup = try storage.commit(next)
        garage = next
        if cleanup == .pending && !cleanupPending { warn(cleanupWarning) }
        cleanupPending = cleanup == .pending
    }

    func retryCleanup() {
        guard !loadFailed, progress == nil else { return }
        do {
            cleanupPending = try storage.retryCleanup() == .pending
            if cleanupPending { warn(cleanupWarning) }
        } catch { self.error = error.localizedDescription }
    }

    func boot() async {
        guard !started || loadFailed else { return }
        started = true
        progress = String(localized: "Preparing reports…")
        defer { progress = nil; sync() }
        do {
            let storage = storage
            let (loaded, cleanup) = try await Task.detached {
                (try storage.read(), try storage.retryCleanup())
            }.value
            garage = loaded
            hasLoadedGarage = true
            loadFailed = false
            cleanupPending = cleanup == .pending
            if cleanupPending { warn(cleanupWarning) }
            if LocalFiles.startupDownloads == .pending { warn(downloadWarning) }
            if vehicle.unavailable { showData = true }
        } catch {
            loadFailed = true
            self.error = String(localized: "Unable to load the garage. Your local files are safe. Try again after unlocking your iPhone.")
        }
    }

    func select(_ id: UUID) {
        guard progress == nil, !loadFailed else { return }
        var next = garage
        next.select(id)
        do {
            try save(next)
        } catch { self.error = error.localizedDescription }
    }

    func rename(_ id: UUID, name: String, model: String) {
        guard progress == nil, !loadFailed, let i = garage.vehicles.firstIndex(where: { $0.id == id }) else { return }
        var next = garage
        guard !next.vehicles[i].unavailable else { return }
        next.vehicles[i].rename(name, model: model)
        do {
            try save(next)
            Keyboard.dismiss()
            sync()
        } catch { self.error = error.localizedDescription }
    }

    func connect(_ folder: URL) {
        guard !legacy, !loadFailed, progress == nil, drive == nil else { return }
        do {
            let link = try DriveLink.connect(folder)
            var next = garage
            try next.connect(link, folder: folder)
            try save(next)
            sync()
        } catch { garage.current.syncError = error.localizedDescription }
    }

    func disconnect() throws {
        var next = garage
        next.current.disconnect()
        try save(next)
        workers[vehicle.id]?.cancel()
    }

    func sync() {
        guard started, !loadFailed, !legacy, progress == nil else { return }
        for car in garage.vehicles where car.link != nil { sync(car) }
    }

    // Every job targets one immutable vehicle identity. A selection change does
    // not redirect its result. Edits invalidate only that vehicle's snapshot.
    private func sync(_ car: Vehicle) {
        let id = car.id
        guard !car.unavailable, let link = car.link, workers[id] == nil else { return }
        let job = Task.detached(priority: .utility) {
            try link.sync(car.library, fresh: car.key == nil, expected: car.key)
        }
        workers[id] = job
        Task {
            let outcome = await job.result
            workers[id] = nil
            guard progress == nil, let i = garage.vehicles.firstIndex(where: { $0.id == id }) else { return }
            let latest = garage.vehicles[i]
            guard latest.link?.device == link.device, latest.revision == car.revision else {
                sync(latest)
                return
            }
            do {
                var next = garage
                try next.accept(outcome.get(), for: id)
                try save(next)
            } catch { garage.vehicles[i].syncError = error.localizedDescription }
        }
    }

    enum Change {
        case add([URL]), restore(Library), reset(all: Bool), remove(UUID)
    }

    func apply(_ action: Change) async {
        guard progress == nil, !loadFailed else { return }
        let before = garage, storage = storage
        switch action {
        case .add: progress = String(localized: "Merging readings…")
        case .restore: progress = String(localized: "Checking backup…")
        case .reset, .remove: progress = String(localized: "Resetting…")
        }
        defer { progress = nil; sync() }
        for job in workers.values { job.cancel() }
        do {
            let (updated, receipt, cleanup) = try await Task.detached(priority: .userInitiated) {
                var copy = before
                let summary: Summary
                switch action {
                case .add(let urls):
                    let receipt = try copy.merge(urls)
                    summary = Summary(message: receipt.message, files: receipt.files)
                case .restore(let library):
                    try copy.restore(library)
                    summary = Summary(message: copy.current.title + "\n" + String(localized: "Backup restored, including settings and saved charts."))
                case .remove(let id):
                    copy.remove(id)
                    summary = Summary(message: String(localized: "Vehicle removed from the garage."))
                case .reset(let all):
                    copy.reset(all: all)
                    summary = Summary(message: all ? String(localized: "Vehicle removed from the garage.") : String(localized: "History cleared. Your settings have been kept."))
                }
                let cleanup = try storage.commit(copy)
                return (copy, summary, cleanup)
            }.value
            garage = updated
            cleanupPending = cleanup == .pending
            summary = receipt
            if cleanupPending { summary?.message += "\n\n" + cleanupWarning }
        } catch { self.error = error.localizedDescription }
    }
}

private enum MainTab: Int {
    case overview, analytics, trips, charging, lease
}

@available(iOS 18.0, *)
private struct TabSwipe: UIGestureRecognizerRepresentable {
    let direction: UISwipeGestureRecognizer.Direction
    let action: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        // A swipe that ends within a large card must not also activate its link.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            !(other is UISwipeGestureRecognizer)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UISwipeGestureRecognizer {
        let swipe = UISwipeGestureRecognizer()
        swipe.direction = direction
        swipe.delegate = context.coordinator
        return swipe
    }

    func handleUIGestureRecognizerAction(_ recognizer: UISwipeGestureRecognizer, context: Context) {
        action()
    }
}

struct RootView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.distanceUnits) private var units
    @ObservedObject var store: Store
    @AppStorage("watchSharing") private var watchSharing = false
    @AppStorage("widgetSharing") private var sharing = false
    @AppStorage("importDays") private var importDays = 0
    @AppStorage("localReminders") private var reminders = false
    @AppStorage("openStatement") private var shortcut = false
    @State private var selectedTab = MainTab.overview
    @State private var editingDashboard = false
    @State private var showingSettings = false
    @State private var showingStatement = false

    private var settingsButton: some View {
        Button { showingSettings = true } label: {
            Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("Settings")
    }

    private func tab<Content: View>(_ tab: MainTab, @ViewBuilder content: () -> Content) -> some View {
        func move(_ step: Int) {
            guard selectedTab == tab, let next = MainTab(rawValue: tab.rawValue + step) else { return }
            selectedTab = next
        }

        // Only the root of each stack handles swipes. Detail views keep the native back gesture.
        return NavigationStack {
            if #available(iOS 18.0, *) {
                content()
                    .gesture(TabSwipe(direction: .left) { move(1) })
                    .gesture(TabSwipe(direction: .right) { move(-1) })
            } else {
                content().simultaneousGesture(
                    DragGesture(minimumDistance: 24, coordinateSpace: .global).onEnded { drag in
                        let dx = drag.translation.width
                        guard abs(dx) >= 48, abs(dx) > 2 * abs(drag.translation.height),
                              (dx < 0 ? -drag.velocity.width : drag.velocity.width) > 250 else { return }
                        move(dx < 0 ? 1 : -1)
                    }
                )
            }
        }
        .tint(nil)
        .tag(tab)
    }

    private func refreshDevices() {
        store.devices.refresh(store, units: units, shareWidget: sharing, shareWatch: watchSharing,
                              reminders: reminders, interval: importDays)
    }

    private func route() {
        guard shortcut, store.progress == nil else { return }
        showingSettings = false
        shortcut = false
        if store.report != nil {
            store.showData = false
            showingStatement = true
        } else { store.showData = true }
    }
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let starting = !store.hasLoadedGarage && !store.loadFailed
        ZStack {
            if starting {
                LaunchProgress(message: store.progress)
            } else if let report = store.report {
                TabView(selection: $selectedTab) {
                    tab(.overview) {
                        Dashboard(report: report, editing: $editingDashboard)
                            .toolbar {
                                if !store.legacy {
                                    ToolbarItem(placement: .topBarLeading) {
                                        Button {
                                            store.showGarage = true
                                            store.showData = true
                                        } label: { Label("My garage", systemImage: "car.2.fill") }
                                        .accessibilityLabel("My garage")
                                    }
                                }
                                ToolbarItemGroup(placement: .topBarTrailing) {
                                    Button { store.showData = true } label: { Label("Data and backups", systemImage: "externaldrive.fill") }
                                        .accessibilityLabel("Data and backups")
                                    Button { editingDashboard = true } label: { Label("Customise cards", systemImage: "slider.horizontal.3") }
                                    settingsButton
                                }
                            }
                    }.tabItem { Label("Overview", systemImage: "square.grid.2x2.fill") }
                    tab(.analytics) {
                        Analytics(report: report) { store.showData = true }
                    }.tabItem { Label("Analytics", systemImage: "chart.xyaxis.line") }
                    tab(.trips) { SessionsView(report: report, charging: false) }
                        .tabItem { Label("Trips", systemImage: "road.lanes") }
                    tab(.charging) { SessionsView(report: report, charging: true) }
                        .tabItem { Label("Charging", systemImage: "bolt.fill") }
                    tab(.lease) { LeaseView(report: report) }
                        .tabItem { Label("Lease", systemImage: "gauge.with.dots.needle.50percent") }
                }.tint(.aqua).id("\(store.vehicle.id)-\(report.start)-\(report.end)-\(store.library.history.imports.count)")
            } else if store.hasSavedData && !store.legacy {
                VStack(spacing: 18) {
                    Image(systemName: "car.2.fill").font(.largeTitle).foregroundStyle(Color.aqua)
                    Text(store.vehicle.title).font(.title.bold())
                    if store.vehicle.unavailable {
                        Text("File unavailable. Restore a backup for this vehicle.").multilineTextAlignment(.center)
                    } else { Text("No readings") }
                    Button("Import or restore") { store.showData = true }.buttonStyle(.borderedProminent)
                    Button("My garage") { store.showGarage = true; store.showData = true }
                }.padding()
            } else {
                Welcome { store.showData = true }
            }
            if !starting, !store.showData, let message = store.progress { BusyOverlay(message: message) }
        }
        .overlay(alignment: .topTrailing) {
            if !starting && store.report == nil && store.progress == nil { settingsButton.padding(.horizontal) }
        }
        .sheet(isPresented: $store.showData, onDismiss: { store.showGarage = false }) {
            DataCentre()
                .environmentObject(store)
                .environmentObject(store.activity)
        }
        .sheet(isPresented: $showingSettings) {
            // Follow the presenting window's resolved scheme, even when switching back to System.
            AppSettings()
                .environmentObject(store)
                .environmentObject(store.activity)
                .environment(\.colorScheme, colorScheme)
                .preferredColorScheme(colorScheme)
        }
        .sheet(isPresented: $showingStatement) {
            if let report = store.report {
                NavigationStack {
                    StatementsView(report: report)
                        .toolbar { CloseToolbar { showingStatement = false } }
                }
                .environmentObject(store)
            }
        }
        .environmentObject(store)
        .environmentObject(store.activity)
        .task {
            await store.boot()
            refreshDevices()
            route()
        }
        .onChange(of: store.vehicle.id) { _, _ in
            selectedTab = .overview
            refreshDevices()
        }
        .onChange(of: store.garage.vehicles.map(\.revision)) { _, _ in refreshDevices() }
        .onChange(of: shortcut) { _, _ in route() }
        .onChange(of: store.progress) { _, _ in route() }
        .onChange(of: importDays) { _, _ in refreshDevices() }
        .onChange(of: reminders) { _, _ in refreshDevices() }
        .onChange(of: units) { _, _ in refreshDevices() }
        .onChange(of: watchSharing) { _, _ in refreshDevices() }
        .onChange(of: sharing) { _, _ in refreshDevices() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.sync()
                refreshDevices()
            }
        }
        .alert("Trajectoire", isPresented: Binding(get: { !store.showData && store.error != nil },
                                                  set: { if !$0 { store.error = nil } })) {
            Button("Close") { store.error = nil }
        } message: { Text(store.error ?? "") }
    }
}

// Avoid flashing the first-run welcome screen while the garage is still unknown.
// Only delay the indicator. Opening the garage starts immediately.
private struct LaunchProgress: View {
    let message: String?
    @State private var showProgress = false

    var body: some View {
        Color.ink.ignoresSafeArea()
            .overlay {
                if showProgress, let message { ProgressView(message).tint(.aqua) }
            }
            .task {
                try? await Task.sleep(for: .milliseconds(350))
                if !Task.isCancelled { showProgress = true }
            }
    }
}

struct BusyOverlay: View {
    let message: String
    var body: some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea()
            ProgressView(message).tint(.aqua).padding(30).background(.regularMaterial, in: .rect(cornerRadius: 22))
        }
    }
}
