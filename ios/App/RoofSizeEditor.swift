import SwiftUI

// The roof's sizes, typed on its 3D picture, shared by New roof and Material order (same boxes, mo.*):
// gable or hip, one slope or one per side, any number of wings, overhangs.

/// Everything worked out from the boxes.
struct RoofSizeState {
    let store: CalculatorStore
    let hip: Bool
    let perSide: Bool
    let split: Bool
    let wings: [QuickWing]

    static let wingKeys = ["a", "o", "f", "p"]
    static func wk(_ n: Int, _ k: String) -> String { "mo.g\(n).\(k)" }
    static func decode(_ json: String) -> [QuickWing] { (try? JSONDecoder().decode([QuickWing].self, from: Data(json.utf8))) ?? [] }
    static func encode(_ w: [QuickWing]) -> String { (try? JSONEncoder().encode(w)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }

    /// From the saved settings (the views that use this also watch them, so they redraw).
    static func current(_ store: CalculatorStore) -> RoofSizeState {
        let d = UserDefaults.standard
        return RoofSizeState(store: store, hip: d.string(forKey: "mo.shape") == RoofTemplate.hip.rawValue,
                             perSide: d.bool(forKey: "mo.perSide"), split: d.bool(forKey: "mo.split"),
                             wings: decode(d.string(forKey: "mo.wings") ?? ""))
    }

    private func v(_ k: String) -> Double? { store.toolValues[k]?.value }

    var quick: QuickRoof { QuickRoof.typed(store, hip: hip, perSide: perSide, split: split) }

    var wingSizes: [(wing: QuickWing, along: Double, out: Double, from: Double, slope: Double?)]? {
        var out: [(wing: QuickWing, along: Double, out: Double, from: Double, slope: Double?)] = []
        for (n, w) in wings.enumerated() {
            guard let a = v(Self.wk(n, "a")), let o = v(Self.wk(n, "o")), a > 0, o > 0 else { return nil }
            out.append((w, a, o, v(Self.wk(n, "f")) ?? 0, v(Self.wk(n, "p"))))
        }
        return out
    }

    var wingIssue: String? {
        guard let ws = wingSizes else { return nil }
        let q = quick
        for (n, w) in ws.enumerated() {
            let wall = (w.wing.side == .front || w.wing.side == .back) ? q.length : q.width
            if wall > 0, w.from + w.along > wall + 1e-6 { return tx("Wing {0} goes past the end of the wall it's on.", "\(n + 1)") }
        }
        return nil
    }

    var parts: [RoofPartSpec] { wingSizes.map { quick.parts($0) } ?? [] }

    /// The roof's planes, wings and valleys included (empty until the sizes work).
    var composite: [RoofCompositeFace] {
        let q = quick
        guard q.check == nil, let ws = wingSizes, wingIssue == nil else { return [] }
        return RoofComposite.faces(q.parts(ws))
    }

    var area: (projected: Double, sloped: Double)? {
        let f = composite
        guard !f.isEmpty else { return nil }
        return (f.reduce(0) { $0 + $1.projected }, f.reduce(0) { $0 + $1.sloped })
    }

    var model: RoofModel? {
        let q = quick
        return RoofComposite.model(composite, length: q.length, width: q.width, height: q.height)
    }

    var fields: [ToolField] {
        var f = [ToolField(key: "mo.l", title: tx("Length")), ToolField(key: "mo.w", title: tx("Width"))]
        if perSide {
            f += [ToolField(key: "mo.p", title: tx("Front slope (per 12)"), kind: .number),
                  ToolField(key: "mo.p2", title: tx("Back slope (per 12)"), kind: .number, optional: true)]
            if hip { f.append(ToolField(key: "mo.pe", title: tx("End slope (per 12)"), kind: .number, optional: true)) }
        } else if v("mo.h") != nil {
            f.append(ToolField(key: "mo.h", title: tx("Height, plate to ridge")))
        } else {
            f.append(ToolField(key: "mo.p", title: tx("Slope (per 12)"), kind: .number))
        }
        for n in wings.indices {
            let name = tx("Wing {0}", "\(n + 1)") + " · "
            f += [ToolField(key: Self.wk(n, "a"), title: name + tx("width along the wall")), ToolField(key: Self.wk(n, "o"), title: name + tx("sticks out")),
                  ToolField(key: Self.wk(n, "f"), title: name + tx("from the start of the wall"), optional: true),
                  ToolField(key: Self.wk(n, "p"), title: name + tx("slope (per 12)"), kind: .number, optional: true)]
        }
        f += split ? [ToolField(key: "mo.eave", title: tx("Eave overhang"), optional: true), ToolField(key: "mo.gable", title: tx("Gable overhang"), optional: true)]
                   : [ToolField(key: "mo.oh", title: tx("Overhang"), optional: true)]
        return f
    }

    /// Clears the roof's sizes and wings.
    static func clear(_ store: CalculatorStore) {
        for k in ["mo.w", "mo.l", "mo.p", "mo.oh", "mo.eave", "mo.gable", "mo.ww", "mo.wp", "mo.wpitch", "mo.p2", "mo.pe", "mo.h"] { store.toolValues[k] = nil }
        for k in store.toolValues.keys where k.hasPrefix("mo.g") && k != "mo.gable" { store.toolValues[k] = nil }
        UserDefaults.standard.set("", forKey: "mo.wings")
        UserDefaults.standard.set(false, forKey: "mo.wing")
    }
}

/// The rows: shape, the 3D picture you type on, slopes, wings, overhangs. Put it inside a Section.
struct RoofSizeEditor: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("mo.shape") private var shapeRaw = RoofTemplate.gable.rawValue
    @AppStorage("mo.perSide") private var perSide = false
    @AppStorage("mo.split") private var split = false
    @AppStorage("mo.wings") private var wingsJSON = ""
    @AppStorage("mo.wing") private var wing = false
    /// Show "See the plywood layout" here.
    var layoutLink = true

