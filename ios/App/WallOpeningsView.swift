import SwiftUI

// Wall Framing: openings (editor, sill section) and the four result views (Layout, Openings, Cut list, Materials).
// Everything here reads WallFraming's members: nothing is worked out a second time in a view.

extension WallOpening {
    /// Measurements typed for this opening live in the tool values under this prefix (so the keypad works).
    var key: String { "wo." + id.uuidString.prefix(8).lowercased() + "." }

    /// The opening with its typed measurements filled in.
    func resolved(_ v: (String) -> Double?) -> WallOpening {
        var o = self
        let k = key
        o.unitWidth = v(k + "uw") ?? 0
        o.unitHeight = v(k + "uh") ?? 0
        // No clearance picked yet: not sized (never assume one).
        if let c = v(k + "cw") { o.clearanceWidth = c } else if !exactRO { o.unitWidth = 0 }
        if let c = v(k + "ch") { o.clearanceHeight = c } else if !exactRO { o.unitHeight = 0 }
        o.roWidthEntered = v(k + "rw") ?? 0
        o.roHeightEntered = v(k + "rh") ?? 0
        o.position = v(k + "pos") ?? 0
        o.positionUnknown = v(k + "pos") == nil
        o.elevation = v(k + "el") ?? 0
        o.floorBuildUp = v(k + "fb") ?? 0
        o.headerElevation = v(k + "he") ?? 0
        if let d = v(k + "hd") { o.headerDepth = d }
        if let t = v(k + "hpt") { o.headerPlyThickness = t }
        if let t = v(k + "hft") { o.headFlatThickness = t }
        if let t = v(k + "tft") { o.topFlatThickness = t }
        if let t = v(k + "st") { o.sillThickness = t }
        o.sillDrop = max(0, v(k + "drop") ?? 0)
        o.sillRun = v(k + "run")
        o.floorAllowance = v(k + "fa") ?? 0
        return o
    }
}

extension OpeningIssue {
    /// Problems that make this opening's cut lengths unusable until fixed.
    var blocking: Bool {
        switch self {
        case .sizeMissing, .positionMissing, .outsideWall, .overlaps, .tooTallForHeader, .headerAboveTop, .sillBelowPlate: return true
        default: return false
        }
    }

    func text(_ store: CalculatorStore) -> String {
        switch self {
        case .sizeMissing: return tx("Enter the size (and pick a clearance).")
        case .positionMissing: return tx("Enter where it is along the wall.")
        case .outsideWall: return tx("Its framing runs past the end of the wall.")
        case .againstEndStud: return tx("Its king lands on the end stud: check the corner.")
        case .overlaps(let t): return tx("Its framing overlaps {0}.", t)
        case .tooTallForHeader: return tx("The top of the opening is higher than the bottom of the header: lower the opening, or make the wall taller.")
        case .headerAboveTop: return tx("The header doesn't fit under the top plates.")
        case .sillBelowPlate: return tx("The sill ends up below the bottom plate.")
        case .collision(let c): return tx("The layout mark at {0} lands against a king: nothing on the layout there to carry the sheathing. Check the sheet joint, or add supports in Framing options.", store.inches(c))
        case .gapAboveHeader(let g): return tx("{0} gap above the header: too small for cripples, shim or fill it.", store.inches(g))
        case .smallInfill(let g): return tx("{0} between the head flat and the header: too small for cripples, fill it solid.", store.inches(g))
        case .slopedOnInteriorWall: return tx("Sloped sills are for exterior walls only.")
        case .gridUnknown: return tx("Cripple count needs where the layout starts (distance to the rough opening).")
        }
    }
}

extension MemberRole {
    var title: String {
        switch self {
        case .endStud: return tx("End stud")
        case .stud: return tx("Stud")
        case .king: return tx("King stud")
        case .jack: return tx("Jack stud")
        case .header: return tx("Header")
        case .topFlat: return tx("Top flat")
        case .headFlat: return tx("Head flat")
        case .infill: return tx("Infill cripple")
        case .upperCripple: return tx("Upper cripple")
        case .sill: return tx("Rough sill")
        case .lowerCripple: return tx("Lower cripple")
        case .support: return tx("Support stud")
        case .shim: return tx("Sill shim")
        case .bottomPlate: return tx("Bottom plate")
        case .topPlate: return tx("Top plate")
        }
    }
}

extension OpeningKind {
    var title: String {
        switch self {
        case .window: return tx("Window")
        case .door: return tx("Door")
        case .patio: return tx("Patio door")
        case .passThrough: return tx("Pass-through")
        case .custom: return tx("Opening")
        }
    }
    var icon: String {
        switch self {
        case .window: return "window.casement"
        case .door: return "door.left.hand.open"
        case .patio: return "door.sliding.left.hand.open"
        case .passThrough: return "rectangle.split.2x1"
        case .custom: return "rectangle.dashed"
        }
    }
}

