import SwiftUI
import PDFKit
import PhotosUI
import Vision
import UniformTypeIdentifiers

// Roof Builder's quick tools: Framing & cuts (a hub), Material order (no framing needed) and Read blueprint
// (written dimensions first, no scale or tracing in normal use).

// MARK: - Framing & cuts

struct FramingHubView: View {
    @Environment(CalculatorStore.self) private var store
    @State private var choosing = false
    @State private var opened: UUID?
    @State private var rafter = false
    @State private var tracing: UUID?
    @State private var importingPlan = false
    @State private var trusses = false

    var body: some View {
        List {
            Section {
                row(tx("One rafter"), tx("Common, hip, valley, jack: lengths and cuts"), "ruler") { rafter = true }
                row(tx("Whole roof"), tx("Pick the shape, enter its size: every rafter and cut"), "house") { choosing = true }
                row(tx("Truss layout"), tx("Placement marks and counts"), "triangle") {
                    if store.roofProjects.isEmpty { choosing = true } else { trusses = true }
                }
            }
            if !store.roofProjects.isEmpty {
                Section {
                    ForEach(store.roofProjects.prefix(4)) { p in
                        NavigationLink(value: RoofRoute.framing(p.id)) { RoofProjectRow(project: p) }
                    }
                } header: { Text(tx("Recent roofs")) }
            }
        }
        .navigationTitle(tx("Framing & cuts"))
        .charcoalBackground()
        .navigationDestination(isPresented: $rafter) { RafterCalculatorView() }
        .navigationDestination(isPresented: $trusses) { RoofProjectsView(trusses: true) }
        .navigationDestination(item: $opened) { RoofProjectView(id: $0) }
        .sheet(isPresented: $choosing) {
            RoofTemplatePicker(pick: { t in
                choosing = false
                let id = store.newRoof(t)
                if t == .custom { store.updateRoof(id) { $0.inputs.traced = TracedRoof() } }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { if t == .custom { tracing = id } else { opened = id } }
            }, importBlueprint: {
                choosing = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { importingPlan = true }
            })
        }
        .navigationDestination(item: $tracing) { RoofTraceView(projectID: $0) }
        .navigationDestination(isPresented: $importingPlan) { BlueprintImportView() }
    }

    private func row(_ title: String, _ subtitle: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title3).foregroundStyle(Color.brand).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 4)
        }
    }
}

// MARK: - Material order

/// Settings shared by Material order and Read blueprint.
struct QuickOrderPrefs {
    static func settings(_ store: CalculatorStore) -> QuickOrderSettings {
        let d = UserDefaults.standard
        var s = QuickOrderSettings()
        switch d.string(forKey: "mo.sheet") ?? (store.isMetric ? "1220" : "4x8") {
        case "4x9": s.sheetLength = 108
        case "4x10": s.sheetLength = 120
        case "1220": s.sheetWidth = 1220 / 25.4; s.sheetLength = 2440 / 25.4
        case "custom":
            s.sheetWidth = store.toolValues["mo.sw"]?.value ?? 48
            s.sheetLength = store.toolValues["mo.sl"]?.value ?? 96
        default: break
        }
        if let c = store.toolValues["mo.cov"]?.value, c > 0 { s.bundleCoverage = store.isMetric ? c / 0.00064516 : c * 144 }
        s.reserveSheets = Int(store.toolValues["mo.rs"]?.value ?? 0)
        s.reserveBundles = Int(store.toolValues["mo.rb"]?.value ?? 0)
        return s
    }

    static var waste: Double {
        get { UserDefaults.standard.object(forKey: "mo.waste") as? Double ?? 10 }
        set { UserDefaults.standard.set(newValue, forKey: "mo.waste") }
    }
}

/// Plywood sheets and shingle bundles in seconds: roof size, a known area, or a count of sheets or bundles.
/// A roof's 3D view from its sizes, with the plywood layout one tap away.
struct QuickRoofPreview: View {
    let inputs: RoofInputs
    var body: some View {
        if let m = RoofModel.make(inputs).0 {
            RoofDrawing(model: m, view: .iso, interactive: false)
                .frame(maxWidth: .infinity)
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            NavigationLink { RoofSheathingView(inputs: inputs) } label: {
                Label(tx("See the plywood layout"), systemImage: "square.grid.3x2")
            }
        }
    }

    /// Gable or hip from overall sizes; with a wing, an L (flush) or T (centred).
    static func inputs(width: Double, length: Double, pitch: Double, eave: Double, gable: Double, shape: RoofTemplate,
                       wingWidth: Double? = nil, wingProjection: Double? = nil, ell: Bool = true) -> RoofInputs {
        var i = RoofInputs()
        i.pitch = pitch
        i.eave1 = eave; i.eave2 = eave; i.gable1 = gable; i.gable2 = gable
        if let ww = wingWidth, let wp = wingProjection {
            i.template = .wing
            i.length = length; i.width = width
            i.wingWidth = ww; i.wingLength = wp
            i.wingOffset = ell ? 0 : nil
        } else {
            i.template = shape
            i.length = max(width, length); i.width = min(width, length)
        }
        return i
    }
}

struct QuickMaterialOrderView: View {
    @Environment(CalculatorStore.self) private var store
    /// 0 roof size, 1 area, 2 sheets / bundles, 3 a saved roof.
    @AppStorage("mo.entry") private var entry = 0
    @AppStorage("mo.areaKind") private var areaKindRaw = QuickAreaKind.sloped.rawValue
    @AppStorage("mo.countKind") private var countKindRaw = QuickCountKind.sheets.rawValue
    @AppStorage("mo.split") private var split = false
    @AppStorage("mo.wing") private var wing = false
    @AppStorage("mo.waste") private var waste = 10.0
    @AppStorage("mo.sheet") private var sheetRaw = "4x8"
    @AppStorage("mo.roof") private var roofID = ""
    @State private var showSettings = false
    @State private var readingPlan = false
    @State private var confirmNew = false
    @AppStorage("mo.shape") private var shapeRaw = RoofTemplate.gable.rawValue
    @AppStorage("mo.perSide") private var perSide = false

