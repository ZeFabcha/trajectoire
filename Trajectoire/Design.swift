// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// The grouped surfaces use the system background hierarchy, including in sheets.
extension Color {
    static let ink = Color(uiColor: .systemGroupedBackground)
    static let panel = Color(uiColor: .secondarySystemGroupedBackground)
    static let muted = Color(uiColor: .secondaryLabel)
    static let separator = Color(uiColor: .separator)
    // Prominent buttons have a light foreground even in dark mode.
    static let actionFill = adaptive(day: 0x00766B, night: 0x00776C, strong: 0x005249)
    static let aqua = adaptive(day: 0x00766B, night: 0x50E3C1, strong: 0x005249)
    static let sky = adaptive(day: 0x1065C4, night: 0x68B5FF, strong: 0x004996)
    static let gold = adaptive(day: 0xB47600, night: 0xFFCC33, strong: 0x805000)
    static let apricot = adaptive(day: 0xAD5000, night: 0xFFA962, strong: 0x783200)

    private static func adaptive(day: Int, night: Int, strong: Int) -> Color {
        Color(uiColor: UIColor { traits in
            let contrast = traits.accessibilityContrast == .high
            let value = traits.userInterfaceStyle == .dark ? night : (contrast ? strong : day)
            return UIColor(red: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
}

extension DistanceUnits {
    func threshold(_ km: Double) -> String {
        label(km, digits: self == .miles ? 2 : 0)
    }
}

extension Double {
    func fmt(_ digits: Int = 0) -> String {
        formatted(.number.precision(.fractionLength(digits)))
    }
    func money(_ code: String) -> String { formatted(.currency(code: code).presentation(.isoCode)) }
    // A value in percent (80 means 80 %), spaced the way the user's language writes it.
    func pct(_ digits: Int = 0, sign: Bool = false) -> String {
        (self / 100).formatted(.percent.precision(.fractionLength(digits))
            .sign(strategy: sign ? .always(includingZero: false) : .automatic))
    }
}
extension Int {
    func pct() -> String { Double(self).pct() }
}
extension Date {
    var short: String { formatted(.dateTime.day().month(.abbreviated)) }
    var full: String { formatted(.dateTime.day().month(.abbreviated).year()) }
    var time: String { formatted(.dateTime.hour().minute()) }
}
extension Int {
    var duration: String {
        let minutes = Int((Double(self) / 60).rounded())
        if minutes < 1 { return "< 1 min" }
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

struct Screen<Content: View>: View {
    var title: String
    var largeTitle = false
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content }
                .frame(maxWidth: 1050)
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 28)
                .frame(maxWidth: .infinity)
        }
        .tint(.aqua)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.ink)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(largeTitle ? .large : .inline)
    }
}

struct Card<Content: View>: View {
    var highlight = false
    @ViewBuilder var content: Content
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Color.panel, in: .rect(cornerRadius: 24, style: .continuous))
            .overlay {
                if contrast == .increased {
                    RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.separator, lineWidth: 1)
                } else if highlight {
                    RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.aqua.opacity(0.15), lineWidth: 1)
                }
            }
    }
}

/// Preserve reading order when the user enlarges text.
struct MetricRow<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var type
    @ViewBuilder var content: Content
    var body: some View {
        let layout = type >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) :
            AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout { content }
    }
}

struct Heading: View {
    var text: String
    var symbol: String
    var tint: Color = .aqua
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(tint).symbolRenderingMode(.hierarchical).accessibilityHidden(true)
            Text(text).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
        }.font(.headline).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

struct Stat: View {
    var title: String
    var value: String
    var unit: String? = nil
    var color: Color = .primary
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            let number = Text(value).font(.system(.title3, design: .rounded, weight: .semibold))
                .foregroundStyle(color).monospacedDigit()
            if let unit {
                let suffix = Text(unit).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) { number; suffix }.fixedSize()
                    VStack(alignment: .leading, spacing: 2) { number; suffix }
                }
            } else {
                number.fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }
}

struct Detail: View {
    var name: String
    var value: String
    var color: Color = .primary
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let label = Text(name).foregroundStyle(.secondary)
        let amount = Text(value).foregroundStyle(color).fontWeight(.medium).monospacedDigit()
        Group {
            if type.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) { label; amount }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        label.fixedSize()
                        Spacer(minLength: 0)
                        amount.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) { label; amount }
                }
            }
        }.font(.subheadline).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

struct Note: View {
    var text: String
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
    }
}

