import SwiftUI
import UIKit

// Even spacing: level runs and stair railings, by max gap or a set number of pieces.
// One compact result, one input group, one live preview, one tape-ready marks list.
// Every number and the drawing come from EvenSpacing.layout and StairRail.

struct EvenSpacingTool: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("even.stairs") private var stairs = false
    @AppStorage("even.fixed") private var fixed = false
    @AppStorage("even.qty") private var quantity = 10
    @AppStorage("even.given") private var givenRaw = StairRail.Given.runRise.rawValue
    @AppStorage("even.along") private var alongRail = false
    @AppStorage("even.mark") private var markKind = 1          // 0 near edge, 1 centre, 2 far edge
    @AppStorage("even.flush") private var flush = false
    @State private var showMarks = false
    @State private var expanded = false
    @State private var typingCount = false
    @State private var countText = ""

    private func v(_ key: String) -> Double? { store.toolValues[key]?.value }
    private var given: StairRail.Given { StairRail.Given(rawValue: givenRaw) ?? .runRise }

    private var rail: StairRail? {
        StairRail.make(given, run: v("even.run"), rise: v("even.rise"), sloped: v("even.sloped"), angle: v("even.angle"))
    }

    private var calc: (SpacingLayout?, SpacingIssue?) {
        let span: Double?
        if stairs {
            guard let r = rail else {
                let typed = ["even.run", "even.rise", "even.sloped", "even.angle"].contains { v($0) != nil }
                return (nil, typed ? .stairs : .missingSpan)
            }
            span = r.run
        } else {
            span = v("even.length")
        }
        // Fixed count still checks a max gap if one was entered.
        let method: EvenSpacing.Method = fixed ? .quantity(quantity, check: v("even.gap")) : .maxGap(v("even.gap") ?? 0)
        return EvenSpacing.layout(span: span, width: v("even.width"), method: method, flush: flush)
    }

    private var spanFields: [ToolField] {
        guard stairs else { return [ToolField(key: "even.length", title: tx("Span"))] }
        switch given {
        case .runRise: return [ToolField(key: "even.run", title: tx("Horizontal run")), ToolField(key: "even.rise", title: tx("Rise"))]
        case .slopedAngle: return [ToolField(key: "even.sloped", title: tx("Along the rail")), ToolField(key: "even.angle", title: tx("Angle"), kind: .number)]
        case .slopedRise: return [ToolField(key: "even.sloped", title: tx("Along the rail")), ToolField(key: "even.rise", title: tx("Rise"))]
        case .runAngle: return [ToolField(key: "even.run", title: tx("Horizontal run")), ToolField(key: "even.angle", title: tx("Angle"), kind: .number)]
        }
    }

    private var fields: [ToolField] {
        var f = spanFields
        f.append(ToolField(key: "even.width", title: tx("Piece width")))
        if !fixed { f.append(ToolField(key: "even.gap", title: tx("Max gap"))) }
        return f
    }

    /// Where the span is measured, said at the span itself.
    private var spanReference: String { flush ? tx("Outside face to outside face") : tx("Inside face to inside face") }

    var body: some View {
        let (l, issue) = calc
        let anyTyped = fields.contains { v($0.key) != nil }
        let shownIssue = anyTyped ? issue : nil
        Form {
            Section {
                EvenSpacingPreview(layout: l, rail: stairs ? (rail ?? StairRail(run: 48, rise: 30)) : nil, real: l != nil,
                                   sampleCount: fixed ? quantity : nil, expanded: false, picked: nil,
                                   spanKey: stairs ? (given == .runRise || given == .runAngle ? "even.run" : nil) : "even.length",
                                   riseKey: stairs && (given == .runRise || given == .slopedRise) ? "even.rise" : nil,
                                   onTap: { _ in expanded = true })
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            } header: {
                HStack {
                    Text(tx("Layout preview"))
                    Spacer()
                    Button { expanded = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                        .accessibilityLabel(tx("Expand"))
                }
            } footer: {
                Text(tx("Checks spacing only, not railing strength, height or code."))
            }
            resultCard(l)
            inputs(l, issue: shownIssue)
        }
        .navigationTitle(tx("Baluster spacing"))
        .charcoalBackground()
        .toolKeypad(fields)
        .onDisappear { store.toolEdit = nil }
        .fullScreenCover(isPresented: $showMarks) {
            if let l {
                WorkListView(list: workList(l), controls: AnyView(EvenMarkControls(stairs: stairs, flush: flush)), compact: true)
            }
        }
        .sheet(isPresented: $expanded) {
            EvenSpacingExpanded(layout: l, rail: stairs ? (rail ?? StairRail(run: 48, rise: 30)) : nil, sampleCount: fixed ? quantity : nil)
        }
        .alert(tx("Pieces"), isPresented: $typingCount) {
            TextField("10", text: $countText).keyboardType(.numberPad)
            Button(tx("OK")) {
                if let n = Int(countText.trimmingCharacters(in: .whitespaces)) { quantity = min(max(n, flush ? 2 : 0), 999) }
            }
            Button(tx("Cancel"), role: .cancel) {}
        } message: { Text(tx("Total pieces in the layout")) }
    }

    // MARK: Result

    private func resultCard(_ l: SpacingLayout?) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 0) {
                    stat(tx("Pieces"), l.map { "\($0.count)" })
                    Divider().frame(height: 44)
                    stat(tx("Clear gap"), l.map { store.length($0.gap) }).padding(.leading, 10)
                    Divider().frame(height: 44)
                    stat(tx("On centre"), l.map { store.length($0.centres) }).padding(.leading, 10)
                }
                Text(summaryLine(l)).font(.footnote).foregroundStyle(.secondary)
                Button { store.endEdit(); showMarks = true } label: {
                    Label(tx("Layout marks"), systemImage: "list.bullet")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent).tint(Color.brand).foregroundStyle(.black)
                .disabled((l?.count ?? 0) == 0)
            }
            .padding(.vertical, 4)
            .overlay(alignment: .topTrailing) {
                if let l {
                    Menu {
                        Button(tx("Copy all"), systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = shareText(l)
                            Ads.shared.afterResult()
                        }
                        ShareLink(item: shareText(l)) { Label(tx("Share"), systemImage: "square.and.arrow.up") }
                    } label: {
                        Image(systemName: "ellipsis").font(.body.weight(.semibold)).padding(6).contentShape(Rectangle())
                    }
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(tx("More"))
                    .offset(x: 6, y: -6)
                }
            }
        }
    }

    private func stat(_ title: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value ?? "–").font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(Color.brand)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contextMenu { if let value { Button(tx("Copy"), systemImage: "doc.on.doc") { UIPasteboard.general.string = value } } }
    }

    private func summaryLine(_ l: SpacingLayout?) -> String {
        guard let l else { return tx("Enter the measurements below.") }
        guard let first = l.firstCentre else { return tx("No pieces needed: the opening is already under your max gap.") }
        let line = tx("First centre {0}", store.length(first))
        return stairs ? tx("Horizontal") + " · " + line : line
    }

    private func shareText(_ l: SpacingLayout) -> String {
        var lines = [tx("{0} pieces, {1} gap, {2} on centre", "\(l.count)", store.length(l.gap), store.length(l.centres))]
        if stairs { lines[0] += " (" + tx("Horizontal").lowercased() + ")" }
        if let f = l.firstCentre { lines.append(tx("First centre {0}", store.length(f))) }
        return lines.joined(separator: "\n")
    }

    // MARK: Inputs

    private func inputs(_ l: SpacingLayout?, issue: SpacingIssue?) -> some View {
        @Bindable var store = store
        func pick(_ kinds: [SpacingIssue]) -> SpacingIssue? { issue.flatMap { kinds.contains($0) ? $0 : nil } }
        let spanIssue = pick([.missingSpan, .stairs])
        let widthIssue = pick([.missingWidth, .tooWide])
        let limitIssue = pick([.maxGap, .quantity, .tooMany, .flushNeedsTwo])
        return Section {
            HStack(spacing: 10) {
                Picker(tx("Where"), selection: $stairs) {
                    Text(tx("Level")).tag(false)
                    Text(tx("Stairs")).tag(true)
                }
                .pickerStyle(.segmented)
                Menu {
                    Picker(tx("Units"), selection: $store.isMetric) {
                        Text(tx("Imperial")).tag(false)
                        Text(tx("Metric")).tag(true)
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(store.isMetric ? "mm" : "in")
                        Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.2)))
                }
                .accessibilityLabel(tx("Units"))
            }
            if stairs {
                Picker(tx("Measured"), selection: $givenRaw) {
                    Text(tx("Run + rise")).tag(StairRail.Given.runRise.rawValue)
                    Text(tx("Rail + angle")).tag(StairRail.Given.slopedAngle.rawValue)
                    Text(tx("Rail + rise")).tag(StairRail.Given.slopedRise.rawValue)
                    Text(tx("Run + angle")).tag(StairRail.Given.runAngle.rawValue)
                }
                .pickerStyle(.menu)
            }
            ForEach(Array(spanFields.enumerated()), id: \.element.key) { n, f in
                EvenInputRow(title: f.title, key: f.key, kind: f.kind, suffix: f.kind == .number ? "°" : "",
                             note: n == 0 ? spanReference : nil, error: n == 0 ? spanIssue.map { tx($0.rawValue) } : nil)
            }
            EvenInputRow(title: tx("Piece width"), key: "even.width", note: stairs ? tx("Measured level") : nil,
                         error: widthIssue.map { tx($0.rawValue) })
            limitRow(l, issue: limitIssue)
            Picker(tx("Ends"), selection: $flush) {
                Text(tx("Equal gaps")).tag(false)
                Text(tx("Flush ends")).tag(true)
            }
            .pickerStyle(.menu)
        } footer: {
            Text(flush ? tx("Flush ends: the first and last pieces sit against the span's ends and count in the total.")
                       : tx("Equal gaps: the gaps at both ends match the gaps between pieces."))
        }
    }

    /// Max gap or Fixed count: switch from the label, edit the active value on the right.
    @ViewBuilder private func limitRow(_ l: SpacingLayout?, issue: SpacingIssue?) -> some View {
        let mode = Menu {
            Button { fixed = false } label: { if !fixed { Label(tx("Max gap"), systemImage: "checkmark") } else { Text(tx("Max gap")) } }
            Button {
                if let l, !fixed { quantity = max(l.count, flush ? 2 : 0) }
                fixed = true
            } label: { if fixed { Label(tx("Fixed count"), systemImage: "checkmark") } else { Text(tx("Fixed count")) } }
        } label: {
            HStack(spacing: 4) {
                Text(fixed ? tx("Fixed count") : (stairs ? tx("Max gap (level)") : tx("Max gap"))).foregroundStyle(.primary)
                Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(Color.brand)
            }
        }
        .buttonStyle(.borderless)
        if fixed {
            VStack(alignment: .trailing, spacing: 4) {
                HStack {
                    mode
                    Spacer()
                    Button { countText = "\(quantity)"; typingCount = true } label: {
                        Text("\(quantity)").font(.body.monospacedDigit()).foregroundStyle(Color.brand)
                    }
                    .buttonStyle(.borderless)
                    Stepper("", value: $quantity, in: (flush ? 2 : 0)...999).labelsHidden().fixedSize()
                }
                if let issue { Text(tx(issue.rawValue)).font(.caption).foregroundStyle(.red) }
                if let l { gapWarning(l) }
            }
        } else {
            VStack(alignment: .trailing, spacing: 4) {
                HStack {
                    mode
                    Spacer()
                    EvenValueButton(title: tx("Max gap"), key: "even.gap")
                }
                if let issue { Text(tx(issue.rawValue)).font(.caption).foregroundStyle(.red) }
                if let l { gapWarning(l) }
            }
            .listRowBackground(store.toolEdit?.key == "even.gap" ? Color.brand.opacity(0.15) : nil)
        }
    }

    /// Only when something needs fixing: over the max, or rounding that would leave a gap over it.
    @ViewBuilder private func gapWarning(_ l: SpacingLayout) -> some View {
        let step = store.isMetric ? 1 / 25.4 : 1 / Double(store.precision)
        if let m = l.maxGap {
            if !l.withinMax {
                Label(tx("Gap {0} is over your {1} max.", store.length(l.gap), store.length(m)), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                if fixed, let fix = EvenSpacing.layout(span: l.span, width: l.width, method: .maxGap(m), flush: l.flush).0, fix.count > l.count {
                    Button(tx("Use {0} pieces (gap {1})", "\(fix.count)", store.length(fix.gap))) { quantity = fix.count }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                }
            } else if l.count > 0, EvenSpacing.rounded(l, step: step).largestGap > m + 1e-9 {
                Label(tx("Rounded marks can leave a gap over your max. Use a finer precision or measure exactly."),
                      systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            }
        }
    }

    // MARK: Layout marks

    private func horizontalMark(_ l: SpacingLayout, _ i: Int) -> Double {
        markKind == 0 ? l.edge(i) : (markKind == 1 ? l.centre(i) : l.farEdge(i))
    }

    /// Each mark from the same zero at full precision; along the rail on stairs when picked.
    private func markValue(_ l: SpacingLayout, _ i: Int) -> Double {
        let h = horizontalMark(l, i)
        return stairs && alongRail ? (rail?.along(h) ?? h) : h
    }

    private func exact(_ x: Double) -> String {
        store.isMetric ? store.number(x * 25.4, places: 2) + " mm" : store.number(x, places: 4) + " in"
    }

    private func workList(_ l: SpacingLayout) -> WorkList {
        let kind = [tx("Near edge"), tx("Centre"), tx("Far edge")][min(max(markKind, 0), 2)]
        let reference = tx("{0} pieces", "\(l.count)") + " · " + (flush ? tx("Flush ends") : tx("Equal gaps"))
        let items = (0..<min(l.count, 500)).map { i in
            WorkItem(id: "p\(i)", number: "\(i + 1)", value: store.length(markValue(l, i)))
        }
        let axis = stairs ? (alongRail ? tx("Along rail") : tx("Horizontal")) : ""
        let head = [tx("Baluster spacing"), EvenMarkControls.origin(stairs: stairs, flush: flush, along: stairs && alongRail),
                    [kind, axis].filter { !$0.isEmpty }.joined(separator: " · ")]
        let text = (head + (0..<min(l.count, 500)).map { "\($0 + 1)\t" + store.length(markValue(l, $0)) + "\t(" + exact(markValue(l, $0)) + ")" })
            .joined(separator: "\n")
        // Check-offs belong to the job, not to how the marks are read.
        return WorkList(title: tx("Layout marks"), reference: reference, items: items, text: text,
                        storageKey: WorkList.key("even", [String(l.span), String(l.width), String(l.count), String(l.flush)]))
    }
}

/// Kept visible above the marks while they scroll: where to hook the tape, which edge, which axis.
struct EvenMarkControls: View {
    let stairs: Bool
    let flush: Bool
    @AppStorage("even.mark") private var markKind = 1
    @AppStorage("even.along") private var alongRail = false

    static func origin(stairs: Bool, flush: Bool, along: Bool) -> String {
        let start = flush ? tx("Start at outside face of first piece")
                          : (stairs ? tx("Start at inside face of bottom post") : tx("Start at inside face of start post"))
        return along ? start + ", " + tx("along the rail") : start
    }

    var body: some View {
        VStack(spacing: 10) {
            if stairs {
                Picker(tx("Axis"), selection: $alongRail) {
                    Text(tx("Horizontal")).tag(false)
                    Text(tx("Along rail")).tag(true)
                }
                .pickerStyle(.segmented)
            }
            Picker(tx("Mark"), selection: $markKind) {
                Text(tx("Near edge")).tag(0)
                Text(tx("Centre")).tag(1)
                Text(tx("Far edge")).tag(2)
            }
            .pickerStyle(.segmented)
            HStack(spacing: 10) {
                Text("0").font(.caption.weight(.heavy)).foregroundStyle(.black)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.brand, in: RoundedRectangle(cornerRadius: 4))
                Text(Self.origin(stairs: stairs, flush: flush, along: stairs && alongRail)).font(.subheadline)
                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, 4)
    }
}

/// A measurement input with a short note under its name and a reason beside it when it can't work.
struct EvenInputRow: View {
    @Environment(CalculatorStore.self) private var store
    let title: String
    let key: String
    var kind: ValueInput.Kind = .length
    var suffix: String = ""
    var note: String?
    var error: String?

    var body: some View {
        let editing = store.toolEdit?.key == key
        Button {
            store.beginEdit(key, title: title, kind: kind)
        } label: {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    EvenValueText(key: key, kind: kind, suffix: suffix)
                    if let error { Text(error).font(.caption).foregroundStyle(.red).multilineTextAlignment(.trailing) }
                }
            }
        }
        .listRowBackground(editing ? Color.brand.opacity(0.15) : nil)
        .id(key)
        .swipeActions { if store.toolValues[key] != nil { Button(tx("Clear"), role: .destructive) { store.toolValues[key] = nil } } }
    }
}