    @AppStorage("mo.wings") private var wingsJSON = ""
    private var wings: [QuickWing] { (try? JSONDecoder().decode([QuickWing].self, from: Data(wingsJSON.utf8))) ?? [] }
    private func setWings(_ w: [QuickWing]) { wingsJSON = (try? JSONEncoder().encode(w)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    private func wk(_ n: Int, _ k: String) -> String { "mo.g\(n).\(k)" }
    private static let wingKeys = ["a", "o", "f", "p"]

    /// Each wing's sizes, once the needed ones are in.
    private var wingSizes: [(wing: QuickWing, along: Double, out: Double, from: Double, slope: Double?)]? {
        var out: [(wing: QuickWing, along: Double, out: Double, from: Double, slope: Double?)] = []
        for (n, w) in wings.enumerated() {
            guard let a = v(wk(n, "a")), let o = v(wk(n, "o")), a > 0, o > 0 else { return nil }
            out.append((w, a, o, v(wk(n, "f")) ?? 0, v(wk(n, "p"))))
        }
        return out
    }

    private var wingIssue: String? {
        guard let ws = wingSizes else { return nil }
        for (n, w) in ws.enumerated() {
            let wall = (w.wing.side == .front || w.wing.side == .back) ? quick.length : quick.width
            if wall > 0, w.from + w.along > wall + 1e-6 { return tx("Wing {0} goes past the end of the wall it's on.", "\(n + 1)") }
        }
        return nil
    }

    /// The roof's planes, wings and valleys included.
    private var composite: [RoofCompositeFace] {
        guard quick.check == nil, let ws = wingSizes, wingIssue == nil else { return [] }
        return RoofComposite.faces(quick.parts(ws))
    }

    private func addWing() {
        store.endEdit()
        setWings(wings + [QuickWing(side: .front, hip: shapeRaw == RoofTemplate.hip.rawValue)])
    }

    private func removeWing(_ n: Int) {
        store.endEdit()
        var w = wings
        guard n < w.count else { return }
        w.remove(at: n)
        for m in n..<w.count { for k in Self.wingKeys { store.toolValues[wk(m, k)] = store.toolValues[wk(m + 1, k)] } }
        for k in Self.wingKeys { store.toolValues[wk(w.count, k)] = nil }
        setWings(w)
    }

    /// A wing from the old screen or a blueprint becomes one of the wings here.
    private func adoptOldWing() {
        guard wing else { return }
        wing = false
        guard let ww = v("mo.ww"), let wp = v("mo.wp") else { return }
        let n = wings.count
        let ell = UserDefaults.standard.object(forKey: "mo.ell") as? Bool ?? true
        setWings(wings + [QuickWing(side: .front, hip: shapeRaw == RoofTemplate.hip.rawValue)])
        store.toolValues[wk(n, "a")] = Quantity(value: ww, dimension: 1)
        store.toolValues[wk(n, "o")] = Quantity(value: wp, dimension: 1)
        let from = ell ? 0 : max(0, ((v("mo.l") ?? ww) - ww) / 2)
        store.toolValues[wk(n, "f")] = from > 0 ? Quantity(value: from, dimension: 1) : nil
        store.toolValues["mo.ww"] = nil; store.toolValues["mo.wp"] = nil
    }

    /// Roof size: the 3D drawing you type on.
    private var plain: Bool { entry == 0 && !wing }
    private var quick: QuickRoof { QuickRoof.typed(store, hip: shapeRaw == RoofTemplate.hip.rawValue, perSide: perSide, split: split) }

    /// What the preview draws: the sizes typed in, or the saved roof.
    private var previewInputs: RoofInputs? {
        if entry == 3 { return UUID(uuidString: roofID).flatMap { id in store.roofProjects.first { $0.id == id }?.inputs } }
        if plain { return nil }
        guard entry == 0, let w = v("mo.w"), let l = v("mo.l"), let p = v("mo.p") else { return nil }
        let oh = v("mo.oh") ?? 0
        return QuickRoofPreview.inputs(width: w, length: l, pitch: p, eave: split ? (v("mo.eave") ?? 0) : oh,
                                       gable: split ? (v("mo.gable") ?? 0) : oh, shape: RoofTemplate(rawValue: shapeRaw) ?? .gable,
                                       wingWidth: wing ? v("mo.ww") : nil, wingProjection: wing ? v("mo.wp") : nil)
    }

    private static let inputKeys = ["mo.w", "mo.l", "mo.p", "mo.oh", "mo.eave", "mo.gable", "mo.ww", "mo.wp", "mo.wpitch", "mo.area", "mo.count", "mo.p2", "mo.pe", "mo.h"]

    /// Clears the sizes for another roof; waste and material settings stay.
    private func newRoof() {
        store.endEdit()
        for k in Self.inputKeys { store.toolValues[k] = nil }
        for k in store.toolValues.keys where k.hasPrefix("mo.g") && k != "mo.gable" { store.toolValues[k] = nil }
        setWings([])
        entry = 0; wing = false; split = false
    }
    @State private var copied = false
    @State private var detailed: UUID?

    private func v(_ k: String) -> Double? { store.toolValues[k]?.value }
    private var areaKind: QuickAreaKind { QuickAreaKind(rawValue: areaKindRaw) ?? .sloped }
    private var countKind: QuickCountKind { QuickCountKind(rawValue: countKindRaw) ?? .sheets }
    private var settings: QuickOrderSettings { QuickOrderPrefs.settings(store) }
    private var areaUnit: Double { store.isMetric ? 1 / 0.00064516 : 144 }   // ft² or m² → square inches

    /// Sloped and plan area from what's entered, or nil.
    private var area: (projected: Double?, sloped: Double)? {
        switch entry {
        case 1:
            guard let a = v("mo.area") else { return nil }
            return QuickOrder.area(a * areaUnit, kind: areaKind, pitch: v("mo.p"))
        case 2:
            guard let c = v("mo.count"), c >= 1 else { return nil }
            return QuickOrder.area(count: Int(c.rounded()), of: countKind, settings).map { (nil, $0) }
        case 3:
            guard let p = store.roofProjects.first(where: { $0.id.uuidString == roofID }), let m = RoofModel.make(p.inputs).0 else { return nil }
            return (nil, m.netArea)
        default:
            if !wing {
                let f = composite
                guard !f.isEmpty else { return nil }
                return (f.reduce(0) { $0 + $1.projected }, f.reduce(0) { $0 + $1.sloped })
            }
            guard let w = v("mo.w"), let l = v("mo.l"), let p = v("mo.p") else { return nil }
            let oh = v("mo.oh") ?? 0
            if wing {
                // The main part's width and length stay as typed: the wing runs along the length.
                guard let ww = v("mo.ww"), let wp = v("mo.wp") else { return nil }
                return QuickOrder.footprint(width: w, length: l, pitch: p, eave: split ? (v("mo.eave") ?? 0) : oh,
                                            gable: split ? (v("mo.gable") ?? 0) : oh, wingWidth: ww, wingProjection: wp, wingPitch: v("mo.wpitch"))
            }
            return QuickOrder.footprint(width: min(w, l), length: max(w, l), pitch: p,
                                        eave: split ? (v("mo.eave") ?? 0) : oh, gable: split ? (v("mo.gable") ?? 0) : oh)
        }
    }

    /// A straight count conversion adds no waste unless you pick some.
    private var effectiveWaste: Double { waste }

    private var order: QuickOrder? {
        area.flatMap { QuickOrder.make(sloped: $0.sloped, projected: $0.projected, waste: effectiveWaste, settings) }
    }

    private var fields: [ToolField] {
        var f: [ToolField] = []
        switch entry {
        case 1:
            f.append(ToolField(key: "mo.area", title: areaKind == .sloped ? tx("Roof surface (sloped)") : tx("Plan area (flat)"), kind: .number))
            if areaKind == .projected { f.append(ToolField(key: "mo.p", title: tx("Pitch (per 12)"), kind: .number)) }
        case 2: f.append(ToolField(key: "mo.count", title: countKind == .sheets ? tx("Sheets") : tx("Bundles"), kind: .number))
        case 3: break
        case _ where !wing:
            f += [ToolField(key: "mo.l", title: tx("Length")), ToolField(key: "mo.w", title: tx("Width"))]
            if perSide {
                f += [ToolField(key: "mo.p", title: tx("Front slope (per 12)"), kind: .number),
                      ToolField(key: "mo.p2", title: tx("Back slope (per 12)"), kind: .number, optional: true)]
                if shapeRaw == RoofTemplate.hip.rawValue { f.append(ToolField(key: "mo.pe", title: tx("End slope (per 12)"), kind: .number, optional: true)) }
            } else if v("mo.h") != nil {
                f.append(ToolField(key: "mo.h", title: tx("Height, plate to ridge")))
            } else {
                f.append(ToolField(key: "mo.p", title: tx("Slope (per 12)"), kind: .number))
            }
            for n in wings.indices {
                let name = tx("Wing {0}", "\(n + 1)") + " · "
                f += [ToolField(key: wk(n, "a"), title: name + tx("width along the wall")), ToolField(key: wk(n, "o"), title: name + tx("sticks out")),
                      ToolField(key: wk(n, "f"), title: name + tx("from the start of the wall"), optional: true),
                      ToolField(key: wk(n, "p"), title: name + tx("slope (per 12)"), kind: .number, optional: true)]
            }
            f += split ? [ToolField(key: "mo.eave", title: tx("Eave overhang"), optional: true), ToolField(key: "mo.gable", title: tx("Gable overhang"), optional: true)]
                       : [ToolField(key: "mo.oh", title: tx("Overhang"), optional: true)]
        default:
            f += [ToolField(key: "mo.w", title: wing ? tx("Main width") : tx("Width")), ToolField(key: "mo.l", title: tx("Length")),
                  ToolField(key: "mo.p", title: tx("Pitch (per 12)"), kind: .number)]
            if wing {
                f += [ToolField(key: "mo.ww", title: tx("Wing width")), ToolField(key: "mo.wp", title: tx("Wing sticks out")),
                      ToolField(key: "mo.wpitch", title: tx("Wing pitch"), kind: .number, optional: true)]
            }
            f += split ? [ToolField(key: "mo.eave", title: tx("Eave overhang"), optional: true), ToolField(key: "mo.gable", title: tx("Gable overhang"), optional: true)]
                       : [ToolField(key: "mo.oh", title: tx("Overhang"), optional: true)]
        }
        f.append(ToolField(key: "mo.wc", title: tx("Waste %"), kind: .number, optional: true))
        return f
    }

    var body: some View {
        let o = order
        Form {
            if let o { answer(o) }
            if o != nil, !plain, let pi = previewInputs {
                Section {
                    QuickRoofPreview(inputs: pi)
                    if entry == 0, !wing {
                        Picker(tx("Roof shape"), selection: $shapeRaw) {
                            Text(RoofTemplate.gable.title).tag(RoofTemplate.gable.rawValue)
                            Text(RoofTemplate.hip.title).tag(RoofTemplate.hip.rawValue)
                        }
                        .pickerStyle(.segmented)
                    }
                } footer: {
                    Text(tx("The plywood layout places every sheet on each slope. The order above uses the area plus waste, so the two counts can differ a little."))
                }
            }
            Section {
                Picker(tx("From"), selection: Binding(get: { entry }, set: { store.endEdit(); entry = $0 })) {
                    Text(tx("Roof size")).tag(0)
                    Text(tx("Area")).tag(1)
                    Text(tx("Count")).tag(2)
                    if !store.roofProjects.isEmpty { Text(tx("Saved roof")).tag(3) }
                }
                .pickerStyle(.segmented)
                inputs
                wasteRow
            }
            if let o { details(o) }
            settingsSection
        }
        .navigationTitle(tx("Material order"))
        .charcoalBackground()
        .toolKeypad(fields)
        .onDisappear { store.toolEdit = nil }
        .onChange(of: store.toolValues["mo.wc"]) { _, q in if let q { waste = max(0, q.value) } }
        .onAppear { adoptOldWing() }
        .onChange(of: wing) { _, _ in adoptOldWing() }
        .onChange(of: store.toolEdit?.key) { _, key in
            guard plain, !perSide else { return }
            if key == "mo.p", v("mo.h") != nil {
                if let w = v("mo.w"), let h = v("mo.h"), let p = QuickRoof.slope(height: h, width: w) { store.toolValues["mo.p"] = Quantity(value: p, dimension: 0) }
                store.toolValues["mo.h"] = nil
            }
            if key == "mo.h" { store.toolValues["mo.p"] = nil }
        }
        .navigationDestination(item: $detailed) { RoofMaterialsView(projectID: $0) }
        .navigationDestination(isPresented: $readingPlan) { SmartBlueprintView(returnToOrder: true) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button(tx("New roof"), systemImage: "square.and.pencil") {
                        if Self.inputKeys.contains(where: { store.toolValues[$0] != nil }) { confirmNew = true } else { newRoof() }
                    }
                    Button(tx("From a blueprint"), systemImage: "doc.text.viewfinder") { store.endEdit(); readingPlan = true }
                } label: { Image(systemName: "plus") }
                .accessibilityLabel(tx("New roof"))
            }
        }
        .confirmationDialog(tx("Start a new roof? The sizes are cleared; waste and material settings stay."),
                            isPresented: $confirmNew, titleVisibility: .visible) {
            Button(tx("New roof"), role: .destructive) { newRoof() }
            Button(tx("From a blueprint")) { newRoof(); readingPlan = true }
        }
    }

