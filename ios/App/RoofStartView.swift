import SwiftUI

/// The one way into a roof: pick the shape, give 4 sizes (or read them off a blueprint), see it.
/// Nothing is saved until you ask for the rafters and trusses.
struct RoofStartView: View {
    @Environment(CalculatorStore.self) private var store
    // Watched so the page redraws when the editor changes them.
    @AppStorage("mo.shape") private var shapeRaw = RoofTemplate.gable.rawValue
    @AppStorage("mo.perSide") private var perSide = false
    @AppStorage("mo.split") private var split = false
    @AppStorage("mo.wings") private var wingsJSON = ""
    @State private var readingPlan = false
    @State private var opened: UUID?
    @State private var savedID: UUID?
    @State private var confirmClear = false

    private var state: RoofSizeState {
        RoofSizeState(store: store, hip: shapeRaw == RoofTemplate.hip.rawValue, perSide: perSide, split: split,
                      wings: RoofSizeState.decode(wingsJSON))
    }

    var body: some View {
        let state = state
        let hasWings = !state.wings.isEmpty
        let simple = hasWings ? nil : state.quick.modelInputs
        Form {
            Section {
                RoofSizeEditor(layoutLink: false)
                Button { store.endEdit(); readingPlan = true } label: {
                    HStack {
                        Label(tx("Fill from a blueprint"), systemImage: "doc.text.viewfinder")
                        BetaBadge()
                    }
                }
            } footer: {
                Text(tx("Outside wall sizes. The overhang goes all around."))
            }

            if state.area != nil {
                Section {
                    if let simple {
                        Button { openFull(simple) } label: {
                            result(tx("Rafters, cuts & trusses"), tx("Every piece, its length and cut. Saves the roof."), "ruler")
                        }
                    }
                    NavigationLink { QuickMaterialOrderView() } label: {
                        result(tx("Plywood & shingles"), tx("Sheets and bundles to order"), "shippingbox")
                    }
                    if let m = state.model {
                        NavigationLink { RoofSheathingView(model: m) } label: {
                            result(tx("Plywood layout"), tx("Every sheet placed on each slope"), "square.grid.3x2")
                        }
                    }
                } header: { Text(tx("Get")) } footer: {
                    if simple == nil {
                        Text(hasWings ? tx("Rafters and trusses are worked out for one rectangle roof: remove the wings to get them.")
                                      : tx("Rafters and trusses need the same slope front and back on a hip roof."))
                    }
                }
            }
        }
        .navigationTitle(tx("New roof"))
        .charcoalBackground()
        .toolKeypad(state.fields)
        .onAppear {
            // Material order shows the same sizes.
            UserDefaults.standard.set(0, forKey: "mo.entry")
        }
        .onDisappear { store.toolEdit = nil }
        .navigationDestination(isPresented: $readingPlan) { SmartBlueprintView(returnToOrder: true) }
        .navigationDestination(item: $opened) { RoofProjectView(id: $0) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(tx("Clear")) { confirmClear = true }
            }
        }
        .confirmationDialog(tx("Clear the sizes?"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(tx("Clear"), role: .destructive) {
                store.endEdit()
                RoofSizeState.clear(store)
                wingsJSON = ""
                savedID = nil
            }
        }
    }

    private func result(_ title: String, _ subtitle: String, _ icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(Color.brand).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    /// Saves the roof (once; later taps update the same one) and opens everything about it.
    private func openFull(_ i: RoofInputs) {
        store.endEdit()
        let id: UUID
        if let s = savedID, store.roofProjects.contains(where: { $0.id == s }) {
            id = s
        } else {
            id = store.newRoof(i.template)
            savedID = id
        }
        store.updateRoof(id) { r in
            let traced = r.inputs.traced
            r.inputs = i
            r.inputs.traced = traced
        }
        store.loadRoof(id, force: true)
        opened = id
    }
}

/// Shown where a saved roof can't be worked out yet: one tap back to its sizes.
struct FinishMeasurementsLink: View {
    @Environment(CalculatorStore.self) private var store
    let id: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tx("This roof is missing some sizes.")).foregroundStyle(.secondary)
            if let id, let p = store.roofProjects.first(where: { $0.id == id }) {
                NavigationLink {
                    if p.inputs.template == .custom { RoofTraceView(projectID: id) } else { RoofProjectView(id: id) }
                } label: {
                    Label(tx("Enter the sizes"), systemImage: "pencil").foregroundStyle(Color.brand)
                }
            }
        }
    }
}
