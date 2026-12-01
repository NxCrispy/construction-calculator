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

    private var kind: WallKind { WallKind(rawValue: kindRaw) ?? .rake }
    private var lumber: LumberSize { LumberSize(rawValue: lumberRaw) ?? .x4 }
    private func v(_ key: String) -> Double? { store.toolValues[key]?.value }

    // MARK: Inputs → geometry

    private var settings: FramingSettings {
        var s = FramingSettings()
        s.spacing = v("wall.spacing") ?? (store.isMetric ? 400 / 25.4 : 16)
        let size = lumber.actual ?? (v("wall.width") ?? 1.5, v("wall.depth") ?? 3.5)
        s.studWidth = size.0
        s.studDepth = size.1
        s.topPlates = topPlates
        s.bottomPlates = bottomPlates
        s.topPlateThickness = v("wall.tthick") ?? size.0
        s.bottomPlateThickness = v("wall.bthick") ?? size.0
        s.heightReference = clearHeights ? .clearStud : .overall
        s.layoutFromRight = fromRight
        s.firstOffset = v("wall.offset") ?? 0
        s.markReference = centreMarks ? .centre : .edge
        s.doubleEndStuds = doubleEnds
        return s
    }

    /// The upper profile from what's typed, or a reason it can't be worked out yet.
    private var profile: (points: [WallPoint]?, issue: WallIssue?) {
        switch kind {
        case .rake:
            guard let l = v("wall.length") else { return (nil, nil) }
            if rakeMode == 0 {
                guard let low = v("wall.low"), let high = v("wall.high") else { return (nil, nil) }
                return (WallFraming.rake(length: l, low: low, high: high, highOnLeft: highOnLeft), nil)
            }
            guard let known = v("wall.known") else { return (nil, nil) }
            let pitch: Double
            if rakeMode == 1 {
                guard let p = v("wall.pitch") else { return (nil, nil) }
                pitch = p
            } else {
                guard let a = v("wall.angle") else { return (nil, nil) }
                guard a >= 0, a < 89 else { return (nil, .badPitch) }
                pitch = WallFraming.pitch(fromAngle: a)
            }
            guard pitch >= 0, pitch.isFinite else { return (nil, .badPitch) }
            let h = WallFraming.rakeHeights(length: l, known: known, knownIsLow: knownLow, pitch: pitch)
            guard h.low > 0 else { return (nil, .badHeight) }
            return (WallFraming.rake(length: l, low: h.low, high: h.high, highOnLeft: highOnLeft), nil)
        case .gable:
            guard let l = v("wall.length"), let end = v("wall.end") else { return (nil, nil) }
            if gableMode == 0 {
                guard let peak = v("wall.peak") else { return (nil, nil) }
                guard peak >= end else { return (nil, .peakTooLow) }
                return (WallFraming.gable(length: l, endHeight: end, peakHeight: peak), nil)
            }
            guard let p = v("wall.pitch") else { return (nil, nil) }
            guard p >= 0 else { return (nil, .badPitch) }
            return (WallFraming.gable(length: l, endHeight: end, pitch: p), nil)
        case .asymmetric:
            guard let l = v("wall.length"), let left = v("wall.left"), let right = v("wall.right"),
                  let peak = v("wall.peak"), let at = v("wall.peakAt") else { return (nil, nil) }
            guard at > 0, at < l else { return (nil, .peakOutside) }
            guard peak >= left, peak >= right else { return (nil, .peakTooLow) }
            return (WallFraming.asymmetric(length: l, left: left, right: right, peakHeight: peak, peakAt: at), nil)
        case .custom:
            guard let start = v("wall.start") else { return (nil, nil) }
            var secs: [(run: Double, end: Double)] = []
            for i in 0..<sectionCount {
                guard let run = v("wall.s.\(i).run"), let end = v("wall.s.\(i).end") else { return (nil, nil) }
                secs.append((run, end))
            }
            return (WallFraming.custom(start: start, sections: secs), nil)
        }
    }

    // MARK: Screen

    var body: some View {
        let p = profile
        let wall = p.points.map { WallFraming.frame($0, settings: settings) }
        Form {
            Section {
                SystemPicker()
                WallKindPicker(kind: Binding(get: { kind }, set: { store.endEdit(); kindRaw = $0.rawValue }))
                    .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))
            }
            inputs
            Section {
                if let wall, wall.isValid {
                    WallDiagram(wall: wall, selected: detail, store: store, kind: kind) { detail = $0 }
                        .frame(height: 230)
                        .overlay(alignment: .topTrailing) {
                            Button { enlarged = true } label: {
                                Image(systemName: "arrow.up.left.and.arrow.down.right").padding(8)
                            }
                            .accessibilityLabel(tx("Enlarge"))
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                } else {
                    Text(tx("Enter the wall measurements to see the framing."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(issues(p.issue, wall), id: \.self) { issue in
                    Label(tx(issue.rawValue), systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Color.brand)
                }
            }
            framingSection
            if let wall, wall.isValid {
                resultsSection(wall)
                cutListSection(wall)
                materialsSection(wall)
            }
            advancedSection
            if let wall, wall.isValid {
                Section {
                    ShareLink(item: shareText(wall)) { Label(tx("Share cut list"), systemImage: "square.and.arrow.up") }
                } footer: {
                    Text(tx("Framing geometry and quantities only: not a structural or code check."))
                }
            }
        }
        .navigationTitle(tx("Wall framing"))
        .charcoalBackground()
        .toolKeypad(order)
        .onAppear(perform: migrateRakeValues)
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
                    WallDiagram(wall: wall, selected: nil, store: store, kind: kind) { n in enlarged = false; detail = n }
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

    private var framingSection: some View {
        Section {
            MeasureField(title: tx("On centre"), key: "wall.spacing",
                         placeholder: store.isMetric ? store.length(400 / 25.4) : "16 in")
            SpacingPresets(key: "wall.spacing")
            Picker(tx("Lumber size"), selection: $lumberRaw) {
                ForEach(LumberSize.allCases) { Text($0.title).tag($0.rawValue) }
            }
            if lumber == .custom {
                // Typed right here: a custom size is no use without its numbers.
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
                             + (sec.rise < -1e-9 ? " ↘" : (sec.rise > 1e-9 ? " ↗" : "")))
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

    private var advancedSection: some View {
        Section {
            DisclosureGroup(tx("Advanced settings"), isExpanded: $showAdvanced) {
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
                MeasureField(title: tx("First layout offset"), key: "wall.offset", placeholder: "0")
                Picker(tx("Marks to the stud"), selection: $centreMarks) {
                    Text(tx("Edge")).tag(false)
                    Text(tx("Centre")).tag(true)
                }
                Picker(tx("End studs"), selection: $doubleEnds) {
                    Text(tx("Single")).tag(false)
                    Text(tx("Double")).tag(true)
                }
            }
        } footer: {
            if showAdvanced {
                Text(tx("Overall height runs from under the bottom plate to the top of the top plates. Sloped plates take off their thickness ÷ cos(slope), measured square to the slope."))
            }
        }
    }

    // MARK: Helpers

    private var order: [ToolField] {
        var keys: [(String, String, ValueInput.Kind)] = []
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
        return WallFraming.cutList(w, title: header, language: .device, format: { store.length($0) }, angle: { angleText($0) })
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
    var onTap: (Int) -> Void

    private struct Frame {
        var ox: CGFloat, oy: CGFloat, sc: CGFloat
        func p(_ x: Double, _ h: Double) -> CGPoint { CGPoint(x: ox + CGFloat(x) * sc, y: oy - CGFloat(h) * sc) }
    }

    private func frame(_ size: CGSize) -> Frame {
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
                    let x = Double((loc.x - f.ox) / f.sc)
                    let w = wall.settings.studWidth
                    let slack = Double(6 / f.sc)
                    if let st = wall.studs.min(by: { abs($0.centre - x) < abs($1.centre - x) }),
                       abs(st.centre - x) <= w / 2 + slack { onTap(st.number) }
                }
        } }
        .background(Color.black.opacity(0.25))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ f: Frame) {
        let amber = Color.brand
        let dim = Color(white: 0.6)
        // grid
        var grid = Path()
        stride(from: 0, through: size.width, by: 18).forEach { x in grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height)) }
        stride(from: 0, through: size.height, by: 18).forEach { y in grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y)) }
        ctx.stroke(grid, with: .color(.white.opacity(0.05)), lineWidth: 0.5)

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
        // Studs
        for st in wall.studs {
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
        let font = Font.system(size: 10, weight: .medium)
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
        label(store.length(l), at: CGPoint(x: f.ox + CGFloat(l) * f.sc / 2, y: yb + 8))
        // end heights (custom walls label every point instead)
        if kind == .custom {
            for pt in wall.points {
                label(store.length(pt.h), at: f.p(pt.x, pt.h).applying(.init(translationX: 0, y: -9)), color: amber)
            }
        } else {
            let first = wall.points[0], last = wall.points[wall.points.count - 1]
            arrowLine(CGPoint(x: f.ox - 14, y: f.oy), CGPoint(x: f.ox - 14, y: f.p(0, first.h).y))
            label(store.length(first.h), at: CGPoint(x: f.ox - 16, y: (f.oy + f.p(0, first.h).y) / 2), anchor: .trailing)
            let xr = f.p(l, 0).x + 14
            arrowLine(CGPoint(x: xr, y: f.oy), CGPoint(x: xr, y: f.p(l, last.h).y))
            label(store.length(last.h), at: CGPoint(x: xr + 2, y: (f.oy + f.p(l, last.h).y) / 2), anchor: .leading)
        }
        // peak position and height
        if kind == .gable || kind == .asymmetric, wall.points.count == 3 {
            let pk = wall.points[1]
            var dash = Path()
            dash.move(to: f.p(pk.x, 0)); dash.addLine(to: f.p(pk.x, pk.h))
            ctx.stroke(dash, with: .color(dim), style: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
            label(store.length(pk.h), at: f.p(pk.x, pk.h).applying(.init(translationX: 0, y: -10)), color: amber)
            if kind == .asymmetric {
                label("↤ " + store.length(pk.x), at: f.p(pk.x, 0).applying(.init(translationX: 4, y: -8)), color: dim, anchor: .trailing)
            }
        }
        // slope angles
        for sec in wall.sections where abs(sec.angle) > 0.01 {
            let mid = f.p((sec.start.x + sec.end.x) / 2, (sec.start.h + sec.end.h) / 2)
            let a = f.p(sec.start.x, sec.start.h), e = f.p(sec.end.x, sec.end.h)
            // Lift the label clear of the plate: half the text width rides up the slope.
            let slope = abs(e.y - a.y) / max(abs(e.x - a.x), 1)
            label(store.number(abs(sec.angle), places: 2) + "°", at: mid.applying(.init(translationX: 0, y: -(12 + 24 * min(slope, 3)))), color: amber)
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
