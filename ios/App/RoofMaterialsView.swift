import SwiftUI

// Roof materials: the full takeoff from a roof project (or a quick estimate from an area you type), every
// category on or off, products' coverage and laps, optional prices. Plus the sheathing panel layout.

extension CalculatorStore {
    /// Your usual products: the same for every roof.
    var roofTakeoffSettings: RoofTakeoffSettings {
        var t = RoofTakeoffSettings()
        let d = UserDefaults.standard
        func v(_ k: String) -> Double? { toolValues[k]?.value }
        func flag(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) as? Bool ?? def }
        t.shingles = roofMaterialSettings
        t.covering = RoofCovering(rawValue: d.string(forKey: "rmf.covering") ?? "") ?? .shingles
        t.nailsPerSquare = v("rm.nails") ?? 0
        t.metal.coverage = v("rm.mcov") ?? 36
        t.metal.maxLength = v("rm.mmax") ?? 480
        t.metal.endLap = v("rm.mlap") ?? 6
        t.metal.allowance = v("rm.mallow") ?? 0
        let area = isMetric ? 1 / 0.00064516 : 144.0
        t.otherCoverage = (v("rm.ocov") ?? 0) * area
        t.otherWaste = v("rm.owaste") ?? 10
        t.sheathingLayout = flag("rmf.layout", false)
        t.sheathing.sheetLength = t.shingles.sheetLength
        t.sheathing.sheetWidth = t.shingles.sheetWidth
        t.sheathing.gap = v("rm.gap") ?? 0.125
        t.sheathing.kerf = v("rm.kerf") ?? 0.125
        t.sheathing.stagger = flag("rmf.stagger", true)
        t.sheathing.minPiece = v("rm.min") ?? 0
        t.underlayment = flag("rmf.under", true)
        t.underlaymentWidth = v("rm.uw") ?? 36
        t.underlaymentLength = v("rm.ul") ?? 1200
        t.underlaymentHeadLap = v("rm.uhl") ?? 4
        t.underlaymentEndLap = v("rm.uel") ?? 6
        t.iceWater = flag("rmf.ice", false)
        t.iceWaterUp = v("rm.iwup") ?? 36
        t.iceWaterWidth = v("rm.iww") ?? 36
        t.iceWaterLength = v("rm.iwl") ?? 780
        t.iceWaterEndLap = v("rm.iwel") ?? 6
        t.drip = flag("rmf.drip", true)
        t.fascia = flag("rmf.fascia", false)
        t.fasciaLength = v("rm.fl") ?? 192
        t.fasciaOnRakes = flag("rmf.fasciaRakes", true)
        t.soffit = flag("rmf.soffit", false)
        t.soffitPanel = (v("rm.spw") ?? 0) * (v("rm.spl") ?? 0)
        t.ridgeVent = flag("rmf.ridgevent", false)
        t.ridgeVentPiece = v("rm.rv") ?? 48
        t.ridgeVentStop = v("rm.rvs") ?? 6
        t.clipsPerSpan = v("rm.clips") ?? 0
        t.flashingPiece = v("rm.fp") ?? 120
        t.valleyFlashing = flag("rmf.valley", true)
        t.valleyPiece = v("rm.vp") ?? 120
        t.valleyLap = v("rm.vl") ?? 6
        t.deductSheathing = flag("rmf.dSheath", true)
        t.deductCovering = flag("rmf.dCover", true)
        t.deductUnderlayment = flag("rmf.dUnder", true)
        return t
    }

    var roofPrices: [String: Double] {
        var p: [String: Double] = [:]
        for (k, q) in toolValues where k.hasPrefix("rm.$.") { p[String(k.dropFirst(5))] = q.value }
        return p
    }
}

extension TakeoffLine {
    var displayTitle: String { tx(title) }
}

extension TakeoffUnit {
    var title: String {
        switch self {
        case .sheets: return tx("sheets")
        case .bundles: return tx("bundles")
        case .panels: return tx("panels")
        case .rolls: return tx("rolls")
        case .pieces: return tx("pieces")
        case .units: return tx("units")
        case .clips: return tx("clips")
        case .nails: return tx("nails")
        case .boards: return tx("boards")
        }
    }
}

/// A small on/off switch stored in UserDefaults (rmf.*).
private struct FlagToggle: View {
    let title: String
    @AppStorage private var on: Bool
    init(_ title: String, key: String, default def: Bool) {
        self.title = title
        _on = AppStorage(wrappedValue: def, key)
    }
    var body: some View { Toggle(title, isOn: $on) }
}