    // MARK: Answer

    private func answer(_ o: QuickOrder) -> some View {
        Section {
            AnswerCard(items: [
                AnswerItem(label: tx("Roof surface"), value: store.area(o.sloped)),
                AnswerItem(label: tx("Plywood sheets"), value: "\(o.sheets)", big: true),
                AnswerItem(label: tx("Shingle bundles"), value: "\(o.bundles)", big: true),
            ], share: orderText(o))
        } footer: {
            Text(tx("{0}% waste included. Starter and cap shingles are separate.", store.number(o.waste, places: 0)))
        }
    }

    @ViewBuilder
    private var inputs: some View {
        switch entry {
        case 1:
            Picker(tx("This area is"), selection: $areaKindRaw) {
                Text(tx("The roof surface")).tag(QuickAreaKind.sloped.rawValue)
                Text(tx("Flat, on the plan")).tag(QuickAreaKind.projected.rawValue)
            }
            MeasureField(title: areaKind == .sloped ? tx("Roof surface (sloped)") : tx("Plan area (flat)"), key: "mo.area", kind: .number,
                         suffix: store.isMetric ? " m²" : " ft²")
            if areaKind == .projected { pitchField }
        case 2:
            Picker(tx("I have"), selection: $countKindRaw) {
                Text(tx("Sheets")).tag(QuickCountKind.sheets.rawValue)
                Text(tx("Bundles")).tag(QuickCountKind.bundles.rawValue)
            }
            .pickerStyle(.segmented)
            MeasureField(title: countKind == .sheets ? tx("Sheets") : tx("Bundles"), key: "mo.count", kind: .number)
        case 3:
            Picker(tx("Roof"), selection: $roofID) {
                Text(tx("Pick one")).tag("")
                ForEach(store.roofProjects) { Text($0.name).tag($0.id.uuidString) }
            }
            if let p = store.roofProjects.first(where: { $0.id.uuidString == roofID }) {
                Button(tx("Detailed materials for {0}", p.name)) { detailed = p.id }
            }
        case _ where !wing:
            Picker(tx("Roof shape"), selection: Binding(get: { shapeRaw }, set: { store.endEdit(); shapeRaw = $0 })) {
                Text(RoofTemplate.gable.title).tag(RoofTemplate.gable.rawValue)
                Text(RoofTemplate.hip.title).tag(RoofTemplate.hip.rawValue)
            }
            .pickerStyle(.segmented)
            RoofSizeDiagram(roof: quick, perSide: perSide, parts: wingSizes.map { quick.parts($0) } ?? [], faces: composite)
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            Text(perSide ? tx("Tap a size or a slope to type it.") : tx("Tap a size to type it. Type the slope or the height: the other is worked out."))
                .font(.footnote).foregroundStyle(.secondary)
            if let issue = quick.check, quick.length > 0, quick.width > 0, quick.front > 0 {
                Text(tx(issue.rawValue)).font(.footnote).foregroundStyle(.red)
            }
            Toggle(tx("A different slope on each side"), isOn: Binding(get: { perSide }, set: { on in
                store.endEdit()
                // Keep the slope the height gave.
                if on, let h = v("mo.h"), let w = v("mo.w"), let p = QuickRoof.slope(height: h, width: w) {
                    store.toolValues["mo.p"] = Quantity(value: p, dimension: 0); store.toolValues["mo.h"] = nil
                }
                perSide = on
            })).font(.callout)
            if !perSide {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach([3.0, 4, 5, 6, 7, 8, 9, 10, 12], id: \.self) { p in
                            let on = v("mo.h") == nil && (v("mo.p").map { abs($0 - p) < 1e-9 } ?? false)
                            Button("\(Int(p))/12") {
                                store.endEdit()
                                store.toolValues["mo.h"] = nil
                                store.toolValues["mo.p"] = Quantity(value: p, dimension: 0)
                            }
                            .font(.subheadline.monospacedDigit()).buttonStyle(.bordered).tint(on ? Color.brand : Color.gray)
                        }
                    }
                }
            }
            if let m = RoofComposite.model(composite, length: quick.length, width: quick.width, height: quick.height) {
                NavigationLink { RoofSheathingView(model: m) } label: {
                    Label(tx("See the plywood layout"), systemImage: "square.grid.3x2")
                }
            }
            ForEach(Array(wings.enumerated()), id: \.element.id) { n, w in
                HStack {
                    Text(tx("Wing {0}", "\(n + 1)")).font(.headline)
                    Spacer()
                    Button(role: .destructive) { removeWing(n) } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(tx("Remove"))
                }
                Picker(tx("Side"), selection: Binding(get: { w.side }, set: { s in var all = wings; all[n].side = s; setWings(all) })) {
                    Text(tx("Front")).tag(QuickWing.Side.front)
                    Text(tx("Back")).tag(QuickWing.Side.back)
                    Text(tx("Left")).tag(QuickWing.Side.left)
                    Text(tx("Right")).tag(QuickWing.Side.right)
                }
                .pickerStyle(.segmented)
                Picker(tx("Wing roof"), selection: Binding(get: { w.hip }, set: { h in var all = wings; all[n].hip = h; setWings(all) })) {
                    Text(tx("Gable end")).tag(false)
                    Text(tx("Hip end")).tag(true)
                }
                .pickerStyle(.segmented)
                MeasureField(title: tx("Width along the wall"), key: wk(n, "a"))
                MeasureField(title: tx("Sticks out"), key: wk(n, "o"))
                MeasureField(title: w.side == .front || w.side == .back ? tx("From the left end") : tx("From the front"), key: wk(n, "f"), placeholder: "0")
                MeasureField(title: tx("Slope (per 12)"), key: wk(n, "p"), kind: .number, suffix: "/12", placeholder: tx("Same"))
            }
            Button(tx("Add a wing (L, T or more)"), systemImage: "plus") { addWing() }
            if let wingIssue { Text(wingIssue).font(.footnote).foregroundStyle(.red) }
            if split {
                MeasureField(title: tx("Eave overhang"), key: "mo.eave", placeholder: "0")
                MeasureField(title: tx("Gable overhang"), key: "mo.gable", placeholder: "0")
            } else {
                MeasureField(title: tx("Overhang"), key: "mo.oh", placeholder: "0")
            }
            Toggle(tx("Different eave and gable overhangs"), isOn: $split).font(.callout)
        default:
            MeasureField(title: wing ? tx("Main width") : tx("Width"), key: "mo.w")
            MeasureField(title: tx("Length"), key: "mo.l")
            pitchField
            Toggle(tx("L or T shape (a wing)"), isOn: Binding(get: { wing }, set: { store.endEdit(); wing = $0 })).font(.callout)
            if wing {
                MeasureField(title: tx("Wing width"), key: "mo.ww")
                MeasureField(title: tx("Wing sticks out"), key: "mo.wp")
                MeasureField(title: tx("Wing pitch"), key: "mo.wpitch", kind: .number, suffix: " / 12", placeholder: tx("Same"))
                if let l = v("mo.l"), let ww = v("mo.ww"), ww > l {
                    Text(tx("The wing can't be wider than the main length ({0}).", store.length(l))).font(.footnote).foregroundStyle(.red)
                }
                Text(tx("Main width is the main part only. The wing sticks out past its wall.")).font(.footnote).foregroundStyle(.secondary)
            }
            if split {
                MeasureField(title: tx("Eave overhang"), key: "mo.eave", placeholder: "0")
                MeasureField(title: tx("Gable overhang"), key: "mo.gable", placeholder: "0")
            } else {
                MeasureField(title: tx("Overhang"), key: "mo.oh", placeholder: "0")
            }
            Toggle(tx("Different eave and gable overhangs"), isOn: $split).font(.callout)
        }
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

    private var wasteRow: some View {
        HStack(spacing: 6) {
            Text(tx("Waste")).font(.callout)
            Spacer(minLength: 4)
            ForEach([0.0, 5, 10, 15, 20], id: \.self) { w in
                let on = abs(waste - w) < 1e-9
                Button { store.endEdit(); waste = w; store.toolValues["mo.wc"] = nil } label: {
                    Text("\(Int(w))%").font(.footnote.weight(.semibold).monospacedDigit()).lineLimit(1).fixedSize()
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .background(Capsule().fill(on ? Color.brand.opacity(0.3) : Color.white.opacity(0.08)))
                        .foregroundStyle(on ? Color.brand : .primary)
                }
                .buttonStyle(.plain)
            }
            Button { store.beginEdit("mo.wc", title: tx("Waste %"), kind: .number) } label: { Image(systemName: "ellipsis") }
                .buttonStyle(.bordered).tint(![0.0, 5, 10, 15, 20].contains(waste) ? Color.brand : Color.gray)
                .accessibilityLabel(tx("Other waste"))
        }
    }

    private func details(_ o: QuickOrder) -> some View {
        Section {
            if let p = o.projected { CopyRow(title: tx("Plan area"), value: store.area(p)) }
            CopyRow(title: tx("Roof surface"), value: store.area(o.sloped))
            CopyRow(title: tx("Roofing squares"), value: store.number(o.sloped / 14_400, places: 2))
            CopyRow(title: tx("Sheets, without waste"), value: "\(o.minimumSheets)")
            CopyRow(title: tx("Bundles, without waste"), value: "\(o.minimumBundles)")
        } footer: {
            Text(tx("Sheets bought with waste don't all end up on the roof: offcuts are part of the order."))
        }
    }

    private var settingsSection: some View {
        Section {
            DisclosureGroup(tx("Material settings"), isExpanded: $showSettings) {
                Picker(tx("Sheet"), selection: $sheetRaw) {
                    Text("4 × 8").tag("4x8"); Text("4 × 9").tag("4x9"); Text("4 × 10").tag("4x10")
                    Text("1220 × 2440").tag("1220"); Text(tx("Custom")).tag("custom")
                }
                if sheetRaw == "custom" {
                    MeasureField(title: tx("Sheet width"), key: "mo.sw")
                    MeasureField(title: tx("Sheet length"), key: "mo.sl")
                }
                MeasureField(title: tx("Bundle covers"), key: "mo.cov", kind: .number,
                             suffix: store.isMetric ? " m²" : " ft²", placeholder: store.isMetric ? "2.97 m²" : "32 ft²")
                Text(tx("{0} bundles per square", store.number(settings.bundlesPerSquare, places: 2))).font(.caption).foregroundStyle(.secondary)
                MeasureField(title: tx("Extra sheets"), key: "mo.rs", kind: .number, placeholder: "0")
                MeasureField(title: tx("Extra bundles"), key: "mo.rb", kind: .number, placeholder: "0")
            }
        } footer: {
            if showSettings { Text(tx("A generic bundle covers 32 ft², like a 4 × 8 sheet. Use your product's coverage (some are 33 1/3 ft²).")) }
        }
    }

    private func orderText(_ o: QuickOrder) -> String {
        let s = settings
        let sheet = store.isMetric ? store.length(s.sheetWidth) + " × " + store.length(s.sheetLength)
                                   : "\(Int(s.sheetWidth / 12)) × \(Int(s.sheetLength / 12))"
        return [tx("Roof order"),
                tx("Roof surface {0} ({1}% waste)", store.area(o.sloped), store.number(o.waste, places: 0)),
                tx("Plywood / OSB {0}: {1} sheets", sheet, "\(o.sheets)"),
                tx("Shingles ({0} per bundle): {1} bundles", store.area(s.bundleCoverage), "\(o.bundles)"),
                tx("Starter and caps not included.")].joined(separator: "\n")
    }
}

