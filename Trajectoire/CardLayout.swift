// SPDX-License-Identifier: MPL-2.0

import SwiftUI

enum Panel: String, Codable, LocalizedLabel {
    case statement = "Bilan mensuel"
    case battery = "Batterie"
    case costs = "Coût total"
    case history = "Historique"
    case latest = "Dernier relevé"
    case energy = "Énergie en conduite"
    case balance = "Solde du leasing"
    case forecast = "Prévision à l’échéance"
    case planner = "Simuler un voyage"
    case pace = "Rythme du leasing"
    case contract = "Contrat"

    static let dashboard: [Panel] = [.statement, .battery, .costs, .history, .latest, .energy]
    static let lease: [Panel] = [.balance, .forecast, .planner, .pace, .contract]
}

struct PanelLayout: Codable {
    var order: [Panel]
    var hidden = Set<Panel>()
    var visible: [Panel] { order.filter { !hidden.contains($0) } }

    static func read(_ data: Data, defaults: [Panel]) -> PanelLayout {
        guard let saved = try? JSONDecoder().decode(Self.self, from: data),
              saved.order.count == defaults.count, Set(saved.order) == Set(defaults),
              !saved.visible.isEmpty else { return PanelLayout(order: defaults) }
        return saved
    }
}

struct PanelEditor: View {
    @Binding var data: Data
    let defaults: [Panel]
    @Environment(\.dismiss) private var dismiss
    @State private var layout: PanelLayout

    init(data: Binding<Data>, defaults: [Panel]) {
        _data = data
        self.defaults = defaults
        _layout = State(initialValue: .read(data.wrappedValue, defaults: defaults))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(layout.order, id: \.self) { panel in
                        Button {
                            if layout.hidden.contains(panel) { layout.hidden.remove(panel) }
                            else { layout.hidden.insert(panel) }
                        } label: {
                            Label(panel.displayName, systemImage: layout.hidden.contains(panel) ? "circle" : "checkmark.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityValue(layout.hidden.contains(panel) ? Text("Hidden") : Text("Visible"))
                        .disabled(layout.visible == [panel])
                    }.onMove { from, to in layout.order.move(fromOffsets: from, toOffset: to) }
                } footer: {
                    Text("Select the cards to show and drag the handles to reorder them.")
                }
                Button("Reset layout") { layout = PanelLayout(order: defaults) }
            }
            .environment(\.editMode, .constant(.active))
            .tint(.aqua)
            .navigationTitle("Customise cards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SaveToolbar(disabled: layout.visible.isEmpty, cancel: { dismiss() }) {
                    if let result = try? JSONEncoder().encode(layout) { data = result }
                    dismiss()
                }
            }
        }
    }
}
