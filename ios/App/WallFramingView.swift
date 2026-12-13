import SwiftUI

// Wall Framing: rake, gable, off-centre gable and multi-slope walls on one screen.
// Everything shown (drawing, cut list, plates, materials) comes from one WallFraming.frame result.

enum LumberSize: String, CaseIterable, Identifiable {
    case x3 = "2×3", x4 = "2×4", x6 = "2×6", x8 = "2×8", x10 = "2×10", custom
    var id: String { rawValue }
    /// Actual size: thickness in the wall, then depth.
    var actual: (Double, Double)? {
        switch self {
        case .x3: return (1.5, 2.5)
        case .x4: return (1.5, 3.5)
        case .x6: return (1.5, 5.5)
        case .x8: return (1.5, 7.25)
        case .x10: return (1.5, 9.25)
        case .custom: return nil
        }
    }
    var title: String { self == .custom ? tx("Custom") : rawValue }
}

struct WallFramingTool: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("wall.kind") private var kindRaw = WallKind.rake.rawValue
    /// Rake: 0 both heights, 1 pitch, 2 angle. Gable: 0 peak height, 1 pitch.
    @AppStorage("wall.rakeMode") private var rakeMode = 0
    @AppStorage("wall.gableMode") private var gableMode = 0
    @AppStorage("wall.knownLow") private var knownLow = true
    @AppStorage("wall.highLeft") private var highOnLeft = false
    @AppStorage("wall.sections") private var sectionCount = 3
    @AppStorage("wall.lumber") private var lumberRaw = LumberSize.x4.rawValue
    @AppStorage("wall.top") private var topPlates = 2
    @AppStorage("wall.bottom") private var bottomPlates = 1
    @AppStorage("wall.fromRight") private var fromRight = false
    @AppStorage("wall.centreMarks") private var centreMarks = false
    @AppStorage("wall.doubleEnds") private var doubleEnds = false
    @AppStorage("wall.clear") private var clearHeights = false
    /// Cut list shows 0 long point, 1 short point, 2 both.
    @AppStorage("wall.points") private var pointsShown = 0
    @State private var detail: Int?
    @State private var enlarged = false
    @State private var allStuds = false
    @State private var showMaterials = false
    @State private var showAdvanced = false
    /// The wall's openings (sizes typed for each live in the tool values, see WallOpening.key).
    @AppStorage("wall.openings") private var openingsJSON = "[]"
    /// 0 a whole wall, 1 one opening on its own.
    @AppStorage("wall.entry") private var entry = 0
    @AppStorage("wall.quick") private var quickJSON = ""
    /// Layout, Openings, Cut list, Materials.
    @AppStorage("wall.tab") private var tab = 0
    @AppStorage("wall.exterior") private var exteriorWall = true
    @AppStorage("wall.bearing") private var bearing = 0
    @AppStorage("wall.supports") private var collisionSupports = false
    @State private var selectedMember: String?
    @State private var editing: UUID?
    @State private var importingSchedule = false

    private var kind: WallKind { WallKind(rawValue: kindRaw) ?? .rake }
    /// Screenshots only: the results right under the drawing.
    static var demoResultsFirst: Bool { ["wall-openings", "wall-cutlist", "wall-materials"].contains(TrimDemo.screen ?? "") }
    private var lumber: LumberSize { LumberSize(rawValue: lumberRaw) ?? .x4 }
    private func v(_ key: String) -> Double? { store.toolValues[key]?.value }

    // MARK: Inputs → geometry

    private var settings: FramingSettings { WallInputs.live(store).settings }

    private var openings: [WallOpening] {
        (try? JSONDecoder().decode([WallOpening].self, from: Data(openingsJSON.utf8))) ?? []
    }

    private func setOpenings(_ list: [WallOpening]) {
        openingsJSON = (try? JSONEncoder().encode(list)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    private var resolvedOpenings: [WallOpening] { openings.map { $0.resolved { store.toolValues[$0]?.value } } }

    private func framed(_ points: [WallPoint]) -> FramedWall {
        WallFraming.frame(points, settings: settings, openings: resolvedOpenings)
    }

    private func binding(_ id: UUID) -> Binding<WallOpening> {
        Binding(get: { openings.first { $0.id == id } ?? WallOpening() },
                set: { new in var l = openings; if let i = l.firstIndex(where: { $0.id == id }) { l[i] = new; setOpenings(l) } })
    }

    private func newOpening(_ kind: OpeningKind, tag: String) -> WallOpening {
        var o = WallOpening(tag: tag, kind: kind)
        o.headerName = lumber == .x4 ? "2×6" : "2×8"
        if let h = OpeningEditor.headers.first(where: { $0.name == o.headerName }) {
            store.toolValues[o.key + "hd"] = Quantity(value: h.depth, dimension: 1)
        }
        let cw = UserDefaults.standard.object(forKey: "wall.clearW") as? Double ?? -1
        let ch = UserDefaults.standard.object(forKey: "wall.clearH") as? Double ?? -1
        if cw >= 0 { store.toolValues[o.key + "cw"] = Quantity(value: cw, dimension: 1) }
        if ch >= 0 { store.toolValues[o.key + "ch"] = Quantity(value: ch, dimension: 1) }
        return o
    }

    private func addOpening(_ kind: OpeningKind) {
        store.endEdit()
        let o = newOpening(kind, tag: WallOpening.nextTag(kind, in: openings))
        setOpenings(openings + [o])
        editing = o.id
    }

    private func deleteOpening(_ id: UUID) {
        store.endEdit()
        guard let o = openings.first(where: { $0.id == id }) else { return }
        store.toolValues = store.toolValues.filter { !$0.key.hasPrefix(o.key) }
        setOpenings(openings.filter { $0.id != id })
    }

    /// A copy beside it: same size and framing, the next tag, 2 ft further along.
    private func duplicate(_ id: UUID) {
        guard let o = openings.first(where: { $0.id == id }) else { return }
        var c = o
        c.id = UUID()
        c.tag = WallOpening.nextTag(o.kind, in: openings)
        for (key, q) in store.toolValues where key.hasPrefix(o.key) {
            store.toolValues[c.key + String(key.dropFirst(o.key.count))] = q
        }
        let width = o.resolved { store.toolValues[$0]?.value }.roWidth
        let pos = store.toolValues[o.key + "pos"]?.value ?? 0
        store.toolValues[c.key + "pos"] = Quantity(value: pos + (o.fromRight ? -1 : 1) * (width + 24), dimension: 1)
        setOpenings(openings + [c])
    }

    // MARK: Quick opening

    private var quickOpening: WallOpening? {
        (try? JSONDecoder().decode(WallOpening.self, from: Data(quickJSON.utf8)))
    }

    private var quickBinding: Binding<WallOpening> {
        Binding(get: { quickOpening ?? WallOpening() },
                set: { quickJSON = (try? JSONEncoder().encode($0)).flatMap { String(data: $0, encoding: .utf8) } ?? "" })
    }

    private var quickWall: FramedWall? {
        guard let o = quickOpening else { return nil }
        let resolved = o.resolved { store.toolValues[$0]?.value }
        let frame = { (h: Double) in WallFraming.quickOpening(resolved, wallHeight: h, settings: settings, layoutReference: v("wall.qref")) }
        if let h = v("wall.qh") { return frame(h) }
        // No wall height given: a standard 8' wall (92 5/8" studs + 3 plates), or the lowest wall the opening and its
        // header fit under when 8' is too short (a tall window or door).
        let fits = { (w: FramedWall) in !(w.openings.first?.issues.contains { $0 == .tooTallForHeader || $0 == .headerAboveTop } ?? false) }
        let standard = frame(97.125)
        if fits(standard) { return standard }
        var lo = 97.125, hi = 600.0
        guard fits(frame(hi)) else { return standard }
        for _ in 0..<40 { let mid = (lo + hi) / 2; if fits(frame(mid)) { hi = mid } else { lo = mid } }
        // Round up to the next 1/8 in.
        return frame((hi * 8).rounded(.up) / 8)
    }

    /// Copies the quick opening into the whole wall, centred where you say, and opens it there.
    private func putInWall() {
        guard let o = quickOpening else { return }
        store.endEdit()
        var c = o
        c.id = UUID()
        c.tag = WallOpening.nextTag(o.kind, in: openings)
        c.positionReference = .center
        c.positionUnknown = false
        for (key, q) in store.toolValues where key.hasPrefix(o.key) {
            store.toolValues[c.key + String(key.dropFirst(o.key.count))] = q
        }
        store.toolValues[c.key + "pos"] = nil
        setOpenings(openings + [c])
        entry = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { editing = c.id }
    }

    /// Which size on the drawing edits which box.
    private var drawingKeys: [String: String] {
        switch kind {
        case .rake:
            if rakeMode == 0 { return ["length": "wall.length", "left": highOnLeft ? "wall.high" : "wall.low", "right": highOnLeft ? "wall.low" : "wall.high"] }
            let leftIsLow = !highOnLeft
            var k = ["length": "wall.length", "slope": rakeMode == 1 ? "wall.pitch" : "wall.angle"]
            k[leftIsLow == knownLow ? "left" : "right"] = "wall.known"
            return k
        case .gable:
            var k = ["length": "wall.length", "left": "wall.end", "right": "wall.end"]
            if gableMode == 0 { k["peak"] = "wall.peak" } else { k["slope"] = "wall.pitch" }
            return k
        case .asymmetric:
            return ["length": "wall.length", "left": "wall.left", "right": "wall.right", "peak": "wall.peak", "peakAt": "wall.peakAt"]
        case .custom:
            return ["left": "wall.start"]
        }
    }

    /// The names shown on the sample drawing, before anything's typed.
    private var drawingNames: [String: String] {
        var n: [String: String] = [:]
        for (spot, key) in drawingKeys where store.toolValues[key] == nil { n[spot] = order.first { $0.key == key }?.title ?? "" }
        // Worked out, not typed: blank until it can be.
        if drawingKeys["slope"] == nil { n["slope"] = "" }
        if kind == .gable, gableMode == 1 { n["peak"] = "" }
        return n
    }

    /// Tap a size on the drawing: type it with the keypad (the list shows the same box).
    private func editFromDrawing(_ key: String) {
        guard let f = order.first(where: { $0.key == key }) else { return }
        store.beginEdit(key, title: f.title, kind: f.kind)
    }

    /// A typical wall of the chosen kind, drawn before the sizes are in.
    private var sampleWall: FramedWall {
        // What's typed so far, typical sizes for the rest: the drawing follows each box as you fill it.
        let L = v("wall.length").flatMap { $0 > 0 ? $0 : nil } ?? (kind == .rake ? 144 : 288)
        let pts: [WallPoint]
        switch kind {
        case .rake:
            var low = v("wall.low"), high = v("wall.high")
            if rakeMode != 0 {
                let known = v("wall.known")
                let rise: Double? = rakeMode == 1 ? v("wall.pitch").map { L * $0 / 12 } : v("wall.angle").map { L * tan($0 * .pi / 180) }
                if knownLow { low = known; high = known.flatMap { k in rise.map { k + $0 } } } else { high = known; low = known.flatMap { k in rise.map { k - $0 } } }
                if low == nil, let h = high { low = h - (rise ?? 24) }
                if high == nil, let l0 = low { high = l0 + (rise ?? 24) }
            }
            let lo = low ?? max((high ?? 120) - 24, 12), hi = high ?? lo + 24
            pts = highOnLeft ? [WallPoint(x: 0, h: hi), WallPoint(x: L, h: lo)] : [WallPoint(x: 0, h: lo), WallPoint(x: L, h: hi)]
        case .gable:
            let end = v("wall.end") ?? 96
            let peak = gableMode == 0 ? (v("wall.peak") ?? end + L / 6) : end + (v("wall.pitch") ?? 4) * L / 24
            pts = [WallPoint(x: 0, h: end), WallPoint(x: L / 2, h: max(peak, end)), WallPoint(x: L, h: end)]
        case .asymmetric:
            let left = v("wall.left") ?? 96, right = v("wall.right") ?? left
            let at = min(max(v("wall.peakAt") ?? L * 2 / 3, 1), L - 1)
            let peak = v("wall.peak") ?? max(left, right) + L / 6
            pts = [WallPoint(x: 0, h: left), WallPoint(x: at, h: max(peak, left, right)), WallPoint(x: L, h: right)]
        case .custom:
            let start = v("wall.start") ?? 96
            pts = [WallPoint(x: 0, h: start), WallPoint(x: 96, h: start + 24), WallPoint(x: 192, h: start + 24), WallPoint(x: 288, h: start)]
        }
        return WallFraming.frame(pts, settings: settings, openings: [])
    }

    /// The upper profile from what's typed, or a reason it can't be worked out yet.
    private var profile: (points: [WallPoint]?, issue: WallIssue?) { WallInputs.live(store).profile }

    // MARK: Screen

    var body: some View {
        let p = profile
        let wall: FramedWall? = entry == 1 ? quickWall : p.points.map { framed($0) }
        Form {
            Section {
                Picker(tx("Frame"), selection: Binding(get: { entry }, set: { store.endEdit(); selectedMember = nil; entry = $0 })) {
                    Text(tx("Whole wall")).tag(0)
                    Text(tx("Quick opening")).tag(1)
                }
                .pickerStyle(.segmented)
            }
            if let wall, !(wall.members.isEmpty && wall.studs.isEmpty) { answerSection(wall) }
            drawingSection(wall, issue: entry == 1 ? nil : p.issue)
            if Self.demoResultsFirst, let wall { resultViews(wall) }
            if entry == 1 {
                quickInputs
            } else {
                Section { WallLibraryBar() }
                Section {
                    SystemPicker()
                    WallKindPicker(kind: Binding(get: { kind }, set: { store.endEdit(); kindRaw = $0.rawValue }))
                        .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))
                }
                inputs
                framingSection
                openingsSection(wall)
            }
            framingOptions
            if let wall, wall.isValid || entry == 1, !wall.members.isEmpty || !wall.studs.isEmpty, !Self.demoResultsFirst {
                resultViews(wall)
                Section {
                    ShareLink(item: shareText(wall)) { Label(tx("Share cut list"), systemImage: "square.and.arrow.up") }
                } footer: {
                    Text(tx("Framing geometry and quantities only: not a structural or code check. Headers are as you entered them, not sized or verified."))
                }
            }
        }
        .navigationDestination(item: $editing) { id in
            OpeningEditor(opening: entry == 1 ? quickBinding : binding(id),
                          wall: { entry == 1 ? quickWall : profile.points.map { framed($0) } },
                          quick: entry == 1,
                          onDelete: { if entry == 1 { quickJSON = "" } else { deleteOpening(id) } })
        }
        .navigationTitle(tx("Wall framing"))
        .charcoalBackground()
        .toolKeypad(order)
        .onAppear(perform: migrateRakeValues)
        .task { if TrimDemo.screen == "wall-editor" { editing = openings.first?.id } }
        .onDisappear { store.toolEdit = nil }
        .sheet(item: Binding(get: { detail.map(StudRef.init) }, set: { detail = $0?.number })) { ref in
            if let wall, wall.isValid {
                StudDetailView(wall: wall, number: ref.number, store: store) { detail = $0 }
                    .presentationDetents([.medium, .large])
            }
        }
        .sheet(isPresented: $enlarged) {
            if let wall, wall.isValid {
                NavigationStack {
                    WallDiagram(wall: wall, selected: nil, store: store, kind: kind, selectedMember: selectedMember,
                                onMember: { selectedMember = $0 }) { n in enlarged = false; detail = n }
                        .padding(8)
                        .navigationTitle(tx("Wall framing"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tx("Done")) { enlarged = false } } }
                }
                .presentationBackground(Color.charcoal)
            }
        }
    }

    private func issues(_ first: WallIssue?, _ wall: FramedWall?) -> [WallIssue] {
        var out: [WallIssue] = []
        if let first { out.append(first) }
        out += wall?.issues ?? []
        return out
    }

    // MARK: Inputs

    @ViewBuilder private var inputs: some View {
        switch kind {
        case .rake:
            Section {
                MeasureField(title: tx("Wall length"), key: "wall.length")
                Picker(tx("Enter"), selection: $rakeMode) {
                    Text(tx("Both heights")).tag(0)
                    Text(tx("Pitch")).tag(1)
                    Text(tx("Angle")).tag(2)
                }
                .pickerStyle(.segmented)
                if rakeMode == 0 {
                    MeasureField(title: tx("Low height"), key: "wall.low")
                    MeasureField(title: tx("High height"), key: "wall.high")
                } else {
                    Picker(tx("Known height"), selection: $knownLow) {
                        Text(tx("Low height")).tag(true)
                        Text(tx("High height")).tag(false)
                    }
                    MeasureField(title: knownLow ? tx("Low height") : tx("High height"), key: "wall.known")
                    if rakeMode == 1 {
                        MeasureField(title: tx("Pitch (rise per 12)"), key: "wall.pitch", kind: .number, suffix: "/12")
                    } else {
                        MeasureField(title: tx("Slope angle"), key: "wall.angle", kind: .number, suffix: "°")
                    }
                }
                Picker(tx("High side"), selection: $highOnLeft) {
                    Text(tx("High side left")).tag(true)
                    Text(tx("High side right")).tag(false)
                }
                .pickerStyle(.segmented)
            }
        case .gable:
            Section {
                MeasureField(title: tx("Wall length"), key: "wall.length")
                MeasureField(title: tx("End height"), key: "wall.end")
                Picker(tx("Enter"), selection: $gableMode) {
                    Text(tx("Peak height")).tag(0)
                    Text(tx("Pitch")).tag(1)
                }
                .pickerStyle(.segmented)
                if gableMode == 0 {
                    MeasureField(title: tx("Peak height"), key: "wall.peak")
                } else {
                    MeasureField(title: tx("Pitch (rise per 12)"), key: "wall.pitch", kind: .number, suffix: "/12")
                }
            } footer: {
                Text(tx("The peak is centred."))
            }
        case .asymmetric:
            Section {
                MeasureField(title: tx("Wall length"), key: "wall.length")
                MeasureField(title: tx("Left height"), key: "wall.left")
                MeasureField(title: tx("Right height"), key: "wall.right")
                MeasureField(title: tx("Peak height"), key: "wall.peak")
                MeasureField(title: tx("Peak from the left"), key: "wall.peakAt")
                Button(tx("Mirror the wall"), systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right", action: mirror)
            }
        case .custom:
            customInputs
        }
    }

    @ViewBuilder private var customInputs: some View {
        Section {
            MeasureField(title: tx("Starting height"), key: "wall.start")
        }
        ForEach(0..<sectionCount, id: \.self) { i in
            Section {
                MeasureField(title: tx("Horizontal run"), key: "wall.s.\(i).run")
                MeasureField(title: tx("Ending height"), key: "wall.s.\(i).end")
            } header: {
                HStack {
                    Text(tx("Section {0}", "\(i + 1)"))
                    Spacer()
                    Menu {
                        if i > 0 { Button(tx("Move up"), systemImage: "arrow.up") { swapSections(i, i - 1) } }
                        if i < sectionCount - 1 { Button(tx("Move down"), systemImage: "arrow.down") { swapSections(i, i + 1) } }
                        if sectionCount > 1 { Button(tx("Remove"), systemImage: "trash", role: .destructive) { removeSection(i) } }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
        Section {
            Button(tx("Add section"), systemImage: "plus") { store.endEdit(); sectionCount += 1 }
            let total = (0..<sectionCount).compactMap { v("wall.s.\($0).run") }.reduce(0, +)
            HStack {
                Text(tx("Overall wall length"))
                Spacer()
                Text(total > 0 ? store.length(total) : "—").foregroundStyle(Color.brand)
            }
        }
    }

    @State private var showLumber = false

    private var framingSection: some View {
        let st = settings
        let summary = (lumber == .custom ? store.inches(st.studWidth) + " × " + store.inches(st.studDepth) : lumber.rawValue) + " · "
            + store.inches(st.spacing) + " " + tx("on centre") + " · "
            + (topPlates == 2 ? tx("double top plate") : (topPlates == 1 ? tx("single top plate") : tx("no top plate")))
        return Section {
            DisclosureGroup(isExpanded: $showLumber) {
                MeasureField(title: tx("On centre"), key: "wall.spacing",
                             placeholder: store.isMetric ? store.length(400 / 25.4) : "16 in")
                SpacingPresets(key: "wall.spacing")
                Picker(tx("Lumber size"), selection: $lumberRaw) {
                    ForEach(LumberSize.allCases) { Text($0.title).tag($0.rawValue) }
                }
                if lumber == .custom {
                    MeasureField(title: tx("Stud thickness"), key: "wall.width", placeholder: "1 1/2 in")
                    MeasureField(title: tx("Stud depth"), key: "wall.depth", placeholder: "3 1/2 in")
                }
                Picker(tx("Top plates"), selection: $topPlates) {
                    Text(tx("None")).tag(0)
                    Text(tx("Single")).tag(1)
                    Text(tx("Double")).tag(2)
                }
                Picker(tx("Bottom plates"), selection: $bottomPlates) {
                    Text(tx("None")).tag(0)
                    Text(tx("Single")).tag(1)
                    Text(tx("Double")).tag(2)
                }
            } label: {
                Text(summary).font(.callout)
            }
        }
    }

    // MARK: Results

    private func resultsSection(_ w: FramedWall) -> some View {
        let sloped = w.sections
        let angles = Array(NSOrderedSet(array: sloped.map { angleText(abs($0.angle)) })) as? [String] ?? []
        let pitches = Array(NSOrderedSet(array: sloped.map { pitchText(abs($0.pitch)) })) as? [String] ?? []
        return Section {
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 8) {
                result(tx("Studs required"), "\(w.studs.count)")
                result(tx("Cut angle"), angles.joined(separator: " / "))
                result(tx("Roof pitch"), pitches.joined(separator: " / "))
                result(tx("Upper profile"), w.sections.map { store.length($0.profileLength) }.joined(separator: " / "))
            }
            .padding(.vertical, 4)
            if w.sections.count > 2 || kind == .custom {
                ForEach(w.sections, id: \.index) { sec in
                    HStack {
                        Text(tx("Section {0}", "\(sec.index + 1)")).foregroundStyle(.secondary)
                        Spacer()
                        Text(store.length(sec.run) + " · " + angleText(abs(sec.angle)) + " · " + pitchText(abs(sec.pitch))
                             + (sec.rise < -1e-9 ? " \u{2198}\u{FE0E}" : (sec.rise > 1e-9 ? " \u{2197}\u{FE0E}" : "")))
                            .font(.footnote).monospacedDigit()
                    }
                }
            }
        }
    }

    private func result(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).foregroundStyle(Color.brand).lineLimit(2).minimumScaleFactor(0.7)
        }
    }

    private func cutListSection(_ w: FramedWall) -> some View {
        let shown = allStuds ? w.studs : Array(w.studs.prefix(6))
        let origin = fromRight ? tx("from the right") : tx("from the left")
        let ref = centreMarks ? tx("centre") : tx("edge")
        return Section {
            Picker(tx("Show"), selection: $pointsShown) {
                Text(tx("Long point")).tag(0)
                Text(tx("Short point")).tag(1)
                Text(tx("Both")).tag(2)
            }
            .pickerStyle(.segmented)
            HStack {
                Text(tx("Stud")).frame(width: 44, alignment: .leading)
                Text(tx("Mark") + " (" + ref + ")")
                Spacer()
                Text(pointsShown == 1 ? tx("Short point") : (pointsShown == 2 ? tx("Long / short") : tx("Long point")))
            }
            .font(.caption).foregroundStyle(.secondary)
            ForEach(shown) { st in
                Button { detail = st.number } label: {
                    HStack {
                        Text("#\(st.number)").frame(width: 44, alignment: .leading).foregroundStyle(.secondary)
                        Text(markText(st.mark))
                        Spacer()
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(pointsShown == 1 ? store.length(st.short)
                                 : (pointsShown == 2 ? store.length(st.long) + " / " + store.length(st.short) : store.length(st.long)))
                            if st.cut == .special {
                                Text(tx("Special cut")).font(.caption2.weight(.semibold)).foregroundStyle(Color.brand)
                            }
                        }
                    }
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                }
            }
            if w.studs.count > 6 {
                Button(allStuds ? tx("Show less") : tx("Show all {0} studs", "\(w.studs.count)")) { allStuds.toggle() }
            }
            WorkListButton(list: workList(w), label: tx("Full-screen cut list"))
        } header: {
            Text(tx("Stud cut list"))
        } footer: {
            Text(tx("Marks are {0}, to the stud {1}. Tap a stud for its cut.", origin, ref))
        }
    }

    private func materialsSection(_ w: FramedWall) -> some View {
        Section {
            DisclosureGroup(tx("Material summary"), isExpanded: $showMaterials) {
                row(tx("Total studs"), "\(w.studs.count)")
                row(tx("End studs"), "\(w.endStuds)")
                row(tx("Regular studs"), "\(w.regularStuds)")
                if let b = w.bottomPlates.first {
                    row(tx("Bottom plate"), "\(w.bottomPlates.count) × " + store.length(b.long))
                }
                ForEach(Array(w.topPlates.enumerated()), id: \.offset) { _, p in
                    let name = w.sections.count > 1
                        ? tx("Top plate {0}, section {1}", "\(p.layer)", "\((p.section ?? 0) + 1)")
                        : tx("Top plate {0}", "\(p.layer)")
                    row(name, store.length(p.long) + (abs(p.long - p.short) > 1e-6 ? " / " + store.length(p.short) : "")
                        + (p.verify ? " ⚠︎" : ""))
                }
                row(tx("Stud length, total"), store.length(w.studLinear))
                row(tx("Plate length, total"), store.length(w.plateLinear))
                row(tx("Wall area"), store.text(Quantity(value: w.area, dimension: 2)).text)
                Text(tx("Finished lengths, not stock boards to buy. Top plates: plumb cut at the wall ends, mitred where slopes meet."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(Color.brand).monospacedDigit().multilineTextAlignment(.trailing)
        }
    }

    private var framingOptions: some View {
        Section {
            DisclosureGroup(tx("Framing options"), isExpanded: $showAdvanced) {
                Picker(tx("Wall"), selection: $exteriorWall) {
                    Text(tx("Exterior")).tag(true)
                    Text(tx("Interior")).tag(false)
                }
                .pickerStyle(.segmented)
                Picker(tx("Load"), selection: $bearing) {
                    Text(tx("Not sure")).tag(0)
                    Text(tx("Load-bearing")).tag(1)
                    Text(tx("Not load-bearing")).tag(2)
                }
                MeasureField(title: tx("Top plate thickness"), key: "wall.tthick", placeholder: store.length(settings.studWidth))
                MeasureField(title: tx("Bottom plate thickness"), key: "wall.bthick", placeholder: store.length(settings.studWidth))
                Picker(tx("Heights are"), selection: $clearHeights) {
                    Text(tx("Overall framed height")).tag(false)
                    Text(tx("Clear stud height")).tag(true)
                }
                Picker(tx("Layout from"), selection: $fromRight) {
                    Text(tx("Left end")).tag(false)
                    Text(tx("Right end")).tag(true)
                }
                MeasureField(title: tx("Layout carried over (first offset)"), key: "wall.offset", placeholder: "0")
                Picker(tx("Marks to the stud"), selection: $centreMarks) {
                    Text(tx("Edge")).tag(false)
                    Text(tx("Centre")).tag(true)
                }
                Picker(tx("End studs"), selection: $doubleEnds) {
                    Text(tx("Single")).tag(false)
                    Text(tx("Double")).tag(true)
                }
                Toggle(tx("Add a stud where the layout lands against a king"), isOn: $collisionSupports)
                WallStockSettings()
            }
        } footer: {
            if showAdvanced {
                Text(tx("Overall height runs from under the bottom plate to the top of the top plates. The layout runs on one grid across the whole wall: openings interrupt studs, not the layout.")
                     + (bearing == 1 ? " " + tx("Load-bearing: headers, jacks and their bearing must come from your plans or an engineer.") : ""))
            }
        }
    }

    // MARK: Helpers

    private var order: [ToolField] {
        var keys: [(String, String, ValueInput.Kind)] = []
        if entry == 1 {
            keys = [("wall.qh", tx("Wall height"), .length), ("wall.qref", tx("Layout start to the opening"), .length),
                    ("wall.spacing", tx("On centre"), .length)]
            if lumber == .custom { keys += [("wall.width", tx("Stud thickness"), .length), ("wall.depth", tx("Stud depth"), .length)] }
            return keys.map { ToolField(key: $0.0, title: $0.1, kind: $0.2, optional: $0.0 != "wall.spacing") }
        }
        switch kind {
        case .rake:
            keys.append(("wall.length", tx("Wall length"), .length))
            if rakeMode == 0 {
                keys += [("wall.low", tx("Low height"), .length), ("wall.high", tx("High height"), .length)]
            } else {
                keys.append(("wall.known", knownLow ? tx("Low height") : tx("High height"), .length))
                keys.append(rakeMode == 1 ? ("wall.pitch", tx("Pitch (rise per 12)"), .number) : ("wall.angle", tx("Slope angle"), .number))
            }
        case .gable:
            keys += [("wall.length", tx("Wall length"), .length), ("wall.end", tx("End height"), .length),
                     gableMode == 0 ? ("wall.peak", tx("Peak height"), .length) : ("wall.pitch", tx("Pitch (rise per 12)"), .number)]
        case .asymmetric:
            keys += [("wall.length", tx("Wall length"), .length), ("wall.left", tx("Left height"), .length),
                     ("wall.right", tx("Right height"), .length), ("wall.peak", tx("Peak height"), .length),
                     ("wall.peakAt", tx("Peak from the left"), .length)]
        case .custom:
            keys.append(("wall.start", tx("Starting height"), .length))
            for i in 0..<sectionCount {
                keys += [("wall.s.\(i).run", tx("Horizontal run"), .length), ("wall.s.\(i).end", tx("Ending height"), .length)]
            }
        }
        keys.append(("wall.spacing", tx("On centre"), .length))
        if lumber == .custom {
            keys += [("wall.width", tx("Stud thickness"), .length), ("wall.depth", tx("Stud depth"), .length)]
        }
        return keys.map { ToolField(key: $0.0, title: $0.1, kind: $0.2) }
    }

    private func markText(_ inches: Double) -> String {
        store.isMetric ? store.length(inches) : store.text(Quantity(value: inches, dimension: 1), as: .inches).text
    }

    private func angleText(_ d: Double) -> String { store.number(d, places: 2) + "°" }

    private func pitchText(_ p: Double) -> String { store.number(p, places: 3) + ":12" }

    /// Every stud full screen: mark, long and short points, angle, with check-offs as they're cut.
    private func workList(_ w: FramedWall) -> WorkList {
        let origin = fromRight ? tx("from the right") : tx("from the left")
        let ref = centreMarks ? tx("centre") : tx("edge")
        let items = w.studs.map { st in
            var details = [WorkItem.Detail(name: tx("Long point"), value: store.length(st.long)),
                           WorkItem.Detail(name: tx("Short point"), value: store.length(st.short))]
            if st.angleFromSquare > 0.01 { details.append(WorkItem.Detail(name: tx("Angle"), value: angleText(st.angleFromSquare))) }
            return WorkItem(id: "s\(st.number)", number: "#\(st.number)", value: markText(st.mark), caption: tx("Mark") + " (" + ref + ")",
                            details: details,
                            tag: st.cut == .special ? tx("Special cut") : (st.kind == .end ? tx("End") : nil))
        }
        return WorkList(title: tx("Stud cut list"), reference: tx("Marks are {0}, to the stud {1}.", origin, ref),
                        items: items, text: shareText(w),
                        storageKey: WorkList.key("wall", w.studs.map { "\($0.mark)/\($0.long)/\($0.short)" }))
    }

    private func shareText(_ w: FramedWall) -> String {
        let name: String = {
            switch kind {
            case .rake: return tx("Standard rake wall")
            case .gable: return tx("Symmetrical gable wall")
            case .asymmetric: return tx("Asymmetrical gable wall")
            case .custom: return tx("Custom multi-slope wall")
            }
        }()
        let s = w.settings
        let plates = tx("Top plates") + " \(s.topPlates), " + tx("Bottom plates") + " \(s.bottomPlates)"
        let header = tx("Wall framing") + " — " + name + "\n" + tx("On centre") + " " + markText(s.spacing) + " · "
            + lumber.title + " · " + plates
        var text = entry == 1 || w.studs.isEmpty ? header
            : WallFraming.cutList(w, title: header, language: .device, format: { store.length($0) }, angle: { angleText($0) })
        let blocked = Set(w.openings.filter { $0.issues.contains { $0.blocking } }.map(\.tag))
        for lo in w.openings where !lo.issues.contains(.sizeMissing) {
            text += "\n\n" + lo.tag + " · " + lo.opening.kind.title + ": " + tx("RO {0}", store.inches(lo.roWidth) + " × " + store.inches(lo.roHeight))
                + ", " + tx("head {0}", store.inches(lo.roHead))
            if blocked.contains(lo.tag) { text += "\n" + tx("Not listed until fixed: {0}", lo.tag); continue }
            for g in WallFraming.groups(w.members) where g.opening == lo.tag {
                var line = "\(g.count)× " + g.role.title + ": " + store.inches(g.length)
                if abs(g.length - g.short) > 1e-6 { line += " / " + store.inches(g.short) }
                if g.bevelNote == .interiorLong { line += " (" + tx("Interior LONG / exterior SHORT, {0}° from square", store.number(g.bevel, places: 2)) + ")" }
                text += "\n" + line
            }
        }
        return text
    }

    private func mirror() {
        store.endEdit()
        guard let l = v("wall.length") else { return }
        let left = store.toolValues["wall.left"], right = store.toolValues["wall.right"]
        store.toolValues["wall.left"] = right
        store.toolValues["wall.right"] = left
        if let at = v("wall.peakAt") { store.toolValues["wall.peakAt"] = Quantity(value: l - at, dimension: 1) }
    }

    private func swapSections(_ a: Int, _ b: Int) {
        store.endEdit()
        for f in ["run", "end"] {
            let ka = "wall.s.\(a).\(f)", kb = "wall.s.\(b).\(f)"
            let va = store.toolValues[ka]
            store.toolValues[ka] = store.toolValues[kb]
            store.toolValues[kb] = va
        }
    }

    private func removeSection(_ i: Int) {
        store.endEdit()
        for k in i..<(sectionCount - 1) {
            for f in ["run", "end"] { store.toolValues["wall.s.\(k).\(f)"] = store.toolValues["wall.s.\(k + 1).\(f)"] }
        }
        for f in ["run", "end"] { store.toolValues["wall.s.\(sectionCount - 1).\(f)"] = nil }
        sectionCount -= 1
    }

    /// Bring over what was typed in the old Rake wall tool.
    private func migrateRakeValues() {
        let pairs = [("rake.length", "wall.length"), ("rake.low", "wall.low"), ("rake.high", "wall.high"), ("rake.spacing", "wall.spacing")]
        for (old, new) in pairs where store.toolValues[new] == nil {
            if let q = store.toolValues[old] { store.toolValues[new] = q }
        }
    }
}

extension WallFramingTool {
    // MARK: Answer

    /// What you came for: how many pieces and their main length. Tap to copy.
    fileprivate func answerSection(_ wall: FramedWall) -> some View {
        let studs = wall.members.filter { $0.role == .stud || $0.role == .endStud }
        let lengths = studs.map(\.length)
        let pieces = wall.members.filter { $0.role != .bottomPlate && $0.role != .topPlate }.reduce(0) { $0 + $1.pieces }
        var items = [AnswerItem(label: entry == 1 ? tx("Pieces") : tx("Pieces to cut"), value: "\(pieces)", big: true)]
        if let lo = lengths.min(), let hi = lengths.max() {
            items.append(AnswerItem(label: tx("Full studs"), value: "\(studs.count)", big: true))
            items.append(AnswerItem(label: abs(hi - lo) < 1e-6 ? tx("Stud length") : tx("Studs, long point"),
                                    value: abs(hi - lo) < 1e-6 ? store.inches(hi) : store.inches(lo) + " – " + store.inches(hi)))
        } else if let lo = wall.openings.first, !lo.issues.contains(.sizeMissing) {
            items.append(AnswerItem(label: tx("Rough opening"), value: store.inches(lo.roWidth) + " × " + store.inches(lo.roHeight)))
        }
        return Section { AnswerCard(items: items, share: shareText(wall), shareTitle: tx("Copy all")) }
    }

    // MARK: Drawing

    @ViewBuilder
    fileprivate func drawingSection(_ wall: FramedWall?, issue: WallIssue?) -> some View {
        Section {
            if let wall, !(wall.members.isEmpty && wall.studs.isEmpty) {
                WallDiagram(wall: wall, selected: detail, store: store, kind: kind,
                            selectedMember: selectedMember, onMember: { selectedMember = $0 == selectedMember ? nil : $0 },
                            editKeys: entry == 0 ? drawingKeys : [:], onEdit: { editFromDrawing($0) }) { detail = $0 }
                    .frame(height: 250)
                    .overlay(alignment: .topTrailing) {
                        Button { enlarged = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").padding(8) }
                            .accessibilityLabel(tx("Enlarge"))
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                if let id = selectedMember, let m = wall.members.first(where: { $0.id == id }) {
                    memberCard(m, wall)
                }
            } else if entry == 0 {
                WallDiagram(wall: sampleWall, selected: nil, store: store, kind: kind, editKeys: drawingKeys,
                            onEdit: { editFromDrawing($0) }, sample: true, sampleNames: drawingNames) { _ in }
                    .frame(height: 250)
                    .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                Text(tx("Tap a size on the drawing, or in the list below, to type it.")).font(.footnote).foregroundStyle(.secondary)
            } else {
                Text(tx("Set up the opening.")).font(.footnote).foregroundStyle(.secondary)
            }
            let all = issues(issue, wall)
            let soft: [WallIssue] = [.specialCuts, .checkPlateJoint, .tooSteep]
            IssueList(blocking: all.filter { !soft.contains($0) }.map { tx($0.rawValue) },
                      notes: all.filter { soft.contains($0) }.map { tx($0.rawValue) }
                        + (wall?.openings.flatMap { lo in lo.issues.filter { !$0.blocking }.map { lo.tag + ": " + $0.text(store) } } ?? []))
        }
    }

    /// The piece tapped in the drawing or the list.
    private func memberCard(_ m: WallMember, _ wall: FramedWall) -> some View {
        let near = wall.settings.layoutFromRight ? wall.length - (m.x + (m.role.isVertical ? m.width : m.width)) : m.x
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(m.role.title + (m.opening.map { " · " + $0 } ?? "")).fontWeight(.semibold)
                Spacer()
                Text(store.inches(m.length) + (abs(m.length - m.short) > 1e-6 ? " / " + store.inches(m.short) : ""))
                    .foregroundStyle(Color.brand).monospacedDigit()
            }
            Group {
                switch m.bevelNote {
                case .interiorLong:
                    Text(tx("Interior LONG / exterior SHORT, {0}° from square", store.number(m.bevel, places: 2)))
                case .rakeLongLeft, .rakeLongRight:
                    Text(tx(m.bevelNote == .rakeLongLeft ? "Long point left, {0}° from square" : "Long point right, {0}° from square",
                            store.number(m.bevel, places: 2)))
                default:
                    EmptyView()
                }
            }
            .font(.footnote).foregroundStyle(.secondary)
            if m.bevel > 0.01 {
                Text(WallSaw.text(m.bevel)).font(.footnote).foregroundStyle(Color.brand.opacity(0.85))
            }
            Text(m.role.isVertical ? tx("Mark {0} from the layout end", markText(near)) : tx("Starts {0} from the left end", markText(m.x)))
                .font(.footnote).foregroundStyle(.secondary)
            if m.role == .stud || m.role == .endStud, let n = Int(m.id.dropFirst()), wall.studs.indices.contains(n - 1) {
                Button(tx("Stud cut details")) { detail = n }.font(.footnote)
            }
        }
    }

    // MARK: Openings

    @ViewBuilder
    fileprivate func openingsSection(_ wall: FramedWall?) -> some View {
        Section {
            ForEach(openings) { o in
                let lo = wall?.openings.first { $0.opening.id == o.id }
                Button { store.endEdit(); editing = o.id } label: {
                    HStack(spacing: 12) {
                        Image(systemName: o.kind.icon).foregroundStyle(Color.brand).frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(o.tag + " · " + o.kind.title).foregroundStyle(.primary)
                            if let lo, !lo.issues.contains(.sizeMissing) {
                                Text(tx("RO {0}", store.inches(lo.roWidth) + " × " + store.inches(lo.roHeight)) + " · "
                                     + tx("head {0}", store.inches(lo.roHead)))
                                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            } else {
                                Text(tx("Enter the size")).font(.caption).foregroundStyle(.orange)
                            }
                        }
                        Spacer()
                        if let lo, lo.issues.contains(where: { $0.blocking && $0 != .sizeMissing }) {
                            Image(systemName: "exclamationmark.octagon.fill").foregroundStyle(.red)
                        } else if let lo, !lo.issues.filter({ $0 != .sizeMissing }).isEmpty {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.brand)
                        }
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .swipeActions {
                    Button(tx("Delete"), role: .destructive) { deleteOpening(o.id) }
                    Button(tx("Duplicate")) { duplicate(o.id) }.tint(.gray)
                }
            }
            Menu {
                ForEach(OpeningKind.allCases) { k in
                    Button(k.title, systemImage: k.icon) { addOpening(k) }
                }
                Divider()
                Button(tx("Import a window schedule"), systemImage: "doc.text.viewfinder") { importingSchedule = true }
            } label: {
                Label(tx("Add opening"), systemImage: "plus")
            }
            .sheet(isPresented: $importingSchedule) { ScheduleImportView { addFromSchedule($0) } }
            if openings.count > 1 {
                Menu {
                    Button(tx("Space them evenly along the wall"), systemImage: "arrow.left.and.right") { spaceEvenly() }
                    Button(tx("Line up the window heads with {0}", openings.first { !$0.kind.isDoor }?.tag ?? ""), systemImage: "arrow.up.to.line") {
                        alignHeads(wall)
                    }
                } label: {
                    Label(tx("Arrange"), systemImage: "rectangle.3.group")
                }
            }
        } header: {
            Text(tx("Openings"))
        } footer: {
            if !openings.isEmpty { Text(tx("Swipe an opening to copy or delete it.")) }
        }
    }

    /// Schedule rows become openings, one per instance, sized as the schedule says, not placed yet.
    private func addFromSchedule(_ rows: [ScheduleRow]) {
        store.endEdit()
        var list = openings
        for r in rows {
            guard let w = r.width, let h = r.height else { continue }
            let kind: OpeningKind = r.tag.hasPrefix("D") ? .door : (r.tag.hasPrefix("P") ? .passThrough : .window)
            for q in 1...max(1, r.quantity) {
                var tag = r.quantity > 1 ? r.tag + "-\(q)" : r.tag
                if list.contains(where: { $0.tag == tag }) { tag = WallOpening.nextTag(kind, in: list) }
                var o = newOpening(kind, tag: tag)
                if r.kind == .roughOpening {
                    o.exactRO = true
                    store.toolValues[o.key + "rw"] = Quantity(value: w, dimension: 1)
                    store.toolValues[o.key + "rh"] = Quantity(value: h, dimension: 1)
                } else {
                    store.toolValues[o.key + "uw"] = Quantity(value: w, dimension: 1)
                    store.toolValues[o.key + "uh"] = Quantity(value: h, dimension: 1)
                }
                list.append(o)
            }
        }
        setOpenings(list)
    }

    /// Centres the openings at equal spaces along the wall (in their current order).
    private func spaceEvenly() {
        guard let l = profile.points.map({ framed($0).length }), l > 0 else { return }
        store.endEdit()
        var list = openings
        let sorted = list.indices.sorted { (store.toolValues[list[$0].key + "pos"]?.value ?? 0) < (store.toolValues[list[$1].key + "pos"]?.value ?? 0) }
        for (n, i) in sorted.enumerated() {
            list[i].positionReference = .center
            list[i].fromRight = false
            store.toolValues[list[i].key + "pos"] = Quantity(value: l * Double(n + 1) / Double(sorted.count + 1), dimension: 1)
        }
        setOpenings(list)
    }

    /// Every window's head at the same height as the first window's.
    private func alignHeads(_ wall: FramedWall?) {
        guard let first = openings.first(where: { !$0.kind.isDoor }),
              let head = wall?.openings.first(where: { $0.opening.id == first.id })?.roHead else { return }
        store.endEdit()
        var list = openings
        for i in list.indices where !list[i].kind.isDoor && list[i].id != first.id {
            list[i].heightMode = .head
            list[i].elevationReference = .subfloor
            store.toolValues[list[i].key + "el"] = Quantity(value: head, dimension: 1)
        }
        setOpenings(list)
    }

    // MARK: Quick opening

    @ViewBuilder
    fileprivate var quickInputs: some View {
        // The opening first; the wall's height only changes the king studs and the cripples above the header.
        Section {
            if let o = quickOpening {
                Button { store.endEdit(); editing = o.id } label: {
                    HStack {
                        Image(systemName: o.kind.icon).foregroundStyle(Color.brand)
                        Text(o.tag + " · " + o.kind.title).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                }
            } else {
                Menu {
                    ForEach(OpeningKind.allCases) { k in
                        Button(k.title, systemImage: k.icon) {
                            let o = newOpening(k, tag: k.prefix + "01")
                            quickJSON = (try? JSONEncoder().encode(o)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                            editing = o.id
                        }
                    }
                } label: { Label(tx("Set up the opening"), systemImage: "plus") }
            }
            if quickOpening != nil {
                Button(tx("Put it in a wall"), systemImage: "rectangle.portrait.and.arrow.right") { putInWall() }
            }
        } footer: {
            if quickOpening != nil {
                Text(tx("Adds this opening to Whole wall, where you give its place: centre (or an edge) from the left or right end."))
            }
        }
        Section {
            MeasureField(title: tx("Wall height"), key: "wall.qh", placeholder: store.length(97.125))
            MeasureField(title: tx("Layout start to the opening"), key: "wall.qref", placeholder: tx("Optional"))
        } footer: {
            Text(tx("Wall height is only for the king studs and the cripples above the header; empty means a standard 8' wall, or taller if the opening needs it. Layout start is from where the stud layout starts to the opening's left edge: it places the cripples."))
        }
        framingSection
    }

    // MARK: Results

    @ViewBuilder
    fileprivate func resultViews(_ wall: FramedWall) -> some View {
        Section {
            Picker(tx("Results"), selection: $tab) {
                Text(TrimLanguage.device == .fr ? "Disposition" : "Layout").tag(0)
                Text(tx("Openings")).tag(1)
                Text(tx("Cut list")).tag(2)
                Text(tx("Materials")).tag(3)
            }
            .pickerStyle(.segmented)
            switch tab {
            case 1:
                openingResults(wall)
            case 2:
                MemberCutList(wall: wall, selected: $selectedMember)
                WorkListButton(list: memberWorkList(wall), label: tx("Full-screen cut list"))
            case 3:
                WallMaterialsView(members: wall.members.isEmpty ? [] : wall.members, walls: entry == 1 ? [] : [wall])
            default:
                if entry == 0, !wall.sections.isEmpty { layoutSummary(wall) }
                PlateMarksView(wall: wall, selected: $selectedMember)
            }
        }
    }

    private func layoutSummary(_ w: FramedWall) -> some View {
        let angles = Array(NSOrderedSet(array: w.sections.map { angleText(abs($0.angle)) })) as? [String] ?? []
        let full = w.members.filter { $0.role == .stud || $0.role == .endStud }.count
        return LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 8) {
            result(tx("Full studs"), "\(full)")
            result(tx("Layout"), markText(w.settings.spacing) + " " + tx("on centre"))
            if w.sections.contains(where: { abs($0.angle) > 0.01 }) {
                result(tx("Cut angle"), angles.joined(separator: " / "))
            }
            result(tx("Openings"), "\(w.openings.count)")
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func openingResults(_ wall: FramedWall) -> some View {
        if wall.openings.isEmpty {
            Text(tx("No openings yet.")).foregroundStyle(.secondary)
        }
        ForEach(wall.openings, id: \.opening.id) { lo in
            Button { store.endEdit(); editing = lo.opening.id } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(lo.tag + " · " + lo.opening.kind.title).fontWeight(.semibold).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    if lo.issues.contains(.positionMissing) && !lo.issues.contains(.sizeMissing) {
                        // Not placed yet: its pieces on their own (cripple count needs the position).
                        let h = min(WallFraming.wallTop(wall, 0), WallFraming.wallTop(wall, wall.length))
                        let q = WallFraming.quickOpening(lo.opening, wallHeight: h, settings: wall.settings, layoutReference: nil)
                        let ql = q.openings.first
                        let jack = q.members.first { $0.role == .jack }, king = q.members.first { $0.role == .king }
                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 2) {
                            GridRow { Text(tx("Rough opening")).foregroundStyle(.secondary); Text(store.inches(lo.roWidth) + " × " + store.inches(lo.roHeight)) }
                            if let ql { GridRow { Text(tx("Head / sill")).foregroundStyle(.secondary); Text(store.inches(ql.roHead) + " / " + store.inches(ql.roBottom)) } }
                            if let jack, let king { GridRow { Text(tx("Kings / jacks")).foregroundStyle(.secondary); Text(store.inches(king.length) + " / " + store.inches(jack.length)) } }
                            if let c = ql?.lowerCripple, lo.opening.kind.hasSill { GridRow { Text(tx("Lower cripples")).foregroundStyle(.secondary); Text(store.inches(c.long)) } }
                        }
                        .font(.callout).monospacedDigit().foregroundStyle(.primary)
                    } else if !lo.issues.contains(.sizeMissing) {
                        let mine = wall.members.filter { $0.opening == lo.tag }
                        let count: (MemberRole) -> Int = { r in mine.filter { $0.role == r }.count }
                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 2) {
                            GridRow { Text(tx("Rough opening")).foregroundStyle(.secondary); Text(store.inches(lo.roWidth) + " × " + store.inches(lo.roHeight)) }
                            GridRow { Text(tx("Head / sill")).foregroundStyle(.secondary); Text(store.inches(lo.roHead) + " / " + store.inches(lo.roBottom)) }
                            GridRow { Text(tx("Header")).foregroundStyle(.secondary); Text(lo.opening.headerName.isEmpty ? store.inches(lo.opening.headerDepth) : lo.opening.headerName) + Text(" × \(lo.opening.headerPlies) · " + store.inches(lo.headerLength)) }
                            GridRow { Text(tx("Kings / jacks")).foregroundStyle(.secondary); Text("\(count(.king)) / \(count(.jack))") }
                            GridRow { Text(tx("Cripples")).foregroundStyle(.secondary); Text("\(count(.lowerCripple)) + \(count(.upperCripple) + count(.infill))") }
                        }
                        .font(.callout).monospacedDigit().foregroundStyle(.primary)
                    }
                    IssueList(blocking: lo.issues.filter { $0.blocking && $0 != .sizeMissing }.map { $0.text(store) },
                              notes: lo.issues.filter { !$0.blocking }.map { $0.text(store) })
                }
            }
        }
    }

    /// Every piece, full screen, with check-offs. Pieces of an opening that has a problem are left out.
    private func memberWorkList(_ w: FramedWall) -> WorkList {
        let blocked = Set(w.openings.filter { $0.issues.contains { $0.blocking } }.map(\.tag))
        let groups = WallFraming.groups(w.members).filter { $0.opening.map { !blocked.contains($0) } ?? true }
        let items = groups.map { g in
            var details: [WorkItem.Detail] = [WorkItem.Detail(name: tx("Quantity"), value: "\(g.count)")]
            if abs(g.length - g.short) > 1e-6 { details.append(WorkItem.Detail(name: tx("Short point"), value: store.inches(g.short))) }
            if g.bevel > 0.01 {
                details.append(WorkItem.Detail(name: tx("Angle"), value: angleText(g.bevel)))
                details.append(WorkItem.Detail(name: tx("Circular saw"), value: WallSaw.setting(g.bevel)))
            }
            if g.bevelNote == .interiorLong { details.append(WorkItem.Detail(name: tx("Long point"), value: tx("interior"))) }
            return WorkItem(id: g.key, number: "\(g.count)×", value: store.inches(g.length),
                            caption: g.role.title + (g.opening.map { " · " + $0 } ?? ""), details: details, tag: g.opening)
        }
        let reference = blocked.isEmpty ? tx("Cut lengths, long point first.") : tx("Not listed until fixed: {0}", blocked.sorted().joined(separator: ", "))
        return WorkList(title: tx("Wall cut list"), reference: reference, items: items, text: shareText(w),
                        storageKey: WorkList.key("wall2", groups.map { $0.key }))
    }
}

private struct StudRef: Identifiable {
    let number: Int
    var id: Int { number }
}

/// Spacing presets: 12, 16, 19.2, 24 in, or 300, 400, 450, 600 mm.
struct SpacingPresets: View {
    @Environment(CalculatorStore.self) private var store
    let key: String

    var body: some View {
        let presets: [(String, Double)] = store.isMetric
            ? [("300", 300 / 25.4), ("400", 400 / 25.4), ("450", 450 / 25.4), ("600", 600 / 25.4)]
            : [("12″", 12), ("16″", 16), ("19.2″", 19.2), ("24″", 24)]
        let current = store.toolValues[key]?.value ?? (store.isMetric ? 400 / 25.4 : 16)
        HStack(spacing: 8) {
            ForEach(presets, id: \.0) { p in
                Button(p.0) {
                    store.toolValues[key] = Quantity(value: p.1, dimension: 1)
                    store.toolTypedFeet[key] = nil
                }
                .buttonStyle(.bordered)
                .tint(abs(current - p.1) < 1e-6 ? Color.brand : Color.gray)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Wall type picker

struct WallKindPicker: View {
    @Binding var kind: WallKind

    var body: some View {
        HStack(spacing: 6) {
            ForEach(WallKind.allCases) { k in
                Button { kind = k } label: {
                    VStack(spacing: 3) {
                        WallKindIcon(kind: k).frame(height: 30)
                        Text(Self.short(k)).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 9).fill(kind == k ? Color.brand.opacity(0.18) : Color.white.opacity(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(kind == k ? Color.brand : Color.clear, lineWidth: 1))
                    .foregroundStyle(kind == k ? Color.brand : Color.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.name(k))
            }
        }
    }

    static func short(_ k: WallKind) -> String {
        switch k {
        case .rake: return tx("Rake")
        case .gable: return tx("Gable")
        case .asymmetric: return tx("Off-centre")
        case .custom: return tx("Custom")
        }
    }

    static func name(_ k: WallKind) -> String {
        switch k {
        case .rake: return tx("Standard rake wall")
        case .gable: return tx("Symmetrical gable wall")
        case .asymmetric: return tx("Asymmetrical gable wall")
        case .custom: return tx("Custom multi-slope wall")
        }
    }
}

/// A tiny drawing of each wall shape.
struct WallKindIcon: View {
    let kind: WallKind
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let profile: [(CGFloat, CGFloat)] = {
                switch kind {
                case .rake: return [(0.1, 0.55), (0.9, 0.15)]
                case .gable: return [(0.1, 0.55), (0.5, 0.1), (0.9, 0.55)]
                case .asymmetric: return [(0.1, 0.6), (0.65, 0.1), (0.9, 0.45)]
                case .custom: return [(0.1, 0.6), (0.35, 0.2), (0.6, 0.2), (0.9, 0.45)]
                }
            }()
            var p = Path()
            p.move(to: CGPoint(x: 0.1 * w, y: 0.95 * h))
            for pt in profile { p.addLine(to: CGPoint(x: pt.0 * w, y: pt.1 * h)) }
            p.addLine(to: CGPoint(x: 0.9 * w, y: 0.95 * h))
            p.closeSubpath()
            ctx.stroke(p, with: .foreground, lineWidth: 1.2)
            // a few studs
            for x in stride(from: 0.26, to: 0.85, by: 0.16) {
                var s = Path()
                s.move(to: CGPoint(x: x * w, y: 0.95 * h))
                s.addLine(to: CGPoint(x: x * w, y: Self.top(profile, x) * h))
                var faint = ctx
                faint.opacity = 0.6
                faint.stroke(s, with: .foreground, lineWidth: 0.7)
            }
        }
    }

    static func top(_ pr: [(CGFloat, CGFloat)], _ x: CGFloat) -> CGFloat {
        for k in 1..<pr.count where x <= pr[k].0 {
            let a = pr[k - 1], b = pr[k]
            return a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0)
        }
        return pr.last?.1 ?? 0
    }
}

// MARK: - Diagram

/// The wall drawn to scale from the framing result: plates, every stud in its real position, and the main dimensions.
struct WallDiagram: View {
    let wall: FramedWall
    let selected: Int?
    let store: CalculatorStore
    let kind: WallKind
    var selectedMember: String? = nil
    var onMember: ((String) -> Void)? = nil
    /// The sizes on the drawing you can tap to type: "length", "left", "right", "peak", "peakAt", "slope" → the value's key.
    var editKeys: [String: String] = [:]
    var onEdit: ((String) -> Void)? = nil
    /// Not typed yet: drawn faint, each size shows its name instead of a number.
    var sample = false
    var sampleNames: [String: String] = [:]
    var onTap: (Int) -> Void

    /// A single opening on its own: only its pieces are drawn.
    private var quickOnly: Bool { wall.studs.isEmpty && !wall.members.isEmpty }

    private struct Frame {
        var ox: CGFloat, oy: CGFloat, sc: CGFloat
        func p(_ x: Double, _ h: Double) -> CGPoint { CGPoint(x: ox + CGFloat(x) * sc, y: oy - CGFloat(h) * sc) }
    }

    private func frame(_ size: CGSize) -> Frame {
        if quickOnly {
            let xs = wall.members.flatMap { [$0.x, $0.x + $0.width] }, tops = wall.members.map(\.top)
            let x0 = xs.min() ?? 0, x1 = xs.max() ?? 1, top = (tops.max() ?? 1)
            let pad: CGFloat = 30
            let sc = min((size.width - 2 * pad) / CGFloat(max(x1 - x0, 1)), (size.height - 2 * pad) / CGFloat(max(top, 1)))
            let ox = (size.width - CGFloat(x1 - x0) * sc) / 2 - CGFloat(x0) * sc
            return Frame(ox: ox, oy: size.height - pad, sc: sc)
        }
        let l = max(wall.length, 1)
        let top = wall.points.map(\.h).max() ?? 1
        let padX: CGFloat = 46, padTop: CGFloat = 30, padBottom: CGFloat = 30
        let sc = min((size.width - 2 * padX) / CGFloat(l), (size.height - padTop - padBottom) / CGFloat(top))
        let ox = (size.width - CGFloat(l) * sc) / 2
        let oy = size.height - padBottom - (size.height - padTop - padBottom - CGFloat(top) * sc) / 2
        return Frame(ox: ox, oy: oy, sc: sc)
    }

    var body: some View {
        ZoomableDrawing { GeometryReader { geo in
            let f = frame(geo.size)
            Canvas { ctx, size in draw(ctx, size, f) }
                .contentShape(Rectangle())
                .onTapGesture { loc in
                    // A size first: tap it to type it (the list below shows the same values).
                    if let onEdit, let hit = sizeSpots(f).filter({ editKeys[$0.0] != nil })
                        .min(by: { hypot($0.1.x - loc.x, $0.1.y - loc.y) < hypot($1.1.x - loc.x, $1.1.y - loc.y) }),
                       hypot(hit.1.x - loc.x, hit.1.y - loc.y) < 34, let key = editKeys[hit.0] {
                        onEdit(key)
                        return
                    }
                    if sample { return }
                    let x = Double((loc.x - f.ox) / f.sc)
                    let z = Double((f.oy - loc.y) / f.sc)
                    if let onMember, !wall.members.isEmpty {
                        let slack = Double(5 / f.sc)
                        let hits = wall.members.filter { m in
                            m.role != .bottomPlate && m.role != .topPlate
                                && x >= m.x - slack && x <= m.x + m.width + slack && z >= m.bottom - slack && z <= m.top + slack
                        }
                        if let m = hits.min(by: { $0.width * ($0.top - $0.bottom) < $1.width * ($1.top - $1.bottom) }) { onMember(m.id) }
                        return
                    }
                    let w = wall.settings.studWidth
                    let slack = Double(6 / f.sc)
                    if let st = wall.studs.min(by: { abs($0.centre - x) < abs($1.centre - x) }),
                       abs(st.centre - x) <= w / 2 + slack { onTap(st.number) }
                }
        } }
        .background(Color.black.opacity(0.25))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .opacity(sample ? 0.75 : 1)
    }

    /// Where each size is written on the drawing.
    private func sizeSpots(_ f: Frame) -> [(String, CGPoint)] {
        guard !quickOnly, let first = wall.points.first, let last = wall.points.last else { return [] }
        let l = wall.length
        var out: [(String, CGPoint)] = [("length", CGPoint(x: f.ox + CGFloat(l) * f.sc / 2, y: f.oy + 24))]
        out.append(("left", CGPoint(x: f.ox - 30, y: (f.oy + f.p(0, first.h).y) / 2)))
        out.append(("right", CGPoint(x: f.p(l, 0).x + 34, y: (f.oy + f.p(l, last.h).y) / 2)))
        if (kind == .gable || kind == .asymmetric), wall.points.count == 3 {
            let pk = wall.points[1]
            out.append(("peak", f.p(pk.x, pk.h).applying(.init(translationX: 0, y: -10))))
            if kind == .asymmetric { out.append(("peakAt", f.p(pk.x, 0).applying(.init(translationX: -24, y: -8)))) }
        }
        if let sec = wall.sections.first(where: { abs($0.angle) > 0.01 }) {
            let mid = f.p((sec.start.x + sec.end.x) / 2, (sec.start.h + sec.end.h) / 2)
            let a = f.p(sec.start.x, sec.start.h), e = f.p(sec.end.x, sec.end.h)
            let slope = abs(e.y - a.y) / max(abs(e.x - a.x), 1)
            out.append(("slope", mid.applying(.init(translationX: 0, y: -(12 + 24 * min(slope, 3))))))
        }
        return out
    }

    private func colour(_ r: MemberRole) -> (fill: Double, base: Color) {
        let amber = Color.brand
        switch r {
        case .header: return (0.85, Color(red: 0.69, green: 0.48, blue: 0.25))
        case .headFlat, .topFlat, .sill: return (0.8, .orange)
        case .king: return (0.32, amber)
        case .jack: return (0.5, amber)
        case .lowerCripple, .upperCripple, .infill: return (0.24, amber)
        case .support: return (0.4, Color(red: 0.4, green: 0.75, blue: 1))
        case .shim: return (0.6, .gray)
        default: return (0.14, amber)
        }
    }

    /// Every piece from the wall's member list, openings and their sizes on top.
    private func drawMembers(_ ctx: GraphicsContext, _ f: Frame) {
        let blue = Color(red: 0.35, green: 0.78, blue: 1)
        let selectedIDs: Set<String> = {
            guard let id = selectedMember, let m = wall.members.first(where: { $0.id == id }) else { return [] }
            // The whole cut-list line lights up.
            let g = WallFraming.groups(wall.members).first { $0.ids.contains(m.id) }
            return Set(g?.ids ?? [id])
        }()
        for m in wall.members where m.role != .bottomPlate && m.role != .topPlate {
            var p = Path()
            p.move(to: f.p(m.x, m.bottom))
            p.addLine(to: f.p(m.x, m.topLeft))
            p.addLine(to: f.p(m.x + m.width, m.topRight))
            p.addLine(to: f.p(m.x + m.width, m.bottom))
            p.closeSubpath()
            let on = selectedIDs.contains(m.id)
            let c = colour(m.role)
            ctx.fill(p, with: .color(on ? blue.opacity(0.55) : c.base.opacity(c.fill)))
            ctx.stroke(p, with: .color(on ? blue : c.base), lineWidth: max(0.6, min(1, f.sc * 0.4)))
        }
        if quickOnly {
            // Plates under and over the opening's framing.
            let xs = wall.members.flatMap { [$0.x, $0.x + $0.width] }
            if let a = xs.min(), let b = xs.max() {
                let s = wall.settings
                let B = WallFraming.bottomPlateTop(s), T = Double(s.topPlates) * s.topPlateThickness
                let top = wall.members.filter { $0.role == .king }.map(\.top).max() ?? 0
                for (y0, y1) in [(0.0, B), (top, top + T)] where y1 > y0 {
                    let r = CGRect(origin: f.p(a, y1), size: CGSize(width: CGFloat(b - a) * f.sc, height: CGFloat(y1 - y0) * f.sc))
                    ctx.fill(Path(r), with: .color(Color.brand.opacity(0.12)))
                    ctx.stroke(Path(r), with: .color(Color.brand), lineWidth: 0.8)
                }
            }
        }
        // Rough openings: dashed, with the tag and size when there's room to read them.
        for lo in wall.openings where !lo.issues.contains(.sizeMissing) {
            let r = CGRect(origin: f.p(lo.roLeft, lo.roHead),
                           size: CGSize(width: CGFloat(lo.roWidth) * f.sc, height: CGFloat(lo.roHeight) * f.sc))
            let bad = lo.issues.contains { $0.blocking }
            ctx.stroke(Path(r), with: .color(bad ? .red : .orange), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            let size = store.inches(lo.roWidth) + " × " + store.inches(lo.roHeight)
            if r.width > 70 && r.height > 34 {
                ctx.draw(Text(lo.tag).font(.system(size: 12, weight: .bold)).foregroundColor(bad ? .red : .white), at: CGPoint(x: r.midX, y: r.midY - 8))
                ctx.draw(Text(size).font(.system(size: 11, weight: .medium)).foregroundColor(Color(white: 0.8)), at: CGPoint(x: r.midX, y: r.midY + 8))
            } else if r.width > 26 {
                ctx.draw(Text(lo.tag).font(.system(size: 11, weight: .bold)).foregroundColor(bad ? .red : .white), at: CGPoint(x: r.midX, y: r.midY))
            }
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ f: Frame) {
        let amber = Color.brand
        let dim = Color(white: 0.6)
        // grid
        var grid = Path()
        stride(from: 0, through: size.width, by: 18).forEach { x in grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height)) }
        stride(from: 0, through: size.height, by: 18).forEach { y in grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y)) }
        ctx.stroke(grid, with: .color(.white.opacity(0.05)), lineWidth: 0.5)
        if quickOnly { drawMembers(ctx, f); return }

        let s = wall.settings
        let overall = s.heightReference == .overall
        let T = Double(s.topPlates) * s.topPlateThickness
        let B = overall ? Double(s.bottomPlates) * s.bottomPlateThickness : 0
        let base = overall ? 0.0 : -T
        let l = wall.length
        // Sample lines along the wall (enough to show the mitred joints exactly at points and joints).
        var xs = Set<Double>((0...240).map { Double($0) / 240 * l })
        wall.points.forEach { xs.insert($0.x) }
        wall.joints.forEach { xs.insert($0) }
        let samples = xs.sorted()
        func offsetLine(_ d: Double) -> [CGPoint] {
            samples.map { f.p($0, WallFraming.undersideHeight(wall, at: $0, offset: d)) }
        }

        // Bottom plates
        if overall && s.bottomPlates > 0 {
            for k in 0..<s.bottomPlates {
                let y0 = Double(k) * s.bottomPlateThickness
                let r = CGRect(origin: f.p(0, y0 + s.bottomPlateThickness), size: CGSize(width: CGFloat(l) * f.sc, height: CGFloat(s.bottomPlateThickness) * f.sc))
                ctx.fill(Path(r), with: .color(amber.opacity(0.12)))
                ctx.stroke(Path(r), with: .color(amber), lineWidth: 0.8)
            }
        }
        if !wall.members.isEmpty { drawMembers(ctx, f) }
        // Studs
        for st in wall.studs where wall.members.isEmpty {
            var p = Path()
            p.move(to: f.p(st.x, B))
            p.addLine(to: f.p(st.x, B + st.leftLength))
            for (jx, jl) in zip(wall.joints.filter { $0 > st.x && $0 < st.x + s.studWidth }, st.breakLengths) {
                p.addLine(to: f.p(jx, B + jl))
            }
            p.addLine(to: f.p(st.x + s.studWidth, B + st.rightLength))
            p.addLine(to: f.p(st.x + s.studWidth, B))
            p.closeSubpath()
            let on = st.number == selected
            ctx.fill(p, with: .color(on ? Color(red: 0.35, green: 0.78, blue: 1).opacity(0.5) : amber.opacity(st.cut == .special ? 0.45 : 0.14)))
            ctx.stroke(p, with: .color(on ? Color(red: 0.35, green: 0.78, blue: 1) : amber), lineWidth: max(0.6, min(1, f.sc * 0.4)))
        }
        // Top plates: each layer outlined
        if s.topPlates > 0 {
            for k in 0...s.topPlates {
                var line = Path()
                line.addLines(offsetLine(base + Double(k) * s.topPlateThickness))
                ctx.stroke(line, with: .color(amber), lineWidth: k == 0 ? 1.4 : 0.8)
            }
            for x in [0.0, l] {
                var edge = Path()
                edge.move(to: f.p(x, WallFraming.undersideHeight(wall, at: x, offset: base)))
                edge.addLine(to: f.p(x, WallFraming.undersideHeight(wall, at: x, offset: base + T)))
                ctx.stroke(edge, with: .color(amber), lineWidth: 0.8)
            }
        } else {
            var line = Path()
            line.addLines(offsetLine(0))
            ctx.stroke(line, with: .color(amber), lineWidth: 1.2)
        }

        // Dimensions
        let font = Font.system(size: 11, weight: .medium)
        func label(_ text: String, at p: CGPoint, color: Color = .white, anchor: UnitPoint = .center) {
            ctx.draw(Text(text).font(font).foregroundColor(color), at: p, anchor: anchor)
        }
        func arrowLine(_ a: CGPoint, _ b: CGPoint) {
            var d = Path()
            d.move(to: a); d.addLine(to: b)
            ctx.stroke(d, with: .color(dim), lineWidth: 0.6)
            for (from, to) in [(a, b), (b, a)] {
                let ang = atan2(to.y - from.y, to.x - from.x)
                var h = Path()
                h.move(to: CGPoint(x: from.x + 6 * cos(ang + 0.4), y: from.y + 6 * sin(ang + 0.4)))
                h.addLine(to: from)
                h.addLine(to: CGPoint(x: from.x + 6 * cos(ang - 0.4), y: from.y + 6 * sin(ang - 0.4)))
                ctx.stroke(h, with: .color(dim), lineWidth: 0.6)
            }
        }
        // overall length
        let yb = f.oy + 16
        arrowLine(CGPoint(x: f.ox, y: yb), f.p(l, 0).applying(.init(translationX: 0, y: 16)))
        label((sample ? sampleNames["length"] : nil) ?? store.length(l), at: CGPoint(x: f.ox + CGFloat(l) * f.sc / 2, y: yb + 8),
              color: editKeys["length"] != nil ? amber : .white)
        // end heights (custom walls label every point instead)
        if kind == .custom {
            for pt in wall.points {
                label(store.length(pt.h), at: f.p(pt.x, pt.h).applying(.init(translationX: 0, y: -9)), color: amber)
            }
        } else {
            let first = wall.points[0], last = wall.points[wall.points.count - 1]
            arrowLine(CGPoint(x: f.ox - 14, y: f.oy), CGPoint(x: f.ox - 14, y: f.p(0, first.h).y))
            label((sample ? sampleNames["left"] : nil) ?? store.length(first.h), at: CGPoint(x: f.ox - 16, y: (f.oy + f.p(0, first.h).y) / 2),
                  color: editKeys["left"] != nil ? amber : .white, anchor: .trailing)
            let xr = f.p(l, 0).x + 14
            arrowLine(CGPoint(x: xr, y: f.oy), CGPoint(x: xr, y: f.p(l, last.h).y))
            label((sample ? sampleNames["right"] : nil) ?? store.length(last.h), at: CGPoint(x: xr + 2, y: (f.oy + f.p(l, last.h).y) / 2),
                  color: editKeys["right"] != nil ? amber : .white, anchor: .leading)
        }
        // peak position and height
        if kind == .gable || kind == .asymmetric, wall.points.count == 3 {
            let pk = wall.points[1]
            var dash = Path()
            dash.move(to: f.p(pk.x, 0)); dash.addLine(to: f.p(pk.x, pk.h))
            ctx.stroke(dash, with: .color(dim), style: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
            label((sample ? sampleNames["peak"] : nil) ?? store.length(pk.h), at: f.p(pk.x, pk.h).applying(.init(translationX: 0, y: -10)), color: amber)
            if kind == .asymmetric {
                label((sample ? sampleNames["peakAt"] : nil) ?? "↤ " + store.length(pk.x), at: f.p(pk.x, 0).applying(.init(translationX: 4, y: -8)),
                      color: editKeys["peakAt"] != nil ? amber : dim, anchor: .trailing)
            }
        }
        // slope angles
        for sec in wall.sections where abs(sec.angle) > 0.01 {
            let mid = f.p((sec.start.x + sec.end.x) / 2, (sec.start.h + sec.end.h) / 2)
            let a = f.p(sec.start.x, sec.start.h), e = f.p(sec.end.x, sec.end.h)
            // Lift the label clear of the plate: half the text width rides up the slope.
            let slope = abs(e.y - a.y) / max(abs(e.x - a.x), 1)
            label((sample ? sampleNames["slope"] : nil) ?? store.number(abs(sec.angle), places: 2) + "°",
                  at: mid.applying(.init(translationX: 0, y: -(12 + 24 * min(slope, 3)))), color: amber)
        }
    }
}

// MARK: - Stud detail

struct StudDetailView: View {
    let wall: FramedWall
    let number: Int
    let store: CalculatorStore
    var go: (Int) -> Void

    var body: some View {
        let st = wall.studs.first { $0.number == number } ?? wall.studs[0]
        NavigationStack {
            List {
                Section {
                    StudCutDrawing(stud: st, width: wall.settings.studWidth, store: store)
                        .frame(height: 170)
                        .listRowInsets(EdgeInsets())
                }
                Section {
                    row(tx("Layout mark"), markText(st.mark))
                    row(tx("Long point"), store.length(st.long))
                    row(tx("Short point"), store.length(st.short))
                    if st.cut == .special {
                        Text(tx("Special cut: the top of the wall changes slope above this stud, so it needs two cuts. Check the fit against the plates."))
                            .font(.footnote).foregroundStyle(Color.brand)
                        ForEach(Array(st.breakLengths.enumerated()), id: \.offset) { _, len in
                            row(tx("At the slope change"), store.length(len))
                        }
                    } else {
                        row(tx("Cut angle from square"), store.number(st.angleFromSquare, places: 2) + "°")
                        if st.angleFromSquare > 0.01 {
                            row(tx("Angle from the stud edge"), store.number(90 - st.angleFromSquare, places: 2) + "°")
                        }
                        Text(cutNote(st)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(tx("Stud #{0}", "\(st.number)") + (st.kind == .end ? " · " + tx("end") : ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(tx("Previous"), systemImage: "chevron.left") { go(st.number - 1) }.disabled(st.number <= 1)
                    Spacer()
                    Text("\(st.number) / \(wall.studs.count)").font(.footnote).monospacedDigit()
                    Spacer()
                    Button(tx("Next"), systemImage: "chevron.right") { go(st.number + 1) }.disabled(st.number >= wall.studs.count)
                }
            }
        }
        .presentationBackground(Color.charcoal)
    }

    private func cutNote(_ st: FramedStud) -> String {
        switch st.cut {
        case .square: return tx("Square cut: both edges the same length.")
        case .longRight: return tx("Long point on the right edge (the wall rises to the right). The angle from square is your saw setting with the stud flat on the saw, face up.")
        case .longLeft: return tx("Long point on the left edge (the wall rises to the left). The angle from square is your saw setting with the stud flat on the saw, face up.")
        case .special: return ""
        }
    }

    private func markText(_ inches: Double) -> String {
        store.isMetric ? store.length(inches) : store.text(Quantity(value: inches, dimension: 1), as: .inches).text
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack { Text(title); Spacer(); Text(value).foregroundStyle(Color.brand).monospacedDigit() }
    }
}

/// One stud with its top cut, long and short sides marked.
struct StudCutDrawing: View {
    let stud: FramedStud
    let width: Double
    let store: CalculatorStore

    var body: some View {
        ZoomableDrawing { Canvas { ctx, size in
            let amber = Color.brand
            let maxL = stud.long, minL = stud.short
            // Exaggerate only the drawing's height difference so the cut reads; the numbers stay exact.
            let w: CGFloat = 70, h: CGFloat = size.height - 50
            let x0 = (size.width - w) / 2, yb = size.height - 22
            let diff = max(maxL - minL, 1e-9)
            func y(_ len: Double) -> CGFloat { yb - h + CGFloat((maxL - len) / diff) * min(30, h * 0.3) * (maxL - minL > 1e-6 ? 1 : 0) }
            var p = Path()
            p.move(to: CGPoint(x: x0, y: yb))
            p.addLine(to: CGPoint(x: x0, y: y(stud.leftLength)))
            if stud.cut == .special {
                for bl in stud.breakLengths { p.addLine(to: CGPoint(x: x0 + w / 2, y: y(bl))) }
            }
            p.addLine(to: CGPoint(x: x0 + w, y: y(stud.rightLength)))
            p.addLine(to: CGPoint(x: x0 + w, y: yb))
            p.closeSubpath()
            ctx.fill(p, with: .color(amber.opacity(0.35)))
            ctx.stroke(p, with: .color(amber), lineWidth: 1.2)
            let font = Font.system(size: 11, weight: .semibold)
            let leftLong = stud.leftLength >= stud.rightLength
            ctx.draw(Text((leftLong ? tx("LONG") : tx("SHORT")) + "\n" + store.length(stud.leftLength)).font(font).foregroundColor(.white),
                     at: CGPoint(x: x0 - 8, y: (yb + y(stud.leftLength)) / 2), anchor: .trailing)
            ctx.draw(Text((leftLong ? tx("SHORT") : tx("LONG")) + "\n" + store.length(stud.rightLength)).font(font).foregroundColor(.white),
                     at: CGPoint(x: x0 + w + 8, y: (yb + y(stud.rightLength)) / 2), anchor: .leading)
            let top = stud.cut == .special ? tx("Special cut") : (stud.cut == .square ? "0°" : store.number(stud.angleFromSquare, places: 2) + "° " + tx("from square"))
            ctx.draw(Text(top).font(font).foregroundColor(amber), at: CGPoint(x: size.width / 2, y: 12))
            ctx.draw(Text(store.length(width)).font(.system(size: 10)).foregroundColor(.gray), at: CGPoint(x: size.width / 2, y: yb + 10))
        } }
        .background(Color.black.opacity(0.25))
    }
}


/// The cut angle as you'd set it on a circular saw: stud flat (wide face up), blade bevelled, cut square across.
enum WallSaw {
    /// Nearest ¼°, the finest a saw's bevel scale reads.
    static func degrees(_ a: Double) -> String {
        let q = (a * 4).rounded() / 4
        let whole = Int(q.rounded(.down)), frac = Int(((q - Double(whole)) * 4).rounded())
        return "\(whole)" + ["", "¼", "½", "¾"][min(max(frac, 0), 3)] + "°"
    }

    static func setting(_ a: Double) -> String {
        a > 45.01 ? tx("over 45°: hand saw") : tx("{0} bevel", degrees(a))
    }

    static func text(_ a: Double) -> String {
        a > 45.01 ? tx("Circular saw: too steep for most saws (45° max). Cut it with a hand saw or a beam saw.")
                  : tx("Circular saw: set the bevel to {0}, stud flat, cut square across the wide face.", degrees(a))
    }
}
