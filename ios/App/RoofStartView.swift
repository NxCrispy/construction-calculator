import SwiftUI

/// The one way into a roof: pick the shape, give 4 sizes (or read them off a blueprint), see it.
/// Nothing is saved until you ask for the rafters and trusses.
struct RoofStartView: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("mo.shape") private var shapeRaw = RoofTemplate.gable.rawValue
    @AppStorage("mo.wing") private var wing = false
    @AppStorage("mo.ell") private var ell = true
    @State private var readingPlan = false
    @State private var opened: UUID?
    @State private var savedID: UUID?
    @State private var confirmClear = false

    private static let keys = ["mo.w", "mo.l", "mo.p", "mo.oh", "mo.eave", "mo.gable", "mo.ww", "mo.wp", "mo.wpitch"]
    private func v(_ k: String) -> Double? { store.toolValues[k]?.value }

    /// 0 gable, 1 hip, 2 L or T.
    private var shapeChoice: Binding<Int> {
        Binding(get: { wing ? 2 : (shapeRaw == RoofTemplate.hip.rawValue ? 1 : 0) },
                set: { n in
                    store.endEdit()
                    wing = n == 2
                    if n < 2 { shapeRaw = (n == 1 ? RoofTemplate.hip : .gable).rawValue }
                })
    }

    private var inputs: RoofInputs? {
        guard let w = v("mo.w"), let l = v("mo.l"), let p = v("mo.p") else { return nil }
        if wing, v("mo.ww") == nil || v("mo.wp") == nil { return nil }
        let oh = v("mo.oh") ?? 0
        var i = QuickRoofPreview.inputs(width: w, length: l, pitch: p, eave: oh, gable: oh,
                                        shape: RoofTemplate(rawValue: shapeRaw) ?? .gable,
                                        wingWidth: wing ? v("mo.ww") : nil, wingProjection: wing ? v("mo.wp") : nil, ell: ell)
        if wing, let wpitch = v("mo.wpitch") { i.pitch2 = wpitch }
        return i
    }

    private var fields: [ToolField] {
        var f = [ToolField(key: "mo.l", title: tx("Length")),
                 ToolField(key: "mo.w", title: wing ? tx("Main width") : tx("Width")),
                 ToolField(key: "mo.p", title: tx("Pitch (per 12)"), kind: .number)]
        if wing { f += [ToolField(key: "mo.ww", title: tx("Wing width")), ToolField(key: "mo.wp", title: tx("Wing sticks out"))] }
        f.append(ToolField(key: "mo.oh", title: tx("Overhang"), optional: true))
        return f
    }

    var body: some View {
        let inputs = inputs
        let model = inputs.flatMap { RoofModel.make($0).0 }
        Form {
            Section {
                Picker(tx("Roof shape"), selection: shapeChoice) {
                    Text(RoofTemplate.gable.title).tag(0)
                    Text(RoofTemplate.hip.title).tag(1)
                    Text(tx("L or T")).tag(2)
                }
                .pickerStyle(.segmented)
                if let model {
                    RoofDrawing(model: model, view: .iso, interactive: false)
                        .frame(maxWidth: .infinity)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                } else {
                    RoofEmptyDrawing(template: wing ? .wing : (RoofTemplate(rawValue: shapeRaw) ?? .gable))
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
                Button { store.endEdit(); readingPlan = true } label: {
                    HStack {
                        Label(tx("Fill from a blueprint"), systemImage: "doc.text.viewfinder")
                        BetaBadge()
                    }
                }
            }

            Section {
                MeasureField(title: tx("Length"), key: "mo.l")
                MeasureField(title: wing ? tx("Main width") : tx("Width"), key: "mo.w")
                pitchField
                if wing {
                    Picker(tx("Wing"), selection: Binding(get: { ell }, set: { store.endEdit(); ell = $0 })) {
                        Text(tx("L: at one end")).tag(true)
                        Text(tx("T: centred")).tag(false)
                    }
                    .pickerStyle(.segmented)
                    MeasureField(title: tx("Wing width"), key: "mo.ww")
                    MeasureField(title: tx("Wing sticks out"), key: "mo.wp")
                }
                MeasureField(title: tx("Overhang"), key: "mo.oh", placeholder: "0")
            } header: { Text(tx("Sizes")) } footer: {
                Text(wing ? tx("Outside wall sizes. Main width is the main part only; the wing sticks out past its wall. The overhang goes all around.")
                          : tx("Outside wall sizes. The overhang goes all around."))
            }

            if let inputs, model != nil {
                Section {
                    Button { openFull(inputs) } label: {
                        result(tx("Rafters, cuts & trusses"), tx("Every piece, its length and cut. Saves the roof."), "ruler")
                    }
                    NavigationLink { QuickMaterialOrderView() } label: {
                        result(tx("Plywood & shingles"), tx("Sheets and bundles to order"), "shippingbox")
                    }
                    NavigationLink { RoofSheathingView(inputs: inputs) } label: {
                        result(tx("Plywood layout"), tx("Every sheet placed on each slope"), "square.grid.3x2")
                    }
                } header: { Text(tx("Get")) }
            } else {
                Section {
                    Text(missing).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(tx("New roof"))
        .charcoalBackground()
        .toolKeypad(fields)
        .onAppear {
            // Material order shows the same sizes.
            UserDefaults.standard.set(0, forKey: "mo.entry")
            UserDefaults.standard.set(false, forKey: "mo.split")
        }
        .onDisappear { store.toolEdit = nil }
        .navigationDestination(isPresented: $readingPlan) { SmartBlueprintView(returnToOrder: true) }
        .navigationDestination(item: $opened) { RoofProjectView(id: $0) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(tx("Clear")) { confirmClear = true }
                    .disabled(!Self.keys.contains { store.toolValues[$0] != nil })
            }
        }
        .confirmationDialog(tx("Clear the sizes?"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(tx("Clear"), role: .destructive) {
                store.endEdit()
                for k in Self.keys { store.toolValues[k] = nil }
                savedID = nil
            }
        }
    }

    private var missing: String {
        var m: [String] = []
        if v("mo.l") == nil { m.append(tx("length")) }
        if v("mo.w") == nil { m.append(wing ? tx("main width") : tx("width")) }
        if v("mo.p") == nil { m.append(tx("pitch")) }
        if wing && v("mo.ww") == nil { m.append(tx("wing width")) }
        if wing && v("mo.wp") == nil { m.append(tx("how far the wing sticks out")) }
        if m.isEmpty { return tx("These sizes don't make a roof: check them.") }
        return tx("Enter the {0} to see the roof and its numbers.", m.joined(separator: ", "))
    }

    private var pitchField: some View {
        VStack(alignment: .leading, spacing: 6) {
            MeasureField(title: tx("Pitch (per 12)"), key: "mo.p", kind: .number, suffix: " / 12")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach([3.0, 4, 5, 6, 7, 8, 9, 10, 12], id: \.self) { p in
                        let on = v("mo.p").map { abs($0 - p) < 1e-9 } ?? false
                        Button("\(Int(p))/12") { store.endEdit(); store.toolValues["mo.p"] = Quantity(value: p, dimension: 0) }
                            .font(.subheadline.monospacedDigit()).buttonStyle(.bordered).tint(on ? Color.brand : Color.gray)
                    }
                }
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