// MARK: - Answer card

struct AnswerItem: Identifiable {
    var id: String { label }
    var label: String
    var value: String
    var big = false
}

/// The answer, first: the numbers you came for, big. Tap one to copy it; share them all.
struct AnswerCard: View {
    let items: [AnswerItem]
    var share: String?
    /// The copy-all button's title; "Copy order" when nil.
    var shareTitle: String?
    @State private var copied: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Long values (an area, a size pair) get a full row; the rest sit side by side.
            ForEach(items.filter { $0.value.count > 10 }) { cell($0) }
            HStack(alignment: .top, spacing: 10) {
                ForEach(items.filter { $0.value.count <= 10 }) { cell($0) }
            }
            if let share {
                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = share
                        Ads.shared.afterResult()
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        copied = "all"
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if copied == "all" { copied = nil } }
                    } label: {
                        Text(copied == "all" ? tx("Copied") : (shareTitle ?? tx("Copy order"))).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).tint(Color.brand).foregroundStyle(.black)
                    ShareLink(item: share) { Image(systemName: "square.and.arrow.up").padding(.vertical, 6) }
                        .simultaneousGesture(TapGesture().onEnded { Ads.shared.afterResult() })
                        .buttonStyle(.bordered)
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
    }

    private func cell(_ item: AnswerItem) -> some View {
        Button {
            UIPasteboard.general.string = item.value
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Ads.shared.afterResult()
            copied = item.label
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if copied == item.label { copied = nil } }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(copied == item.label ? tx("Copied") : item.label).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(item.value)
                    .font(item.big ? .system(size: 34, weight: .bold, design: .rounded) : .title2.weight(.semibold))
                    .foregroundStyle(Color.brand).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .accessibilityHint(tx("Copies it"))
    }
}

