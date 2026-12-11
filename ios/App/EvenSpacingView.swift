import SwiftUI
import UIKit

// Even spacing: level runs and stair railings, by max gap or a set number of pieces, with layout marks.
// Every number and the drawing come from EvenSpacing.layout and StairRail.

struct EvenSpacingTool: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("even.stairs") private var stairs = false
    @AppStorage("even.fixed") private var fixed = false
    @AppStorage("even.qty") private var quantity = 10
    @AppStorage("even.check") private var checkMax = false
    @AppStorage("even.given") private var givenRaw = StairRail.Given.runRise.rawValue
    @AppStorage("even.along") private var alongRail = false
    @AppStorage("even.mark") private var markKind = 1          // 0 edge, 1 centre, 2 far edge
    @AppStorage("even.flush") private var flush = false
    @State private var showMore = false
    @State private var showMarks = false
    @State private var showOptions = false
    @State private var picked: Int?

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
        let method: EvenSpacing.Method = fixed ? .quantity(quantity, check: checkMax ? v("even.gap") : nil) : .maxGap(v("even.gap") ?? 0)
        return EvenSpacing.layout(span: span, width: v("even.width"), method: method, flush: flush)
    }

    private var fields: [ToolField] {
        var f: [ToolField] = []
        if stairs {
            switch given {
            case .runRise: f += [ToolField(key: "even.run", title: tx("Horizontal run")), ToolField(key: "even.rise", title: tx("Rise"))]
            case .slopedAngle: f += [ToolField(key: "even.sloped", title: tx("Along the rail")), ToolField(key: "even.angle", title: tx("Angle"), kind: .number)]
            case .slopedRise: f += [ToolField(key: "even.sloped", title: tx("Along the rail")), ToolField(key: "even.rise", title: tx("Rise"))]
            case .runAngle: f += [ToolField(key: "even.run", title: tx("Horizontal run")), ToolField(key: "even.angle", title: tx("Angle"), kind: .number)]
            }
        } else {
            f.append(ToolField(key: "even.length", title: tx("Between posts")))
        }
        f.append(ToolField(key: "even.width", title: tx("Piece width")))
        if !fixed || checkMax { f.append(ToolField(key: "even.gap", title: tx("Max gap"))) }
        return f
    }

    /// Horizontal → what's shown (along the rail on stairs when picked).
    private func shown(_ x: Double) -> Double { stairs && alongRail ? (rail?.along(x) ?? x) : x }

    var body: some View {
        let (l, issue) = calc
        let anyTyped = fields.contains { v($0.key) != nil }
        Form {
            if let l {
                Section {
                    AnswerCard(items: [AnswerItem(label: tx("Pieces"), value: "\(l.count)", big: true),
                                       AnswerItem(label: tx("Clear gap"), value: store.length(l.gap), big: true),
                                       AnswerItem(label: tx("On centre"), value: store.length(l.centres))],
                               share: tx("{0} pieces, {1} gap, {2} on centre", "\(l.count)", store.length(l.gap), store.length(l.centres)), shareTitle: tx("Copy all"))
                }
            }
            Section {
                SystemPicker()
                Picker(tx("Where"), selection: $stairs) {
                    Text(tx("Level")).tag(false)
                    Text(tx("Stairs")).tag(true)
                }
                .pickerStyle(.segmented)
                SpacingDiagram(layout: l, rail: stairs ? (rail ?? StairRail(run: 48, rise: 36)) : nil, real: l != nil,
                               stairs: stairs, given: given, picked: picked, sampleCount: fixed ? quantity : nil)
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                Picker(tx("Method"), selection: $fixed) {
                    Text(tx("Max gap")).tag(false)
                    Text(tx("Fixed quantity")).tag(true)
                }
                .pickerStyle(.segmented)
            }
            Section {
                if stairs {
                    Picker(tx("Measured"), selection: $givenRaw) {
                        Text(tx("Run + rise")).tag(StairRail.Given.runRise.rawValue)
                        Text(tx("Rail + angle")).tag(StairRail.Given.slopedAngle.rawValue)
                        Text(tx("Rail + rise")).tag(StairRail.Given.slopedRise.rawValue)
                        Text(tx("Run + angle")).tag(StairRail.Given.runAngle.rawValue)
                    }
                    .pickerStyle(.menu)
                }
                ForEach(fields.filter { $0.key != "even.gap" }, id: \.key) { f in
                    MeasureField(title: f.title, key: f.key, kind: f.kind, suffix: f.kind == .number ? "°" : "")
                }
                if fixed {
                    QuantityStepper(tx("Pieces: {0}", "\(quantity)"), value: $quantity, in: flush ? 2...999 : 0...999)
                    Toggle(tx("Check a max gap"), isOn: $checkMax)
                }
                if !fixed || checkMax {
                    MeasureField(title: stairs ? tx("Max gap (level)") : tx("Max gap"), key: "even.gap")
                    HStack(spacing: 8) {
                        ForEach(store.isMetric ? [100.0 / 25.4] : [4.0], id: \.self) { g in
                            Button(store.length(g)) { store.endEdit(); store.toolValues["even.gap"] = Quantity(value: g, dimension: 1) }
                                .buttonStyle(.bordered).tint(.brand).controlSize(.small)
                        }
                        Text(tx("Use your local code's limit.")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let issue, anyTyped, issue != .missingSpan || stairs {
                    if issue != .missingWidth && issue != .missingSpan {
                        Label(tx(issue.rawValue), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            if let l { results(l) }
            if let l, l.count > 0 { marks(l) }
            options
        }
        .navigationTitle(tx("Even spacing"))
        .charcoalBackground()
        .toolKeypad(fields)
        .onDisappear { store.toolEdit = nil }
    }

    // MARK: Results

    private func results(_ l: SpacingLayout) -> some View {
        Section {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    big(tx("Pieces"), "\(l.count)")
                    big(stairs && alongRail ? tx("Gap (level)") : tx("Clear gap"), store.length(l.gap))
                }
                GridRow {
                    small(tx("On centre"), store.length(shown(l.centres)))
                    small(tx("First centre"), l.firstCentre.map { store.length(shown($0)) } ?? "—")
                }
            }
            .padding(.vertical, 4)
            if stairs {
                Picker(tx("Measured"), selection: $alongRail) {
                    Text(tx("Horizontal")).tag(false)
                    Text(tx("Along rail")).tag(true)
                }
                .pickerStyle(.segmented)
            }
            status(l)
            DisclosureGroup(isExpanded: $showMore) {
                ResultRow(tx("Gaps"), "\(l.gaps)")
                if l.count > 0 {
                    ResultRow(tx("First edge"), store.length(shown(l.edge(0))), measure: Quantity(value: shown(l.edge(0)), dimension: 1))
                    ResultRow(tx("Last centre"), store.length(shown(l.lastCentre ?? 0)), measure: Quantity(value: shown(l.lastCentre ?? 0), dimension: 1))
                }
                ResultRow(tx("Width taken by pieces"), store.length(l.occupied), measure: Quantity(value: l.occupied, dimension: 1))
                ResultRow(tx("Open space"), store.length(l.open), measure: Quantity(value: l.open, dimension: 1))
                if stairs, let r = rail {
                    ResultRow(tx("Along the rail"), store.length(r.sloped), measure: Quantity(value: r.sloped, dimension: 1))
                    ResultRow(tx("Angle"), store.number(r.angle, places: 2) + "°")
                    ResultRow(tx("Run"), store.length(r.run), measure: Quantity(value: r.run, dimension: 1))
                    ResultRow(tx("Rise"), store.length(r.rise), measure: Quantity(value: r.rise, dimension: 1))
                    ResultRow(tx("Gap along the rail"), store.length(r.along(l.gap)), measure: Quantity(value: r.along(l.gap), dimension: 1))
                    ResultRow(tx("Piece along the rail"), store.length(r.along(l.width)), measure: Quantity(value: r.along(l.width), dimension: 1))
                }
            } label: { Text(tx("More")) }
        } header: {
            Text(tx("Result"))
        } footer: {
            if stairs { Text(alongRail ? tx("Along rail: measured on the slope of the rail.") : tx("Horizontal: measured level.")) }
        }
    }

    private func big(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.semibold).monospacedDigit()).foregroundStyle(Color.brand)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contextMenu { Button(tx("Copy"), systemImage: "doc.on.doc") { UIPasteboard.general.string = value } }
    }

    private func small(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.body.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contextMenu { Button(tx("Copy"), systemImage: "doc.on.doc") { UIPasteboard.general.string = value } }
    }

    @ViewBuilder private func status(_ l: SpacingLayout) -> some View {
        let step = store.isMetric ? 1 / 25.4 : 1 / Double(store.precision)
        if let m = l.maxGap {
            if !l.withinMax {
                Label(tx("Over the max gap you entered."), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                // The fewest pieces that keep every gap within it, from the same exact numbers.
                if fixed, let fix = EvenSpacing.layout(span: l.span, width: l.width, method: .maxGap(m), flush: l.flush).0, fix.count > l.count {
                    Button(tx("Use {0} pieces (gap {1})", "\(fix.count)", store.length(fix.gap))) { quantity = fix.count }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                }
            } else if l.count > 0, EvenSpacing.rounded(l, step: step).largestGap > m + 1e-9 {
                Label(tx("Rounded marks can leave a gap over your max. Use a finer precision or measure exactly."),
                      systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
            } else {
                Label(tx("Within the max gap you entered"), systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.green)
            }
        }
        if l.count == 0 {
            Text(tx("The opening is already under your max: no pieces needed for spacing.")).font(.footnote).foregroundStyle(.secondary)
        }
    }

    // MARK: Layout marks

    private func markValue(_ l: SpacingLayout, _ i: Int) -> Double {
        shown(markKind == 0 ? l.edge(i) : (markKind == 1 ? l.centre(i) : l.farEdge(i)))
    }

    private func marks(_ l: SpacingLayout) -> some View {
        Section {
            DisclosureGroup(isExpanded: $showMarks) {
                Picker(tx("Mark"), selection: $markKind) {
                    Text(tx("Edge")).tag(0)
                    Text(tx("Centre")).tag(1)
                    Text(tx("Far edge")).tag(2)
                }
                .pickerStyle(.segmented)
                ForEach(0..<min(l.count, 500), id: \.self) { i in
                    Button {
                        picked = picked == i ? nil : i
                    } label: {
                        HStack {
                            Text("\(i + 1)").foregroundStyle(.secondary).monospacedDigit().frame(width: 36, alignment: .leading)
                            Spacer()
                            Text(store.length(markValue(l, i))).monospacedDigit()
                                .foregroundStyle(picked == i ? Color.brand : .primary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Button(tx("Copy the marks"), systemImage: "doc.on.doc") {
                    let lines = (0..<l.count).map { "\($0 + 1)\t" + store.length(markValue(l, $0)) }
                    UIPasteboard.general.string = lines.joined(separator: "\n")
                }
            } label: { Text(tx("Layout marks")) }
            WorkListButton(list: workList(l))
        } footer: {
            if showMarks {
                Text(stairs && alongRail ? tx("All from the start post, along the rail. Each mark is worked out on its own, never added up.")
                     : tx("All from the start post. Each mark is worked out on its own, never added up."))
            }
        }
    }

    /// The marks full screen, with check-offs.
    private func workList(_ l: SpacingLayout) -> WorkList {
        let kind = [tx("Edge"), tx("Centre"), tx("Far edge")][min(max(markKind, 0), 2)]
        let reference = (stairs && alongRail ? tx("From the start post, along the rail") : tx("From the start post")) + " · " + kind
        let items = (0..<min(l.count, 500)).map { i in
            WorkItem(id: "p\(i)", number: "\(i + 1)", value: store.length(markValue(l, i)), caption: kind,
                     details: markKind == 1 ? [] : [WorkItem.Detail(name: tx("Centre"), value: store.length(shown(l.centre(i))))])
        }
        let text = ([tx("Even spacing"), reference] + items.map { $0.number + "\t" + $0.value }).joined(separator: "\n")
        return WorkList(title: tx("Layout marks"), reference: reference, items: items, text: text,
                        storageKey: WorkList.key("even", [String(l.span), String(l.width), String(l.count), String(l.flush)]))
    }

    private var options: some View {
        Section {
            DisclosureGroup(isExpanded: $showOptions) {
                Picker(tx("Ends"), selection: $flush) {
                    Text(tx("Equal end gaps")).tag(false)
                    Text(tx("Flush ends")).tag(true)
                }
                .pickerStyle(.segmented)
            } label: { Text(tx("Layout options")) }
        } footer: {
            Text(tx("Checks spacing only, not railing strength, height or code."))
        }
    }
}

/// Posts, rails and the pieces at their real positions; stairs at their real slope.
struct SpacingDiagram: View {
    @Environment(CalculatorStore.self) private var store
    let layout: SpacingLayout?
    let rail: StairRail?
    let real: Bool
    let stairs: Bool
    let given: StairRail.Given
    let picked: Int?
    /// Fixed quantity: the illustration shows that many pieces even before the sizes are in.
    var sampleCount: Int? = nil
    let aspect = 1.6

    var body: some View {
        let sampleSpan = rail?.run ?? 60
        let sample = sampleCount.flatMap { n in
            EvenSpacing.layout(span: sampleSpan, width: min(1.5, sampleSpan / Double(max(n, 1)) * 0.5), method: .quantity(n, check: nil)).0
        } ?? EvenSpacing.layout(span: sampleSpan, width: 1.5, method: .maxGap(4)).0!
        let l = layout ?? sample
        let run = rail?.run ?? l.span, rise = rail?.rise ?? 0
        let ratio = rise / max(run, 1e-9)
        // Uniform scale: rails at their real slope; pieces stand a set height above the bottom rail.
        let tall = stairs ? max(rise, 1e-9) + 0.45 * (run * run + rise * rise).squareRoot() * 0.6 : run * 0.42
        let s = min(aspect * 0.78 / run, 0.66 / tall)
        let ox = (aspect - run * s) / 2, baseY = 0.5 + tall * s / 2
        let pieceH = stairs ? 0.45 * (run * run + rise * rise).squareRoot() * 0.6 : run * 0.36
        func p(_ x: Double, _ y: Double) -> Sketch.P { ((ox + x * s) / aspect, baseY - y * s) }
        let yBottom = { (x: Double) in x * ratio }
        var labels: [DiagramLabel] = []
        let bottom = p(run / 2, -run * 0.09)
        if stairs {
            switch given {
            case .runRise, .runAngle: labels.append(store.inputLabel("even.run", tx("Horizontal run"), bottom.0, bottom.1))
            default: labels.append(store.resultLabel("run", tx("Run"), bottom.0, bottom.1, real ? store.length(run) : nil, bare: true))
            }
            let riseAt = p(run + run * 0.08, rise / 2)
            if given == .runRise || given == .slopedRise {
                labels.append(store.inputLabel("even.rise", tx("Rise"), riseAt.0, riseAt.1))
            } else {
                labels.append(store.resultLabel("rise", tx("Rise"), riseAt.0, riseAt.1, real ? store.length(rise) : nil, bare: true))
            }
            let slopeAt = p(run * 0.42, run * 0.42 * ratio + pieceH + run * 0.08)
            if given == .slopedAngle || given == .slopedRise {
                labels.append(store.inputLabel("even.sloped", tx("Along the rail"), slopeAt.0, slopeAt.1))
            } else {
                labels.append(store.resultLabel("sloped", tx("Along the rail"), slopeAt.0, slopeAt.1, real ? rail.map { store.length($0.sloped) } : nil, bare: true))
            }
        } else {
            labels.append(store.inputLabel("even.length", tx("Between posts"), bottom.0, bottom.1))
        }
        if l.count > 0 {
            let gx = l.flush ? l.farEdge(0) + l.gap / 2 : l.gap / 2
            let gp = p(gx, yBottom(gx) + pieceH + run * 0.06)
            labels.append(store.resultLabel("gap", tx("Gap"), gp.0, gp.1, real ? store.length(l.gap) : nil, bare: true))
        }
        // Where each piece goes: its near edge from the start, above the top rail (staggered when they're close).
        if real, l.count > 0, l.count <= 60 {
            let rows = l.count > 16 ? 3 : (l.count > 6 ? 2 : 1)
            for i in 0..<l.count {
                let x = l.edge(i)
                let at = p(x + l.width / 2, yBottom(x) + pieceH + run * (0.14 + 0.07 * Double(i % rows)))
                labels.append(store.resultLabel("pos\(i)", "", at.0, at.1, store.length(x), bare: true))
            }
        }
        let countAt = p(run / 2, (stairs ? rise / 2 : 0) + pieceH * 0.5)
        labels.append(store.resultLabel("count", tx("Pieces"), countAt.0, countAt.1, real ? "\(l.count)" : nil))

        return ToolDiagram(aspect: aspect, labels: labels) { sk in
            let postW = max(run * 0.025, 1)
            let top = { (x: Double) in yBottom(x) + pieceH }
            // Posts
            for x in [-postW, run] {
                let y0 = (x < 0 ? 0 : rise) - run * 0.02, y1 = (x < 0 ? 0 : rise) + pieceH + run * 0.06
                sk.fill([p(x, y0), p(x + postW, y0), p(x + postW, y1), p(x, y1)], color: Color.brand.opacity(0.18))
                sk.stroke([p(x, y0), p(x + postW, y0), p(x + postW, y1), p(x, y1)], closed: true, width: 1.5)
            }
            // Rails
            let railT = pieceH * 0.06
            for y in [0.0, pieceH] {
                let quad = [p(0, y - railT / 2), p(run, run * ratio + y - railT / 2), p(run, run * ratio + y + railT / 2), p(0, y + railT / 2)]
                sk.fill(quad, color: Color.brand.opacity(0.12))
                sk.stroke(quad, closed: true, width: 1.2)
            }
            // Pieces (vertical), cut to the rails
            for i in 0..<min(l.count, 400) {
                let a = l.edge(i), b = l.farEdge(i)
                let quad = [p(a, yBottom(a) + railT / 2), p(b, yBottom(b) + railT / 2), p(b, top(b) - railT / 2), p(a, top(a) - railT / 2)]
                sk.fill(quad, color: Color.brand.opacity(picked == i ? 0.7 : 0.25))
                sk.stroke(quad, closed: true, width: picked == i ? 2 : 1, record: false)
            }
            // Measurements
            let dy = -run * 0.09
            sk.ext(p(0, -run * 0.02), p(0, dy - run * 0.02))
            sk.ext(p(run, (stairs ? 0 : 0) - run * 0.02), p(run, dy - run * 0.02))
            sk.dimension(p(0, dy), p(run, dy))
            if stairs {
                let rx = run + run * 0.08
                sk.ext(p(run + postW, rise), p(rx + run * 0.02, rise))
                sk.ext(p(run * 0.0 + run, 0), p(rx + run * 0.02, 0))
                sk.dimension(p(rx, 0), p(rx, rise))
                let off = pieceH + run * 0.08
                sk.dimension(p(0, off), p(run, rise + off))
            }
            if l.count > 0 {
                let a = l.flush ? l.farEdge(0) : 0.0, b = l.flush ? l.edge(1) : l.edge(0)
                let y = pieceH + run * 0.035
                sk.dimension(p(a, yBottom(a) + y), p(b, yBottom(b) + y))
            }
        }
    }
}