/// Just the value side of an input (for rows whose label is a menu).
struct EvenValueButton: View {
    @Environment(CalculatorStore.self) private var store
    let title: String
    let key: String
    var body: some View {
        Button { store.beginEdit(key, title: title, kind: .length) } label: { EvenValueText(key: key, kind: .length, suffix: "") }
            .buttonStyle(.borderless)
            .id(key)
    }
}

struct EvenValueText: View {
    @Environment(CalculatorStore.self) private var store
    let key: String
    let kind: ValueInput.Kind
    let suffix: String
    var body: some View {
        if store.toolEdit?.key == key {
            HStack(spacing: 2) {
                MeasureLine(text: store.toolEditText.isEmpty ? " " : store.toolEditText, size: 17)
                Rectangle().fill(Color.brand).frame(width: 2, height: 18)
            }
        } else if let q = store.toolValues[key] {
            Text(kind == .length ? (store.inputLength(key) ?? "") : store.number(q.value) + suffix).foregroundStyle(Color.brand)
        } else {
            Text(tx("Enter")).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Preview

/// Posts with caps, the handrail on the slope, balusters landing on the treads (or the floor when level),
/// every piece at its calculated place. Only the span (and rise) and the tape's zero are labelled.
struct EvenSpacingPreview: View {
    @Environment(CalculatorStore.self) private var store
    let layout: SpacingLayout?
    let rail: StairRail?
    let real: Bool
    var sampleCount: Int?
    var expanded: Bool
    var picked: Int?
    /// Marks along the rail (expanded view, selected piece).
    var alongRail = false
    var markKind = 1
    /// Boxes the span and rise on the drawing edit (tap to type); nil: just shown.
    var spanKey: String? = nil
    var riseKey: String? = nil
    var onTap: ((Double) -> Void)?

    struct Frame {
        let aspect: Double, xmin: Double, ymin: Double, s: Double, ox: Double, oy: Double
        func p(_ x: Double, _ y: Double) -> Sketch.P { ((ox + (x - xmin) * s) / aspect, oy - (y - ymin) * s) }
        /// Drawing fraction → horizontal inches.
        func worldX(_ fx: Double) -> Double { (fx * aspect - ox) / s + xmin }
    }

    static func sample(_ span: Double, count: Int?) -> SpacingLayout {
        if let n = count, let l = EvenSpacing.layout(span: span, width: min(1.5, span / Double(max(n, 1)) * 0.5), method: .quantity(n, check: nil)).0 { return l }
        return EvenSpacing.layout(span: span, width: 1.5, method: .maxGap(4)).0!
    }

    var body: some View {
        let l = layout ?? Self.sample(rail?.run ?? 60, count: sampleCount)
        let run = rail?.run ?? l.span, rise = rail?.rise ?? 0
        let stairs = rail != nil
        let aspect = expanded ? 1.15 : 1.75
        let railH = stairs ? min(max(0.3 * run, 0.55 * rise), 0.9 * run) : 0.32 * run
        let postW = max(3.5, run * 0.035)
        let capH = postW * 0.45
        let xmin = -postW * 1.6, xmax = run + postW * 1.6 + (stairs ? run * 0.16 : 0)
        let ymin = -run * (expanded ? 0.16 : 0.13), ymax = rise + railH + capH * 3 + (expanded && stairs ? run * 0.12 : 0)
        let s = min(aspect * 0.94 / (xmax - xmin), 0.92 / (ymax - ymin))
        let f = Frame(aspect: aspect, xmin: xmin, ymin: ymin, s: s,
                      ox: (aspect - (xmax - xmin) * s) / 2, oy: 0.5 + (ymax - ymin) * s / 2)
        let ratio = stairs ? rise / max(run, 1e-9) : 0
        let steps = stairs ? max(3, Int((rise / 7.5).rounded())) : 1
        let tw = run / Double(steps), rh = stairs ? rise / Double(max(steps - 1, 1)) : 0
        let tread = { (x: Double) -> Double in
            guard stairs else { return 0 }
            return Double(min(steps - 1, max(0, Int(floor(x / tw))))) * rh
        }
        let railY = { (x: Double) -> Double in x * ratio + railH }
        let railT = max(1.2, run * 0.014)

        var labels: [DiagramLabel] = []
        let dimY = -run * 0.07
        let b = f.p(run / 2, dimY)
        if let spanKey {
            labels.append(store.inputLabel(spanKey, rail == nil ? tx("Span") : tx("Horizontal run"), b.0, b.1))
        } else {
            labels.append(store.resultLabel("span", "", b.0, b.1, real ? store.length(run) : nil, bare: true))
        }
        let z = f.p(-postW * 0.9, dimY)
        labels.append(store.resultLabel("zero", "", z.0, z.1, "0", bare: true))
        let rx = run + postW * 1.6 + run * 0.07
        if stairs {
            let r = f.p(rx, rise / 2)
            if let riseKey {
                labels.append(store.inputLabel(riseKey, tx("Rise"), r.0, r.1))
            } else {
                labels.append(store.resultLabel("rise", "", r.0, r.1, real ? store.length(rise) : nil, bare: true))
            }
        }
        if expanded, let rail, real {
            let a = f.p(run * 0.42, railY(run * 0.42) + run * 0.08)
            labels.append(store.resultLabel("sloped", tx("Along the rail"), a.0, a.1, store.length(rail.sloped)))
            let g = f.p(run * 0.12, run * 0.02 - run * 0.0)
            labels.append(store.resultLabel("angle", tx("Angle"), g.0 + 0.04, g.1 - 0.06, store.number(rail.angle, places: 1) + "°"))
        }
        if expanded, real, let i = picked, i < l.count {
            let h = markKind == 0 ? l.edge(i) : (markKind == 1 ? l.centre(i) : l.farEdge(i))
            let value = alongRail ? (rail?.along(h) ?? h) : h
            let at = alongRail ? f.p(h / 2, railY(h / 2) + run * 0.05) : f.p(h / 2, dimY - run * 0.05)
            labels.append(store.resultLabel("pick", tx("Piece {0}", "\(i + 1)"), at.0, at.1, store.length(value)))
        }

        return ToolDiagram(aspect: aspect, labels: labels, onTap: { pt in onTap?(f.worldX(pt.x)) }) { sk in
            let faint = !real
            let line = Color.brand.opacity(faint ? 0.5 : 1)
            // Stair profile (or the floor)
            if stairs {
                var pts: [Sketch.P] = [f.p(-postW * 1.6, -run * 0.02), f.p(-postW * 1.6, 0)]
                for j in 0..<steps {
                    let x0 = Double(j) * tw, y = Double(j) * rh
                    pts.append(f.p(x0, y)); pts.append(f.p(x0 + tw, y))
                    if j < steps - 1 { pts.append(f.p(x0 + tw, y + rh)) }
                }
                pts += [f.p(run + postW * 1.6, rise), f.p(run + postW * 1.6, -run * 0.02)]
                sk.fill(pts, color: Color.brand.opacity(0.06))
                sk.stroke(Array(pts.dropFirst().dropLast()), width: 1.6, color: line)
            } else {
                sk.stroke([f.p(-postW * 1.6, 0), f.p(run + postW * 1.6, 0)], width: 1.6, color: line)
            }
            // Balusters
            for i in 0..<min(l.count, 400) {
                let a = l.edge(i), c = l.centre(i), e = l.farEdge(i)
                let bottom = tread(c), top = railY(c) - railT / 2
                let quad = [f.p(a, bottom), f.p(e, bottom), f.p(e, top), f.p(a, top)]
                sk.fill(quad, color: picked == i ? Color.cyan.opacity(0.5) : Color.drawing)
                sk.stroke(quad, closed: true, width: picked == i ? 2 : 1.2, color: picked == i ? .cyan : line, record: false)
            }
            // Handrail
            let pl = -postW / 2, pr = run + postW / 2
            let railQuad = [f.p(pl, railY(pl) - railT / 2), f.p(pr, railY(pr) - railT / 2), f.p(pr, railY(pr) + railT / 2), f.p(pl, railY(pl) + railT / 2)]
            sk.fill(railQuad, color: Color.drawing)
            sk.stroke(railQuad, closed: true, width: 1.8, color: line)
            // Posts with caps
            for (x, base) in [(-postW, 0.0), (run, rise)] {
                let top = railY(x + postW / 2) + capH * 1.5
                let post = [f.p(x, base), f.p(x + postW, base), f.p(x + postW, top), f.p(x, top)]
                sk.fill(post, color: Color.drawing)
                sk.stroke(post, closed: true, width: 1.8, color: line)
                let cap = [f.p(x - postW * 0.2, top), f.p(x + postW * 1.2, top), f.p(x + postW * 1.2, top + capH), f.p(x - postW * 0.2, top + capH)]
                sk.fill(cap, color: Color.drawing)
                sk.stroke(cap, closed: true, width: 1.8, color: line)
            }
            // Span from the tape's zero
            sk.ext(f.p(0, -run * 0.01), f.p(0, dimY - run * 0.025))
            sk.ext(f.p(run, (stairs ? 0 : 0) - run * 0.01), f.p(run, dimY - run * 0.025))
            sk.dimension(f.p(0, dimY), f.p(run, dimY))
            if stairs {
                sk.ext(f.p(run + postW * 1.2, rise), f.p(rx + run * 0.02, rise))
                sk.ext(f.p(run + postW * 1.7, 0), f.p(rx + run * 0.02, 0))
                sk.dimension(f.p(rx, 0), f.p(rx, rise))
            }
            // Expanded: the picked piece's mark on its axis
            if expanded, real, let i = picked, i < l.count {
                let h = markKind == 0 ? l.edge(i) : (markKind == 1 ? l.centre(i) : l.farEdge(i))
                if alongRail {
                    let o = run * 0.035
                    sk.dimension(f.p(0, railY(0) + o), f.p(h, railY(h) + o))
                } else {
                    let y = dimY - run * 0.05
                    sk.ext(f.p(h, tread(h)), f.p(h, y - run * 0.02))
                    sk.dimension(f.p(0, y), f.p(h, y))
                }
            }
        }
    }
}

/// The preview full size: pinch and pan, rail length and angle, tap a piece to see its mark.
struct EvenSpacingExpanded: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CalculatorStore.self) private var store
    let layout: SpacingLayout?
    let rail: StairRail?
    var sampleCount: Int?
    @AppStorage("even.mark") private var markKind = 1
    @AppStorage("even.along") private var alongRail = false
    @State private var picked: Int?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                EvenSpacingPreview(layout: layout, rail: rail, real: layout != nil, sampleCount: sampleCount, expanded: true,
                                   picked: picked, alongRail: rail != nil && alongRail, markKind: markKind) { x in
                    guard let l = layout, l.count > 0 else { return }
                    let i = (0..<l.count).min { abs(l.centre($0) - x) < abs(l.centre($1) - x) }!
                    picked = abs(l.centre(i) - x) < max(l.centres, l.width) ? (picked == i ? nil : i) : nil
                }
                if rail != nil {
                    Picker(tx("Axis"), selection: $alongRail) {
                        Text(tx("Horizontal")).tag(false)
                        Text(tx("Along rail")).tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Picker(tx("Mark"), selection: $markKind) {
                    Text(tx("Near edge")).tag(0)
                    Text(tx("Centre")).tag(1)
                    Text(tx("Far edge")).tag(2)
                }
                .pickerStyle(.segmented)
                Text(picked == nil ? tx("Tap a piece to see its mark. Pinch to zoom.") : tx("Measured from the tape's zero."))
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer()
            }
            .padding()
            .navigationTitle(tx("Layout preview"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tx("Done")) { dismiss() } } }
            .background(Color.charcoal)
        }
        .tint(.brand)
        .preferredColorScheme(.dark)
    }
}
