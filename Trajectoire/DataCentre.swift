// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import UniformTypeIdentifiers

private struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.propertyList, .commaSeparatedText]
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else { throw HistoryError.damaged }
        self.data = contents
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct DataCentre: View {
    @Environment(\.distanceUnits) private var units
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var garageFromData = false
    @Environment(\.openURL) private var openURL
    @State private var selecting = false
    @State private var restoring = false
    @State private var restoreLibrary: Library?
    @State private var resetAll = false
    @State private var confirmReset = false
    @State private var exporting = false
    @State private var document: ExportDocument?
    @State private var format = UTType.propertyList
    private var history: History { store.library.history }

    private func showVehicleData() {
        garageFromData = false
        store.showGarage = false
    }

    private var garage: some View {
        GarageView(openDashboard: { dismiss() }, showData: showVehicleData) { action in
            showVehicleData()
            switch action {
            case .portal: openPortal()
            case .zip: restoring = false; selecting = true
            case .backup: restoring = true; selecting = true
            }
        }
    }

    @ViewBuilder private var root: some View {
        if store.showGarage {
            garage
        } else {
            ZStack {
                List {
                    if store.loadFailed {
                        Button("Try again") { Task { await store.boot() } }
                    } else if store.vehicle.unavailable {
                        Text("File unavailable. Restore a backup for this vehicle.").foregroundStyle(Color.apricot)
                    }
                    if store.cleanupPending && !store.loadFailed {
                        Section {
                            Label(store.cleanupWarning, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(Color.apricot)
                            Button("Retry file deletion") { store.retryCleanup() }
                        }
                    }
                    if !store.loadFailed && !store.legacy {
                        Section {
                            Button { garageFromData = true } label: {
                                HStack {
                                    // A navigation row: primary text and a tinted icon, like Sync and backup.
                                    Label { Text("My garage") } icon: { Image(systemName: "car.2.fill").foregroundStyle(Color.aqua) }
                                    Spacer()
                                    if store.vehicle.key != nil {
                                        Text(store.vehicle.garageLabel).foregroundStyle(Color.muted).lineLimit(1)
                                    }
                                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.muted)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                    if let report = store.report {
                        Section {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(interval(report.start, report.end)).font(.headline)
                                if !store.legacy {
                                    Text(String(localized: "\(history.imports.count) imports") + " · " + String(localized: "\(history.count) unique readings"))
                                        .font(.subheadline).foregroundStyle(Color.aqua)
                                }
                                Text(units.label(report.distance) + " · " + String(localized: "\(report.trips.count) trips") + " · " + String(localized: "\(report.charges.count) charges"))
                                    .font(.footnote).foregroundStyle(Color.muted)
                            }.padding(.vertical, 5)
                        } header: { Text("Local history") }
                    }
                    if store.legacy {
                        Section {
                            Text("This report predates merged imports. Import its original ZIP once to enable history and full backups.")
                                .font(.subheadline).foregroundStyle(Color.apricot)
                        }
                    }
                    if !store.loadFailed { inputs }
                    if !history.imports.isEmpty {
                        Section {
                            NavigationLink {
                                ImportLog(records: history.imports)
                            } label: { Label("Import log", systemImage: "clock.arrow.circlepath") }
                        }
                    }
                    if !store.legacy && !store.loadFailed && !store.vehicle.unavailable {
                        Section {
                            NavigationLink {
                                DriveSettings()
                            } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Sync and backup")
                                        if store.driveError != nil {
                                            Text("Check folder").foregroundStyle(Color.apricot).font(.caption)
                                        } else if let drive = store.drive {
                                            Text(drive.name).foregroundStyle(Color.muted).font(.caption)
                                        } else {
                                            Text("Set up iCloud Drive").foregroundStyle(Color.muted).font(.caption)
                                        }
                                    }
                                } icon: { Image(systemName: "icloud").foregroundStyle(Color.aqua) }
                            }
                        }
                    }
                    if !store.loadFailed { outputs }
                    if store.report != nil && !store.loadFailed {
                        Section {
                            Button("Clear history", role: .destructive) { resetAll = false; confirmReset = true }
                            if store.legacy {
                                Button("Remove this vehicle", role: .destructive) { resetAll = true; confirmReset = true }
                            }
                        } footer: { Text("Files in the Files app and data in your XPENG account will be left untouched.") }
                    }
                }
                .listStyle(.insetGrouped).tint(.aqua)
                .disabled(store.progress != nil)
                if let message = store.progress { BusyOverlay(message: message) }
            }
            .navigationTitle("My data").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $garageFromData) { garage }
        }
    }

    var body: some View {
        NavigationStack {
            root.toolbar { CloseToolbar(disabled: store.progress != nil) { dismiss() } }
        }
        .interactiveDismissDisabled(store.progress != nil)
        .fileImporter(isPresented: $selecting, allowedContentTypes: restoring ? [.propertyList] : [.zip],
                      allowsMultipleSelection: !restoring) { result in
            do {
                let files = try result.get()
                if restoring, let url = files.first {
                    store.progress = String(localized: "Checking backup…")
                    Task {
                        defer { store.progress = nil; store.sync() }
                        do {
                            restoreLibrary = try await Task.detached {
                                let library = try Library.read(url)
                                guard library.history.vehicle != nil else { throw HistoryError.damaged }
                                return library
                            }.value
                        } catch { store.error = error.localizedDescription }
                    }
                } else if !files.isEmpty { Task { await store.apply(.add(files)) } }
            } catch { store.error = error.localizedDescription }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: format,
                      defaultFilename: (format == .propertyList ? String(localized: "Trajectoire-backup") : String(localized: "Trajectoire-daily")) + "-" + store.vehicle.code) { result in
            document = nil
            if case .failure(let e) = result { store.error = e.localizedDescription }
        }
        .alert("Restore backup?", isPresented: Binding(get: { restoreLibrary != nil }, set: { if !$0 { restoreLibrary = nil } }),
               presenting: restoreLibrary) { library in
            Button("Restore", role: .destructive) { Task { await store.apply(.restore(library)) } }
            Button("Cancel", role: .cancel) {}
        } message: { library in
            if let target = store.garage.known.first(where: { $0.key == library.history.vehicle }) {
                Text(target.identifiedTitle + "\n" + String(localized: "Only this vehicle’s readings and settings will be replaced. Sync will be disconnected for this vehicle."))
            } else {
                Text(Vehicle(library: library).title + "\n" + String(localized: "This vehicle and its settings will be added to the garage."))
            }
        }
        .alert(resetAll ? String(localized: "Remove this vehicle?") : String(localized: "Clear history?"), isPresented: $confirmReset) {
            Button("Cancel", role: .cancel) {}
            Button(resetAll ? String(localized: "Remove this vehicle") : String(localized: "Clear"), role: .destructive) {
                Task { await store.apply(.reset(all: resetAll)) }
            }
        } message: {
            Text(store.vehicle.identifiedTitle + "\n" + (resetAll ? String(localized: "This vehicle’s data will be removed from this iPhone. Other vehicles and backups will be kept.") :
                    String(localized: "Readings, import history and charging invoices will be removed. Your contract, logbook, rates and favourites will be kept. Sync will disconnect.")))
        }
        .alert("Trajectoire", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK") {}
        } message: { Text(store.error ?? "") }
        .alert("Trajectoire", isPresented: Binding(get: { store.summary != nil && store.error == nil },
                                                   set: { if !$0 { store.summary = nil } }),
               presenting: store.summary) { receipt in
            if receipt.files.isEmpty {
                Button("OK") {}
            } else {
                Button("Keep", role: .cancel) {}
                Button("Delete from Files", role: .destructive) { deleteOriginals(receipt.files) }
            }
        } message: { receipt in
            Text(receipt.message + deletionPrompt(receipt.files))
        }
    }

    private func openPortal() {
        openURL(URL(string: "https://www.xpeng.com/data-act/my-data")!) { accepted in
            if !accepted { store.error = String(localized: "Unable to open the XPENG portal. Try again in Safari.") }
        }
    }

    private func deletionPrompt(_ files: [ImportedZIP]) -> String {
        guard let first = files.first else { return "" }
        let question = files.count == 1
            ? String(localized: "Delete “\(first.url.lastPathComponent)” from Files?")
            : String(localized: "Delete all \(files.count) selected ZIP files from Files?")
        return "\n\n" + question + " " + String(localized: "This also removes synced copies on other devices. Your imported readings will stay in Trajectoire.")
    }

    private func deleteOriginals(_ files: [ImportedZIP]) {
        store.progress = String(localized: "Deleting ZIP files…")
        Task {
            defer { store.progress = nil; store.sync() }
            let failed = await Task.detached {
                files.compactMap { file -> String? in
                    do { try file.deleteOriginal(); return nil }
                    catch { return file.url.lastPathComponent }
                }
            }.value
            if !failed.isEmpty {
                store.error = String(localized: "Import saved. These ZIP files could not be deleted. Check them in Files.") + "\n" + failed.joined(separator: "\n")
            }
        }
    }

    private var inputs: some View {
        Section {
            Button(action: openPortal) { Label("Open XPENG portal", systemImage: "safari") }
            Button { restoring = false; selecting = true } label: { Label("Import ZIP files", systemImage: "folder.fill") }
        } header: { Text("Add readings") } footer: {
            Text("Download your ZIP in Safari or your default browser. Return here to import it from Files. Readings merge automatically by vehicle.")
        }
    }

    private var outputs: some View {
        Section {
            if !history.isEmpty {
                Button { export(backup: true) } label: { Label("Export backup", systemImage: "square.and.arrow.up") }
            }
            if store.report != nil {
                Button { export(backup: false) } label: { Label("Export daily data as CSV", systemImage: "tablecells") }
            }
            Button { restoring = true; selecting = true } label: { Label("Restore backup", systemImage: "arrow.counterclockwise") }
        } header: { Text("Backup and sharing") } footer: {
            Text("The .plist backup includes readings, settings and saved charts. It is unencrypted. Save it in a private location. The CSV is a spreadsheet summary.")
        }
    }

    private func export(backup: Bool) {
        guard let report = store.report else { return }
        let library = store.library
        store.progress = String(localized: "Preparing export…")
        Task {
            defer { store.progress = nil; store.sync() }
            do {
                let data = try await Task.detached { try backup ? library.backup() : report.dailyCSV }.value
                document = ExportDocument(data)
                format = backup ? .propertyList : .commaSeparatedText
                exporting = true
            } catch { store.error = error.localizedDescription }
        }
    }
}

private func interval(_ first: Int, _ last: Int) -> String {
    if Calendar.current.isDate(first.date, inSameDayAs: last.date) {
        return first.date.full + " · " + first.date.time + " – " + last.date.time
    }
    return first.date.full + " – " + last.date.full
}

struct ImportLog: View {
    let records: [ImportRecord]
    var body: some View {
        Screen(title: String(localized: "Import log")) {
            ForEach(records.reversed()) { item in
                Card {
                    if item.fromDrive == true { Label("Sync", systemImage: "icloud").foregroundStyle(Color.aqua) }
                    Text(interval(item.first, item.last)).font(.headline)
                    Note(text: String(localized: "Added on \(item.imported.full) at \(item.imported.time)"))
                    Detail(name: String(localized: "New readings"), value: Double(item.added).fmt(), color: .aqua)
                    Detail(name: String(localized: "Readings updated"), value: Double(item.enriched).fmt())
                    Detail(name: String(localized: "Duplicates skipped"), value: Double(item.skipped).fmt())
                }
            }
        }
    }
}