// MARK: - Read blueprint

enum SmartBlueprintReader {
    /// Every line of text on each page with its box (in the page image's pixels) and whether it reads up the page.
    static func texts(_ b: RoofBlueprint) async -> [PlanText] {
        var out: [PlanText] = []
        var scanned: [Int] = []
        let doc = b.isPDF ? PDFDocument(url: BlueprintFiles.url(b)) : nil
        for page in 0..<min(b.pageCount, 40) {
            guard let img = BlueprintFiles.image(b, page: page) else { continue }
            if let p = doc?.page(at: page), let text = p.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                out += pdfLines(p, text: text, page: page + 1, imageWidth: img.size.width)
                continue
            }
            guard let cg = img.cgImage else { continue }
            out += await ocr(cg, page: page + 1)
            scanned.append(page)
        }
        // The PDF's own text gave no size or pitch at all (a drawing font that doesn't come back as text):
        // read every page as a picture instead.
        if doc != nil, scanned.isEmpty,
           !out.contains(where: { !RoofPlanReader.lengths($0.text).isEmpty || !RoofPlanReader.pitches($0.text).isEmpty }) {
            out = []
            for page in 0..<min(b.pageCount, 40) {
                guard let cg = BlueprintFiles.image(b, page: page)?.cgImage else { continue }
                out += await ocr(cg, page: page + 1)
                scanned.append(page)
            }
        }
        // Scanned pages and photos: dimension text is only a few pixels tall at page size, so the plan pages
        // (any page when none is titled) are read again in pieces at full detail.
        let kinds = Dictionary(grouping: out, by: \.page).mapValues { RoofPlanReader.pageKind($0) }
        var again = scanned.filter { [PlanPageKind.roofPlan, .floorPlan].contains(kinds[$0 + 1] ?? .other) }
        if again.isEmpty { again = scanned.filter { (kinds[$0 + 1] ?? .other) == .other } }
        for page in again.prefix(6) {
            guard let big = detailed(b, page: page) else { continue }
            let fine = await tiles(big.image, page: page + 1, back: big.back)
            let coarse = out.filter { $0.page == page + 1 }
            out += fine.filter { f in !coarse.contains { $0.text == f.text && abs($0.x - f.x) < 12 && abs($0.y - f.y) < 12 } }
        }
        return out
    }

    /// The PDF's own text, line by line, with each line's box turned the way the page is shown (AutoCAD sheets are
    /// often stored sideways). A line whose box can't be found is kept, without a box.
    private static func pdfLines(_ p: PDFPage, text: String, page: Int, imageWidth: CGFloat) -> [PlanText] {
        let r = p.bounds(for: .mediaBox)
        let rotation = ((p.rotation % 360) + 360) % 360
        let shownWidth = rotation % 180 == 0 ? r.width : r.height
        let k = imageWidth / shownWidth
        var out: [PlanText] = []
        let ns = text as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { line, range, _, _ in
            guard let line, !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            var bb = p.selection(for: range)?.bounds(for: p) ?? .zero
            if bb.isEmpty {
                let a = p.characterBounds(at: range.location), z = p.characterBounds(at: range.location + range.length - 1)
                bb = a.union(z)
            }
            // Page space (y up) → as shown (y down), for 0, 90, 180, 270 degrees clockwise.
            let px = bb.minX - r.minX, py = bb.minY - r.minY, w = bb.width, h = bb.height
            let box: CGRect
            switch rotation {
            case 90: box = CGRect(x: py, y: px, width: h, height: w)
            case 180: box = CGRect(x: r.width - px - w, y: py, width: w, height: h)
            case 270: box = CGRect(x: r.height - py - h, y: r.width - px - w, width: h, height: w)
            default: box = CGRect(x: px, y: r.height - py - h, width: w, height: h)
            }
            let vertical = box.height > box.width * 1.5 && line.count > 2
            out.append(PlanText(text: line, page: page, x: box.minX * k, y: box.minY * k, w: box.width * k, h: box.height * k,
                                vertical: vertical))
        }
        return out
    }

    /// The page at about 3× the page image, and how to get back to page-image pixels.
    private static func detailed(_ b: RoofBlueprint, page: Int) -> (image: CGImage, back: Double)? {
        let long = BlueprintFiles.longSide * 3
        if b.isPDF {
            guard let doc = PDFDocument(url: BlueprintFiles.url(b)), let p = doc.page(at: page) else { return nil }
            let r = p.bounds(for: .mediaBox)
            let size = p.rotation % 180 != 0 ? CGSize(width: r.height, height: r.width) : r.size
            let k = long / max(size.width, size.height)
            guard let cg = p.thumbnail(of: CGSize(width: size.width * k, height: size.height * k), for: .mediaBox).cgImage else { return nil }
            return (cg, Double(BlueprintFiles.longSide) / Double(max(cg.width, cg.height)))
        }
        // A photo: its own pixels (upright), no bigger than 3× the page image.
        guard let raw = UIImage(contentsOfFile: BlueprintFiles.url(b).path) else { return nil }
        let k = min(1, long / max(raw.size.width, raw.size.height))
        let size = CGSize(width: (raw.size.width * k).rounded(), height: (raw.size.height * k).rounded())
        guard max(size.width, size.height) > BlueprintFiles.longSide * 1.2 else { return nil }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: format).image { _ in raw.draw(in: CGRect(origin: .zero, size: size)) }
        guard let cg = img.cgImage else { return nil }
        return (cg, Double(BlueprintFiles.longSide) / Double(max(cg.width, cg.height)))
    }

    /// Reads a big image in overlapping pieces; boxes come back in page-image pixels.
    private static func tiles(_ cg: CGImage, page: Int, back: Double) async -> [PlanText] {
        let W = cg.width, H = cg.height, tile = 2200, overlap = 320
        var out: [PlanText] = []
        var y = 0
        while y < H {
            var x = 0
            while x < W {
                let rect = CGRect(x: x, y: y, width: min(tile, W - x), height: min(tile, H - y))
                if let piece = cg.cropping(to: rect) {
                    for t in await ocr(piece, page: page) {
                        let moved = PlanText(text: t.text, page: page, x: (t.x + Double(x)) * back, y: (t.y + Double(y)) * back,
                                             w: t.w * back, h: t.h * back, vertical: t.vertical)
                        // Pieces overlap: the same words twice in the same place count once.
                        if !out.contains(where: { $0.text == moved.text && abs($0.x - moved.x) < 12 && abs($0.y - moved.y) < 12 }) {
                            out.append(moved)
                        }
                    }
                }
                if x + tile >= W { break }
                x += tile - overlap
            }
            if y + tile >= H { break }
            y += tile - overlap
        }
        return out
    }

    /// Text read on the phone; rotated words come back as vertical text.
    static func ocr(_ cg: CGImage, page: Int) async -> [PlanText] {
        await withCheckedContinuation { cont in
            let request = VNRecognizeTextRequest { req, _ in
                let W = Double(cg.width), H = Double(cg.height)
                let out: [PlanText] = ((req.results as? [VNRecognizedTextObservation]) ?? []).compactMap { o in
                    guard let s = o.topCandidates(1).first?.string else { return nil }
                    let bb = o.boundingBox
                    return PlanText(text: s, page: page, x: bb.minX * W, y: (1 - bb.maxY) * H, w: bb.width * W, h: bb.height * H,
                                    vertical: bb.height * H > bb.width * W * 1.5 && s.count > 2)
                }
                cont.resume(returning: out)
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US", "fr-FR"]
            DispatchQueue.global(qos: .userInitiated).async {
                do { try VNImageRequestHandler(cgImage: cg).perform([request]) } catch { cont.resume(returning: []) }
            }
        }
    }
}