/// Buttons that set a measurement to a preset (lit when it's the current value).
struct ValuePresets: View {
    @Environment(CalculatorStore.self) private var store
    let key: String
    let presets: [(String, Double)]
    var scale: Double = 1
    var onPick: (Double) -> Void = { _ in }

    var body: some View {
        let current = store.toolValues[key]?.value
        HStack(spacing: 6) {
            ForEach(presets, id: \.0) { p in
                Button(p.0) {
                    store.endEdit()
                    store.toolValues[key] = Quantity(value: p.1 * scale, dimension: 1)
                    store.toolTypedFeet[key] = nil
                    onPick(p.1)
                }
                .font(.callout.monospacedDigit())
                .buttonStyle(.bordered)
                .tint(current.map { abs($0 - p.1 * scale) < 1e-6 } == true ? Color.brand : Color.gray)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Opening editor

struct OpeningEditor: View {
    @Environment(CalculatorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var opening: WallOpening
    /// The wall framed with this opening (live).
    let wall: () -> FramedWall?
    var quick = false
    var onDelete: () -> Void = {}
    @AppStorage("wall.clearW") private var rememberedW = -1.0
    @AppStorage("wall.clearH") private var rememberedH = -1.0
    @AppStorage("wall.perSide") private var perSide = false
    @State private var showPacks = false
    @State private var showSillDetail = false
    @State private var showFraming = false

    private var k: String { opening.key }
    private func v(_ f: String) -> Double? { store.toolValues[k + f]?.value }

    static let clearances: [(String, Double)] = [("½", 0.5), ("¾", 0.75), ("1", 1), ("1¼", 1.25), ("1½", 1.5), ("2", 2)]
    static let headers: [(name: String, ply: Double, depth: Double)] = [
        ("2×6", 1.5, 5.5), ("2×8", 1.5, 7.25), ("2×10", 1.5, 9.25), ("2×12", 1.5, 11.25),
        ("LVL 1¾ × 9¼", 1.75, 9.25), ("LVL 1¾ × 11⅞", 1.75, 11.875),
    ]

    var body: some View {
        let w = wall()
        let lo = w?.openings.first { $0.opening.id == opening.id }
        Form {
            summary(lo, w)
            kindSection
            sizeSection(lo)
            if !quick { positionSection }
            heightSection
            framingRow
            if showFraming {
                headerSection
                if opening.kind.hasSill { sillSection(lo, w) }
            }
            Section {
                Button(tx("Delete {0}", opening.tag), systemImage: "trash", role: .destructive) { onDelete(); dismiss() }
            }
        }
        .navigationTitle(opening.tag)
        .navigationBarTitleDisplayMode(.inline)
        .charcoalBackground()
        .toolKeypad(order)
        .onDisappear { store.toolEdit = nil }
        .onChange(of: store.toolValues[k + "cws"]) { _, q in
            if let q { store.toolValues[k + "cw"] = Quantity(value: q.value * 2, dimension: 1); rememberedW = q.value * 2 }
        }
        .onChange(of: store.toolValues[k + "chs"]) { _, q in
            if let q { store.toolValues[k + "ch"] = Quantity(value: q.value * 2, dimension: 1); rememberedH = q.value * 2 }
        }
    }

    // MARK: Summary

    private func memberLine(_ lo: OpeningLayout, _ w: FramedWall) -> String {
        let mine = w.members.filter { $0.opening == opening.tag }
        let jack = mine.first { $0.role == .jack }, king = mine.first { $0.role == .king }
        let lower = mine.filter { $0.role == .lowerCripple }
        var parts: [String] = []
        if let jack { parts.append(tx("Jacks {0}", store.inches(jack.length))) }
        if let king { parts.append(tx("Kings {0}", store.inches(king.length))) }
        if let c = lo.lowerCripple, opening.kind.hasSill {
            let len = abs(c.long - c.short) > 1e-9 ? store.inches(c.long) + "/" + store.inches(c.short) : store.inches(c.long)
            parts.append(tx("Cripples {0}", (lo.issues.contains(.gridUnknown) || lo.issues.contains(.positionMissing) ? "? × " : "\(lower.count) × ") + len))
        }
        if opening.sloped { parts.append(tx("{0} at the exterior edge", store.inches(lo.exteriorHeight))) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func summary(_ lo: OpeningLayout?, _ w: FramedWall?) -> some View {
        Section {
            if let lo, !lo.issues.contains(.sizeMissing) {
                AnswerCard(items: [
                    AnswerItem(label: tx("Rough opening"), value: store.inches(lo.roWidth) + " × " + store.inches(lo.roHeight)),
                    AnswerItem(label: tx("Head"), value: store.inches(lo.roHead)),
                    AnswerItem(label: opening.kind.hasSill ? tx("Sill") : tx("Bottom"), value: store.inches(lo.roBottom)),
                ])
                if let w {
                    Text(memberLine(lo, w)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
            } else {
                Text(tx("Enter the size to see the framing.")).foregroundStyle(.secondary)
            }
            IssueList(blocking: lo?.issues.filter { $0.blocking && $0 != .sizeMissing }.map { $0.text(store) } ?? [],
                      notes: lo?.issues.filter { !$0.blocking }.map { $0.text(store) } ?? [])
        }
    }

    /// Header, flats, jacks, kings and sill in one line; tap to change them.
    private var framingRow: some View {
        let o = opening.resolved { store.toolValues[$0]?.value }
        var parts = [(o.headerName.isEmpty ? store.inches(o.headerDepth) : o.headerName) + " " + tx("header")]
        if o.headFlat { parts.append(tx("flat between jacks")) }
        parts.append("\(o.jacksLeft)+\(o.kingsLeft)")
        if o.kind.hasSill { parts.append(o.sloped ? tx("sloped sill") : tx("flat sill")) }
        return Section {
            Button { withAnimation { showFraming.toggle() } } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tx("Framing")).foregroundStyle(.primary)
                        Text(parts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: showFraming ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func row(_ title: String, _ value: String, strong: Bool = false) -> some View {
        HStack {
            Text(title).foregroundStyle(strong ? .primary : .secondary)
            Spacer()
            Text(value).foregroundStyle(Color.brand).fontWeight(strong ? .semibold : .regular).monospacedDigit()
        }
    }

    // MARK: Sections

    private var kindSection: some View {
        Section {
            Picker(tx("Type"), selection: Binding(get: { opening.kind }, set: { new in
                let old = opening.kind
                opening.kind = new
                if new.prefix != old.prefix, let n = Int(opening.tag.dropFirst()) { opening.tag = new.prefix + String(format: "%02d", n) }
                if new.isDoor && !old.isDoor { opening.headerPlacement = .followsOpening }
            })) {
                ForEach(OpeningKind.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
            }
            HStack {
                Text(tx("Tag"))
                Spacer()
                TextField("W01", text: $opening.tag).multilineTextAlignment(.trailing).foregroundStyle(Color.brand)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
            }
        }
    }

    @ViewBuilder
    private func sizeSection(_ lo: OpeningLayout?) -> some View {
        Section {
            Picker(tx("Size from"), selection: $opening.exactRO) {
                Text(tx("Unit + clearance")).tag(false)
                Text(tx("Exact rough opening")).tag(true)
            }
            .pickerStyle(.segmented)
            if opening.exactRO {
                MeasureField(title: tx("Rough opening width"), key: k + "rw")
                MeasureField(title: tx("Rough opening height"), key: k + "rh")
            } else {
                MeasureField(title: tx("Actual unit width"), key: k + "uw")
                MeasureField(title: tx("Actual unit height"), key: k + "uh")
                clearanceRow(tx("Extra width"), "cw", remembered: $rememberedW)
                clearanceRow(tx("Extra height"), "ch", remembered: $rememberedH)
                Toggle(tx("Enter per side"), isOn: $perSide)
            }
        } header: {
            Text(tx("Size"))
        } footer: {
            Text(opening.exactRO
                 ? tx("A rough opening from the plans or the maker: no clearance is added.")
                 : (perSide ? tx("Per side: the total is both sides added together.") : tx("Extra is the total, both sides together. Your last choice is remembered: check the maker's rough opening.")))
        }
    }

    private func clearanceRow(_ title: String, _ f: String, remembered: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                if let t = v(f) {
                    Text(perSide ? store.inches(t / 2) + " " + tx("each side") + " · " + store.inches(t) : store.inches(t) + " " + tx("total"))
                        .foregroundStyle(Color.brand).monospacedDigit()
                } else {
                    Text(tx("Pick one")).foregroundStyle(.orange)
                }
            }
            ValuePresets(key: k + f, presets: Self.clearances, scale: perSide ? 2 : 1) { remembered.wrappedValue = $0 * (perSide ? 2 : 1) }
            MeasureField(title: perSide ? tx("Other, each side") : tx("Other, total"), key: k + (perSide ? f + "s" : f), placeholder: tx("Type"))
        }
        .onChange(of: store.toolValues[k + f]) { _, q in if let q, !perSide { remembered.wrappedValue = q.value } }
    }

    private var positionSection: some View {
        Section {
            Picker(tx("Measure to"), selection: $opening.positionReference) {
                Text(tx("Left edge")).tag(HorizontalReference.leftEdge)
                Text(tx("Centre")).tag(HorizontalReference.center)
                Text(tx("Right edge")).tag(HorizontalReference.rightEdge)
            }
            .pickerStyle(.segmented)
            Picker(tx("From"), selection: $opening.fromRight) {
                Text(tx("Left end of the wall")).tag(false)
                Text(tx("Right end of the wall")).tag(true)
            }
            MeasureField(title: tx("Distance"), key: k + "pos")
        } header: {
            Text(tx("Position"))
        } footer: {
            Text(tx("To the rough opening, not the framing."))
        }
    }

    @ViewBuilder
    private var heightSection: some View {
        if opening.kind.isDoor {
            Section {
                Toggle(tx("Bottom plate cut out"), isOn: $opening.removePlate)
                MeasureField(title: tx("Allowance under the door"), key: k + "fa", placeholder: "0")
            } header: {
                Text(tx("Height"))
            } footer: {
                Text(opening.removePlate ? tx("The rough opening starts at the subfloor. The plate is cut out after the wall stands.")
                                         : tx("The rough opening starts on top of the bottom plate."))
            }
        } else {
            Section {
                Picker(tx("Opening height"), selection: $opening.heightMode) {
                    Text(tx("As high as it goes")).tag(OpeningHeightMode.maximum)
                    Text(tx("Head at")).tag(OpeningHeightMode.head)
                    Text(tx("Sill at")).tag(OpeningHeightMode.sill)
                    Text(tx("Centre at")).tag(OpeningHeightMode.center)
                    Text(tx("Down from the top of the wall")).tag(OpeningHeightMode.fromTop)
                }
                if opening.heightMode != .maximum {
                    MeasureField(title: heightTitle, key: k + "el")
                    if opening.heightMode != .fromTop {
                        Picker(tx("Measured from"), selection: $opening.elevationReference) {
                            Text(tx("Subfloor")).tag(ElevationReference.subfloor)
                            Text(tx("Finished floor")).tag(ElevationReference.finishedFloor)
                            Text(tx("Top of the bottom plate")).tag(ElevationReference.plateTop)
                        }
                        if opening.elevationReference == .finishedFloor {
                            MeasureField(title: tx("Floor build-up"), key: k + "fb")
                        }
                    }
                    if opening.heightMode == .sill && opening.sloped {
                        Picker(tx("Sill height is at"), selection: $opening.sillLowEdge) {
                            Text(tx("Interior (high) edge")).tag(false)
                            Text(tx("Exterior (low) edge")).tag(true)
                        }
                    }
                }
            } header: {
                Text(tx("Height"))
            } footer: {
                if opening.heightMode == .maximum { Text(tx("The header goes against the top plates; the opening sits right under it.")) }
            }
        }
    }

    private var heightTitle: String {
        switch opening.heightMode {
        case .head: return tx("Head height")
        case .sill: return tx("Sill height")
        case .center: return tx("Centre height")
        case .fromTop: return tx("Down from the top")
        case .maximum: return ""
        }
    }

    private var headerSection: some View {
        Section {
            if opening.kind.isDoor || opening.heightMode != .maximum {
                Picker(tx("Header"), selection: $opening.headerPlacement) {
                    Text(tx("Against the top plates (level walls)")).tag(HeaderPlacement.againstPlates)
                    Text(tx("Right above the opening")).tag(HeaderPlacement.followsOpening)
                    Text(tx("At a height")).tag(HeaderPlacement.custom)
                }
                if opening.headerPlacement == .custom {
                    MeasureField(title: tx("Underside of the header"), key: k + "he")
                }
            }
            Picker(tx("Header size"), selection: Binding(get: { opening.headerName }, set: { name in
                opening.headerName = name
                if let h = Self.headers.first(where: { $0.name == name }) {
                    store.toolValues[k + "hd"] = Quantity(value: h.depth, dimension: 1)
                    store.toolValues[k + "hpt"] = Quantity(value: h.ply, dimension: 1)
                }
            })) {
                ForEach(Self.headers, id: \.name) { Text($0.name).tag($0.name) }
                Text(tx("Custom")).tag("")
            }
            if opening.headerName.isEmpty {
                MeasureField(title: tx("Header depth (height)"), key: k + "hd", placeholder: store.inches(opening.headerDepth))
                MeasureField(title: tx("Ply thickness"), key: k + "hpt", placeholder: store.inches(opening.headerPlyThickness))
            }
            Stepper(tx("{0} plies", "\(opening.headerPlies)"), value: $opening.headerPlies, in: 1...4)
            Toggle(tx("Flat under the header, between the jacks"), isOn: $opening.headFlat)
            Toggle(tx("Flat on top of the header"), isOn: $opening.topFlat)
            DisclosureGroup(tx("Jacks and kings: {0}", packsSummary), isExpanded: $showPacks) {
                Stepper(tx("Jacks left: {0}", "\(opening.jacksLeft)"), value: $opening.jacksLeft, in: 1...4)
                Stepper(tx("Jacks right: {0}", "\(opening.jacksRight)"), value: $opening.jacksRight, in: 1...4)
                Stepper(tx("Kings left: {0}", "\(opening.kingsLeft)"), value: $opening.kingsLeft, in: 0...3)
                Stepper(tx("Kings right: {0}", "\(opening.kingsRight)"), value: $opening.kingsRight, in: 0...3)
                if opening.headFlat { MeasureField(title: tx("Head flat thickness"), key: k + "hft", placeholder: store.inches(1.5)) }
                if opening.topFlat { MeasureField(title: tx("Top flat thickness"), key: k + "tft", placeholder: store.inches(1.5)) }
            }
        } header: {
            Text(tx("Header"))
        } footer: {
            Text(tx("Jacks run up to the header on both sides; the flat fits between them. Header size as on your plans: BuildKey doesn't size headers (that needs verified span tables or an engineer)."))
        }
    }

    private var packsSummary: String {
        if opening.jacksLeft == opening.jacksRight && opening.kingsLeft == opening.kingsRight {
            return tx("{0} + {1} each side", "\(opening.jacksLeft)", "\(opening.kingsLeft)")
        }
        return "\(opening.jacksLeft)+\(opening.kingsLeft) / \(opening.jacksRight)+\(opening.kingsRight)"
    }

    @ViewBuilder
    private func sillSection(_ lo: OpeningLayout?, _ w: FramedWall?) -> some View {
        let sloped = (v("drop") ?? 0) > 0
        Section {
            Picker(tx("Sill"), selection: Binding(get: { sloped }, set: { on in
                store.endEdit()
                store.toolValues[k + "drop"] = on ? Quantity(value: 0.375, dimension: 1) : nil
            })) {
                Text(tx("Flat")).tag(false)
                Text(tx("Sloped to the outside")).tag(true)
            }
            .pickerStyle(.segmented)
            if sloped {
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text(tx("Drop across the sill")); Spacer() }
                    ValuePresets(key: k + "drop", presets: [("¼", 0.25), ("⅜", 0.375), ("½", 0.5)])
                    MeasureField(title: tx("Other drop"), key: k + "drop")
                }
                Picker(tx("How"), selection: $opening.sillMethod) {
                    Text(tx("Bevel the cripple tops")).tag(SillMethod.beveledCripples)
                    Text(tx("Square cripples, tapered shim")).tag(SillMethod.taperedShim)
                }
                if let lo, let w, !lo.issues.contains(.sizeMissing) {
                    SillSectionDrawing(layout: lo, depth: w.settings.studDepth, store: store)
                        .frame(height: 200)
                        .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))
                }
            }
            Picker(tx("Sill boards"), selection: $opening.sills) {
                Text(tx("Single")).tag(1)
                Text(tx("Double")).tag(2)
            }
            DisclosureGroup(tx("Sill details"), isExpanded: $showSillDetail) {
                MeasureField(title: tx("Sill board thickness"), key: k + "st", placeholder: store.inches(1.5))
                if sloped {
                    MeasureField(title: tx("Run across the sill"), key: k + "run", placeholder: store.inches(w?.settings.studDepth ?? 3.5))
                    Picker(tx("Sill thickness counted as"), selection: $opening.sillGeometry) {
                        Text(tx("Same vertical thickness")).tag(SillGeometry.verticalThickness)
                        Text(tx("Tilted board, exact")).tag(SillGeometry.rigidBoard)
                    }
                }
            }
        } header: {
            Text(tx("Sill"))
        } footer: {
            Text(sloped ? tx("Always drains out: interior high, exterior low. The opening height is kept at the high (interior) side. Not a substitute for a sill pan or flashing.")
                        : tx("Lower cripples sit on the wall's own layout, never spaced out inside the window."))
        }
    }

    private var order: [ToolField] {
        var f: [ToolField] = []
        if opening.exactRO {
            f += [ToolField(key: k + "rw", title: tx("Rough opening width")), ToolField(key: k + "rh", title: tx("Rough opening height"))]
        } else {
            f += [ToolField(key: k + "uw", title: tx("Actual unit width")), ToolField(key: k + "uh", title: tx("Actual unit height")),
                  ToolField(key: k + (perSide ? "cws" : "cw"), title: tx("Extra width")), ToolField(key: k + (perSide ? "chs" : "ch"), title: tx("Extra height"))]
        }
        if !quick { f.append(ToolField(key: k + "pos", title: tx("Distance"))) }
        if opening.kind.isDoor {
            f.append(ToolField(key: k + "fa", title: tx("Allowance under the door")))
        } else if opening.heightMode != .maximum {
            f.append(ToolField(key: k + "el", title: heightTitle))
            if opening.elevationReference == .finishedFloor { f.append(ToolField(key: k + "fb", title: tx("Floor build-up"))) }
        }
        if opening.headerPlacement == .custom { f.append(ToolField(key: k + "he", title: tx("Underside of the header"))) }
        if opening.headerName.isEmpty {
            f += [ToolField(key: k + "hd", title: tx("Header depth (height)")), ToolField(key: k + "hpt", title: tx("Ply thickness"))]
        }
        if opening.kind.hasSill {
            f += [ToolField(key: k + "drop", title: tx("Other drop")), ToolField(key: k + "st", title: tx("Sill board thickness")),
                  ToolField(key: k + "run", title: tx("Run across the sill"))]
        }
        f += [ToolField(key: k + "hft", title: tx("Head flat thickness")), ToolField(key: k + "tft", title: tx("Top flat thickness"))]
        return f
    }
}

// MARK: - Sill section

/// The sill seen from the end: interior on the left (high), exterior on the right (low), the cripple under it with
/// its long and short points. The drop is drawn bigger than it is so it can be seen; the numbers are exact.
struct SillSectionDrawing: View {
    let layout: OpeningLayout
    let depth: Double
    let store: CalculatorStore

    var body: some View {
        Canvas { c, size in
            let amber = Color.brand
            let lo = layout
            let o = lo.opening
            let lc = lo.lowerCripple ?? (0, 0)
            let w = min(size.width * 0.44, 190), x0 = (size.width - w) / 2
            let yBase = size.height - 26, yTop: CGFloat = 52
            let exaggerate: CGFloat = 22
            let sillH: CGFloat = 16 * CGFloat(max(1, o.sills))
            // Cripple: square bottom, top falls to the exterior.
            var cr = Path()
            cr.move(to: CGPoint(x: x0, y: yBase))
            cr.addLine(to: CGPoint(x: x0, y: yTop + sillH))
            cr.addLine(to: CGPoint(x: x0 + w, y: yTop + sillH + (o.sillMethod == .beveledCripples ? exaggerate : exaggerate)))
            cr.addLine(to: CGPoint(x: x0 + w, y: yBase))
            cr.closeSubpath()
            if o.sillMethod == .taperedShim {
                cr = Path(CGRect(x: x0, y: yTop + sillH + exaggerate, width: w, height: yBase - yTop - sillH - exaggerate))
                var shim = Path()
                shim.move(to: CGPoint(x: x0, y: yTop + sillH)); shim.addLine(to: CGPoint(x: x0 + w, y: yTop + sillH + exaggerate))
                shim.addLine(to: CGPoint(x: x0 + w, y: yTop + sillH + exaggerate)); shim.addLine(to: CGPoint(x: x0, y: yTop + sillH + exaggerate))
                shim.closeSubpath()
                c.fill(shim, with: .color(.gray.opacity(0.5)))
            }
            c.fill(cr, with: .color(amber.opacity(0.25)))
            c.stroke(cr, with: .color(amber), lineWidth: 1.2)
            var sill = Path()
            sill.move(to: CGPoint(x: x0, y: yTop)); sill.addLine(to: CGPoint(x: x0 + w, y: yTop + exaggerate))
            sill.addLine(to: CGPoint(x: x0 + w, y: yTop + exaggerate + sillH)); sill.addLine(to: CGPoint(x: x0, y: yTop + sillH))
            sill.closeSubpath()
            c.fill(sill, with: .color(Color.orange.opacity(0.7)))
            c.stroke(sill, with: .color(.orange), lineWidth: 1)
            // Drain arrow.
            var arrow = Path()
            let a0 = CGPoint(x: x0 + w * 0.25, y: yTop - 14), a1 = CGPoint(x: x0 + w + 18, y: yTop + exaggerate - 6)
            arrow.move(to: a0); arrow.addLine(to: a1)
            arrow.move(to: a1); arrow.addLine(to: CGPoint(x: a1.x - 9, y: a1.y - 6))
            arrow.move(to: a1); arrow.addLine(to: CGPoint(x: a1.x - 7, y: a1.y + 5))
            c.stroke(arrow, with: .color(Color(red: 0.4, green: 0.75, blue: 1)), lineWidth: 1.6)
            let f = Font.system(size: 12, weight: .semibold)
            c.draw(Text(tx("INTERIOR")).font(f).foregroundColor(Color(red: 0.4, green: 0.85, blue: 0.6)), at: CGPoint(x: x0, y: 14), anchor: .leading)
            c.draw(Text(tx("EXTERIOR")).font(f).foregroundColor(.orange), at: CGPoint(x: x0 + w, y: 14), anchor: .trailing)
            let small = Font.system(size: 12, weight: .medium)
            c.draw(Text(tx("LONG") + "\n" + store.inches(lc.long)).font(small).foregroundColor(.white),
                   at: CGPoint(x: x0 - 8, y: (yBase + yTop + sillH) / 2), anchor: .trailing)
            c.draw(Text(tx("SHORT") + "\n" + store.inches(lc.short)).font(small).foregroundColor(.white),
                   at: CGPoint(x: x0 + w + 8, y: (yBase + yTop + sillH + exaggerate) / 2), anchor: .leading)
            c.draw(Text(tx("Drop {0}", store.inches(o.sillDrop)) + " · " + store.number(lo.bevel, places: 2) + "° " + tx("from square"))
                    .font(small).foregroundColor(amber), at: CGPoint(x: size.width / 2, y: 32))
            c.draw(Text(store.inches(lo.sillRun) + " " + tx("run")).font(.system(size: 11)).foregroundColor(.gray),
                   at: CGPoint(x: size.width / 2, y: yBase + 13))
        }
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityLabel(tx("Sill drains to the exterior. Long point {0} interior, short point {1} exterior.",
                               store.inches(layout.lowerCripple?.long ?? 0), store.inches(layout.lowerCripple?.short ?? 0)))
    }
}

// MARK: - Results

/// Plate marks: where every stud, king, jack and cripple goes, from the layout end.
struct PlateMarksView: View {
    @Environment(CalculatorStore.self) private var store
    let wall: FramedWall
    @Binding var selected: String?
    @AppStorage("wall.markEdge") private var markEdge = 0
    /// 0 bottom plate, 1 top plate.
    @AppStorage("wall.markPlate") private var plate = 0
    @State private var all = false

    private var sloped: Bool { Set(wall.points.map { ($0.h * 1000).rounded() }).count > 1 }

    private func position(_ m: PlateMark, _ W: Double) -> Double {
        let u = m.near + Double(markEdge) * W / 2
        return plate == 1 ? WallFraming.alongTop(wall, u) : u
    }

    var body: some View {
        let marks = WallFraming.marks(wall).filter { plate == 0 || WallFraming.topPlateRoles.contains($0.member.role) }
        let W = wall.settings.studWidth
        Picker(tx("Plate"), selection: $plate) {
            Text(tx("Bottom plate")).tag(0)
            Text(tx("Top plate")).tag(1)
        }
        .pickerStyle(.segmented)
        if plate == 1 {
            Text(sloped ? tx("Measured along the slope of the top plate, from the same end. Jacks and cripples under openings aren't on it.")
                        : tx("Flat top: same marks as the bottom plate, without jacks and lower cripples."))
                .font(.footnote).foregroundStyle(.secondary)
        }
        let shown = all ? marks : Array(marks.prefix(10))
        Picker(tx("Mark to"), selection: $markEdge) {
            Text(tx("Near edge")).tag(0)
            Text(tx("Centre")).tag(1)
            Text(tx("Far edge")).tag(2)
        }
        .pickerStyle(.segmented)
        ForEach(Array(shown.enumerated()), id: \.offset) { _, m in
            Button { selected = m.member.id } label: {
                HStack {
                    Text(m.symbol).font(.headline.monospaced()).frame(width: 26).foregroundStyle(Color.brand)
                    Text(store.isMetric ? store.inches(position(m, W))
                                        : store.text(Quantity(value: position(m, W), dimension: 1), as: .inches).text)
                        .monospacedDigit()
                    Spacer()
                    Text(m.member.role.title + (m.member.opening.map { " · " + $0 } ?? "")).font(.caption).foregroundStyle(.secondary)
                }
                .foregroundStyle(selected == m.member.id ? Color.brand : .primary)
            }
        }
        if marks.count > 10 {
            Button(all ? tx("Show less") : tx("Show all {0} marks", "\(marks.count)")) { all.toggle() }
        }
    }
}

/// The cut list: pieces grouped by what they are, their size and cut. Tapping a line lights them up in the drawing.
struct MemberCutList: View {
    @Environment(CalculatorStore.self) private var store
    let wall: FramedWall
    @Binding var selected: String?

    var body: some View {
        let groups = WallFraming.groups(wall.members)
        let blocked = Set(wall.openings.filter { $0.issues.contains { $0.blocking } }.map(\.tag))
        ForEach(groups) { g in
            Button { selected = g.ids.first } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(g.count)×").monospacedDigit().frame(width: 40, alignment: .leading).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(g.role.title + (g.opening.map { " · " + $0 } ?? "")).foregroundStyle(.primary)
                        if let note = cutNote(g) { Text(note).font(.caption).foregroundStyle(.secondary) }
                        if let t = g.opening, blocked.contains(t) {
                            Text(tx("Fix {0} first", t)).font(.caption.weight(.semibold)).foregroundStyle(.red)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(store.inches(g.length)).monospacedDigit().foregroundStyle(Color.brand)
                        if abs(g.length - g.short) > 1e-6 { Text(store.inches(g.short)).font(.caption).monospacedDigit().foregroundStyle(.secondary) }
                    }
                }
                .opacity(g.opening.map { blocked.contains($0) } == true ? 0.45 : 1)
                .padding(.vertical, 2)
                .background(g.ids.contains(selected ?? "") ? Color.brand.opacity(0.12) : Color.clear)
            }
        }
    }

    private func cutNote(_ g: MemberGroup) -> String? {
        var parts: [String] = []
        if g.role == .header { parts.append(tx("{0} plies", "\(g.pieces)")) }
        switch g.bevelNote {
        case .interiorLong:
            parts.append(tx("Interior LONG / exterior SHORT, {0}° from square", store.number(g.bevel, places: 2)))
        case .rakeLongLeft:
            parts.append(tx("Long point left, {0}° from square", store.number(g.bevel, places: 2)))
        case .rakeLongRight:
            parts.append(tx("Long point right, {0}° from square", store.number(g.bevel, places: 2)))
        case .sloped:
            parts.append(tx("Slopes to the outside"))
        case .none:
            if g.bevel > 0.01 { parts.append(store.number(g.bevel, places: 2) + "°") }
        }
        if [.headFlat, .topFlat, .sill].contains(g.role) { parts.append(tx("laid flat")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// What to buy: boards by size and length (kerf counted), plus sheathing. Exact counts, and the waste allowance apart.
struct WallMaterialsView: View {
    @Environment(CalculatorStore.self) private var store
    let members: [WallMember]
    let walls: [FramedWall]
    @AppStorage("wall.studStock") private var studStockRaw = "92.625,104.625,116.625"
    @AppStorage("wall.longStock") private var longStockRaw = "96,120,144,168,192"
    @AppStorage("wall.waste") private var waste = 10.0

    static func lengths(_ raw: String) -> [Double] { raw.split(separator: ",").compactMap { Double($0) } }

    var body: some View {
        let lines = WallFraming.materials(members, studStocks: Self.lengths(studStockRaw), longStocks: Self.lengths(longStockRaw))
        ForEach(lines) { line in
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(line.stock).fontWeight(.semibold)
                    Spacer()
                    Text(tx("{0} boards", "\(line.boards.count)")).foregroundStyle(Color.brand).monospacedDigit()
                }
                Text(boardText(line.boards)).font(.callout).monospacedDigit()
                Text(tx("{0} pieces · {1} of cuts", "\(line.pieces)", store.inches(line.linear))).font(.caption).foregroundStyle(.secondary)
                if line.tooLong > 0 { Text(tx("{0} longer than your longest board", "\(line.tooLong)")).font(.caption).foregroundStyle(.red) }
            }
        }
        if waste > 0 {
            let total = lines.reduce(0) { $0 + $1.boards.count }
            HStack {
                Text(tx("Waste allowance {0}%", store.number(waste, places: 0)))
                Spacer()
                Text("+\(Int((Double(total) * waste / 100).rounded(.up)))").foregroundStyle(Color.brand)
            }
        }
        let sheets = walls.map { WallFraming.sheathing($0) }
        if !sheets.isEmpty {
            HStack {
                Text(tx("Sheathing, 4×8 standing"))
                Spacer()
                Text("\(sheets.reduce(0) { $0 + $1.sheets })").foregroundStyle(Color.brand)
            }
            HStack {
                Text(tx("Wall area, gross / net")).foregroundStyle(.secondary)
                Spacer()
                Text(store.text(Quantity(value: sheets.reduce(0) { $0 + $1.gross }, dimension: 2)).text + " / "
                     + store.text(Quantity(value: sheets.reduce(0) { $0 + $1.net }, dimension: 2)).text)
                    .font(.callout).monospacedDigit()
            }
        }
    }

    private func boardText(_ boards: [StockBoard]) -> String {
        var counts: [Double: Int] = [:]
        for b in boards { counts[b.stock, default: 0] += 1 }
        return counts.keys.sorted(by: >).map { l in
            "\(counts[l]!) × " + (store.isMetric ? store.length(l) : (l.truncatingRemainder(dividingBy: 12) == 0 ? "\(Int(l / 12))′" : store.inches(l)))
        }.joined(separator: "  ·  ")
    }
}

/// Stock lengths you can buy, by kind.
struct WallStockSettings: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("wall.studStock") private var studStockRaw = "92.625,104.625,116.625"
    @AppStorage("wall.longStock") private var longStockRaw = "96,120,144,168,192"
    @AppStorage("wall.waste") private var waste = 10.0

    var body: some View {
        chips(tx("Precut studs"), [92.625, 104.625, 116.625], $studStockRaw)
        chips(tx("Boards"), [96, 120, 144, 168, 192, 240], $longStockRaw)
        Stepper(tx("Waste allowance {0}%", store.number(waste, places: 0)), value: $waste, in: 0...30, step: 5)
    }

    private func chips(_ title: String, _ all: [Double], _ raw: Binding<String>) -> some View {
        let on = Set(WallMaterialsView.lengths(raw.wrappedValue))
        return VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(all, id: \.self) { l in
                        Button(store.isMetric ? store.inches(l) : (l.truncatingRemainder(dividingBy: 12) == 0 ? "\(Int(l / 12))′" : store.inches(l))) {
                            var set = on
                            if set.contains(l) { set.remove(l) } else { set.insert(l) }
                            raw.wrappedValue = set.sorted().map { String($0) }.joined(separator: ",")
                        }
                        .font(.callout.monospacedDigit())
                        .buttonStyle(.bordered)
                        .tint(on.contains(l) ? Color.brand : Color.gray)
                    }
                }
            }
        }
    }
}
