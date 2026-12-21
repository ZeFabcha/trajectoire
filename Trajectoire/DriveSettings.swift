// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import UniformTypeIdentifiers

struct DriveSettings: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var activity: SyncActivity
    @State private var choosing = false
    @State private var confirming = false
    @State private var selectedCopy: DriveLink.Copy?
    @State private var restoring = false
    @State private var requestedSync: DriveLink?

    private var syncing: Bool { activity.vehicles.contains(store.vehicle.id) }

    var body: some View {
        List {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("iCloud Drive").font(.headline)
                        Text("Choose a separate private iCloud Drive folder for each vehicle. Use the same folder for the same XPENG on all your devices.")
                            .font(.subheadline).foregroundStyle(Color.muted)
                    }
                } icon: {
                    Image(systemName: "icloud.fill").foregroundStyle(Color.aqua)
                }.padding(.vertical, 6)
                if store.vehicle.key != nil {
                    LabeledContent("Vehicle", value: store.vehicle.title)
                }
                if let link = store.drive {
                    LabeledContent("Folder", value: link.name)
                    if syncing {
                        ProgressView("Syncing…").tint(Color.aqua)
                    } else if let date = link.checked {
                        LabeledContent("Last checked", value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let date = link.saved {
                        LabeledContent("Last backup", value: date.formatted(date: .abbreviated, time: .shortened))
                    } else if !syncing && store.driveError == nil {
                        Text("No readings to back up yet.").foregroundStyle(Color.muted)
                    }
                    Button {
                        requestedSync = link
                        store.sync()
                    } label: {
                        Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
                    }.disabled(syncing || store.progress != nil)
                    // Only a successfully committed check advances this date.
                    if let request = requestedSync, request.device == link.device,
                       request.checked != link.checked, !syncing, store.driveError == nil {
                        Label {
                            if request.saved == link.saved { Text("Everything is up to date.") }
                            else { Text("Sync complete.") }
                        } icon: { Image(systemName: "checkmark.circle.fill") }
                        .font(.footnote).foregroundStyle(Color.aqua)
                        .task {
                            try? await Task.sleep(for: .seconds(5))
                            if !Task.isCancelled { requestedSync = nil }
                        }
                    }
                } else {
                    Button { choosing = true } label: {
                        Label("Choose a folder in Files", systemImage: "folder.badge.plus")
                    }
                }
                if let failure = store.driveError {
                    Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(Color.apricot)
                }
            } footer: {
                Text("The backup date shows when the file was saved to the folder. Files handles the iCloud transfer. An “On My iPhone” folder stays local.")
            }
            Section {
                Label("Readings are merged without duplicates when you open or return to the app and after each change.", systemImage: "arrow.triangle.merge")
                Label("Backups include your contract, rates, logbook, bills and favourites. Only readings merge between devices after the initial restore.", systemImage: "clock.arrow.circlepath")
                Label("On a fresh installation, the folder also restores your settings. To roll back to a specific version, use “Restore backup”.", systemImage: "arrow.down.doc")
            } header: { Text("Automatic backup") }
              footer: { Text("Trajectoire does not encrypt .plist files. Keep this folder private. ZIP files and XPENG login details are excluded.") }
            if let link = store.drive, !link.copies.isEmpty, let key = store.vehicle.key {
                Section {
                    ForEach(link.copies.reversed(), id: \.name) { copy in
                        Button {
                            selectedCopy = copy
                            restoring = true
                        } label: {
                            Label(copy.timestamp?.formatted(date: .abbreviated, time: .standard) ?? copy.name, systemImage: "clock.arrow.circlepath")
                        }.disabled(syncing || store.progress != nil)
                    }
                } header: { Text("Backups from this device") } footer: {
                    Text("Restoring replaces this vehicle’s data and disconnects its folder.")
                }
                .alert("Restore backup?", isPresented: $restoring, presenting: selectedCopy) { copy in
                    Button("Restore", role: .destructive) {
                        Task {
                            store.progress = String(localized: "Checking backup…")
                            do {
                                let library = try await Task.detached { try link.version(copy, expected: key) }.value
                                store.progress = nil
                                await store.apply(.restore(library))
                            } catch {
                                store.progress = nil
                                store.error = error.localizedDescription
                            }
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { copy in
                    Text(store.vehicle.identifiedTitle + " · " + (copy.timestamp?.formatted() ?? copy.name) + "\n" + String(localized: "Restoring replaces this vehicle’s data and disconnects its folder."))
                }
            }
            if store.drive != nil {
                Section {
                    Button("Disconnect folder", role: .destructive) { confirming = true }
                } footer: { Text("Your local data and the backups in the folder will be kept.") }
            }
        }
        .listStyle(.insetGrouped)
        .onChange(of: store.driveError) { _, error in
            if error != nil { requestedSync = nil }
        }
        .onChange(of: store.drive?.device) { requestedSync = nil }
        .navigationTitle("Sync").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            do { store.connect(try result.get()) }
            catch { store.error = error.localizedDescription }
        }
        .alert("Disconnect folder?", isPresented: $confirming) {
            Button("Disconnect", role: .destructive) {
                do { try store.disconnect() }
                catch { store.error = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your local data and the backups in the folder will be kept.") }
    }
}