/// Import a plan, read its written dimensions, check what was found, get materials (or a roof to frame).
struct SmartBlueprintView: View {
    @Environment(CalculatorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Opened from Material order: "Open in Material order" goes back to it with the sizes filled in.
    var returnToOrder = false
    @AppStorage("mo.waste") private var waste = 10.0
    @State private var importing = false
    @State private var photo: PhotosPickerItem?
    @State private var blueprint: RoofBlueprint?
    @State private var reading: RoofPlanReading?
    /// Everything read off the plans, to show when no size was found.
    @State private var readTexts: [PlanText] = []
    @State private var busy = false
    @State private var failed = false
    @State private var shown: PlanText?
    @State private var shape = RoofTemplate.gable
    @State private var openedRoof: UUID?
    @State private var tracing: UUID?
    @State private var toOrder = false
    /// 0 rectangle, 1 L, 2 T.
    @AppStorage("pb.shape") private var outline = 0

    private func v(_ k: String) -> Double? { store.toolValues[k]?.value }

    /// Each value: yours if you changed it, otherwise what the plan says.
    private func value(_ key: String, _ p: PlanValue?) -> (Double?, PlanValueStatus) {
        if let mine = v(key) { return (mine, .corrected) }
        return (p?.value, p?.status ?? .missing)
    }

    var body: some View {
        let r = reading
        let L = value("pb.l", r?.length), W = value("pb.w", r?.width), P = value("pb.p", r?.pitch), O = value("pb.oh", r?.overhang)
        let ww = outline > 0 ? v("pb.ww") : nil, wp = outline > 0 ? v("pb.wp") : nil
        let area: (projected: Double, sloped: Double)? = {
            guard let l = L.0, let w = W.0, let p = P.0, L.1 != .conflicting, W.1 != .conflicting, P.1 != .conflicting else { return nil }
            if outline > 0 {
                // Overall width on the plan includes the wing: the main part is what's left.
                guard let ww, let wp, min(w, l) - wp > 0 else { return nil }
                return QuickOrder.footprint(width: min(w, l) - wp, length: max(w, l), pitch: p, eave: O.0 ?? 0, gable: O.0 ?? 0,
                                            wingWidth: ww, wingProjection: wp)
            }
            return QuickOrder.footprint(width: min(w, l), length: max(w, l), pitch: p, eave: O.0 ?? 0, gable: O.0 ?? 0)
        }()
        let order = area.flatMap { QuickOrder.make(sloped: $0.sloped, projected: $0.projected, waste: waste, QuickOrderPrefs.settings(store)) }
        Form {
            if let order {
                Section {
                    AnswerCard(items: [AnswerItem(label: tx("Roof surface"), value: store.area(order.sloped)),
                                       AnswerItem(label: tx("Plywood sheets"), value: "\(order.sheets)", big: true),
                                       AnswerItem(label: tx("Shingle bundles"), value: "\(order.bundles)", big: true)])
                } footer: { Text(tx("From the plan's written dimensions, {0}% waste. Check the values below before ordering.", store.number(waste, places: 0))) }
            }
            Section {
                Button { importing = true } label: { Label(blueprint == nil ? tx("Choose a PDF or image") : tx("Choose another plan"), systemImage: "doc") }
                PhotosPicker(selection: $photo, matching: .images) { Label(tx("Choose a photo or screenshot"), systemImage: "photo") }
                if busy { HStack { ProgressView(); Text(tx("Reading the plans…")).foregroundStyle(.secondary) } }
                if failed { Text(tx("That file couldn't be opened.")).foregroundStyle(.red) }
            } footer: {
                if reading == nil { Text(tx("Reads the written dimensions on your phone: no scale to set, nothing to trace, nothing sent anywhere.")) }
            }
            if let r, r.length.value == nil, r.width.value == nil, r.pitch.value == nil {
                Section {
                    Label(tx("No sizes could be read on this plan."), systemImage: "doc.text.magnifyingglass").font(.headline)
                    Text(r.lineCount == 0
                         ? tx("No text was found on it. Try a sharper photo, or a screenshot zoomed in on the roof plan.")
                         : tx("Text was found ({0} lines), but no sizes like 40'-0\" or 12 192 mm. Try a screenshot zoomed in on the roof plan, or enter the sizes below.", "\(r.lineCount)"))
                        .font(.callout).foregroundStyle(.secondary)
                    if !readTexts.isEmpty {
                        DisclosureGroup(tx("See the text it found")) {
                            ForEach(Array(readTexts.prefix(150).enumerated()), id: \.offset) { _, t in
                                Text("p\(t.page)  " + t.text).font(.caption.monospaced()).textSelection(.enabled)
                            }
                        }
                        .font(.callout)
                    }
                }
            }
            if let r {
                Section {
                    found(tx("Length"), key: "pb.l", L, r.length.source, r.length.others)
                    found(tx("Width"), key: "pb.w", W, r.width.source, r.width.others)
                    found(tx("Pitch"), key: "pb.p", P, r.pitch.source, r.pitch.others, pitch: true)
                    found(tx("Overhang"), key: "pb.oh", O, r.overhang.source, r.overhang.others)
                } header: { Text(tx("Found on the plans")) } footer: {
                    Text(tx("Tap a value to see where it came from. Lengths are taken as the wall lines; the overhang is added all around.")
                         + (r.guessedPages && r.length.value != nil ? " " + tx("No page is titled roof plan or floor plan: check these are the building's overall sizes.") : "")
                         + (r.notToScale ? " " + tx("The plans say not to scale: only written dimensions are used.") : ""))
                }
                wingSection(r, overallWidth: W.0.flatMap { w in L.0.map { min(w, $0) } })
                Section {
                    Button(returnToOrder ? tx("Use these sizes") : tx("Open in Material order"),
                           systemImage: returnToOrder ? "checkmark.circle" : "shippingbox") { sendToOrder(L.0, W.0, P.0, O.0) }
                        .disabled(area == nil)
                    if !returnToOrder {
                    if area != nil, let l = L.0, let w = W.0, let p = P.0 {
                        let wp = outline > 0 ? v("pb.wp") : nil
                        QuickRoofPreview(inputs: QuickRoofPreview.inputs(width: min(l, w) - (wp ?? 0), length: max(l, w), pitch: p,
                                                                         eave: O.0 ?? 0, gable: O.0 ?? 0, shape: shape,
                                                                         wingWidth: outline > 0 ? v("pb.ww") : nil, wingProjection: wp,
                                                                         ell: outline == 1))
                    }
                    if outline == 0 {
                        Picker(tx("Roof shape"), selection: $shape) {
                            Text(RoofTemplate.gable.title).tag(RoofTemplate.gable)
                            Text(RoofTemplate.hip.title).tag(RoofTemplate.hip)
                        }
                    }
                    Button(tx("Make a roof to frame"), systemImage: "ruler") { makeRoof(L.0, W.0, P.0, O.0) }
                        .disabled(area == nil)
                    if let b = blueprint {
                        Button(tx("Trace it instead (advanced)"), systemImage: "hand.draw") { trace(b) }
                    }
                    }
                } footer: {
                    if area == nil {
                        Text(missingText(L, W, P)).foregroundStyle(.orange)
                    } else if returnToOrder {
                        Text(tx("Check the sizes, then use them. You can still change them after."))
                    } else {
                        Text(tx("Framing needs more than the plans' overall sizes: check the roof it makes."))
                    }
                }
            }
        }
        .navigationTitle(tx("Read blueprint"))
        .charcoalBackground()
        .toolKeypad([ToolField(key: "pb.l", title: tx("Length")), ToolField(key: "pb.w", title: tx("Width")),
                     ToolField(key: "pb.p", title: tx("Pitch (per 12)"), kind: .number), ToolField(key: "pb.oh", title: tx("Overhang"))]
                    + (outline > 0 ? [ToolField(key: "pb.ww", title: tx("Wing width")), ToolField(key: "pb.wp", title: tx("Wing sticks out"))] : []))
        .onDisappear { store.toolEdit = nil }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                load(data, name: url.deletingPathExtension().lastPathComponent, ext: url.pathExtension.isEmpty ? "pdf" : url.pathExtension)
            } else { failed = true }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data), let jpg = img.jpegData(compressionQuality: 0.92) {
                    load(jpg, name: tx("Photo"), ext: "jpg")
                } else { failed = true }
                photo = nil
            }
        }
        .sheet(item: Binding(get: { shown.map(SourceRef.init) }, set: { shown = $0?.text })) { ref in
            if let b = blueprint { SourceView(blueprint: b, text: ref.text) }
        }
        .navigationDestination(item: $openedRoof) { RoofProjectView(id: $0) }
        .navigationDestination(item: $tracing) { RoofTraceView(projectID: $0) }
        .navigationDestination(isPresented: $toOrder) { QuickMaterialOrderView() }
    }

    /// Why the buttons are off: what's still missing or needs picking.
    private func missingText(_ L: (Double?, PlanValueStatus), _ W: (Double?, PlanValueStatus), _ P: (Double?, PlanValueStatus)) -> String {
        var need: [String] = []
        for (name, x) in [(tx("Length"), L), (tx("Width"), W), (tx("Pitch"), P)] where x.0 == nil || x.1 == .conflicting {
            need.append(name)
        }
        if need.isEmpty { return tx("Fill in the wing's width and how far it sticks out.") }
        return tx("To continue, pick or enter: {0}.", need.joined(separator: ", "))
    }

    /// The size or pitch a line on the plan gives.
    private func candidate(_ t: PlanText, pitch: Bool) -> Double? {
        pitch ? RoofPlanReader.pitches(t.text).first : RoofPlanReader.lengths(t.text).max()
    }

    private func found(_ title: String, key: String, _ v: (Double?, PlanValueStatus), _ source: PlanText?, _ others: [PlanText], pitch: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Button {
                    store.beginEdit(key, title: title, kind: pitch ? .number : .length)
                } label: {
                    Text(v.0.map { pitch ? store.number($0, places: 2) + " / 12" : store.length($0) } ?? tx("Enter it"))
                        .foregroundStyle(v.0 == nil ? Color.orange : Color.brand).monospacedDigit()
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 6) {
                statusChip(v.1)
                if let s = source, v.1 != .corrected {
                    Button { shown = s } label: {
                        Text("“" + s.text + "” · " + tx("page {0}", "\(s.page)")).font(.caption.monospaced()).lineLimit(1)
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            if v.1 == .conflicting {
                // Pick the right one: the plan's first guess or any other one found.
                Text(tx("Tap the right one to use it:")).font(.caption.weight(.semibold)).foregroundStyle(.red)
                ForEach(Array(([source].compactMap { $0 } + others).enumerated()), id: \.offset) { _, o in
                    if let x = candidate(o, pitch: pitch) {
                        Button { store.endEdit(); store.toolValues[key] = Quantity(value: x, dimension: pitch ? 0 : 1) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "circle").font(.caption)
                                Text((pitch ? store.number(x, places: 2) + " / 12" : store.length(x)) + " · " + tx("page {0}", "\(o.page)"))
                                    .font(.callout.monospacedDigit())
                            }
                        }
                        .buttonStyle(.plain).foregroundStyle(Color.brand)
                        .contextMenu { Button(tx("Show on the plan"), systemImage: "doc.text.magnifyingglass") { shown = o } }
                    }
                }
            }
        }
    }

    /// Rectangle, L or T. For an L or T, the wing's width and how far it sticks out, picked from the plan's other lengths.
    @ViewBuilder
    private func wingSection(_ r: RoofPlanReading, overallWidth: Double?) -> some View {
        Section {
            Picker(tx("Shape"), selection: Binding(get: { outline }, set: { store.endEdit(); outline = $0 })) {
                Text(tx("Rectangle")).tag(0)
                Text("L").tag(1)
                Text("T").tag(2)
            }
            .pickerStyle(.segmented)
            if outline > 0 {
                wingRow(tx("Wing width"), key: "pb.ww", r.otherLengths)
                wingRow(tx("Wing sticks out"), key: "pb.wp", r.otherLengths)
                if let ow = overallWidth, let wp = v("pb.wp") {
                    if ow - wp > 0 {
                        Text(tx("Main part: {0} wide ({1} overall − {2})", store.length(ow - wp), store.length(ow), store.length(wp)))
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text(tx("The wing sticks out more than the overall width.")).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
        } footer: {
            if outline > 0 { Text(tx("The width on the plans is taken as the overall, wing included. Tap a length found on the plans or type it.")) }
        }
    }

    private func wingRow(_ title: String, key: String, _ found: [PlanValue]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Button { store.beginEdit(key, title: title, kind: .length) } label: {
                    Text(v(key).map { store.length($0) } ?? tx("Enter it"))
                        .foregroundStyle(v(key) == nil ? Color.orange : Color.brand).monospacedDigit()
                }
                .buttonStyle(.plain)
            }
            if !found.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(found.enumerated()), id: \.offset) { _, f in
                            if let x = f.value {
                                let on = v(key).map { abs($0 - x) < 0.06 } ?? false
                                Button(store.length(x)) { store.endEdit(); store.toolValues[key] = Quantity(value: x, dimension: 1) }
                                    .font(.footnote.monospacedDigit()).buttonStyle(.bordered).tint(on ? Color.brand : Color.gray)
                            }
                        }
                    }
                }
            }
        }
    }

    private func statusChip(_ s: PlanValueStatus) -> some View {
        let (text, colour): (String, Color) = {
            switch s {
            case .extracted: return (tx("Read from the plan"), .green)
            case .needsReview: return (tx("Check"), .orange)
            case .missing: return (tx("Not on the plans"), .orange)
            case .conflicting: return (tx("Plans disagree"), .red)
            case .corrected: return (tx("Changed by you"), Color.brand)
            }
        }()
        return Text(text).font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(colour.opacity(0.2))).foregroundStyle(colour)
    }

    private func load(_ data: Data, name: String, ext: String) {
        guard let b = BlueprintFiles.save(data, name: name, ext: ext) else { failed = true; return }
        failed = false
        blueprint = b
        reading = nil
        for k in ["pb.l", "pb.w", "pb.p", "pb.oh", "pb.ww", "pb.wp"] { store.toolValues[k] = nil }
        busy = true
        Task {
            let texts = await SmartBlueprintReader.texts(b)
            readTexts = texts
            reading = RoofPlanReader.read(texts)
            busy = false
        }
    }

    private func sendToOrder(_ l: Double?, _ w: Double?, _ p: Double?, _ oh: Double?) {
        guard let l, let w, let p else { return }
        store.endEdit()
        let wp = outline > 0 ? v("pb.wp") : nil
        store.toolValues["mo.l"] = Quantity(value: max(l, w), dimension: 1)
        store.toolValues["mo.w"] = Quantity(value: min(l, w) - (wp ?? 0), dimension: 1)
        UserDefaults.standard.set(outline > 0, forKey: "mo.wing")
        UserDefaults.standard.set(outline != 2, forKey: "mo.ell")
        store.toolValues["mo.ww"] = outline > 0 ? store.toolValues["pb.ww"] : nil
        store.toolValues["mo.wp"] = outline > 0 ? store.toolValues["pb.wp"] : nil
        store.toolValues["mo.wpitch"] = nil
        store.toolValues["mo.p"] = Quantity(value: p, dimension: 0)
        store.toolValues["mo.oh"] = oh.map { Quantity(value: $0, dimension: 1) }
        UserDefaults.standard.set(0, forKey: "mo.entry")
        UserDefaults.standard.set(false, forKey: "mo.split")
        if returnToOrder { dismiss() } else { toOrder = true }
    }

    private func makeRoof(_ l: Double?, _ w: Double?, _ p: Double?, _ oh: Double?) {
        guard let l, let w, let p else { return }
        store.endEdit()
        let wp = outline > 0 ? v("pb.wp") : nil, ww = outline > 0 ? v("pb.ww") : nil
        let id = store.newRoof(outline > 0 ? .wing : shape)
        store.updateRoof(id) { r in
            r.name = blueprint?.name ?? r.name
            r.inputs.length = max(l, w)
            r.inputs.width = min(l, w) - (wp ?? 0)
            if outline > 0 {
                r.inputs.wingWidth = ww
                r.inputs.wingLength = wp
                // An L sits flush with an end; a T is centred.
                r.inputs.wingOffset = outline == 1 ? 0 : nil
            }
            r.inputs.pitch = p
            r.inputs.eave1 = oh ?? 0; r.inputs.eave2 = oh ?? 0
            r.inputs.gable1 = oh ?? 0; r.inputs.gable2 = oh ?? 0
            if let b = blueprint { r.blueprints = [b] }
        }
        store.loadRoof(id)
        openedRoof = id
    }

    private func trace(_ b: RoofBlueprint) {
        let id = store.newRoof(.custom)
        store.updateRoof(id) { p in
            p.name = b.name
            p.blueprints = [b]
            var t = TracedRoof()
            t.blueprint = b.id
            t.scale = 0
            p.inputs.traced = t
        }
        tracing = id
    }
}