    private var wings: [QuickWing] { RoofSizeState.decode(wingsJSON) }
    private func setWings(_ w: [QuickWing]) { wingsJSON = RoofSizeState.encode(w) }
    private func v(_ k: String) -> Double? { store.toolValues[k]?.value }
    private func wk(_ n: Int, _ k: String) -> String { RoofSizeState.wk(n, k) }
    private var state: RoofSizeState {
        RoofSizeState(store: store, hip: shapeRaw == RoofTemplate.hip.rawValue, perSide: perSide, split: split, wings: wings)
    }

    var body: some View {
        let state = state
        let quick = state.quick
        Picker(tx("Roof shape"), selection: Binding(get: { shapeRaw }, set: { store.endEdit(); shapeRaw = $0 })) {
            Text(RoofTemplate.gable.title).tag(RoofTemplate.gable.rawValue)
            Text(RoofTemplate.hip.title).tag(RoofTemplate.hip.rawValue)
        }
        .pickerStyle(.segmented)
        RoofSizeDiagram(roof: quick, perSide: perSide, parts: state.parts, faces: state.composite)
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            .onAppear(perform: adoptOldWing)
            .onChange(of: wing) { _, _ in adoptOldWing() }
            .onChange(of: store.toolEdit?.key) { _, key in
                // Slope or height: whichever you start typing wins.
                guard !perSide else { return }
                if key == "mo.p", v("mo.h") != nil {
                    if let w = v("mo.w"), let h = v("mo.h"), let p = QuickRoof.slope(height: h, width: w) {
                        store.toolValues["mo.p"] = Quantity(value: p, dimension: 0)
                    }
                    store.toolValues["mo.h"] = nil
                }
                if key == "mo.h" { store.toolValues["mo.p"] = nil }
            }
        Text(perSide ? tx("Tap a size or a slope to type it.") : tx("Tap a size to type it. Type the slope or the height: the other is worked out."))
            .font(.footnote).foregroundStyle(.secondary)
        if let issue = quick.check, quick.length > 0, quick.width > 0, quick.front > 0 {
            Text(tx(issue.rawValue)).font(.footnote).foregroundStyle(.red)
        }
        // The same boxes as on the picture, as a list.
        MeasureField(title: tx("Length"), key: "mo.l")
        MeasureField(title: tx("Width"), key: "mo.w")
        if !perSide {
            if v("mo.h") != nil {
                MeasureField(title: tx("Height, plate to ridge"), key: "mo.h")
            } else {
                MeasureField(title: tx("Slope (per 12)"), key: "mo.p", kind: .number, suffix: "/12")
            }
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
        } else {
            MeasureField(title: tx("Front slope (per 12)"), key: "mo.p", kind: .number, suffix: "/12")
            MeasureField(title: tx("Back slope (per 12)"), key: "mo.p2", kind: .number, suffix: "/12", placeholder: tx("Same"))
            if shapeRaw == RoofTemplate.hip.rawValue {
                MeasureField(title: tx("End slope (per 12)"), key: "mo.pe", kind: .number, suffix: "/12", placeholder: tx("Same"))
            }
        }
        Toggle(tx("A different slope on each side"), isOn: Binding(get: { perSide }, set: { on in
            store.endEdit()
            // Keep the slope the height gave.
            if on, let h = v("mo.h"), let w = v("mo.w"), let p = QuickRoof.slope(height: h, width: w) {
                store.toolValues["mo.p"] = Quantity(value: p, dimension: 0); store.toolValues["mo.h"] = nil
            }
            perSide = on
        })).font(.callout)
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
        if let issue = state.wingIssue { Text(issue).font(.footnote).foregroundStyle(.red) }
        if split {
            MeasureField(title: tx("Eave overhang"), key: "mo.eave", placeholder: "0")
            MeasureField(title: tx("Gable overhang"), key: "mo.gable", placeholder: "0")
        } else {
            MeasureField(title: tx("Overhang"), key: "mo.oh", placeholder: "0")
        }
        Toggle(tx("Different eave and gable overhangs"), isOn: $split).font(.callout)
        if layoutLink, let m = state.model {
            NavigationLink { RoofSheathingView(model: m) } label: {
                Label(tx("See the plywood layout"), systemImage: "square.grid.3x2")
            }
        }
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
        for m in n..<w.count { for k in RoofSizeState.wingKeys { store.toolValues[wk(m, k)] = store.toolValues[wk(m + 1, k)] } }
        for k in RoofSizeState.wingKeys { store.toolValues[wk(w.count, k)] = nil }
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
}
