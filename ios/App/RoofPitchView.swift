import SwiftUI
import UIKit

// Roof pitch: four ways in, a true-to-angle roof drawing, rafter with overhang and ridge board, cut angles.
// All numbers come from RoofPitch.make; the drawing uses the same run, rise and overhang.

struct PitchTool: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("roof.mode") private var modeRaw = RoofMode.riseRun.rawValue
    @AppStorage("roof.span") private var spanMode = false
    @AppStorage("roof.overhang") private var useOverhang = false
    @AppStorage("roof.ridge") private var useRidge = false
    /// Convert: from 0 pitch, 1 angle, 2 percent.
    @AppStorage("roof.convertFrom") private var convertFrom = 0
    @State private var showRafter = false
    @State private var showCuts = false
    @State private var showMore = false

    private var mode: RoofMode { RoofMode(rawValue: modeRaw) ?? .riseRun }
    private func v(_ key: String) -> Double? { store.toolValues[key]?.value }
    private var usesRun: Bool { mode != .pitchRise && mode != .convert }
    private var runKey: String { spanMode ? "pitch.span" : "pitch.run" }

    private var result: (RoofPitch?, RoofIssue?) {
        if mode == .convert {
            return RoofPitch.make(.convert, pitch: convertFrom == 0 ? v("pitch.p") : nil, angle: convertFrom == 1 ? v("pitch.angle") : nil,
                                  percent: convertFrom == 2 ? v("pitch.pct") : nil)
        }
        return RoofPitch.make(mode, rise: v("pitch.rise"), run: usesRun ? v(runKey) : nil, pitch: v("pitch.p"), angle: v("pitch.angle"),
                       runIsSpan: spanMode && usesRun, overhang: useOverhang ? (v("pitch.over") ?? 0) : 0,
                       ridge: useRidge ? (v("pitch.ridge") ?? 0) : 0)
    }

    private var fields: [ToolField] {
        let runField = ToolField(key: runKey, title: spanMode ? tx("Full span") : tx("Run"))
        var f: [ToolField]
        switch mode {
        case .riseRun: f = [ToolField(key: "pitch.rise", title: tx("Rise")), runField]
        case .pitchRun: f = [ToolField(key: "pitch.p", title: tx("Pitch (per 12)"), kind: .number), runField]
        case .angleRun: f = [ToolField(key: "pitch.angle", title: tx("Angle"), kind: .number), runField]
        case .pitchRise: f = [ToolField(key: "pitch.p", title: tx("Pitch (per 12)"), kind: .number), ToolField(key: "pitch.rise", title: tx("Rise"))]
        case .convert:
            return [convertFrom == 1 ? ToolField(key: "pitch.angle", title: tx("Angle"), kind: .number)
                    : (convertFrom == 2 ? ToolField(key: "pitch.pct", title: tx("Slope %"), kind: .number)
                       : ToolField(key: "pitch.p", title: tx("Pitch (per 12)"), kind: .number))]
        }
        if useOverhang { f.append(ToolField(key: "pitch.over", title: tx("Overhang (level)"))) }
        if useRidge { f.append(ToolField(key: "pitch.ridge", title: tx("Ridge board thickness"))) }
        return f
    }

    var body: some View {
        let (roof, issue) = result
        let anyTyped = fields.contains { v($0.key) != nil }
        Form {
            Section {
                SystemPicker()
                Picker(tx("Enter"), selection: $modeRaw) {
                    Text(tx("Rise + run")).tag(RoofMode.riseRun.rawValue)
                    Text(tx("Pitch + run")).tag(RoofMode.pitchRun.rawValue)
                    Text(tx("Angle + run")).tag(RoofMode.angleRun.rawValue)
                    Text(tx("Pitch + rise")).tag(RoofMode.pitchRise.rawValue)
                    Text(tx("Convert only")).tag(RoofMode.convert.rawValue)
                }
                .pickerStyle(.menu)
                if mode == .convert {
                    Picker(tx("From"), selection: Binding(get: { convertFrom }, set: { store.endEdit(); convertFrom = $0 })) {
                        Text(tx("Pitch")).tag(0)
                        Text(tx("Angle")).tag(1)
                        Text(tx("Slope %")).tag(2)
                    }
                    .pickerStyle(.segmented)
                } else {
                    RoofDiagram(roof: roof, mode: mode, span: spanMode && usesRun, runKey: runKey)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
            }
            Section {
                ForEach(fields.prefix(2), id: \.key) { f in
                    MeasureField(title: f.title, key: f.key, kind: f.kind,
                                 suffix: f.key == "pitch.angle" ? "°" : (f.key == "pitch.p" ? " / 12" : (f.key == "pitch.pct" ? " %" : "")))
                }
                if usesRun {
                    Picker(tx("Measured"), selection: Binding(get: { spanMode }, set: { setSpan($0) })) {
                        Text(tx("Run")).tag(false)
                        Text(tx("Full span")).tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if mode == .pitchRun || mode == .pitchRise || (mode == .convert && convertFrom == 0) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach([2.0, 3, 4, 5, 6, 7, 8, 9, 10, 12], id: \.self) { p in
                                let on = v("pitch.p").map { abs($0 - p) < 1e-9 } ?? false
                                Button {
                                    store.endEdit()
                                    store.toolValues["pitch.p"] = Quantity(value: p, dimension: 0)
                                } label: {
                                    Text("\(Int(p))/12").font(.subheadline.monospacedDigit())
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(Capsule().fill(on ? Color.brand.opacity(0.22) : Color.white.opacity(0.06)))
                                        .overlay(Capsule().stroke(on ? Color.brand : Color.clear, lineWidth: 1))
                                        .foregroundStyle(on ? Color.brand : Color.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                if let issue, anyTyped, issue != .missing {
                    Label(tx(issue.rawValue), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red)
                }
            }
            if let roof { results(roof) }
            if let roof { rafterOptions(roof) }
            if let roof { cutAngles(roof) }
            if let roof { more(roof) }
        }
        .navigationTitle(tx("Pitch & slope"))
        .charcoalBackground()
        .toolKeypad(fields)
        .onDisappear { store.toolEdit = nil }
    }

    /// Run ↔ full span keeps the same building: a 12' run becomes a 24' span, not a 12' span.
    private func setSpan(_ on: Bool) {
        guard on != spanMode else { return }
        store.endEdit()
        if on, let r = store.toolValues["pitch.run"] { store.toolValues["pitch.span"] = Quantity(value: r.value * 2, dimension: 1) }
        if !on, let s = store.toolValues["pitch.span"] { store.toolValues["pitch.run"] = Quantity(value: s.value / 2, dimension: 1) }
        spanMode = on
    }

    private func pitchText(_ p: Double) -> String { store.number(p, places: 2) + " / 12" }
    private func angleText(_ a: Double) -> String { store.number(a, places: 2) + "°" }

    private func results(_ r: RoofPitch) -> some View {
        Section {
            AnswerCard(items: [AnswerItem(label: tx("Pitch"), value: pitchText(r.pitch), big: true)]
                       + (r.rafter.map { [AnswerItem(label: tx("Common rafter"), value: store.length($0), big: true)] }
                          ?? [AnswerItem(label: tx("Angle"), value: angleText(r.angle), big: true),
                              AnswerItem(label: tx("Slope"), value: store.number(r.percent, places: 1) + "%")]))
            if let rafter = r.rafter { CopyRow(title: tx("Common rafter"), value: store.length(rafter), big: true) }
            CopyRow(title: tx("Angle"), value: angleText(r.angle))
            if let rise = r.rise { CopyRow(title: tx("Rise"), value: store.length(rise)) }
            if let run = r.run { CopyRow(title: tx("Run"), value: store.length(run)) }
            if spanMode, let s = r.span { CopyRow(title: tx("Full span"), value: store.length(s)) }
        } header: { Text(tx("Result")) } footer: {
            Text(r.run == nil ? tx("Add a run or rise for lengths. Touch and hold a result to copy it.")
                 : tx("Common rafter is to the wall line, along the slope. Touch and hold a result to copy it."))
        }
    }

    private func rafterOptions(_ r: RoofPitch) -> some View {
        Section {
            DisclosureGroup(isExpanded: $showRafter) {
                Toggle(tx("Roof overhang"), isOn: $useOverhang)
                if useOverhang { MeasureField(title: tx("Overhang (level)"), key: "pitch.over", placeholder: "0") }
                Toggle(tx("Ridge board"), isOn: $useRidge)
                if useRidge { MeasureField(title: tx("Ridge board thickness"), key: "pitch.ridge", placeholder: "0") }
                if let rafter = r.rafter, useOverhang || useRidge {
                    CopyRow(title: tx("Rafter to the wall line"), value: store.length(rafter))
                    if useOverhang {
                        CopyRow(title: tx("Overhang, level"), value: store.length(r.overhang))
                        CopyRow(title: tx("Tail, along the rafter"), value: store.length(r.tail))
                        if let t = r.total { CopyRow(title: tx("Rafter with tail"), value: store.length(t)) }
                    }
                    if useRidge {
                        CopyRow(title: tx("Ridge deduction, along the rafter"), value: store.length(r.ridgeDeduction))
                        if let a = r.adjusted { CopyRow(title: tx("Rafter, ridge deducted"), value: store.length(a), big: true) }
                    }
                }
            } label: { Text(tx("Rafter options")) }
        } footer: {
            if showRafter {
                Text(tx("Straight common rafter, geometry only: no birdsmouth, height above plate or fascia. The ridge takes off half its thickness, level, then converted along the slope."))
            }
        }
    }

    private func cutAngles(_ r: RoofPitch) -> some View {
        Section {
            DisclosureGroup(isExpanded: $showCuts) {
                CutAnglesDrawing(angle: r.angle).frame(height: 120)
                CopyRow(title: tx("Roof angle (from level)"), value: angleText(r.angle))
                CopyRow(title: tx("Plumb cut to rafter edge"), value: angleText(r.plumbCut))
                CopyRow(title: tx("Level cut to rafter edge"), value: angleText(r.levelCut))
                CopyRow(title: tx("Framing square"), value: tx("{0} rise, 12 run", store.number(r.pitch, places: 3)))
            } label: { Text(tx("Cut angles")) }
        } footer: {
            if showCuts { Text(tx("Angles on the board, not saw settings. Saws measure angles differently: check yours.")) }
        }
    }

    private func more(_ r: RoofPitch) -> some View {
        Section {
            DisclosureGroup(isExpanded: $showMore) {
                CopyRow(title: tx("Slope"), value: store.number(r.percent, places: 2) + "%")
                CopyRow(title: tx("Rise per foot"), value: store.number(r.risePerFoot, places: 3) + " in")
                CopyRow(title: tx("Rise per metre"), value: store.number(r.risePerMetre, places: 1) + " mm")
                CopyRow(title: tx("Rafter per foot of run"), value: store.number(r.rafterPerFoot, places: 3) + " in")
                CopyRow(title: tx("Rafter per metre of run"), value: store.number(r.rafterPerMetre, places: 1) + " mm")
                CopyRow(title: tx("Rafter multiplier"), value: store.number(r.multiplier, places: 5))
            } label: { Text(tx("More")) }
        }
    }
}

/// A result you can copy with a long press.
struct CopyRow: View {
    let title: String
    let value: String
    var big = false
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(big ? .primary : .secondary)
            Spacer()
            Text(value).font(big ? .title3.weight(.semibold).monospacedDigit() : .body.monospacedDigit())
                .foregroundStyle(big ? Color.brand : .primary)
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button(tx("Copy"), systemImage: "doc.on.doc") { UIPasteboard.general.string = value }
        }
    }
}

/// The roof at its real angle, one slope (shed) or both (full span), sized to fit without stretching.
struct RoofDiagram: View {
    @Environment(CalculatorStore.self) private var store
    let roof: RoofPitch?
    let mode: RoofMode
    let span: Bool
    let runKey: String
    let aspect = 1.6

    private struct Geo {
        let run, rise, over, ridge: Double
        let span: Bool
        let d: Double
        let s: Double, ox: Double, oy: Double, aspect: Double
        init(run: Double, rise: Double, over: Double, ridge: Double, span: Bool, aspect: Double) {
            self.run = run; self.rise = rise; self.over = over; self.ridge = ridge; self.span = span; self.aspect = aspect
            let width = (span ? 2 * run : run) + 2 * over
            d = 0.11 * max(width, rise)
            let minX = -over - d * 0.2, maxX = (span ? 2 * run : run) + (span ? over : 0) + d * 1.3
            let minY = -over * rise / max(run, 1e-9) - d * (span ? 2.4 : 1.4), maxY = rise + d * 1.1
            let w = maxX - minX, h = max(maxY - minY, 1e-9)
            s = min((aspect * 0.9) / w, 0.86 / h)
            ox = (aspect - w * s) / 2 - minX * s
            oy = (1 - h * s) / 2 + maxY * s
        }
        func p(_ x: Double, _ y: Double) -> Sketch.P { ((ox + x * s) / aspect, oy - y * s) }
    }

    var body: some View {
        let run = roof?.run ?? 144
        let rise = roof?.run != nil ? (roof?.rise ?? 0) : run * (roof?.ratio ?? 0.5)
        let g = Geo(run: run, rise: rise, over: roof?.overhang ?? 0, ridge: roof?.ridge ?? 0, span: span, aspect: aspect)
        let ratio = rise / max(run, 1e-9)
        let real = roof?.run != nil
        func lab(_ key: String, _ title: String, _ p: Sketch.P, kind: ValueInput.Kind = .length, suffix: String = "") -> DiagramLabel {
            store.inputLabel(key, title, p.0, p.1, kind: kind, suffix: suffix)
        }
        func res(_ id: String, _ title: String, _ p: Sketch.P, _ value: String?) -> DiagramLabel {
            store.resultLabel(id, title, p.0, p.1, value, bare: true)
        }
        var labels: [DiagramLabel] = []
        let runLabelAt = g.p(run / 2, -g.d)
        let riseLabelAt = g.p(run + g.d * 0.8, rise / 2)
        let pitchAt = g.p(run * 0.42 - g.d * 0.55 * ratio / (1 + ratio * ratio).squareRoot(), rise * 0.42 + g.d * 0.8)
        let angleAt = g.p(min(run * 0.32, g.d * 2.2), g.d * 0.28 + min(run * 0.32, g.d * 2.2) * ratio * 0.45)
        let rafterAt = g.p(run * 0.6 - g.d * 0.4, rise * 0.6 + g.d * 0.4)
        if mode != .pitchRise {
            labels.append(span ? lab(runKey, tx("Full span"), g.p(run, -g.d * 2)) : lab(runKey, tx("Run"), runLabelAt))
            if span { labels.append(res("run", tx("Run"), runLabelAt, real ? store.length(run) : nil)) }
        } else {
            labels.append(res("run", tx("Run"), runLabelAt, real ? store.length(run) : nil))
        }
        if mode == .riseRun || mode == .pitchRise {
            labels.append(lab("pitch.rise", tx("Rise"), riseLabelAt))
        } else {
            labels.append(res("rise", tx("Rise"), riseLabelAt, real ? store.length(rise) : nil))
        }
        if mode == .pitchRun || mode == .pitchRise {
            labels.append(lab("pitch.p", tx("Pitch"), pitchAt, kind: .number, suffix: " / 12"))
        } else {
            labels.append(res("pitch", tx("Pitch"), pitchAt, roof.map { store.number($0.pitch, places: 2) + " / 12" }))
        }
        if mode == .angleRun {
            labels.append(lab("pitch.angle", tx("Angle"), angleAt, kind: .number, suffix: "°"))
        } else {
            labels.append(res("angle", tx("Angle"), angleAt, roof.map { store.number($0.angle, places: 2) + "°" }))
        }
        if real { labels.append(res("rafter", tx("Rafter"), rafterAt, roof?.rafter.map { store.length($0) })) }
        if g.over > 0 { labels.append(lab("pitch.over", tx("Overhang"), g.p(-g.over / 2, -g.over * ratio - g.d * 0.4))) }

        return ToolDiagram(aspect: aspect, labels: labels) { s in
            let grey = Color.white.opacity(0.4)
            let far = span ? 2 * run : run
            // Wall line (level) and the wall(s).
            s.stroke([g.p(0, 0), g.p(far, 0)], width: 1, color: grey)
            s.stroke([g.p(0, 0), g.p(0, -g.d * 0.6)], width: 1, color: grey)
            s.stroke([g.p(far, 0), g.p(far, -g.d * 0.6)], width: 1, color: grey)
            if !span { s.stroke([g.p(run, 0), g.p(run, rise)], width: 1, color: grey, dashed: true) }
            // Rafters, with the tail past the wall and the ridge board if there is one.
            let half = g.ridge / 2
            let top = (run - half, (run - half) * ratio)
            s.stroke([g.p(-g.over, -g.over * ratio), g.p(top.0, top.1)], width: 3)
            if span {
                s.stroke([g.p(far + g.over, -g.over * ratio), g.p(run + half, (run - half) * ratio)], width: 3)
                s.stroke([g.p(run, 0), g.p(run, rise)], width: 1, color: grey, dashed: true)
            }
            if g.ridge > 0 {
                let depth = max(g.d * 0.5, g.ridge * 3)
                s.rect(g.p(run - half, 0).0, g.p(0, rise + depth * 0.25).1, (g.ridge * g.s) / g.aspect, depth * g.s,
                       fill: Color.brand.opacity(0.3), width: 1.5)
            }
            // Measurements.
            s.ext(g.p(0, -g.d * 0.15), g.p(0, -g.d * 1.1))
            s.ext(g.p(run, -g.d * 0.15), g.p(run, -g.d * 1.1))
            s.dimension(g.p(0, -g.d), g.p(run, -g.d))
            if span {
                s.ext(g.p(far, -g.d * 0.15), g.p(far, -g.d * 2.1))
                s.ext(g.p(0, -g.d * 1.1), g.p(0, -g.d * 2.1))
                s.dimension(g.p(0, -g.d * 2), g.p(far, -g.d * 2))
            }
            let rx = (span ? far : run) + g.d * 0.8
            s.ext(g.p(run + g.d * 0.1, rise), g.p(rx + g.d * 0.15, rise))
            s.ext(g.p((span ? far : run) + g.d * 0.1, 0), g.p(rx + g.d * 0.15, 0))
            s.dimension(g.p(rx, 0), g.p(rx, rise))
            if g.over > 0 {
                let y = -g.over * ratio - g.d * 0.4
                s.ext(g.p(-g.over, -g.over * ratio - g.d * 0.1), g.p(-g.over, y - g.d * 0.1))
                s.dimension(g.p(-g.over, y), g.p(0, y))
            }
            let rad = min(run * 0.28, g.d * 2) * g.s / g.aspect
            if rise > 0 { s.angleArc(at: g.p(0, 0), radius: rad, from: 0, to: atan(ratio) * 180 / .pi) }
        }
    }
}

/// A rafter at the roof angle with its plumb and level cut lines.
struct CutAnglesDrawing: View {
    let angle: Double
    var body: some View {
        ZoomableDrawing { Canvas { c, size in
            let a = min(80, max(2, angle)) * .pi / 180
            let w = size.width, h = size.height
            let len = min(w * 0.8, (h * 0.8) / max(sin(a), 0.05))
            let start = CGPoint(x: w / 2 - len * cos(a) / 2, y: h / 2 + len * sin(a) / 2)
            let dir = CGPoint(x: cos(a), y: -sin(a)), nrm = CGPoint(x: sin(a), y: cos(a))
            let depth: CGFloat = 16
            func pt(_ along: CGFloat, _ down: CGFloat) -> CGPoint {
                CGPoint(x: start.x + dir.x * along + nrm.x * down, y: start.y + dir.y * along + nrm.y * down)
            }
            var board = Path()
            board.move(to: pt(len * 0.1, 0)); board.addLine(to: pt(len * 0.9, 0))
            board.move(to: pt(len * 0.1, depth)); board.addLine(to: pt(len * 0.9, depth))
            c.stroke(board, with: .color(.brand), lineWidth: 2)
            // Plumb cut at the top end, level cut at the bottom end.
            let top = pt(len * 0.9, 0)
            var plumb = Path()
            plumb.move(to: top); plumb.addLine(to: CGPoint(x: top.x, y: top.y + depth / cos(a)))
            c.stroke(plumb, with: .color(.white), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            let low = pt(len * 0.1, depth)
            var level = Path()
            level.move(to: low); level.addLine(to: CGPoint(x: low.x + depth / sin(max(a, 0.05)), y: low.y))
            c.stroke(level, with: .color(.white), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            c.draw(Text(tx("Plumb")).font(.caption2).foregroundStyle(.white), at: CGPoint(x: top.x + 22, y: top.y + depth / 2))
            c.draw(Text(tx("Level")).font(.caption2).foregroundStyle(.white), at: CGPoint(x: low.x - 6, y: low.y + 10))
        } }
    }
}