private struct SourceRef: Identifiable {
    let text: PlanText
    var id: String { "\(text.page)-\(text.x)-\(text.y)-\(text.text)" }
}

/// The plan page with the text a value came from boxed.
struct SourceView: View {
    @Environment(\.dismiss) private var dismiss
    let blueprint: RoofBlueprint
    let text: PlanText

    var body: some View {
        NavigationStack {
            Group {
                if let img = BlueprintFiles.image(blueprint, page: text.page - 1) {
                    ZoomableDrawing {
                        GeometryReader { geo in
                            let k = min(geo.size.width / img.size.width, geo.size.height / img.size.height)
                            let ox = (geo.size.width - img.size.width * k) / 2, oy = (geo.size.height - img.size.height * k) / 2
                            ZStack(alignment: .topLeading) {
                                Image(uiImage: img).resizable().frame(width: img.size.width * k, height: img.size.height * k)
                                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                                Rectangle().stroke(Color.brand, lineWidth: 3)
                                    .background(Color.brand.opacity(0.2))
                                    .frame(width: max(12, text.w * k + 8), height: max(12, text.h * k + 8))
                                    .position(x: ox + (text.x + text.w / 2) * k, y: oy + (text.y + text.h / 2) * k)
                            }
                        }
                    }
                } else {
                    Text(tx("That page couldn't be shown.")).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("“" + text.text + "” · " + tx("page {0}", "\(text.page)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tx("Done")) { dismiss() } } }
            .background(Color.charcoal)
        }
    }
}

// MARK: - Notes

/// Problems that make a number wrong stay in red; everything else folds into one "notes" line.
struct IssueList: View {
    let blocking: [String]
    let notes: [String]
    @State private var open = false

    var body: some View {
        ForEach(blocking, id: \.self) { t in
            Label(t, systemImage: "exclamationmark.octagon.fill").font(.footnote).foregroundStyle(.red)
        }
        if notes.count == 1 {
            Label(notes[0], systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
        } else if notes.count > 1 {
            DisclosureGroup(isExpanded: $open) {
                ForEach(notes, id: \.self) { t in Text(t).font(.footnote).foregroundStyle(.secondary) }
            } label: {
                Label(tx("{0} notes", "\(notes.count)"), systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
