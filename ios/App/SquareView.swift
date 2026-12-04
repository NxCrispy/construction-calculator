import SwiftUI
import UIKit

// Diagonal / square: find the missing side, check a corner, compare a layout's diagonals.
// Each mode keeps its own measurements; every number and drawing comes from SquareCalc.

struct DiagonalTool: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("diag.mode") private var mode = 0                 // 0 diagonal, 1 corner, 2 layout
    @AppStorage("diag.solve") private var solveRaw = SquareCalc.Side.diagonal.rawValue
    @AppStorage("diag.tol") private var tolerance = 0.125          // inches; -1 = custom
    @AppStorage("diag.tolMetric") private var toleranceMetric = 2.0 // mm; -1 = custom
    @State private var showDetails = false
    @State private var sent = false

    private var solve: SquareCalc.Side { SquareCalc.Side(rawValue: solveRaw) ?? .diagonal }
    private func v(_ key: String) -> Double? { store.toolValues[key]?.value }
    private static let sideKey: [SquareCalc.Side: String] = [.run: "diag.a", .rise: "diag.b", .diagonal: "diag.c"]

    private var tol: Double {
        if store.isMetric {
            return toleranceMetric < 0 ? (v("diag.tolc") ?? 0) : toleranceMetric / 25.4
        }
        return tolerance < 0 ? (v("diag.tolc") ?? 0) : tolerance
    }

    private var fields: [ToolField] {
        var f: [ToolField]
        switch mode {
        case 1: f = [ToolField(key: "diag.sa", title: tx("Side A")), ToolField(key: "diag.sb", title: tx("Side B")),
                     ToolField(key: "diag.measured", title: tx("Measured diagonal"))]
        case 2: f = [ToolField(key: "diag.len", title: tx("Length")), ToolField(key: "diag.wid", title: tx("Width")),
                     ToolField(key: "diag.d1", title: "D1"), ToolField(key: "diag.d2", title: "D2")]
        default:
            f = [ToolField(key: "diag.a", title: tx("Run")), ToolField(key: "diag.b", title: tx("Rise")),
                 ToolField(key: "diag.c", title: tx("Diagonal"))].filter { $0.key != Self.sideKey[solve] }
        }
        if mode != 0, (store.isMetric ? toleranceMetric : tolerance) < 0 { f.append(ToolField(key: "diag.tolc", title: tx("Tolerance"))) }
        return f
    }

    /// A tiny non-zero difference never shows as 0: it reads "less than 1/16 in".
    private func diff(_ x: Double) -> String {
        let s = store.length(abs(x))
        if abs(x) > 1e-9, s == store.length(0) {
            let step = store.isMetric ? 1 / 25.4 : 1 / Double(store.precision)
            return tx("less than {0}", store.length(step))
        }
        return s
    }

    var body: some View {
        Form {
            if mode == 0, let value = solved.0 {
                Section {
                    AnswerCard(items: [AnswerItem(label: solve == .diagonal ? tx("Diagonal") : (solve == .run ? tx("Run") : tx("Rise")),
                                                  value: store.length(value), big: true)])
                }
            }
            Section {
                SystemPicker()
                Picker(tx("Mode"), selection: $mode) {
                    Text(tx("Diagonal")).tag(0)
                    Text(tx("Check corner")).tag(1)
                    Text(tx("Square layout")).tag(2)
                }
                .pickerStyle(.segmented)
                switch mode {
                case 1: cornerDiagram.listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                case 2: layoutDiagram.listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                default: triangleDiagram.listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
                if mode != 2 { presets }
            }
            switch mode {
            case 1: cornerSection
            case 2: layoutSection
            default: diagonalSection
            }
            if mode != 0 { toleranceSection }
        }
        .navigationTitle(tx("Diagonal / square"))
        .charcoalBackground()
        .toolKeypad(fields)
        .onChange(of: mode) { store.endEdit(); showDetails = false }
        .onDisappear { store.toolEdit = nil }
    }

    // MARK: Presets

    private var presets: some View {
        let m = 1 / 25.4
        let list: [(String, Double, Double)] = store.isMetric
            ? [("300 · 400 · 500 mm", 300 * m, 400 * m), ("600 · 800 · 1000 mm", 600 * m, 800 * m), ("900 · 1200 · 1500 mm", 900 * m, 1200 * m)]
            : [("3 · 4 · 5 ft", 36, 48), ("6 · 8 · 10 ft", 72, 96), ("9 · 12 · 15 ft", 108, 144)]
        return HStack(spacing: 6) {
            ForEach(list, id: \.0) { p in
                Button {
                    store.endEdit()
                    if mode == 1 {
                        store.toolValues["diag.sa"] = Quantity(value: p.1, dimension: 1)
                        store.toolValues["diag.sb"] = Quantity(value: p.2, dimension: 1)
                        store.toolValues["diag.measured"] = nil      // an old measurement would no longer match
                    } else {
                        solveRaw = SquareCalc.Side.diagonal.rawValue
                        store.toolValues["diag.a"] = Quantity(value: p.1, dimension: 1)
                        store.toolValues["diag.b"] = Quantity(value: p.2, dimension: 1)
                    }
                } label: {
                    Text(p.0).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.brand.opacity(0.16)))
                        .foregroundStyle(Color.brand)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Diagonal

    private var solved: (Double?, SquareIssue?) {
        SquareCalc.rightTriangle(run: solve == .run ? nil : v("diag.a"), rise: solve == .rise ? nil : v("diag.b"),
                                 diagonal: solve == .diagonal ? nil : v("diag.c"), solve: solve)
    }

    private func side(_ s: SquareCalc.Side) -> Double? {
        s == solve ? solved.0 : v(Self.sideKey[s]!)
    }

    private var triangleDiagram: some View {
        let run = side(.run) ?? 144, rise = side(.rise) ?? 108
        let aspect = 1.5
        let sc = min(aspect * 0.7 / run, 0.66 / rise)
        let ox = (aspect - run * sc) / 2 - 0.03, oy = 0.5 + rise * sc / 2
        func p(_ x: Double, _ y: Double) -> Sketch.P { ((ox + x * sc) / aspect, oy - y * sc) }
        func label(_ s: SquareCalc.Side, _ title: String, _ at: Sketch.P) -> DiagramLabel {
            if s == solve {
                return store.resultLabel(s.rawValue, title, at.0, at.1, solved.0.map { store.length($0) })
            }
            return store.inputLabel(Self.sideKey[s]!, title, at.0, at.1)
        }
        let len = hypot(run, rise)
        let nx = -rise / len, ny = run / len
        let labels = [label(.run, tx("Run"), p(run / 2, -0.09 / sc)),
                      label(.rise, tx("Rise"), p(run + 0.1 / sc, rise / 2)),
                      label(.diagonal, tx("Diagonal"), p(run / 2 + nx * 0.07 / sc, rise / 2 + ny * 0.07 / sc))]
        return ToolDiagram(aspect: aspect, labels: labels) { s in
            let tri = [p(0, 0), p(run, 0), p(run, rise)]
            s.fill(tri)
            s.stroke([p(0, 0), p(run, 0)], width: solve == .run ? 2.6 : 2)
            s.stroke([p(run, 0), p(run, rise)], width: solve == .rise ? 2.6 : 2)
            s.stroke([p(0, 0), p(run, rise)], width: solve == .diagonal ? 2.6 : 2)
            s.rightAngle(at: p(run, 0), towardX: -1, towardY: -1, size: 0.035)
            s.ext(p(0, -0.02 / sc), p(0, -0.11 / sc)); s.ext(p(run, -0.02 / sc), p(run, -0.11 / sc))
            s.dimension(p(0, -0.09 / sc), p(run, -0.09 / sc))
            s.ext(p(run + 0.02 / sc, 0), p(run + 0.12 / sc, 0)); s.ext(p(run + 0.02 / sc, rise), p(run + 0.12 / sc, rise))
            s.dimension(p(run + 0.1 / sc, 0), p(run + 0.1 / sc, rise))
        }
    }

    private var diagonalSection: some View {
        let (value, issue) = solved
        return Group {
            Section {
                ForEach(SquareCalc.Side.allCases, id: \.self) { s in
                    let title = s == .run ? tx("Run") : (s == .rise ? tx("Rise") : tx("Diagonal"))
                    if s == solve {
                        HStack {
                            Text(title).foregroundStyle(.secondary)
                            Text(tx("calculated")).font(.caption).padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Color.brand.opacity(0.18))).foregroundStyle(Color.brand)
                            Spacer()
                            Text(value.map { store.length($0) } ?? "—").font(.body.weight(.semibold)).foregroundStyle(Color.brand)
                        }
                        .listRowBackground(Color.brand.opacity(0.08))
                    } else {
                        MeasureField(title: title, key: Self.sideKey[s]!)
                            .swipeActions(edge: .leading) {
                                Button(tx("Calculate this")) { setSolve(s) }.tint(.brand)
                            }
                    }
                }
                Picker(tx("Calculate"), selection: Binding(get: { solveRaw }, set: { setSolve(SquareCalc.Side(rawValue: $0) ?? .diagonal) })) {
                    Text(tx("Run")).tag(SquareCalc.Side.run.rawValue)
                    Text(tx("Rise")).tag(SquareCalc.Side.rise.rawValue)
                    Text(tx("Diagonal")).tag(SquareCalc.Side.diagonal.rawValue)
                }
                .pickerStyle(.segmented)
                if let issue { Label(tx(issue.rawValue), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red) }
            }
            if let value {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(solve == .diagonal ? tx("Diagonal") : (solve == .run ? tx("Run") : tx("Rise"))).font(.caption).foregroundStyle(.secondary)
                        Text(store.length(value)).font(.largeTitle.weight(.semibold).monospacedDigit()).foregroundStyle(Color.brand)
                    }
                    .contextMenu { Button(tx("Copy"), systemImage: "doc.on.doc") { UIPasteboard.general.string = store.length(value) } }
                    HStack(spacing: 14) {
                        Button(tx("Copy"), systemImage: "doc.on.doc") { UIPasteboard.general.string = store.length(value) }
                        Button(tx("Swap"), systemImage: "arrow.left.arrow.right") { swap() }
                        Button(sent ? tx("Sent") : tx("To calculator"), systemImage: sent ? "checkmark" : "plus.forwardslash.minus") {
                            let q = Quantity(value: value, dimension: 1)
                            store.useAnswer(HistoryItem(tokens: [.answer(q)], result: q))
                            sent = true
                        }
                    }
                    .font(.subheadline).buttonStyle(.borderless)
                    Button(tx("Check this corner"), systemImage: "arrow.turn.down.right") {
                        if let a = side(.run), let b = side(.rise) {
                            store.toolValues["diag.sa"] = Quantity(value: a, dimension: 1)
                            store.toolValues["diag.sb"] = Quantity(value: b, dimension: 1)
                            store.toolValues["diag.measured"] = nil
                            mode = 1
                        }
                    }
                    .font(.subheadline)
                } footer: {
                    Button(tx("Reset"), role: .destructive) {
                        store.endEdit()
                        for k in ["diag.a", "diag.b", "diag.c"] { store.toolValues[k] = nil }
                        solveRaw = SquareCalc.Side.diagonal.rawValue
                    }
                    .font(.footnote)
                }
                .onChange(of: value) { sent = false }
            }
        }
    }

    /// Changing what's calculated keeps the measurements that still apply: the old answer becomes a typed value.
    private func setSolve(_ s: SquareCalc.Side) {
        guard s != solve else { return }
        store.endEdit()
        if let old = solved.0 { store.toolValues[Self.sideKey[solve]!] = Quantity(value: old, dimension: 1) }
        store.toolValues[Self.sideKey[s]!] = nil
        solveRaw = s.rawValue
    }

    private func swap() {
        store.endEdit()
        let a = store.toolValues["diag.a"], b = store.toolValues["diag.b"]
        store.toolValues["diag.a"] = b
        store.toolValues["diag.b"] = a
        if solve == .run { solveRaw = SquareCalc.Side.rise.rawValue } else if solve == .rise { solveRaw = SquareCalc.Side.run.rawValue }
    }

    // MARK: Check corner

    private var cornerResult: (SquareCalc.Corner?, SquareIssue?) {
        SquareCalc.corner(sideA: v("diag.sa"), sideB: v("diag.sb"), measured: v("diag.measured"))
    }

    private var cornerDiagram: some View {
        let a = v("diag.sa") ?? 36, b = v("diag.sb") ?? 48
        let c = cornerResult.0
        // Out-of-square corners are drawn with the angle enlarged so the direction shows.
        let realErr = c?.angleError ?? 0
        let shownErr = realErr == 0 ? 0 : (realErr > 0 ? 1 : -1) * min(12, max(4, abs(realErr) * 8))
        let exaggerated = abs(realErr) > 1e-6 && abs(shownErr) > abs(realErr) + 0.01
        let aspect = 1.5
        let sc = min(aspect * 0.66 / b, 0.66 / a)
        let ox = (aspect - b * sc) / 2 + 0.04, oy = 0.5 + a * sc / 2
        func p(_ x: Double, _ y: Double) -> Sketch.P { ((ox + x * sc) / aspect, oy - y * sc) }
        let rad = (90 + shownErr) * .pi / 180
        let tipA = (a * cos(rad), a * sin(rad))
        var labels = [store.inputLabel("diag.sa", tx("Side A"), p(-0.1 / sc, a / 2).0, p(0, a / 2).1),
                      store.inputLabel("diag.sb", tx("Side B"), p(b / 2, 0).0, p(0, -0.09 / sc).1)]
        let mid = p(b / 2 + 0.05 / sc, a / 2 + 0.05 / sc)
        labels.append(store.resultLabel("target", tx("Target"), mid.0, mid.1, c.map { store.length($0.target) }))
        if c?.measured != nil {
            let m2 = p(b / 2 - 0.02 / sc, a / 2 - 0.08 / sc)
            labels.append(store.inputLabel("diag.measured", tx("Measured"), m2.0, m2.1))
        }
        return ToolDiagram(aspect: aspect, labels: labels) { s in
            // Ideal 90° geometry dashed, the measured corner solid.
            if shownErr != 0 {
                s.stroke([p(0, a), p(0, 0)], width: 1.2, color: Color.white.opacity(0.45), dashed: true)
                s.stroke([p(0, a), p(b, 0)], width: 1, color: Color.white.opacity(0.45), dashed: true)
            }
            s.stroke([p(tipA.0, tipA.1), p(0, 0), p(b, 0)], width: 5, color: Color.gray.opacity(0.8))
            s.stroke([p(tipA.0, tipA.1), p(b, 0)], width: 2, dashed: c?.measured == nil)
            for pt in [p(tipA.0, tipA.1), p(b, 0)] {
                s.fill([(pt.0 - 0.006, pt.1 - 0.009), (pt.0 + 0.006, pt.1 - 0.009), (pt.0 + 0.006, pt.1 + 0.009), (pt.0 - 0.006, pt.1 + 0.009)], color: Color.brand)
            }
            if shownErr == 0 { s.rightAngle(at: p(0, 0), towardX: 1, towardY: -1, size: 0.035) }
            s.ext(p(-0.02 / sc, 0), p(-0.12 / sc, 0)); s.ext(p(-0.02 / sc, a), p(-0.12 / sc, a))
            s.dimension(p(-0.1 / sc, 0), p(-0.1 / sc, a))
            s.ext(p(0, -0.02 / sc), p(0, -0.11 / sc)); s.ext(p(b, -0.02 / sc), p(b, -0.11 / sc))
            s.dimension(p(0, -0.09 / sc), p(b, -0.09 / sc))
            if shownErr != 0 {
                // Arrow: which way side A must go (open when the diagonal is short, close when long).
                let from = p(tipA.0, tipA.1 + 0.04 / sc), to = p(tipA.0 + (shownErr > 0 ? 1 : -1) * 0.1 / sc, tipA.1 + 0.04 / sc)
                s.stroke([from, to], width: 1.6, color: .green, record: false)
                s.arrowHead(at: to, from: from, color: .green)
            }
        }
        .overlay(alignment: .topTrailing) {
            if exaggerated { Text(tx("Angle drawn larger to be seen")).font(.caption2).foregroundStyle(.secondary).padding(8) }
        }
    }

    private var cornerSection: some View {
        let (c, issue) = cornerResult
        return Group {
            Section {
                MeasureField(title: tx("Side A"), key: "diag.sa")
                MeasureField(title: tx("Side B"), key: "diag.sb")
                if let c { HStack { Text(tx("Target diagonal")).foregroundStyle(.secondary); Spacer(); Text(store.length(c.target)).foregroundStyle(Color.brand) } }
                MeasureField(title: tx("Measured diagonal"), key: "diag.measured", placeholder: tx("Optional"))
                if let issue { Label(tx(issue.rawValue), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red) }
            }
            if let c, let e = c.error {
                Section {
                    let ok = SquareCalc.within(e, tolerance: tol)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ok ? tx("Within tolerance") : (e > 0 ? tx("{0} too long", diff(e)) : tx("{0} too short", diff(e))))
                            .font(.title.weight(.semibold)).foregroundStyle(ok ? Color.green : Color.brand)
                        if !ok {
                            Text(e > 0 ? tx("Close the corner slightly, then remeasure.") : tx("Open the corner slightly, then remeasure."))
                                .font(.subheadline)
                        }
                        Text(tx("Difference: {0} · Tolerance: {1}", abs(e) < 1e-9 ? store.length(0) : diff(e), tol > 0 ? store.length(tol) : tx("exact")))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    DisclosureGroup(isExpanded: $showDetails) {
                        if let ang = c.angle {
                            ResultRow(tx("Corner angle"), store.number(ang, places: 2) + "°")
                            ResultRow(tx("From square"), store.number(abs(ang - 90), places: 2) + "°")
                        }
                        ResultRow(tx("Exact difference"), (e < 0 ? "−" : "") + store.number(abs(e), places: 4) + " in · " + store.number(abs(e) * 25.4, places: 2) + " mm")
                        ResultRow(tx("Target, exact"), store.number(c.target, places: 4) + " in · " + store.number(c.target * 25.4, places: 1) + " mm")
                    } label: { Text(tx("Details")) }
                } footer: { Text(tx("Keep both sides the same and move the corner; the diagonal error is not how far to move the wall.")) }
            }
        }
    }

    // MARK: Square layout

    private var layoutResult: (SquareCalc.Layout?, SquareIssue?) {
        SquareCalc.layout(length: v("diag.len"), width: v("diag.wid"), d1: v("diag.d1"), d2: v("diag.d2"))
    }

    private var layoutDiagram: some View {
        let l = v("diag.len") ?? 192, w = v("diag.wid") ?? 144
        let aspect = 1.5
        let sc = min(aspect * 0.66 / l, 0.62 / w)
        let ox = (aspect - l * sc) / 2 - 0.02, oy = 0.53 + w * sc / 2
        func p(_ x: Double, _ y: Double) -> Sketch.P { ((ox + x * sc) / aspect, oy - y * sc) }
        let t = layoutResult.0?.target
        let labels = [store.inputLabel("diag.len", tx("Length"), p(l / 2, 0).0, p(0, w + 0.08 / sc).1),
                      store.inputLabel("diag.wid", tx("Width"), p(l + 0.11 / sc, 0).0, p(0, w / 2).1),
                      store.inputLabel("diag.d1", "D1", p(l * 0.24, w * 0.76).0, p(l * 0.24, w * 0.76).1),
                      store.inputLabel("diag.d2", "D2", p(l * 0.24, w * 0.24).0, p(l * 0.24, w * 0.24).1),
                      store.resultLabel("target", tx("Target"), p(l / 2, 0).0, p(0, -0.07 / sc).1, t.map { store.length($0) })]
        return ToolDiagram(aspect: aspect, labels: labels) { s in
            s.stroke([p(0, 0), p(l, 0), p(l, w), p(0, w)], closed: true, width: 1.2, color: Color.white.opacity(0.55))
            s.stroke([p(0, w), p(l, 0)], width: 2.4)                                   // D1 solid
            s.stroke([p(0, 0), p(l, w)], width: 2, color: Color(red: 0.93, green: 0.86, blue: 0.72), dashed: true)   // D2 dashed
            s.ext(p(0, w + 0.02 / sc), p(0, w + 0.11 / sc)); s.ext(p(l, w + 0.02 / sc), p(l, w + 0.11 / sc))
            s.dimension(p(0, w + 0.08 / sc), p(l, w + 0.08 / sc))
            s.ext(p(l + 0.02 / sc, 0), p(l + 0.13 / sc, 0)); s.ext(p(l + 0.02 / sc, w), p(l + 0.13 / sc, w))
            s.dimension(p(l + 0.11 / sc, 0), p(l + 0.11 / sc, w))
        }
    }

    private var layoutSection: some View {
        let (r, issue) = layoutResult
        return Group {
            Section {
                MeasureField(title: tx("Length"), key: "diag.len", placeholder: tx("Optional"))
                MeasureField(title: tx("Width"), key: "diag.wid", placeholder: tx("Optional"))
                if let t = r?.target { HStack { Text(tx("Target diagonal")).foregroundStyle(.secondary); Spacer(); Text(store.length(t)).foregroundStyle(Color.brand) } }
                MeasureField(title: tx("Diagonal 1 (solid)"), key: "diag.d1", placeholder: tx("Optional"))
                MeasureField(title: tx("Diagonal 2 (dashed)"), key: "diag.d2", placeholder: tx("Optional"))
                if let issue { Label(tx(issue.rawValue), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red) }
            }
            if let r, r.difference != nil || r.d1Error != nil || r.d2Error != nil { layoutVerdict(r) }
        }
    }

    private func layoutVerdict(_ r: SquareCalc.Layout) -> some View {
        Section {
            if let d = r.difference, let longer = r.longer {
                let ok = SquareCalc.within(d, tolerance: tol)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tx("Diagonal difference")).font(.caption).foregroundStyle(.secondary)
                    Text(ok ? tx("Diagonals match") : diff(d)).font(.title.weight(.semibold)).foregroundStyle(ok ? Color.green : Color.brand)
                    if !ok { Text(longer == 1 ? tx("D1 is longer. Shorten D1, then remeasure both.") : tx("D2 is longer. Shorten D2, then remeasure both.")).font(.subheadline) }
                    Text(tx("Difference: {0} · Tolerance: {1}", d < 1e-9 ? store.length(0) : diff(d), tol > 0 ? store.length(tol) : tx("exact")))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            if let e1 = r.d1Error { errorRow("D1", e1) }
            if let e2 = r.d2Error { errorRow("D2", e2) }
            if let d = r.difference, SquareCalc.within(d, tolerance: tol), let e1 = r.d1Error, !SquareCalc.within(e1, tolerance: tol) {
                Label(tx("The diagonals match each other but not the target. Recheck the side lengths."), systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(.orange)
            }
        } footer: {
            Text(r.target == nil ? tx("Matching diagonals alone don't prove the layout is square: check the side lengths too.")
                 : tx("Recheck the side lengths after adjusting."))
        }
    }

    private func errorRow(_ name: String, _ e: Double) -> some View {
        let ok = SquareCalc.within(e, tolerance: tol)
        return HStack {
            Text(name).font(.headline)
            Spacer()
            Text(ok ? tx("on target") : (e > 0 ? tx("{0} too long", diff(e)) : tx("{0} too short", diff(e))))
                .foregroundStyle(ok ? Color.green : Color.brand)
        }
    }

    // MARK: Tolerance

    private var toleranceSection: some View {
        Section {
            if store.isMetric {
                Picker(tx("Tolerance"), selection: $toleranceMetric) {
                    Text(tx("Exact")).tag(0.0)
                    ForEach([1.0, 2, 3, 5], id: \.self) { Text("\(Int($0)) mm").tag($0) }
                    Text(tx("Custom")).tag(-1.0)
                }
                if toleranceMetric < 0 { MeasureField(title: tx("Tolerance"), key: "diag.tolc") }
            } else {
                Picker(tx("Tolerance"), selection: $tolerance) {
                    Text(tx("Exact")).tag(0.0)
                    Text("1/16 in").tag(0.0625)
                    Text("1/8 in").tag(0.125)
                    Text("1/4 in").tag(0.25)
                    Text("1/2 in").tag(0.5)
                    Text(tx("Custom")).tag(-1.0)
                }
                if tolerance < 0 { MeasureField(title: tx("Tolerance"), key: "diag.tolc") }
            }
        } footer: { Text(tx("Pick what's acceptable for this job; no tolerance suits all work.")) }
    }
}