struct BigNumber: View {
    var value: String
    var unit: String
    @ScaledMetric(relativeTo: .largeTitle) private var size = 43.0
    var body: some View {
        let number = Text(value).font(.system(size: size, weight: .bold, design: .rounded)).monospacedDigit()
        let suffix = Text(unit).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 6) { number; suffix }.fixedSize()
            VStack(alignment: .leading, spacing: 0) {
                number.lineLimit(1).minimumScaleFactor(0.56)
                suffix
            }
        }.accessibilityElement(children: .combine)
    }
}

struct Welcome: View {
    var action: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize = 88.0
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        GeometryReader { bounds in
            ScrollView {
                VStack(spacing: 26) {
                    Spacer(minLength: 12)
                    Image("WelcomeMark")
                        .resizable().scaledToFit().frame(width: min(iconSize, 124))
                        .shadow(color: .aqua.opacity(0.18), radius: 12, y: 6)
                        .accessibilityHidden(true)
                    VStack(spacing: 10) {
                        Text("Trajectoire").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        Text("Your XPENG at a glance").font(.title3).foregroundStyle(.secondary)
                    }.multilineTextAlignment(.center)
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 23) {
                        feature("chart.bar.xaxis", .aqua, "Trips and consumption", "Explore your trips and compare monthly reports.")
                        feature("bolt.fill", .sky, "Electricity and petrol", "See how much you spend on charging and how much you save.")
                        feature("gauge.with.dots.needle.50percent", .indigo, "Lease tracking", "Check your remaining mileage and plan a trip.")
                    }
                    Spacer(minLength: 0)
                    VStack(spacing: 16) {
                        Label("Readings are analysed on this device. iCloud backup is optional.", systemImage: "lock.shield.fill")
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Import an XPENG ZIP from Files or restore a Trajectoire backup.")
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, type.isAccessibilitySize ? 20 : 32).padding(.vertical, 24)
                .frame(maxWidth: 510, minHeight: bounds.size.height).frame(maxWidth: .infinity)
            }
        }
        .background(Color(uiColor: .systemBackground))
        .welcomeAction {
            Button(action: action) {
                Text("Import or restore").font(.headline).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .primaryGlassAction().controlSize(.large).buttonBorderShape(.capsule)
            .frame(maxWidth: 450).padding(.horizontal, 24).padding(.vertical, 12)
        }
    }

    private func feature(_ symbol: String, _ color: Color, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.title.weight(.semibold)).foregroundStyle(color)
                .frame(width: 44, height: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }.fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
    }
}

extension View {
    func adaptivePicker() -> some View { modifier(AdaptivePicker()) }
}

private struct AdaptivePicker: ViewModifier {
    @Environment(\.dynamicTypeSize) private var type
    func body(content: Content) -> some View {
        if type >= .xLarge {
            content.pickerStyle(.menu).buttonStyle(.bordered)
        } else {
            content.pickerStyle(.segmented)
        }
    }
}

// Keep the glass layer for controls. System roles supply the shape and the
// highlighted confirmation action, including when transparency is reduced.
struct CloseToolbar: ToolbarContent {
    var disabled = false
    var close: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Group {
                if #available(iOS 26, *) {
                    Button(role: .close, action: close)
                } else {
                    Button(action: close) { Label("Close", systemImage: "xmark") }
                }
            }.disabled(disabled)
        }
    }
}

@MainActor
enum Keyboard {
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

struct SaveToolbar: ToolbarContent {
    var disabled: Bool
    var cancel: (() -> Void)? = nil
    var save: () -> Void

    var body: some ToolbarContent {
        if let cancel {
            ToolbarItem(placement: .cancellationAction) {
                if #available(iOS 26, *) {
                    Button(role: .cancel, action: cancel)
                } else {
                    Button("Cancel", action: cancel)
                }
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Group {
                if #available(iOS 26, *) {
                    Button(role: .confirm, action: save)
                        .accessibilityLabel("Save")
                } else {
                    Button("Save", action: save)
                }
            }.tint(.actionFill).disabled(disabled)
        }
    }
}

extension View {
    @ViewBuilder func primaryGlassAction() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glassProminent).tint(.actionFill)
        } else {
            buttonStyle(.borderedProminent).tint(.actionFill)
        }
    }
}

private extension View {
    @ViewBuilder func welcomeAction<Bar: View>(@ViewBuilder bar: () -> Bar) -> some View {
        if #available(iOS 26, *) {
            safeAreaBar(edge: .bottom, content: bar)
        } else {
            safeAreaInset(edge: .bottom, content: bar)
        }
    }
}