struct RoofMaterialsView: View {
    @Environment(CalculatorStore.self) private var store
    let projectID: UUID?
    @State private var chosen: UUID?
    @AppStorage("rm.starterRakes") private var starterOnRakes = false
    @AppStorage("rm.dripRakes") private var dripOnRakes = true
    @AppStorage("rmf.covering") private var coveringRaw = RoofCovering.shingles.rawValue
    @AppStorage("rmf.layout") private var layoutMode = false
    @AppStorage("rmf.lumber") private var includeLumber = true
    @State private var showLayout = false
    // Watched so the takeoff updates as soon as a switch below changes.
    @AppStorage("rmf.under") private var watchUnder = true
    @AppStorage("rmf.ice") private var watchIce = false
    @AppStorage("rmf.drip") private var watchDrip = true
    @AppStorage("rmf.fascia") private var watchFascia = false
    @AppStorage("rmf.fasciaRakes") private var watchFasciaRakes = true
    @AppStorage("rmf.soffit") private var watchSoffit = false
    @AppStorage("rmf.ridgevent") private var watchVent = false
    @AppStorage("rmf.valley") private var watchValley = true
    @AppStorage("rmf.stagger") private var watchStagger = true
    @AppStorage("rmf.dSheath") private var watchDSheath = true
    @AppStorage("rmf.dCover") private var watchDCover = true
    @AppStorage("rmf.dUnder") private var watchDUnder = true

    private func v(_ k: String) -> Double? { store.toolValues[k]?.value }
    private var roofID: UUID? { projectID ?? chosen }
    private var project: RoofProject? { roofID.flatMap { id in store.roofProjects.first { $0.id == id } } }
    private var model: RoofModel? { project.flatMap { RoofModel.make($0.inputs).0 } }
    private var areaKey: String { store.isMetric ? "rq.sqm" : "rq.sqft" }
    private var covering: RoofCovering { RoofCovering(rawValue: coveringRaw) ?? .shingles }

    private var manual: RoofMaterials? {
        guard let a = v(areaKey) else { return nil }
        let sqIn = store.isMetric ? a / 0.00064516 : a * 144
        return RoofMaterials.make(area: sqIn, eaves: v("rq.eave").map { [$0] } ?? [], rakes: v("rq.rake").map { [$0] } ?? [],
                                  ridges: v("rq.cap") ?? 0, hips: 0, store.roofMaterialSettings)
    }

    private var takeoff: RoofTakeoff? {
        guard let model, let project else { return nil }
        let framing = includeLumber ? RoofFraming.make(model, project.framing) : nil
        return RoofTakeoff.make(model, store.roofTakeoffSettings, framing: framing, detail: includeLumber ? project.framing : nil)
    }

    private var fields: [ToolField] {
        var f: [ToolField] = []
        if roofID == nil {
            f += [ToolField(key: areaKey, title: tx("Sloped roof area"), kind: .number),
                  ToolField(key: "rq.eave", title: tx("Eaves, total")), ToolField(key: "rq.rake", title: tx("Rakes, total")),
                  ToolField(key: "rq.cap", title: tx("Ridges and hips, total"))]
        }
        if let t = takeoff { f += t.lines.map { ToolField(key: "rm.$." + $0.id, title: tx("Price: {0}", $0.displayTitle), kind: .number) } }
        return f
    }

