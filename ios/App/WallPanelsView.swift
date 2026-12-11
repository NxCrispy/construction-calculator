import SwiftUI

// Wall panels / accent walls: picture frame moulding, shared-trim grids, board and batten, vertical slats.
// Drawing, results, cut list, installation marks and materials all come from one PanelCalc layout.

enum PanelStyle: String, CaseIterable, Identifiable {
    case frames, grid, batten, slats
    var id: String { rawValue }
    var title: String {
        switch self {
        case .frames: return tx("Picture frames")
        case .grid: return tx("Grid panels")
        case .batten: return tx("Board & batten")
        case .slats: return tx("Slats")
        }
    }
}

enum PanelPreset: String, CaseIterable, Identifiable {
    case equal, centre, upper, lower, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .equal: return tx("Equal")
        case .centre: return tx("Large centre")
        case .upper: return tx("Large upper")
        case .lower: return tx("Large lower")
        case .custom: return tx("Custom")
        }
    }
}

struct WallPanelsTool: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("wp.style") private var styleRaw = PanelStyle.frames.rawValue
    // Picture frames
    @AppStorage("wp.cols") private var cols = 3
    @AppStorage("wp.rows") private var rows = 1
    @AppStorage("wp.preset") private var presetRaw = PanelPreset.equal.rawValue
    @AppStorage("wp.colRatios") private var colRatios = ""
    @AppStorage("wp.rowRatios") private var rowRatios = ""
    @AppStorage("wp.linkGaps") private var linkGaps = true
    @AppStorage("wp.linkEdges") private var linkEdges = true
    @AppStorage("wp.perRow") private var perRow = false
    @AppStorage("wp.rowCounts") private var rowCounts = ""
    // Grid
    @AppStorage("wp.gCols") private var gCols = 3
    @AppStorage("wp.gRows") private var gRows = 2
    @AppStorage("wp.gPreset") private var gPresetRaw = PanelPreset.equal.rawValue
    @AppStorage("wp.gColRatios") private var gColRatios = ""
    @AppStorage("wp.gRowRatios") private var gRowRatios = ""
    @AppStorage("wp.sameTrim") private var sameTrim = true
    @AppStorage("wp.continuous") private var continuousRaw = PanelCalc.Continuous.rails.rawValue
    @AppStorage("wp.eTop") private var eTop = true
    @AppStorage("wp.eBottom") private var eBottom = true
    @AppStorage("wp.eLeft") private var eLeft = true
    @AppStorage("wp.eRight") private var eRight = true
    // Board and batten
    @AppStorage("wp.bBySpacing") private var bBySpacing = true
    @AppStorage("wp.bSpaces") private var bSpaces = 7
    @AppStorage("wp.topRail") private var topRail = true
    @AppStorage("wp.bottomRail") private var bottomRail = true
    @AppStorage("wp.sides") private var sideBattens = true
    // Slats
    @AppStorage("wp.sByGap") private var sByGap = true
    @AppStorage("wp.sCount") private var sCount = 40
    @AppStorage("wp.slatEdge") private var slatEdgeRaw = PanelCalc.SlatEdge.equal.rawValue
    // Views and materials
    @AppStorage("wp.view") private var view = 0
    @AppStorage("wp.fromRight") private var fromRight = false
    @AppStorage("wp.fromTop") private var fromTop = false
    @AppStorage("wp.centres") private var centreMarks = false
    @AppStorage("wp.stock") private var stockFeet = 8.0
    @AppStorage("wp.defaults") private var defaultsSet = false
    @State private var selected: Int?
    @State private var drawingSize: CGSize = .zero
    @State private var showCuts = false
    @State private var showInstall = false
    @State private var showPlan = false
    @State private var showAdvanced = false

    private var style: PanelStyle { PanelStyle(rawValue: styleRaw) ?? .frames }
    private func v(_ key: String) -> Double? { store.toolValues[key]?.value }

    // MARK: Proportions

    private static func ratios(_ text: String, count: Int) -> [Double] {
        var r = Tools.pattern(text) ?? []
        if r.count > count { r = Array(r.prefix(count)) }
        while r.count < count { r.append(1) }
        return r
    }

    private var preset: PanelPreset { PanelPreset(rawValue: presetRaw) ?? .equal }

    private var frameColumns: [Double] {
        switch preset {
        case .centre:
            guard cols >= 3 else { return Array(repeating: 1, count: cols) }
            return (0..<cols).map { i in
                cols % 2 == 1 ? (i == cols / 2 ? 2 : 1) : ((i == cols / 2 || i == cols / 2 - 1) ? 2 : 1)
            }
        case .custom: return Self.ratios(colRatios, count: cols)
        default: return Array(repeating: 1, count: cols)
        }
    }

    private var frameRows: [Double] {
        switch preset {
        case .upper: return rows < 2 ? [1] : (0..<rows).map { $0 == 0 ? 3 : 1 }
        case .lower: return rows < 2 ? [1] : (0..<rows).map { $0 == rows - 1 ? 3 : 1 }
        case .custom: return Self.ratios(rowRatios, count: rows)
        default: return Array(repeating: 1, count: rows)
        }
    }

    private var rowColumnCounts: [Int] {
        let typed = rowCounts.split(separator: " ").compactMap { Int($0) }
        return (0..<rows).map { i in i < typed.count ? max(1, min(12, typed[i])) : cols }
    }

    private var gridPreset: PanelPreset { PanelPreset(rawValue: gPresetRaw) ?? .equal }
    private var gridColumns: [Double] {
        gridPreset == .custom ? Self.ratios(gColRatios, count: gCols)
            : (gridPreset == .centre && gCols >= 3 ? (0..<gCols).map { $0 == gCols / 2 && gCols % 2 == 1 ? 2 : 1 } : Array(repeating: 1, count: gCols))
    }
    private var gridRows: [Double] {
        switch gridPreset {
        case .custom: return Self.ratios(gRowRatios, count: gRows)
        case .upper where gRows >= 2: return (0..<gRows).map { $0 == 0 ? 3 : 1 }
        case .lower where gRows >= 2: return (0..<gRows).map { $0 == gRows - 1 ? 3 : 1 }
        default: return Array(repeating: 1, count: gRows)
        }
    }

    // MARK: Layout (the one source for everything shown)

    private var margins: PanelMargins {
        let e = v("wp.edge") ?? 3
        return linkEdges ? .all(e) : PanelMargins(left: v("wp.el") ?? e, right: v("wp.er") ?? e, top: v("wp.et") ?? e, bottom: v("wp.eb") ?? e)
    }

    private func layout(width: Double?, height: Double?) -> PanelLayout {
        switch style {
        case .frames:
            let hg = v("wp.hgap") ?? 3
            return PanelCalc.pictureFrames(width: width, height: height, columns: frameColumns, rows: frameRows, hGap: hg,
                                           vGap: linkGaps ? hg : (v("wp.vgap") ?? hg), margins: margins, moulding: v("wp.mould"),
                                           rowColumns: perRow ? rowColumnCounts.map { Array(repeating: 1, count: $0) } : nil)
        case .grid:
            let s = v("wp.trim") ?? 3
            return PanelCalc.grid(width: width, height: height, columns: gridColumns, rows: gridRows, stile: s,
                                  rail: sameTrim ? s : (v("wp.rail") ?? s),
                                  edges: PanelCalc.Edges(top: eTop, bottom: eBottom, left: eLeft, right: eRight),
                                  continuous: PanelCalc.Continuous(rawValue: continuousRaw) ?? .rails)
        case .batten:
            return PanelCalc.boardAndBatten(width: width, height: height, batten: v("wp.batten") ?? 3,
                                            mode: bBySpacing ? .spacing(v("wp.space") ?? 16) : .spaces(bSpaces),
                                            topRail: topRail ? (v("wp.trail") ?? 3.5) : nil,
                                            bottomRail: bottomRail ? (v("wp.brail") ?? 5.5) : nil, sideBattens: sideBattens)
        case .slats:
            return PanelCalc.slats(width: width, height: height, slat: v("wp.slat") ?? 1.5,
                                   mode: sByGap ? .gap(v("wp.sgap") ?? 0.75) : .count(sCount),
                                   edge: PanelCalc.SlatEdge(rawValue: slatEdgeRaw) ?? .equal)
        }
    }

    // MARK: Screen

    var body: some View {
        let real = layout(width: v("wp.width"), height: v("wp.height"))
        let sample = real.isValid ? real : layout(width: 144, height: 96)
        Form {
            Section {
                SystemPicker()
                stylePicker
                drawing(sample, real: real.isValid)
                Picker(tx("View"), selection: $view) {
                    Text(tx("Layout")).tag(0)
                    Text(tx("Dimensions")).tag(1)
                    Text(tx("Installation")).tag(2)
                }
                .pickerStyle(.segmented)
                if let i = selected, i < sample.parts.count + sample.openings.count, real.isValid {
                    selectedRow(real, i)
                }
            }
            Section {
                MeasureField(title: tx("Wall width"), key: "wp.width")
                MeasureField(title: tx("Paneling height"), key: "wp.height")
                if let issue = real.issues.first, issue != .missing {
                    Label(tx(issue.rawValue), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red)
                }
            } footer: {
                Text(tx("Height of the area you're covering, e.g. top of the baseboard to under the crown."))
            }
            settings
            if real.isValid {
                summary(real)
                cutList(real)
                installation(real)
                materials(real)
                Section {
                    ShareLink(item: shareText(real)) { Label(tx("Share the layout"), systemImage: "square.and.arrow.up") }
                } footer: {
                    Text(tx("Assumes a plain rectangular area with no doors, windows or outlets."))
                }
            }
        }
        .navigationTitle(tx("Wall panels"))
        .charcoalBackground()
        .toolKeypad(fields.map { ToolField(key: $0.0, title: $0.1, kind: $0.2) })
        .onAppear(perform: setDefaults)
        .onChange(of: styleRaw) { selected = nil }
        .onDisappear { store.toolEdit = nil }
    }

    private var fields: [(String, String, ValueInput.Kind)] {
        var f: [(String, String, ValueInput.Kind)] = [("wp.width", tx("Wall width"), .length), ("wp.height", tx("Paneling height"), .length)]
        switch style {
        case .frames:
            f.append(("wp.hgap", linkGaps ? tx("Space between frames") : tx("Space across"), .length))
            if !linkGaps { f.append(("wp.vgap", tx("Space up and down"), .length)) }
            if linkEdges { f.append(("wp.edge", tx("Space at the edges"), .length)) } else {
                f += [("wp.el", tx("Left"), .length), ("wp.er", tx("Right"), .length), ("wp.et", tx("Top"), .length), ("wp.eb", tx("Bottom"), .length)]
            }
            f.append(("wp.mould", tx("Moulding width"), .length))
        case .grid:
            f.append(("wp.trim", sameTrim ? tx("Trim width") : tx("Stile width"), .length))
            if !sameTrim { f.append(("wp.rail", tx("Rail width"), .length)) }
        case .batten:
            f.append(("wp.batten", tx("Batten width"), .length))
            if bBySpacing { f.append(("wp.space", tx("Target space"), .length)) }
            if topRail { f.append(("wp.trail", tx("Top rail width"), .length)) }
            if bottomRail { f.append(("wp.brail", tx("Bottom rail width"), .length)) }
        case .slats:
            f.append(("wp.slat", tx("Slat width"), .length))
            if sByGap { f.append(("wp.sgap", tx("Target gap"), .length)) }
        }
        f += [("wp.waste", tx("Extra for waste"), .number), ("wp.kerf", tx("Saw blade (kerf)"), .length)]
        if stockFeet == 0 { f.append(("wp.stockLen", tx("Stock length"), .length)) }
        return f
    }

    private func setDefaults() {
        if store.toolValues["wp.width"] == nil, let w = store.toolValues["panels.width"] { store.toolValues["wp.width"] = w }
        if store.toolValues["wp.height"] == nil, let h = store.toolValues["panels.height"] { store.toolValues["wp.height"] = h }
        guard !defaultsSet else { return }
        defaultsSet = true
        let metric = store.isMetric
        func set(_ k: String, _ inches: Double, _ mm: Double) {
            if store.toolValues[k] == nil { store.toolValues[k] = Quantity(value: metric ? mm / 25.4 : inches, dimension: 1) }
        }
        set("wp.hgap", 3, 75); set("wp.edge", 3, 75); set("wp.trim", 3, 75); set("wp.batten", 3, 75); set("wp.space", 16, 400)
        set("wp.trail", 3.5, 90); set("wp.brail", 5.5, 140); set("wp.slat", 1.5, 38); set("wp.sgap", 0.75, 19); set("wp.kerf", 0.125, 3)
        if store.toolValues["wp.waste"] == nil { store.toolValues["wp.waste"] = Quantity(value: 10, dimension: 0) }
        if metric { stockFeet = 0; if store.toolValues["wp.stockLen"] == nil { store.toolValues["wp.stockLen"] = Quantity(value: 2400 / 25.4, dimension: 1) } }
    }

    // MARK: Style picker

    private var stylePicker: some View {
        HStack(spacing: 6) {
            ForEach(PanelStyle.allCases) { s in
                Button { store.endEdit(); styleRaw = s.rawValue } label: {
                    VStack(spacing: 3) {
                        PanelStyleIcon(style: s).frame(height: 30)
                        Text(s.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 9).fill(style == s ? Color.brand.opacity(0.18) : Color.white.opacity(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(style == s ? Color.brand : Color.clear, lineWidth: 1))
                    .foregroundStyle(style == s ? Color.brand : Color.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))
    }

    // MARK: Drawing

    private struct Frame {
        let w: Double, h: Double, aspect: Double
        let s: Double, ox: Double, oy: Double
        init(_ w: Double, _ h: Double, aspect: Double) {
            self.w = w; self.h = h; self.aspect = aspect
            s = min(0.8 * aspect / w, 0.68 / h)
            ox = (aspect - w * s) / 2 + 0.02 * aspect
            oy = 0.15
        }
        /// x from the left, y up from the bottom → drawing fractions.
        func p(_ x: Double, _ y: Double) -> Sketch.P { ((ox + x * s) / aspect, oy + (h - y) * s) }
    }

    private func drawing(_ l: PanelLayout, real: Bool) -> some View {
        let aspect = 1.5
        let f = Frame(l.width, l.height, aspect: aspect)
        var labels: [DiagramLabel] = [
            store.inputLabel("wp.width", tx("Wall width"), f.p(l.width / 2, 0).0, f.p(0, 0).1 + 0.07),
            store.inputLabel("wp.height", tx("Paneling height"), f.p(l.width, 0).0 + 0.06, f.p(0, l.height / 2).1),
        ]
        if real { labels += viewLabels(l, f) }
        let sel = selected
        return ToolDiagram(aspect: aspect, labels: labels, onTap: { u in select(at: u, l, f) }) { s in
            // Wall outline: neutral, so it doesn't read as trim.
            let wall: [Sketch.P] = [f.p(0, 0), f.p(l.width, 0), f.p(l.width, l.height), f.p(0, l.height)]
            s.fill(wall, color: Color.white.opacity(0.03))
            s.stroke(wall, closed: true, width: 1, color: Color.white.opacity(0.35), dashed: true, record: false)
            let mould = v("wp.mould") ?? 0
            for (i, part) in l.parts.enumerated() {
                let pts: [Sketch.P] = [f.p(part.x, part.y), f.p(part.x + part.w, part.y), f.p(part.x + part.w, part.y + part.h), f.p(part.x, part.y + part.h)]
                let hot = sel == i
                if part.kind == .frame {
                    if mould > 0, 2 * mould < min(part.w, part.h) {
                        let inner: [Sketch.P] = [f.p(part.x + mould, part.y + mould), f.p(part.x + part.w - mould, part.y + mould),
                                                 f.p(part.x + part.w - mould, part.y + part.h - mould), f.p(part.x + mould, part.y + part.h - mould)]
                        s.fill(pts, color: Color.brand.opacity(hot ? 0.45 : 0.22))
                        s.fill(inner, color: Color.drawing)
                        s.stroke(inner, closed: true, width: 1)
                    } else if hot {
                        s.fill(pts, color: Color.brand.opacity(0.15))
                    }
                    s.stroke(pts, closed: true, width: hot ? 2.5 : 1.8)
                } else {
                    s.fill(pts, color: Color.brand.opacity(hot ? 0.6 : 0.28))
                    s.stroke(pts, closed: true, width: hot ? 2 : 1)
                }
            }
            if let sel, sel >= l.parts.count, sel - l.parts.count < l.openings.count {
                let o = l.openings[sel - l.parts.count]
                s.fill([f.p(o.x, o.y), f.p(o.x + o.w, o.y), f.p(o.x + o.w, o.y + o.h), f.p(o.x, o.y + o.h)], color: Color.white.opacity(0.12))
            }
            s.dimension(f.p(0, -l.height * 0.06), f.p(l.width, -l.height * 0.06))
            s.dimension(f.p(l.width * 1.04, 0), f.p(l.width * 1.04, l.height))
            viewLines(s, l, f)
        }
        .background(GeometryReader { g in
            Color.clear.onAppear { drawingSize = g.size }.onChange(of: g.size) { _, n in drawingSize = n }
        })
        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
    }

    /// `unit`: where the drawing was tapped, as a fraction of its width and height (zoom already taken out).
    private func select(at unit: CGPoint, _ l: PanelLayout, _ f: Frame) {
        guard drawingSize.width > 0 else { return }
        let fx = unit.x * f.aspect, fy = unit.y
        let x = (fx - f.ox) / f.s, y = f.h - (fy - f.oy) / f.s
        func inside(_ a: Double, _ b: Double, _ w: Double, _ h: Double, pad: Double) -> Bool {
            x >= a - pad && x <= a + w + pad && y >= b - pad && y <= b + h + pad
        }
        let pad = 6 / (f.s * drawingSize.height)
        // Trim first (thin, so a little extra room), then the panels between.
        if let i = l.parts.indices.first(where: { l.parts[$0].kind != .frame && inside(l.parts[$0].x, l.parts[$0].y, l.parts[$0].w, l.parts[$0].h, pad: pad) }) {
            selected = selected == i ? nil : i
        } else if let i = l.parts.indices.first(where: { l.parts[$0].kind == .frame && inside(l.parts[$0].x, l.parts[$0].y, l.parts[$0].w, l.parts[$0].h, pad: 0) }) {
            selected = selected == i ? nil : i
        } else if let j = l.openings.indices.first(where: { inside(l.openings[$0].x, l.openings[$0].y, l.openings[$0].w, l.openings[$0].h, pad: 0) }) {
            let i = l.parts.count + j
            selected = selected == i ? nil : i
        } else {
            selected = nil
        }
    }

    /// Positions measured from the chosen edges.
    private func fromSide(_ x: Double, _ w: Double, _ l: PanelLayout) -> Double { fromRight ? l.width - x - w : x }
    private func fromEnd(_ y: Double, _ h: Double, _ l: PanelLayout) -> Double { fromTop ? l.height - y - h : y }

    private func viewLabels(_ l: PanelLayout, _ f: Frame) -> [DiagramLabel] {
        var out: [DiagramLabel] = []
        switch view {
        case 1:
            let firstRow = l.openings.filter { $0.row == 0 }
            if firstRow.count <= 40 {
                // Every space gets its size; narrow ones alternate height so they don't sit on each other.
                for (i, o) in firstRow.enumerated() {
                    let p = f.p(o.x + o.w / 2, o.y + o.h * (firstRow.count > 6 ? (i % 2 == 0 ? 0.62 : 0.38) : 0.5))
                    out.append(store.resultLabel("w\(i)", "", p.0, p.1, store.length(o.w), bare: true))
                }
                if style == .frames || style == .grid {
                    for (i, o) in l.openings.filter({ $0.column == 0 }).enumerated() {
                        let p = f.p(o.x + o.w / 2, o.y + o.h * 0.25)
                        out.append(store.resultLabel("h\(i)", "", p.0, p.1, "⇕ " + store.length(o.h), bare: true))
                    }
                }
            }
            if let g = l.clearSpacing {
                let x: Double? = l.openings.first.map { $0.x + $0.w / 2 }
                    ?? (l.parts.count > 1 ? l.parts[0].x + l.parts[0].w + g / 2 : nil)
                if let x {
                    let p = f.p(x, l.height * 0.55)
                    out.append(store.resultLabel("gap", "", p.0, p.1, store.length(g), bare: true))
                }
            }
        case 2:
            let marks = installMarks(l)
            // Every mark, staggered on up to three rows when they're close together.
            let rows = marks.count > 14 ? 3 : (marks.count > 5 ? 2 : 1)
            for (i, m) in marks.enumerated() {
                let x = fromRight ? l.width - m : m
                let p = f.p(x, l.height)
                out.append(store.resultLabel("m\(i)", "", p.0, p.1 - 0.04 - Double(i % rows) * 0.05, store.length(m), bare: true))
            }
            // Heights on the left side, from the bottom (or top).
            for (i, hgt) in heightMarks(l).enumerated() {
                let y = fromTop ? l.height - hgt : hgt
                let p = f.p(0, y)
                out.append(store.resultLabel("hm\(i)", "", p.0 - 0.07, p.1, "↕ " + store.length(hgt), bare: true))
            }
        default: break
        }
        return out
    }

    private func viewLines(_ s: Sketch, _ l: PanelLayout, _ f: Frame) {
        guard view == 2 else { return }
        for m in installMarks(l) {
            let x = fromRight ? l.width - m : m
            s.stroke([f.p(x, l.height), f.p(x, l.height * 1.02)], width: 1, color: Color.measure, record: false)
        }
        for hgt in heightMarks(l) {
            let y = fromTop ? l.height - hgt : hgt
            s.stroke([f.p(0, y), f.p(-l.width * 0.02, y)], width: 1, color: Color.measure, record: false)
        }
    }

    /// Heights up the wall from the chosen end (bottom or top): rail edges for grids, frame edges for picture frames.
    private func heightMarks(_ l: PanelLayout) -> [Double] {
        switch style {
        case .frames:
            return Array(Set(l.openings.filter { $0.column == 0 }.flatMap { o in [fromEnd(o.y, o.h, l), fromEnd(o.y, o.h, l) + o.h] }
                .map { ($0 * 64).rounded() / 64 })).sorted()
        case .grid:
            return Array(Set(l.parts.filter { $0.kind == .rail }.map { (fromEnd($0.y, $0.h, l) * 64).rounded() / 64 })).sorted()
        case .batten, .slats:
            return []
        }
    }

    /// Marks along the wall from the chosen side: frame/opening edges, batten or slat edges (or centres).
    private func installMarks(_ l: PanelLayout) -> [Double] {
        switch style {
        case .frames:
            return l.openings.filter { $0.row == 0 }.flatMap { o in [fromSide(o.x, o.w, l), fromSide(o.x, o.w, l) + o.w] }.sorted()
        case .grid:
            return l.parts.filter { $0.kind == .stile && $0.row == 0 }.map { fromSide($0.x, $0.w, l) }.sorted()
        case .batten, .slats:
            return l.parts.filter { $0.kind == .batten || $0.kind == .slat }.map { centreMarks ? fromSide($0.x, $0.w, l) + $0.w / 2 : fromSide($0.x, $0.w, l) }.sorted()
        }
    }

    private func selectedRow(_ l: PanelLayout, _ i: Int) -> some View {
        let text: String
        if i < l.parts.count {
            let p = l.parts[i]
            let name: String
            switch p.kind {
            case .frame: name = tx("Frame")
            case .rail: name = tx("Rail")
            case .stile: name = tx("Stile")
            case .batten: name = tx("Batten")
            case .slat: name = tx("Slat")
            }
            let size = p.kind == .frame ? store.length(p.w) + " × " + store.length(p.h)
                : store.length(p.kind == .rail ? p.w : p.h)
            text = (p.letter.isEmpty ? "" : p.letter + " · ") + name + ": " + size + " · "
                + tx("{0} from the {1}", store.length(fromSide(p.x, p.w, l)), fromRight ? tx("right") : tx("left"))
        } else {
            let o = l.openings[i - l.parts.count]
            var t = tx("Panel") + ": " + store.length(o.w) + " × " + store.length(o.h)
            if let inner = o.inner { t += " · " + tx("inside {0}", store.length(inner.w) + " × " + store.length(inner.h)) }
            t += " · " + tx("{0} from the {1}", store.length(fromSide(o.x, o.w, l)), fromRight ? tx("right") : tx("left"))
            t += ", " + tx("{0} from the {1}", store.length(fromEnd(o.y, o.h, l)), fromTop ? tx("top") : tx("bottom"))
            text = t
        }
        return Text(text).font(.footnote).foregroundStyle(Color.brand)
    }

    // MARK: Settings per style

    @ViewBuilder private var settings: some View {
        switch style {
        case .frames:
            Section {
                QuantityStepper(tx("Columns: {0}", "\(cols)"), value: $cols, in: 1...12)
                QuantityStepper(tx("Rows: {0}", "\(rows)"), value: $rows, in: 1...6)
                presetChips($presetRaw, rowsAvailable: rows >= 2)
                if preset == .custom {
                    ratioEditor(text: $colRatios, count: cols, name: tx("Column"))
                    ratioEditor(text: $rowRatios, count: rows, name: tx("Row"))
                }
                MeasureField(title: linkGaps ? tx("Space between frames") : tx("Space across"), key: "wp.hgap")
                if !linkGaps { MeasureField(title: tx("Space up and down"), key: "wp.vgap") }
                Toggle(tx("Same space across and up/down"), isOn: $linkGaps)
                if linkEdges {
                    MeasureField(title: tx("Space at the edges"), key: "wp.edge")
                } else {
                    MeasureField(title: tx("Left"), key: "wp.el")
                    MeasureField(title: tx("Right"), key: "wp.er")
                    MeasureField(title: tx("Top"), key: "wp.et")
                    MeasureField(title: tx("Bottom"), key: "wp.eb")
                }
                Toggle(tx("Same space on all four edges"), isOn: $linkEdges)
                MeasureField(title: tx("Moulding width"), key: "wp.mould", placeholder: tx("Optional"))
            } header: { Text(tx("Layout")) }
            Section {
                DisclosureGroup(isExpanded: $showAdvanced) {
                    Toggle(tx("Different number of frames per row"), isOn: $perRow)
                    if perRow {
                        ForEach(0..<rows, id: \.self) { r in
                            Stepper(tx("Row {0}: {1} frames", "\(r + 1)", "\(rowColumnCounts[r])"),
                                    onIncrement: { setRowCount(r, rowColumnCounts[r] + 1) },
                                    onDecrement: { setRowCount(r, rowColumnCounts[r] - 1) })
                        }
                    }
                } label: { Text(tx("Advanced")) }
            }
        case .grid:
            Section {
                QuantityStepper(tx("Columns: {0}", "\(gCols)"), value: $gCols, in: 1...12)
                QuantityStepper(tx("Rows: {0}", "\(gRows)"), value: $gRows, in: 1...6)
                presetChips($gPresetRaw, rowsAvailable: gRows >= 2)
                if gridPreset == .custom {
                    ratioEditor(text: $gColRatios, count: gCols, name: tx("Column"))
                    ratioEditor(text: $gRowRatios, count: gRows, name: tx("Row"))
                }
                MeasureField(title: sameTrim ? tx("Trim width") : tx("Stile width"), key: "wp.trim")
                if !sameTrim { MeasureField(title: tx("Rail width"), key: "wp.rail") }
            } header: { Text(tx("Layout")) }
            Section {
                DisclosureGroup(isExpanded: $showAdvanced) {
                    Toggle(tx("Same width for rails and stiles"), isOn: $sameTrim)
                    Picker(tx("Runs through"), selection: $continuousRaw) {
                        Text(tx("Rails")).tag(PanelCalc.Continuous.rails.rawValue)
                        Text(tx("Stiles")).tag(PanelCalc.Continuous.stiles.rawValue)
                    }
                    .pickerStyle(.segmented)
                    Toggle(tx("Trim along the top"), isOn: $eTop)
                    Toggle(tx("Trim along the bottom"), isOn: $eBottom)
                    Toggle(tx("Trim on the left"), isOn: $eLeft)
                    Toggle(tx("Trim on the right"), isOn: $eRight)
                } label: { Text(tx("Advanced")) }
            } footer: {
                Text(tx("Turn off an edge when the baseboard, crown or a corner does that job."))
            }
        case .batten:
            Section {
                MeasureField(title: tx("Batten width"), key: "wp.batten")
                Picker(tx("Spacing"), selection: $bBySpacing) {
                    Text(tx("By spacing")).tag(true)
                    Text(tx("By number of spaces")).tag(false)
                }
                .pickerStyle(.segmented)
                if bBySpacing {
                    MeasureField(title: tx("Target space"), key: "wp.space")
                } else {
                    QuantityStepper(tx("Spaces: {0}", "\(bSpaces)"), value: $bSpaces, in: 1...60)
                }
                Toggle(tx("Battens at both ends"), isOn: $sideBattens)
                Toggle(tx("Top rail"), isOn: $topRail)
                if topRail { MeasureField(title: tx("Top rail width"), key: "wp.trail") }
                Toggle(tx("Bottom rail"), isOn: $bottomRail)
                if bottomRail { MeasureField(title: tx("Bottom rail width"), key: "wp.brail") }
            } header: { Text(tx("Layout")) } footer: {
                Text(tx("Turn off the bottom rail when the baseboard is the bottom. The space shown is the real one that fits."))
            }
        case .slats:
            Section {
                MeasureField(title: tx("Slat width"), key: "wp.slat")
                Picker(tx("Spacing"), selection: $sByGap) {
                    Text(tx("By gap")).tag(true)
                    Text(tx("By number of slats")).tag(false)
                }
                .pickerStyle(.segmented)
                if sByGap { MeasureField(title: tx("Target gap"), key: "wp.sgap") } else {
                    QuantityStepper(tx("Slats: {0}", "\(sCount)"), value: $sCount, in: 1...300)
                }
                HStack(spacing: 8) {
                    ForEach(PanelCalc.SlatEdge.allCases, id: \.self) { e in
                        Button { slatEdgeRaw = e.rawValue } label: {
                            VStack(spacing: 4) {
                                SlatEdgeIcon(edge: e).frame(height: 22)
                                Text(e == .equal ? tx("Equal gaps") : (e == .half ? tx("Half gaps") : tx("Flush"))).font(.caption2)
                            }
                            .padding(6).frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 8).fill(slatEdgeRaw == e.rawValue ? Color.brand.opacity(0.18) : Color.white.opacity(0.04)))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(slatEdgeRaw == e.rawValue ? Color.brand : Color.clear, lineWidth: 1))
                            .foregroundStyle(slatEdgeRaw == e.rawValue ? Color.brand : Color.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: { Text(tx("Layout")) } footer: { Text(tx("Gap at the wall edges: same as between, half, or none.")) }
        }
    }

    private func setRowCount(_ r: Int, _ n: Int) {
        var c = rowColumnCounts
        c[r] = max(1, min(12, n))
        rowCounts = c.map(String.init).joined(separator: " ")
    }

    private func presetChips(_ binding: Binding<String>, rowsAvailable: Bool) -> some View {
        let list = PanelPreset.allCases.filter { rowsAvailable || ($0 != .upper && $0 != .lower) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(list) { p in
                    Button { binding.wrappedValue = p.rawValue } label: {
                        HStack(spacing: 5) {
                            PresetIcon(preset: p).frame(width: 22, height: 14)
                            Text(p.title).font(.subheadline)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Capsule().fill(binding.wrappedValue == p.rawValue ? Color.brand.opacity(0.2) : Color.white.opacity(0.06)))
                        .overlay(Capsule().stroke(binding.wrappedValue == p.rawValue ? Color.brand : Color.clear, lineWidth: 1))
                        .foregroundStyle(binding.wrappedValue == p.rawValue ? Color.brand : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// One stepper per column (or row): how many times wider than the narrowest it is.
    private func ratioEditor(text: Binding<String>, count: Int, name: String) -> some View {
        let r = Self.ratios(text.wrappedValue, count: count)
        return ForEach(0..<count, id: \.self) { i in
            Stepper(name + " \(i + 1): ×" + store.number(r[i], places: 1),
                    onIncrement: { var x = r; x[i] = min(9, x[i] + 0.5); text.wrappedValue = x.map { store.number($0, places: 1) }.joined(separator: " ") },
                    onDecrement: { var x = r; x[i] = max(0.5, x[i] - 0.5); text.wrappedValue = x.map { store.number($0, places: 1) }.joined(separator: " ") })
        }
    }

    // MARK: Results

    private func summary(_ l: PanelLayout) -> some View {
        Section {
            switch style {
            case .frames:
                let sizes = Array(Set(l.openings.map { store.length($0.w) + " × " + store.length($0.h) })).sorted()
                ForEach(sizes, id: \.self) { s in ResultRow(tx("Frame size (outside)"), s, highlight: true) }
                if let inner = l.openings.first?.inner, sizes.count == 1 {
                    ResultRow(tx("Inside opening"), store.length(inner.w) + " × " + store.length(inner.h))
                }
                ResultRow(tx("Frames"), "\(l.openings.count)")
            case .grid:
                let sizes = Array(Set(l.openings.map { store.length($0.w) + " × " + store.length($0.h) })).sorted()
                ForEach(sizes, id: \.self) { s in ResultRow(tx("Panel opening"), s, highlight: true) }
                ResultRow(tx("Panels"), "\(l.openings.count)")
            case .batten:
                ResultRow(tx("Space between battens"), store.length(l.clearSpacing ?? 0), highlight: true, measure: Quantity(value: l.clearSpacing ?? 0, dimension: 1))
                ResultRow(tx("Centre to centre"), store.length(l.centres ?? 0), measure: Quantity(value: l.centres ?? 0, dimension: 1))
                ResultRow(tx("Battens"), "\(l.parts.filter { $0.kind == .batten }.count)")
            case .slats:
                ResultRow(tx("Gap between slats"), store.length(l.clearSpacing ?? 0), highlight: true, measure: Quantity(value: l.clearSpacing ?? 0, dimension: 1))
                ResultRow(tx("Centre to centre"), store.length(l.centres ?? 0), measure: Quantity(value: l.centres ?? 0, dimension: 1))
                ResultRow(tx("Slats"), "\(l.parts.count)")
                if let first = l.parts.first, let last = l.parts.last {
                    ResultRow(tx("First and last slat"), store.length(first.x) + " · " + store.length(last.x))
                }
            }
            ResultRow(tx("Pieces to cut"), "\(l.pieces)")
            ResultRow(tx("Total material"), store.length(l.linear) + " (" + store.number(l.linear / 12, places: 1) + " ft)")
        } header: { Text(tx("Result")) } footer: {
            if style == .batten { Text(tx("Space is the clear gap between battens; centre to centre adds one batten width.")) }
        }
    }

    private func cutList(_ l: PanelLayout) -> some View {
        Section {
            DisclosureGroup(isExpanded: $showCuts) {
                ForEach(l.cuts, id: \.letter) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(c.letter).font(.headline).foregroundStyle(Color.brand).frame(width: 22, alignment: .leading)
                            Text(tx(c.name))
                            Spacer()
                            Text("\(c.count) × " + store.length(c.length)).monospacedDigit()
                        }
                        Text(tx(c.joint)).font(.caption).foregroundStyle(.secondary).padding(.leading, 22)
                    }
                }
            } label: {
                HStack { Text(tx("Cut list")); Spacer(); Text(tx("{0} pieces", "\(l.pieces)")).foregroundStyle(.secondary) }
            }
        }
    }

    private func installation(_ l: PanelLayout) -> some View {
        Section {
            DisclosureGroup(isExpanded: $showInstall) {
                Picker(tx("Measure from"), selection: $fromRight) {
                    Text(tx("Left")).tag(false)
                    Text(tx("Right")).tag(true)
                }
                .pickerStyle(.segmented)
                Picker(tx("Heights from"), selection: $fromTop) {
                    Text(tx("Bottom")).tag(false)
                    Text(tx("Top")).tag(true)
                }
                .pickerStyle(.segmented)
                if style == .batten || style == .slats {
                    Picker(tx("Mark"), selection: $centreMarks) {
                        Text(tx("Edges")).tag(false)
                        Text(tx("Centres")).tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                ForEach(installRows(l), id: \.0) { row in
                    HStack {
                        Text(row.0).foregroundStyle(.secondary)
                        Spacer()
                        Text(row.1).monospacedDigit()
                    }
                }
            } label: { Text(tx("Installation marks")) }
            WorkListButton(list: installList(l))
        } footer: {
            if showInstall { Text(tx("Each board: the edge nearest where you measure from → its far edge. Every mark is measured from the same edge, from the exact layout (no adding up rounded sizes).")) }
        }
    }

    /// Installation marks full screen, with check-offs.
    private func installList(_ l: PanelLayout) -> WorkList {
        let rows = installRows(l)
        let items = rows.enumerated().map { k, row in WorkItem(id: "m\(k)", number: "\(k + 1)", value: row.1, caption: row.0) }
        let side = fromRight ? tx("right") : tx("left"), end = fromTop ? tx("top") : tx("bottom")
        let reference = tx("From the {0} edge and the {1}", side, end)
        let text = ([tx("Installation marks"), reference] + rows.map { $0.0 + "\t" + $0.1 }).joined(separator: "\n")
        return WorkList(title: tx("Installation marks"), reference: reference, items: items, text: text,
                        storageKey: WorkList.key("panels", rows.map { $0.0 + $0.1 }))
    }

    private func installRows(_ l: PanelLayout) -> [(String, String)] {
        let side = fromRight ? tx("right") : tx("left"), end = fromTop ? tx("top") : tx("bottom")
        var out: [(String, String)] = []
        switch style {
        case .frames:
            var rowsSeen = Set<Int>()
            for o in l.openings.sorted(by: { ($0.row, $0.column) < ($1.row, $1.column) }) {
                if !rowsSeen.contains(o.row) {
                    rowsSeen.insert(o.row)
                    out.append((tx("Row {0}: bottom edge, from the {1}", "\(o.row + 1)", end), store.length(fromEnd(o.y, o.h, l)) + " → " + store.length(fromEnd(o.y, o.h, l) + o.h)))
                }
                let a = fromSide(o.x, o.w, l)
                out.append(("  " + tx("Frame {0}, from the {1}", "\(o.row + 1)-\(o.column + 1)", side), store.length(a) + " → " + store.length(a + o.w)))
            }
        case .grid:
            for (i, p) in l.parts.filter({ $0.kind == .stile && ($0.row == 0 || $0.h == l.height) }).sorted(by: { fromSide($0.x, $0.w, l) < fromSide($1.x, $1.w, l) }).enumerated() {
                let a = fromSide(p.x, p.w, l)
                out.append((tx("Stile {0}, from the {1}", "\(i + 1)", side), store.length(a) + " → " + store.length(a + p.w)))
            }
            for (i, p) in l.parts.filter({ $0.kind == .rail && ($0.column == 0 || $0.w == l.width) }).sorted(by: { fromEnd($0.y, $0.h, l) < fromEnd($1.y, $1.h, l) }).enumerated() {
                let a = fromEnd(p.y, p.h, l)
                out.append((tx("Rail {0}, from the {1}", "\(i + 1)", end), store.length(a) + " → " + store.length(a + p.h)))
            }
        case .batten, .slats:
            let name = style == .batten ? tx("Batten") : tx("Slat")
            let w = l.parts.first { $0.kind == .batten || $0.kind == .slat }?.w ?? 0
            for (i, m) in installMarks(l).enumerated() {
                out.append((name + " \(i + 1)", centreMarks ? tx("centre {0}", store.length(m)) : store.length(m) + " → " + store.length(m + w)))
            }
            for p in l.parts where p.kind == .rail {
                out.append((p.y > 0 ? tx("Top rail, from the {0}", end) : tx("Bottom rail, from the {0}", end), store.length(fromEnd(p.y, p.h, l))))
            }
        }
        return out
    }

    private func materials(_ l: PanelLayout) -> some View {
        let waste = v("wp.waste") ?? 10
        let stockLen = stockFeet > 0 ? stockFeet * 12 : (v("wp.stockLen") ?? 96)
        let plan = PanelCalc.stock(cuts: l.cuts, stockLength: stockLen, kerf: v("wp.kerf") ?? 0.125, wastePercent: waste)
        return Section {
            ResultRow(tx("Exact material"), store.number(l.linear / 12, places: 2) + " ft")
            MeasureField(title: tx("Extra for waste"), key: "wp.waste", kind: .number, suffix: "%", placeholder: "10%")
            ResultRow(tx("With waste"), store.number(l.linear / 12 * (1 + waste / 100), places: 2) + " ft", highlight: true)
            Picker(tx("Stock length"), selection: $stockFeet) {
                ForEach([8.0, 10, 12, 14, 16], id: \.self) { Text("\(Int($0)) ft").tag($0) }
                Text(tx("Custom")).tag(0.0)
            }
            if stockFeet == 0 { MeasureField(title: tx("Stock length"), key: "wp.stockLen") }
            MeasureField(title: tx("Saw blade (kerf)"), key: "wp.kerf")
            if let plan {
                if !plan.tooLong.isEmpty {
                    Label(tx("{0} pieces are longer than the stock. Pick longer stock or plan a joint.", "\(plan.tooLong.count)"),
                          systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                }
                ResultRow(tx("Boards to buy"), "\(plan.count)", highlight: true)
                DisclosureGroup(isExpanded: $showPlan) {
                    ForEach(Array(plan.boards.enumerated()), id: \.offset) { i, b in
                        HStack(alignment: .top) {
                            Text("\(i + 1).").foregroundStyle(.secondary)
                            Text(b.isEmpty ? tx("Extra for waste") : b.map { store.length($0) }.joined(separator: " + "))
                                .font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                } label: { Text(tx("How to cut the boards")) }
            }
        } header: { Text(tx("Materials")) } footer: {
            Text(tx("Boards counted from the real cut lengths with the saw blade between cuts, plus waste."))
        }
    }

    private func shareText(_ l: PanelLayout) -> String {
        var s = [style.title + " — " + store.length(l.width) + " × " + store.length(l.height), ""]
        if let g = l.clearSpacing { s.append(tx("Space") + ": " + store.length(g) + " · " + tx("Centre to centre") + ": " + store.length(l.centres ?? 0)) }
        let sizes = Array(Set(l.openings.map { store.length($0.w) + " × " + store.length($0.h) })).sorted()
        if style == .frames || style == .grid { for x in sizes { s.append(tx("Panel") + ": " + x) } }
        s.append("")
        s.append(tx("Cut list"))
        for c in l.cuts { s.append(c.letter + "  " + tx(c.name) + ": \(c.count) × " + store.length(c.length) + " (" + tx(c.joint) + ")") }
        s.append(tx("Total material") + ": " + store.number(l.linear / 12, places: 2) + " ft")
        s.append("")
        s.append(tx("Installation marks"))
        for r in installRows(l) { s.append(r.0.trimmingCharacters(in: .whitespaces) + ": " + r.1) }
        return s.joined(separator: "\n")
    }
}

// MARK: Little pictures

struct PanelStyleIcon: View {
    let style: PanelStyle
    var body: some View {
        Canvas { c, size in
            let w = size.width, h = size.height
            let wall = CGRect(x: w * 0.12, y: h * 0.1, width: w * 0.76, height: h * 0.8)
            c.stroke(Path(wall), with: .color(.secondary.opacity(0.5)), lineWidth: 0.8)
            var p = Path()
            switch style {
            case .frames:
                for i in 0..<3 {
                    p.addRect(CGRect(x: wall.minX + 3 + Double(i) * (wall.width - 6) / 3 + 1.5, y: wall.minY + 3,
                                     width: (wall.width - 6) / 3 - 3, height: wall.height - 6))
                }
                c.stroke(p, with: .foreground, lineWidth: 1.2)
            case .grid:
                for i in 0...3 { p.addRect(CGRect(x: wall.minX + Double(i) * (wall.width - 2) / 3, y: wall.minY, width: 2, height: wall.height)) }
                for j in 0...2 { p.addRect(CGRect(x: wall.minX, y: wall.minY + Double(j) * (wall.height - 2) / 2, width: wall.width, height: 2)) }
                c.fill(p, with: .foreground)
            case .batten:
                for i in 0...5 { p.addRect(CGRect(x: wall.minX + Double(i) * (wall.width - 2) / 5, y: wall.minY, width: 2, height: wall.height)) }
                p.addRect(CGRect(x: wall.minX, y: wall.minY, width: wall.width, height: 2.5))
                p.addRect(CGRect(x: wall.minX, y: wall.maxY - 3, width: wall.width, height: 3))
                c.fill(p, with: .foreground)
            case .slats:
                for i in 0..<9 { p.addRect(CGRect(x: wall.minX + 1.5 + Double(i) * (wall.width - 3) / 9, y: wall.minY, width: (wall.width - 3) / 9 * 0.55, height: wall.height)) }
                c.fill(p, with: .foreground)
            }
        }
    }
}

struct PresetIcon: View {
    let preset: PanelPreset
    var body: some View {
        Canvas { c, size in
            let w = size.width, h = size.height
            var p = Path()
            switch preset {
            case .equal: for i in 0..<3 { p.addRect(CGRect(x: Double(i) * w / 3 + 1, y: 1, width: w / 3 - 2, height: h - 2)) }
            case .centre:
                p.addRect(CGRect(x: 1, y: 1, width: w * 0.22, height: h - 2))
                p.addRect(CGRect(x: w * 0.27, y: 1, width: w * 0.46, height: h - 2))
                p.addRect(CGRect(x: w * 0.77, y: 1, width: w * 0.22, height: h - 2))
            case .upper:
                p.addRect(CGRect(x: 1, y: 1, width: w - 2, height: h * 0.62))
                p.addRect(CGRect(x: 1, y: h * 0.7, width: w - 2, height: h * 0.28))
            case .lower:
                p.addRect(CGRect(x: 1, y: 1, width: w - 2, height: h * 0.28))
                p.addRect(CGRect(x: 1, y: h * 0.36, width: w - 2, height: h * 0.62))
            case .custom:
                p.addRect(CGRect(x: 1, y: 1, width: w * 0.35, height: h - 2))
                p.addRect(CGRect(x: w * 0.4, y: 1, width: w * 0.58, height: h * 0.45))
                p.addRect(CGRect(x: w * 0.4, y: h * 0.53, width: w * 0.58, height: h * 0.45))
            }
            c.stroke(p, with: .foreground, lineWidth: 1)
        }
    }
}

struct SlatEdgeIcon: View {
    let edge: PanelCalc.SlatEdge
    var body: some View {
        Canvas { c, size in
            let w = size.width, h = size.height
            var wall = Path()
            wall.move(to: CGPoint(x: 1, y: 0)); wall.addLine(to: CGPoint(x: 1, y: h))
            wall.move(to: CGPoint(x: w - 1, y: 0)); wall.addLine(to: CGPoint(x: w - 1, y: h))
            c.stroke(wall, with: .color(.secondary), lineWidth: 1)
            let n = 4, slat = w * 0.12
            let free = w - 2 - Double(n) * slat
            let gap: Double, first: Double
            switch edge {
            case .equal: gap = free / Double(n + 1); first = 1 + gap
            case .half: gap = free / Double(n); first = 1 + gap / 2
            case .flush: gap = free / Double(n - 1); first = 1
            }
            var p = Path()
            for i in 0..<n { p.addRect(CGRect(x: first + Double(i) * (slat + gap), y: 2, width: slat, height: h - 4)) }
            c.fill(p, with: .foreground)
        }
    }
}
