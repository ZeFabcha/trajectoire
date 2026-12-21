// SPDX-License-Identifier: MPL-2.0

import SwiftUI

enum Appearance: String {
    case system, light, dark

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension EnvironmentValues {
    @Entry var distanceUnits: DistanceUnits = .kilometres
    @Entry var fuelUnit: FuelUnit = .litres
}

struct AppSettings: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("distancePreference") private var distance = DistancePreference.automatic
    @AppStorage("fuelPreference") private var fuel = FuelPreference.automatic

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Appearance", selection: $appearance) {
                        Text("System").tag(Appearance.system)
                        Text("Light").tag(Appearance.light)
                        Text("Dark").tag(Appearance.dark)
                    }
                    Picker("Distance unit", selection: $distance) {
                        Text("Automatic (\(DistancePreference.automatic.resolved(in: locale).rawValue))").tag(DistancePreference.automatic)
                        Text("Kilometres").tag(DistancePreference.kilometres)
                        Text("Miles").tag(DistancePreference.miles)
                    }
                    Picker("Fuel unit", selection: $fuel) {
                        Text("Automatic (\(FuelPreference.automatic.resolved(in: locale).rawValue))").tag(FuelPreference.automatic)
                        Text("Litres").tag(FuelPreference.litres)
                        Text("Gallons").tag(FuelPreference.gallons)
                    }
                } footer: {
                    Text("Changing the fuel unit keeps the numbers you entered for petrol price and consumption.")
                }
                Section {
                    if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                        Link(destination: settingsURL) {
                            Label("App language", systemImage: "globe")
                        }
                    }
                } footer: {
                    Text("Choose French or English in the iOS settings for Trajectoire.")
                }
                DeviceSettings()
                Section {
                    NavigationLink { AboutView() } label: {
                        Label("About", systemImage: "info.circle")
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseToolbar(disabled: false) { dismiss() } }
        }
        .tint(.aqua)
    }
}

private struct AboutView: View {
    private let repository = URL(string: "https://github.com/ZeFabcha/trajectoire")!
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—" }
    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—" }
    private var helpPath: String {
        Bundle.main.preferredLocalizations.first == "fr" ? "blob/main/docs/fr/support.md" : "blob/main/docs/support.md"
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Image("WelcomeMark").resizable().scaledToFit().frame(width: 76, height: 76).accessibilityHidden(true)
                    Text("Trajectoire").font(.title.bold())
                    Text("Version \(version) (\(build))").font(.subheadline).foregroundStyle(.secondary)
                    Text("Explore your XPENG trips, charging costs and lease mileage.").font(.callout).padding(.top, 4)
                }
                .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                NavigationLink { PrivacyNotice() } label: {
                    Label("Privacy policy", systemImage: "hand.raised")
                }
                Link(destination: repository.appending(path: helpPath)) {
                    Label("Help and FAQ", systemImage: "questionmark.circle")
                }
                Link(destination: repository.appending(path: "issues/new")) {
                    Label("Report an issue", systemImage: "ladybug")
                }
            } footer: {
                Text("GitHub issues are public. Never include a VIN, personal data or exports.")
            }
            Section {
                Link(destination: repository) { Label("Source code on GitHub", systemImage: "chevron.left.forwardslash.chevron.right") }
                Link(destination: repository.appending(path: "blob/main/LICENSE")) {
                    Label("Mozilla Public License 2.0", systemImage: "doc.text")
                }
                Link(destination: URL(string: "https://josepinto1989.github.io/xpeng-analytics/")!) {
                    Label("Inspired by XPENG Analytics", systemImage: "heart")
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: "© 2026 Chatelain Fabrice")
                    Text("Trajectoire is independent. XPENG does not publish or sponsor it.")
                }
            }
        }
        .navigationTitle("About").navigationBarTitleDisplayMode(.inline)
    }
}