    var body: some View {
        Form {
            Section {
                SystemPicker()
                if projectID == nil {
                    Picker(tx("Roof"), selection: $chosen) {
                        Text(tx("Enter the area")).tag(UUID?.none)
                        ForEach(store.roofProjects) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    .pickerStyle(.menu)
                }
                if roofID == nil {
                    MeasureField(title: tx("Sloped roof area"), key: areaKey, kind: .number, suffix: store.isMetric ? " m²" : " ft²")
                    MeasureField(title: tx("Eaves, total"), key: "rq.eave", placeholder: "0")
                    MeasureField(title: tx("Rakes, total"), key: "rq.rake", placeholder: "0")
                    MeasureField(title: tx("Ridges and hips, total"), key: "rq.cap", placeholder: "0")
                } else if model == nil {
                    FinishMeasurementsLink(id: roofID)
                }
            } header: { Text(tx("Roof")) } footer: {
                if roofID == nil { Text(tx("Or pick a roof project for the full takeoff: areas and edges come straight from the roof.")) }
            }
            if let t = takeoff, let model {
                summary(t, model)
                lines(t)
                if covering == .metal, let m = MetalLayout.make(model, store.roofTakeoffSettings.metal) { metalList(m) }
            } else if let m = manual {
                quick(m)
            }
            if roofID != nil { RoofProductSettings(layoutMode: $layoutMode, coveringRaw: $coveringRaw, includeLumber: $includeLumber,
                                                   starterOnRakes: $starterOnRakes, dripOnRakes: $dripOnRakes, showLayout: { showLayout = true }) }
            else { RoofQuickSettings(starterOnRakes: $starterOnRakes, dripOnRakes: $dripOnRakes) }
        }
        .navigationTitle(tx("Materials"))
        .charcoalBackground()
        .toolKeypad(fields)
        .navigationDestination(isPresented: $showLayout) { if let id = roofID { RoofSheathingView(projectID: id) } }
        .onAppear { if let id = roofID { store.loadRoof(id) } }
        .onDisappear { store.toolEdit = nil }
    }

    private func summary(_ t: RoofTakeoff, _ m: RoofModel) -> some View {
        Section {
            CopyRow(title: tx("Sloped roof area"), value: store.area(t.grossArea), big: true)
            if t.netArea < t.grossArea - 1e-6 { CopyRow(title: tx("Less openings"), value: store.area(t.netArea)) }
            CopyRow(title: tx("Roofing squares"), value: store.number(t.netArea / 14_400, places: 2))
            if let c = RoofTakeoff.cost(t.lines, prices: store.roofPrices, tax: v("rm.tax") ?? 0) {
                CopyRow(title: tx("Subtotal"), value: store.number(c.subtotal, places: 2) + " $")
                if c.tax > 0 { CopyRow(title: tx("Tax"), value: store.number(c.tax, places: 2) + " $") }
                CopyRow(title: tx("Total material cost"), value: store.number(c.total, places: 2) + " $", big: true)
            }
        } header: { Text(project?.name ?? tx("Roof")) } footer: {
            Text(tx("Estimate from the roof's real surface and edges. Check coverage, laps and approvals on each product."))
        }
    }

    private func lines(_ t: RoofTakeoff) -> some View {
        Section {
            ForEach(t.lines) { l in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.displayTitle)
                            if let d = detail(l) { Text(d).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Text("\(l.quantity) " + l.unit.title).fontWeight(.semibold).foregroundStyle(Color.brand).monospacedDigit()
                    }
                    MeasureField(title: tx("Price each"), key: "rm.$." + l.id, kind: .number, suffix: " $", placeholder: tx("Optional"))
                        .font(.callout)
                }
            }
            MeasureField(title: tx("Tax %"), key: "rm.tax", kind: .number, suffix: " %", placeholder: "0")
        } header: { Text(tx("Takeoff")) } footer: {
            Text(tx("Prices are optional and kept for your next roof."))
        }
    }

    private func detail(_ l: TakeoffLine) -> String? {
        var parts: [String] = []
        if l.id.hasPrefix("lumber."), let note = l.note {
            let size = note.split(separator: "x").compactMap { Double($0) }
            if size.count == 2 { parts.append(Lumber(thickness: size[0], depth: size[1]).name(metric: store.isMetric) ?? note) }
            if let len = l.length { parts.append(store.length(len)) }
            return parts.joined(separator: " · ")
        }
        if let a = l.area { parts.append(store.area(a, places: 0)) }
        if let len = l.length { parts.append(store.length(len)) }
        if let note = l.note, !l.id.hasPrefix("lumber.") { parts.append(tx(note)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func metalList(_ m: MetalLayout) -> some View {
        Section {
            ForEach(Array(m.cutList.enumerated()), id: \.offset) { _, row in
                HStack {
                    Text(store.length(row.length)).monospacedDigit()
                    Spacer()
                    Text("× \(row.count)").foregroundStyle(Color.brand).monospacedDigit()
                }
            }
            WorkListButton(list: metalWorkList(m), label: tx("Panel list, full screen"))
        } header: { Text(tx("Metal panels to order")) } footer: {
            Text(tx("Each panel at the longest point of its strip, laid from the left of each plane. Hip and valley panels are cut on the roof."))
        }
    }

    private func metalWorkList(_ m: MetalLayout) -> WorkList {
        let items = m.panels.map { p in
            WorkItem(id: "\(p.plane)-\(p.index)", number: p.plane + "·" + String(format: "%02d", p.index),
                     value: p.pieces.map { store.length($0) }.joined(separator: " + "),
                     caption: tx("Plane {0}", p.plane), details: [], tag: nil)
        }
        let text = m.panels.map { "\($0.plane)·\($0.index)\t" + $0.pieces.map { store.length($0) }.joined(separator: " + ") }.joined(separator: "\n")
        return WorkList(title: tx("Metal panels"), reference: tx("From the left of each plane, looking up the slope."), items: items, text: text,
                        storageKey: WorkList.key("roofmetal", [roofID?.uuidString ?? ""] + m.panels.map { "\($0.length)" }))
    }

    private func quick(_ m: RoofMaterials) -> some View {
        Group {
            Section {
                CopyRow(title: tx("Sheathing sheets"), value: "\(m.sheets)", big: true)
                CopyRow(title: tx("Minimum, no waste"), value: "\(m.sheetsMinimum)")
                CopyRow(title: tx("Field shingle bundles"), value: "\(m.fieldBundles)", big: true)
                CopyRow(title: tx("Roofing squares"), value: store.number(m.squares, places: 2))
                CopyRow(title: tx("Starter strip"), value: store.length(m.starterLength) + (m.starterBundles.map { " · " + tx("{0} bundles", "\($0)") } ?? ""))
                CopyRow(title: tx("Hip & ridge cap"), value: store.length(m.capLength) + (m.capBundles.map { " · " + tx("{0} bundles", "\($0)") } ?? ""))
                CopyRow(title: tx("Drip edge pieces"), value: m.dripPieces.map { "\($0)" } ?? "—")
            } header: { Text(tx("Quick estimate")) } footer: {
                Text(tx("From the area only. A roof project gives the full takeoff, panel layout and prices."))
            }
        }
    }
}

/// Shingle and sheet settings for the quick estimate.
private struct RoofQuickSettings: View {
    @Environment(CalculatorStore.self) private var store
    @Binding var starterOnRakes: Bool
    @Binding var dripOnRakes: Bool
    var body: some View {
        Section {
            DisclosureGroup(tx("Products and waste")) {
                RoofSheetFields()
                RoofShingleFields(starterOnRakes: $starterOnRakes)
                MeasureField(title: tx("Drip edge piece"), key: "rm.drip", placeholder: store.length(store.roofMaterialSettings.dripLength))
                MeasureField(title: tx("Drip edge overlap"), key: "rm.dripo", placeholder: "0")
                Toggle(tx("Drip edge on rakes too"), isOn: $dripOnRakes)
            }
        } footer: { Text(tx("Use the coverage printed on your products. Starter and caps are only counted when you enter their coverage.")) }
    }
}

private struct RoofSheetFields: View {
    @Environment(CalculatorStore.self) private var store
    var body: some View {
        let m = store.roofMaterialSettings
        MeasureField(title: tx("Sheet width"), key: "rm.sw", placeholder: store.length(m.sheetWidth))
        MeasureField(title: tx("Sheet length"), key: "rm.sl", placeholder: store.length(m.sheetLength))
        MeasureField(title: tx("Sheathing waste %"), key: "rm.waste", kind: .number, placeholder: store.number(m.sheetWaste) + " %")
    }
}

private struct RoofShingleFields: View {
    @Environment(CalculatorStore.self) private var store
    @Binding var starterOnRakes: Bool
    var body: some View {
        let m = store.roofMaterialSettings
        MeasureField(title: tx("Bundles per square"), key: "rm.bps", kind: .number, placeholder: store.number(m.bundlesPerSquare))
        MeasureField(title: tx("Shingle waste %"), key: "rm.swaste", kind: .number, placeholder: store.number(m.shingleWaste) + " %")
        MeasureField(title: tx("Starter, length per bundle"), key: "rm.starter", placeholder: tx("Not counted"))
        Toggle(tx("Starter on rakes too"), isOn: $starterOnRakes)
        MeasureField(title: tx("Hip & ridge cap, length per bundle"), key: "rm.cap", placeholder: tx("Not counted"))
    }
}

/// Every product setting for the full takeoff, one category at a time.
private struct RoofProductSettings: View {
    @Environment(CalculatorStore.self) private var store
    @Binding var layoutMode: Bool
    @Binding var coveringRaw: String
    @Binding var includeLumber: Bool
    @Binding var starterOnRakes: Bool
    @Binding var dripOnRakes: Bool
    let showLayout: () -> Void

    var body: some View {
        let t = store.roofTakeoffSettings
        Section {
            Picker(tx("Covering"), selection: $coveringRaw) {
                Text(tx("Asphalt shingles")).tag(RoofCovering.shingles.rawValue)
                Text(tx("Metal panels")).tag(RoofCovering.metal.rawValue)
                Text(tx("Other (tile, roll…)")).tag(RoofCovering.other.rawValue)
            }
            DisclosureGroup(tx("Covering settings")) {
                switch RoofCovering(rawValue: coveringRaw) ?? .shingles {
                case .shingles:
                    RoofShingleFields(starterOnRakes: $starterOnRakes)
                    MeasureField(title: tx("Nails per square"), key: "rm.nails", kind: .number, placeholder: tx("Not counted"))
                case .metal:
                    MeasureField(title: tx("Coverage width (after side lap)"), key: "rm.mcov", placeholder: store.length(t.metal.coverage))
                    MeasureField(title: tx("Longest panel"), key: "rm.mmax", placeholder: store.length(t.metal.maxLength))
                    MeasureField(title: tx("End lap"), key: "rm.mlap", placeholder: store.length(t.metal.endLap))
                    MeasureField(title: tx("Extra length per panel"), key: "rm.mallow", placeholder: "0")
                case .other:
                    MeasureField(title: tx("Area one unit covers"), key: "rm.ocov", kind: .number, suffix: store.isMetric ? " m²" : " ft²")
                    MeasureField(title: tx("Waste %"), key: "rm.owaste", kind: .number, placeholder: "10 %")
                }
                FlagToggle(tx("Deduct openings"), key: "rmf.dCover", default: true)
            }
        } header: { Text(tx("Roof covering")) } footer: {
            Text(tx("Follow the product's requirements for this pitch: the app doesn't approve a covering."))
        }
        Section {
            Picker(tx("Sheathing"), selection: $layoutMode) {
                Text(tx("Area estimate")).tag(false)
                Text(tx("Panel layout")).tag(true)
            }
            .pickerStyle(.segmented)
            if layoutMode { Button(tx("Open the panel layout")) { showLayout() } }
            DisclosureGroup(tx("Sheet settings")) {
                RoofSheetFields()
                MeasureField(title: tx("Gap between panels"), key: "rm.gap", placeholder: store.length(0.125))
                MeasureField(title: tx("Saw kerf"), key: "rm.kerf", placeholder: store.length(0.125))
                FlagToggle(tx("Stagger the joints"), key: "rmf.stagger", default: true)
                MeasureField(title: tx("Smallest piece allowed"), key: "rm.min", placeholder: tx("No check"))
                MeasureField(title: tx("Panel clips per rafter bay"), key: "rm.clips", kind: .number, placeholder: tx("Not counted"))
                FlagToggle(tx("Deduct openings"), key: "rmf.dSheath", default: true)
            }
        } header: { Text(tx("Plywood / OSB")) } footer: {
            Text(layoutMode ? tx("Panels laid on each plane's real surface, joints on the rafters, cut pieces sharing sheets where they fit.")
                 : tx("Area plus waste. Switch to Panel layout for a piece-by-piece count."))
        }
        Section {
            FlagToggle(tx("Underlayment"), key: "rmf.under", default: true)
            DisclosureGroup(tx("Underlayment roll")) {
                MeasureField(title: tx("Roll width"), key: "rm.uw", placeholder: store.length(t.underlaymentWidth))
                MeasureField(title: tx("Roll length"), key: "rm.ul", placeholder: store.length(t.underlaymentLength))
                MeasureField(title: tx("Head lap"), key: "rm.uhl", placeholder: store.length(t.underlaymentHeadLap))
                MeasureField(title: tx("End lap"), key: "rm.uel", placeholder: store.length(t.underlaymentEndLap))
                FlagToggle(tx("Deduct openings"), key: "rmf.dUnder", default: true)
            }
            FlagToggle(tx("Ice & water membrane"), key: "rmf.ice", default: false)
            DisclosureGroup(tx("Ice & water")) {
                MeasureField(title: tx("Up the slope from the eave"), key: "rm.iwup", placeholder: store.length(t.iceWaterUp))
                MeasureField(title: tx("Roll width"), key: "rm.iww", placeholder: store.length(t.iceWaterWidth))
                MeasureField(title: tx("Roll length"), key: "rm.iwl", placeholder: store.length(t.iceWaterLength))
                MeasureField(title: tx("End lap"), key: "rm.iwel", placeholder: store.length(t.iceWaterEndLap))
            }
        } header: { Text(tx("Membranes")) } footer: {
            Text(tx("Enter the coverage your code and product call for: the app doesn't decide how far up it goes."))
        }
        Section {
            FlagToggle(tx("Drip edge"), key: "rmf.drip", default: true)
            DisclosureGroup(tx("Drip edge")) {
                MeasureField(title: tx("Drip edge piece"), key: "rm.drip", placeholder: store.length(store.roofMaterialSettings.dripLength))
                MeasureField(title: tx("Drip edge overlap"), key: "rm.dripo", placeholder: "0")
                Toggle(tx("Drip edge on rakes too"), isOn: $dripOnRakes)
            }
            FlagToggle(tx("Fascia"), key: "rmf.fascia", default: false)
            DisclosureGroup(tx("Fascia")) {
                MeasureField(title: tx("Board length"), key: "rm.fl", placeholder: store.length(t.fasciaLength))
                FlagToggle(tx("On rakes too"), key: "rmf.fasciaRakes", default: true)
            }
            FlagToggle(tx("Soffit"), key: "rmf.soffit", default: false)
            DisclosureGroup(tx("Soffit panel")) {
                MeasureField(title: tx("Panel width"), key: "rm.spw")
                MeasureField(title: tx("Panel length"), key: "rm.spl")
            }
            FlagToggle(tx("Ridge vent"), key: "rmf.ridgevent", default: false)
            DisclosureGroup(tx("Ridge vent")) {
                MeasureField(title: tx("Piece length"), key: "rm.rv", placeholder: store.length(t.ridgeVentPiece))
                MeasureField(title: tx("Stop short at each end"), key: "rm.rvs", placeholder: store.length(t.ridgeVentStop))
            }
            FlagToggle(tx("Valley flashing"), key: "rmf.valley", default: true)
            DisclosureGroup(tx("Valley flashing")) {
                MeasureField(title: tx("Piece length"), key: "rm.vp", placeholder: store.length(t.valleyPiece))
                MeasureField(title: tx("Lap between pieces"), key: "rm.vl", placeholder: store.length(t.valleyLap))
            }
            DisclosureGroup(tx("Wall flashing")) {
                MeasureField(title: tx("Roof against walls, length"), key: "rp.wf", placeholder: "0")
                MeasureField(title: tx("Flashing piece"), key: "rm.fp", placeholder: store.length(t.flashingPiece))
            }
        } header: { Text(tx("Edges and trims")) } footer: {
            Text(tx("Lengths come from the roof's eaves, rakes and ridges. Vent amounts and fasteners follow your approved specs."))
        }
        Section {
            Toggle(tx("Framing lumber from the cut list"), isOn: $includeLumber)
        } footer: { Text(tx("Rafters, hips and jacks as boards to buy, from Roof framing.")) }
    }
}

// MARK: - Sheathing layout

struct RoofSheathingView: View {
    @Environment(CalculatorStore.self) private var store
    /// A saved roof, or just its sizes (Material order, Read blueprint).
    var projectID: UUID?
    var inputs: RoofInputs?
    /// A roof put together from parts (Material order with wings): no framing, just the planes.
    var given: RoofModel?

    init(projectID: UUID) { self.projectID = projectID }
    init(inputs: RoofInputs) { self.inputs = inputs }
    init(model: RoofModel) { self.given = model }
    /// "*": every plane from above.
    @State private var plane = "*"
    @State private var selected: String?
    @AppStorage("rmf.stagger") private var watchStagger = true

    private var project: RoofProject? { store.roofProjects.first { $0.id == projectID } }

    var body: some View {
        let model = given ?? (project?.inputs ?? inputs).flatMap { RoofModel.make($0).0 }
        let detail = project?.framing ?? FramingDetail()
        let layout = model.flatMap { m in
            SheathingLayout.make(m, framing: given == nil ? RoofFraming.make(m, detail) : nil, rafterThickness: detail.rafter.thickness,
                                 spacing: detail.spacingValue, store.roofTakeoffSettings.sheathing)
        }
        Form {
            if let layout, let model {
                Section {
                    if model.planes.count > 5 {
                        Picker(tx("Plane"), selection: $plane) {
                            Text(tx("All, from above")).tag("*")
                            ForEach(model.planes) { Text($0.id).tag($0.id) }
                        }
                        .pickerStyle(.menu)
                    } else {
                        Picker(tx("Plane"), selection: $plane) {
                            Text(tx("All")).tag("*")
                            ForEach(model.planes) { Text($0.id).tag($0.id) }
                        }
                        .pickerStyle(.segmented)
                    }
                    if plane == "*" {
                        SheathingTopView(model: model, layout: layout, selected: $selected) { id in plane = id }
                            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                        if let sel = selected, let piece = layout.planes.flatMap(\.pieces).first(where: { $0.id == sel }) { pieceCard(piece) }
                    } else if let p = layout.planes.first(where: { $0.id == plane }) {
                        SheathingPlaneDrawing(plane: p, selected: $selected)
                            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                        if let sel = selected, let piece = p.pieces.first(where: { $0.id == sel }) { pieceCard(piece) }
                    }
                } footer: { Text(tx("Looking up the slope, eave at the bottom, true size. Dashed: rafters. Red: a joint off a rafter. Tap a panel for its cut.")) }
                Section {
                    CopyRow(title: tx("Sheets to buy"), value: "\(layout.sheets)", big: true)
                    CopyRow(title: tx("Full panels"), value: "\(layout.fullPanels)")
                    CopyRow(title: tx("Cut pieces"), value: "\(layout.cutPieces)")
                    if layout.shared > 0 { CopyRow(title: tx("Cut pieces sharing a sheet"), value: "\(layout.shared)") }
                    if layout.unsupportedCount > 0 {
                        Label(tx("{0} end joints miss a rafter: add blocking or move the layout.", "\(layout.unsupportedCount)"), systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    if !layout.narrow.isEmpty {
                        Label(tx("Narrower than your smallest piece: {0}", layout.narrow.prefix(6).joined(separator: ", ")), systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    WorkListButton(list: workList(layout), label: tx("Panel list, full screen"))
                } header: { Text(tx("Sheathing")) } footer: {
                    Text(tx("An estimated layout, not a verified installation plan: follow the panel maker's gaps, edge support and nailing. The sheet count is a good packing, not a guaranteed minimum."))
                }
            } else {
                FinishMeasurementsLink(id: projectID)
            }
        }
        .navigationTitle(tx("Panel layout"))
        .charcoalBackground()
    }

    private func pieceCard(_ p: SheathingPiece) -> some View {
        let b = RoofGeometry2D.bounds(p.shape)
        func widthAt(_ v: Double) -> Double {
            let s = p.shape.filter { abs($0.v - v) < 1e-6 }.map(\.u)
            return (s.max() ?? 0) - (s.min() ?? 0)
        }
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(p.id).fontWeight(.semibold).foregroundStyle(Color.brand)
                Spacer()
                Text(p.full ? tx("Full sheet") : (p.aroundOpening ? tx("Cut around an opening") : tx("Cut piece"))).font(.callout).foregroundStyle(.secondary)
            }
            if !p.full {
                Text(tx("Bottom {0} · top {1} · height {2}", store.length(widthAt(b.v0)), store.length(widthAt(b.v1)), store.length(b.v1 - b.v0)))
                    .font(.callout).monospacedDigit()
                Text(tx("From the sheet's bottom-left corner: {0}", p.shape.map { "(" + store.length($0.u - b.u0) + ", " + store.length($0.v - b.v0) + ")" }.joined(separator: " ")))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func workList(_ l: SheathingLayout) -> WorkList {
        let items = l.pieces.map { p in
            WorkItem(id: p.id, number: p.id, value: p.full ? tx("Full sheet") : store.length(p.width) + " × " + store.length(p.height),
                     caption: tx("Row {0}, piece {1}", "\(p.row)", "\(p.column)"), details: [], tag: p.full ? nil : tx("Cut"))
        }
        let text = l.pieces.map { "\($0.id)\t" + ($0.full ? "full" : store.length($0.width) + " × " + store.length($0.height)) }.joined(separator: "\n")
        return WorkList(title: tx("Panel layout"), reference: tx("Rows from the eave, pieces from the left looking up the slope."), items: items, text: text,
                        storageKey: WorkList.key("roofsheath", [projectID?.uuidString ?? "quick"] + l.pieces.map { "\($0.id)\($0.area)" }))
    }
}

/// One plane unfolded flat with its panels.
struct SheathingPlaneDrawing: View {
    let plane: SheathingPlane
    @Binding var selected: String?
    let aspect = 1.6

    var body: some View {
        let b = RoofGeometry2D.bounds(plane.polygon)
        let pad = 0.04 * max(b.u1 - b.u0, b.v1 - b.v0)
        let f = RoofDrawing.Fit(plane.polygon.map { ($0.u, $0.v) }, pad: (pad, pad, pad, pad), aspect: aspect)
        return ToolDiagram(aspect: aspect, labels: [], onTap: { tap in pick(tap, f) }) { s in
            s.fill(plane.polygon.map { f.p($0.u, $0.v) }, color: Color.white.opacity(0.06))
            for p in plane.pieces {
                let pts = p.shape.map { f.p($0.u, $0.v) }
                let on = p.id == selected
                s.fill(pts, color: (p.full ? Color.brand.opacity(0.26) : Color(red: 0.42, green: 0.72, blue: 0.86).opacity(0.3)).opacity(on ? 2 : 1))
                s.stroke(pts, closed: true, width: on ? 2.5 : 1, color: on ? .white : nil)
            }
            for u in plane.rafters {
                let strip = RoofGeometry2D.clip(plane.polygon, u0: u - 0.01, u1: u + 0.01, v0: b.v0 - 1, v1: b.v1 + 1)
                guard !strip.isEmpty else { continue }
                let sb = RoofGeometry2D.bounds(strip)
                s.stroke([f.p(u, sb.v0), f.p(u, sb.v1)], width: 0.6, color: .white.opacity(0.35), dashed: true)
            }
            for o in plane.openings {
                s.stroke([f.p(o.fromLeft, o.fromEave), f.p(o.fromLeft + o.width, o.fromEave), f.p(o.fromLeft + o.width, o.fromEave + o.height), f.p(o.fromLeft, o.fromEave + o.height)],
                         closed: true, width: 2, color: .white)
            }
            for (_, u) in plane.unsupported {
                let strip = RoofGeometry2D.clip(plane.polygon, u0: u - 0.01, u1: u + 0.01, v0: b.v0 - 1, v1: b.v1 + 1)
                let sb = RoofGeometry2D.bounds(strip)
                s.stroke([f.p(u, sb.v0), f.p(u, sb.v1)], width: 2, color: .red)
            }
            s.stroke(plane.polygon.map { f.p($0.u, $0.v) }, closed: true, width: 2)
        }
    }

    private func pick(_ tap: CGPoint, _ f: RoofDrawing.Fit) {
        for p in plane.pieces {
            if RoofDrawing.contains(p.shape.map { f.p($0.u, $0.v) }, (Double(tap.x), Double(tap.y))) {
                selected = selected == p.id ? nil : p.id
                return
            }
        }
        selected = nil
    }
}


/// Every plane's sheets seen from above, so the whole roof shows at once. Tap a panel for its cut, a letter to open that plane.
struct SheathingTopView: View {
    let model: RoofModel
    let layout: SheathingLayout
    @Binding var selected: String?
    var openPlane: (String) -> Void

    private struct Shape2 { let id: String; let plane: String; let pts: [CGPoint]; let full: Bool }
    private struct Outline: Identifiable { let id: String; let pts: [CGPoint] }

    /// Plan outline of each panel, and each plane's outline and label spot.
    private var geometry: (pieces: [Shape2], planes: [Outline]) {
        var pieces: [Shape2] = []
        var planes: [Outline] = []
        for sp in layout.planes {
            guard let f = RoofPlaneFrame(model, sp.id) else { continue }
            let plan = { (uv: UV) -> CGPoint in
                CGPoint(x: f.origin.x + uv.u * f.eu.x + uv.v * f.ev.x, y: f.origin.y + uv.u * f.eu.y + uv.v * f.ev.y)
            }
            planes.append(Outline(id: sp.id, pts: sp.polygon.map(plan)))
            for pc in sp.pieces { pieces.append(Shape2(id: pc.id, plane: sp.id, pts: pc.shape.map(plan), full: pc.full)) }
        }
        return (pieces, planes)
    }

    var body: some View {
        let g = geometry
        let all = g.planes.flatMap(\.pts)
        let minX = all.map(\.x).min() ?? 0, maxX = all.map(\.x).max() ?? 1
        let minY = all.map(\.y).min() ?? 0, maxY = all.map(\.y).max() ?? 1
        ZoomableDrawing {
            GeometryReader { geo in
                let pad: CGFloat = 16
                let sc = min((geo.size.width - 2 * pad) / max(maxX - minX, 1), (geo.size.height - 2 * pad) / max(maxY - minY, 1))
                let ox = (geo.size.width - (maxX - minX) * sc) / 2, oy = (geo.size.height - (maxY - minY) * sc) / 2
                // Front (y = 0) at the bottom of the screen.
                let s = { (p: CGPoint) in CGPoint(x: ox + (p.x - minX) * sc, y: oy + (maxY - p.y) * sc) }
                ZStack {
                    Canvas { ctx, _ in
                        for pc in g.pieces {
                            var path = Path(); path.addLines(pc.pts.map(s)); path.closeSubpath()
                            let on = pc.id == selected
                            let fill = on ? Color.cyan.opacity(0.55) : (pc.full ? Color.brand.opacity(0.32) : Color(red: 0.27, green: 0.38, blue: 0.45))
                            ctx.fill(path, with: .color(fill))
                            ctx.stroke(path, with: .color(on ? .cyan : Color.brand.opacity(0.9)), lineWidth: on ? 2 : 0.7)
                        }
                        for pl in g.planes {
                            var path = Path(); path.addLines(pl.pts.map(s)); path.closeSubpath()
                            ctx.stroke(path, with: .color(Color.brand), lineWidth: 2)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { loc in
                        let hit = g.pieces.first { pc in
                            var path = Path(); path.addLines(pc.pts.map(s)); path.closeSubpath()
                            return path.contains(loc)
                        }
                        selected = hit.map { $0.id == selected ? nil : $0.id } ?? nil
                    }
                    ForEach(g.planes) { pl in
                        let c = pl.pts.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x / CGFloat(pl.pts.count), y: $0.y + $1.y / CGFloat(pl.pts.count)) }
                        Button(pl.id) { openPlane(pl.id) }
                            .font(.caption.weight(.heavy)).foregroundStyle(.black)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.brand, in: Capsule())
                            .position(s(c))
                    }
                }
            }
        }
        .aspectRatio(max(0.6, min(2, (maxX - minX) / max(maxY - minY, 1))), contentMode: .fit)
        .background(Color.drawing, in: RoundedRectangle(cornerRadius: 14))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .bottomLeading) {
            Text(tx("Seen from above · front at the bottom")).font(.caption2).foregroundStyle(.secondary).padding(8)
        }
    }
}
