import SwiftUI
import UIKit

// Stringer cut layout: framing square settings, the cut piece drawn to scale, end cuts, throat, stock and step marks.

struct StringerLayoutView: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("st.top") private var topRaw = TopAttachment.floorIsTread.rawValue
    @AppStorage("st.subfloorBear") private var bearsOnSubfloor = false
    @State private var flight = 0
    @State private var zoom = 0          // 0 whole, 1 bottom, 2 top
    @State private var showSteps = false
    @State private var pickedStep: Int?

    private var top: TopAttachment { TopAttachment(rawValue: topRaw) ?? .floorIsTread }

    private var fields: [ToolField] {
        var f = [ToolField(key: "stairs.tt", title: tx("Tread thickness")), ToolField(key: "stairs.board", title: tx("Stringer board depth"))]
        if top == .rim { f.append(ToolField(key: "stairs.subfloor", title: tx("Subfloor thickness"))) }
        if top == .supported {
            f += [ToolField(key: "stairs.seatdrop", title: tx("Support below the subfloor")), ToolField(key: "stairs.seatlen", title: tx("Seat length"))]
        }
        return f
    }

    var body: some View {
        let _ = (topRaw, bearsOnSubfloor)       // re-read the stair when these change
        let input = StairsTool.makeInput(store)
        if let r = StairCalc.solve(input).0 {
            let f = min(flight, r.stringers.count - 1)
            let s = r.stringers[f]
            Form {
                Section {
                    if r.stringers.count == 2 {
                        Picker(tx("Flight"), selection: $flight) {
                            Text(tx("Flight 1")).tag(0)
                            Text(tx("Flight 2")).tag(1)
                        }
                        .pickerStyle(.segmented)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tx("Framing square")).font(.caption).foregroundStyle(.secondary)
                        Text(tx("{0} rise × {1} run", store.length(s.flight.riser), store.length(s.flight.unitRun)))
                            .font(.title2.weight(.semibold).monospacedDigit()).foregroundStyle(Color.brand)
                    }
                    StringerDrawing(stringer: s, zoom: zoom, pickedStep: pickedStep)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    Picker(tx("Zoom"), selection: $zoom) {
                        Text(tx("Whole")).tag(0)
                        Text(tx("Bottom cut")).tag(1)
                        Text(tx("Top cut")).tag(2)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(tx("Orange: the stringer as cut. Dashed: finished treads and the finished steps."))
                }
                Section {
                    ResultRow(tx("Riser marks"), "\(s.flight.risers)")
                    ResultRow(tx("Tread cuts"), "\(s.flight.treads)")
                    MeasureField(title: tx("Tread thickness"), key: "stairs.tt", placeholder: tx("Not entered"))
                    if input.treadThickness == nil {
                        Text(tx("No tread thickness yet: the bottom is laid out as if the tread were 0. Enter it to cut.")).font(.footnote).foregroundStyle(.orange)
                    }
                    Picker(tx("Bottom bears on"), selection: $bearsOnSubfloor) {
                        Text(tx("Finished floor")).tag(false)
                        Text(tx("Subfloor")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    ResultRow(tx("First riser, rough (bottom cut)"), store.length(s.firstRough), highlight: true, measure: Quantity(value: s.firstRough, dimension: 1))
                    ResultRow(tx("Finished riser"), store.length(s.flight.riser), measure: Quantity(value: s.flight.riser, dimension: 1))
                } header: { Text(tx("Bottom")) }
                Section {
                    if f == r.stringers.count - 1 {
                        HStack(spacing: 8) {
                            ForEach(TopAttachment.allCases) { t in
                                Button { topRaw = t.rawValue } label: {
                                    VStack(spacing: 4) {
                                        TopCutIcon(kind: t).frame(height: 44)
                                        Text(t == .floorIsTread ? tx("Floor is the last tread") : (t == .rim ? tx("Against the rim") : tx("On a support")))
                                            .font(.caption2).multilineTextAlignment(.center).lineLimit(2)
                                    }
                                    .padding(6).frame(maxWidth: .infinity)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(top == t ? Color.brand.opacity(0.18) : Color.white.opacity(0.04)))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(top == t ? Color.brand : Color.clear, lineWidth: 1))
                                    .foregroundStyle(top == t ? Color.brand : Color.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        if top == .rim { MeasureField(title: tx("Subfloor thickness"), key: "stairs.subfloor") }
                        if top == .supported {
                            MeasureField(title: tx("Support below the subfloor"), key: "stairs.seatdrop")
                            MeasureField(title: tx("Seat length"), key: "stairs.seatlen")
                        }
                    } else {
                        Text(tx("Flight 1 ends at the landing: plumb cut against the landing frame.")).font(.footnote)
                    }
                    Text(tx(s.topCut)).font(.footnote).foregroundStyle(s.topHeight == nil ? Color.orange : Color.secondary)
                    if let t = s.topHeight {
                        ResultRow(tx("Top of stringer above its bearing"), store.length(t), measure: Quantity(value: t, dimension: 1))
                        ResultRow(tx("Top riser, rough"), store.length(t - (s.firstRough + Double(max(0, s.flight.risers - 2)) * s.flight.riser)), measure: Quantity(value: t - (s.firstRough + Double(max(0, s.flight.risers - 2)) * s.flight.riser), dimension: 1))
                    }
                } header: { Text(tx("Top")) }
                Section {
                    MeasureField(title: tx("Stringer board depth"), key: "stairs.board", placeholder: input.boardDepth.map { store.length($0) } ?? tx("Not entered"))
                    if let th = s.throat {
                        ResultRow(tx("Throat (square to the edge)"), store.length(th), highlight: true, warning: th < input.minThroat, measure: Quantity(value: th, dimension: 1))
                        if th < input.minThroat { Text(tx(StairWarning.throat.rawValue)).font(.footnote).foregroundStyle(.orange) }
                    }
                    if let stock = s.stock {
                        ResultRow(tx("Board length needed"), store.length(stock), highlight: true, measure: Quantity(value: stock, dimension: 1))
                    } else {
                        Text(tx("Board length needs the board depth and the top cut.")).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: { Text(tx("Board")) } footer: {
                    Text(tx("Throat is not a strength check. Board length is the cut piece measured along the board, before trimming allowance."))
                }
                Section {
                    DisclosureGroup(isExpanded: $showSteps) {
                        Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 6) {
                            GridRow {
                                Text(tx("Step")).gridColumnAlignment(.leading)
                                Text(tx("Across"))
                                Text(tx("Finished"))
                                Text(tx("Rough"))
                            }
                            .font(.caption).foregroundStyle(.secondary)
                            ForEach(Array(r.steps(f).enumerated()), id: \.offset) { k, st in
                                GridRow {
                                    Text(k == s.flight.risers - 1 ? (f == r.flights.count - 1 ? tx("Upper floor") : tx("Landing")) : "\(k + 1)")
                                        .gridColumnAlignment(.leading)
                                    Text(store.length(st.x))
                                    Text(store.length(st.finished))
                                    Text(store.length(st.rough + (input.bearsOnSubfloor && f == 0 ? input.lowerFinish : 0)))
                                }
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(pickedStep == k ? Color.brand : .primary)
                                .contentShape(Rectangle())
                                .onTapGesture { pickedStep = pickedStep == k ? nil : k }
                            }
                        }
                    } label: { Text(tx("Step layout")) }
                    WorkListButton(list: stepList(r, f, s, input))
                } footer: {
                    if showSteps { Text(tx("Across: from the face of the bottom riser. Heights: up from where the stringer bears. Each line from the exact layout.")) }
                }
            }
            .navigationTitle(tx("Stringer cut layout"))
            .navigationBarTitleDisplayMode(.inline)
            .charcoalBackground()
            .toolKeypad(fields)
        } else {
            Text(tx("Enter the stair measurements first.")).foregroundStyle(.secondary)
        }
    }

    /// Step marks full screen, with check-offs as each step is laid out.
    private func stepList(_ r: StairResult, _ f: Int, _ s: Stringer, _ input: StairInput) -> WorkList {
        let steps = r.steps(f)
        let items = steps.enumerated().map { k, st in
            WorkItem(id: "step\(k)", number: k == s.flight.risers - 1 ? (f == r.flights.count - 1 ? tx("Top") : tx("Landing")) : "\(k + 1)",
                     value: store.length(st.x), caption: tx("Across"),
                     details: [WorkItem.Detail(name: tx("Finished"), value: store.length(st.finished)),
                               WorkItem.Detail(name: tx("Rough"), value: store.length(st.rough + (input.bearsOnSubfloor && f == 0 ? input.lowerFinish : 0)))])
        }
        let text = ([tx("Step layout"), tx("Across: from the face of the bottom riser. Heights: up from where the stringer bears.")]
                    + items.map { $0.number + "\t" + $0.value + "\t" + $0.details.map(\.value).joined(separator: "\t") }).joined(separator: "\n")
        return WorkList(title: tx("Step layout"), reference: tx("Across: from the face of the bottom riser. Heights: up from where the stringer bears."),
                        items: items, text: text, storageKey: WorkList.key("stairs", steps.map { "\($0.x)/\($0.rough)" } + ["\(f)"]))
    }

}

/// The stringer to scale: cut outline (orange), finished treads (dashed), throat, framing-square triangle.
struct StringerDrawing: View {
    @Environment(CalculatorStore.self) private var store
    let stringer: Stringer
    let zoom: Int
    let pickedStep: Int?
    let aspect = 1.6

    var body: some View {
        let s = stringer, f = s.flight
        let outline = s.outline ?? s.profile
        let xs = outline.map(\.0), ys = outline.map(\.1)
        var minX = (xs.min() ?? 0) - f.unitRun * 0.3, maxX = (xs.max() ?? 1) + f.unitRun * 0.3
        var minY = min(0, ys.min() ?? 0) - f.riser * 0.4, maxY = (ys.max() ?? 1) + f.riser * 0.8
        if zoom == 1 { maxX = minX + f.unitRun * 2.6; maxY = minY + f.riser * 2.8 }
        if zoom == 2 { minX = maxX - f.unitRun * 2.6; minY = maxY - f.riser * 3.2 }
        let sc = min(aspect * 0.86 / (maxX - minX), 0.86 / (maxY - minY))
        let ox = (aspect - (maxX - minX) * sc) / 2 - minX * sc, oy = 0.5 + (maxY + minY) / 2 * sc
        func p(_ x: Double, _ y: Double) -> Sketch.P { ((ox + x * sc) / aspect, oy - y * sc) }
        let t = s.treadThickness
        let riseLbl = p(f.unitRun * 1 + f.unitRun * 0.18, s.firstRough + f.riser * 0.5)
        let runLbl = p(f.unitRun * 1.5, s.firstRough + f.riser + f.riser * 0.35)
        let firstLbl = p(-f.unitRun * 0.22, s.firstRough / 2)
        var labels = [store.resultLabel("r", "", riseLbl.0, riseLbl.1, store.length(f.riser), bare: true),
                      store.resultLabel("u", "", runLbl.0, runLbl.1, store.length(f.unitRun), bare: true),
                      store.resultLabel("f", "", firstLbl.0, firstLbl.1, store.length(s.firstRough), bare: true)]
        if let th = s.throat, let e = s.lowerEdge {
            let mx = f.unitRun * Double(max(1, f.treads / 2))
            let inner = (mx, s.firstRough + (mx / f.unitRun - 1) * f.riser)
            let along = (e.slope * inner.0 + e.offset)
            let mid = p(inner.0 + f.unitRun * 0.2, (inner.1 + along) / 2 - f.riser * 0.2)
            labels.append(store.resultLabel("throat", tx("Throat"), mid.0, mid.1, store.length(th)))
        }
        return ToolDiagram(aspect: aspect, labels: labels) { sk in
            let pts = outline.map { p($0.0, $0.1) }
            sk.fill(pts, color: Color.brand.opacity(0.2))
            sk.stroke(pts, closed: s.outline != nil, width: 2)
            if s.outline == nil, let e = s.lowerEdge {
                // Board edge without a top cut yet.
                let x1 = Double(f.treads) * f.unitRun
                sk.stroke([p(max(0, -e.offset / e.slope), 0), p(x1, e.slope * x1 + e.offset)], width: 1.2, color: Color.brand.opacity(0.6), dashed: true)
            }
            // Finished treads (thickness) and nosing line.
            for k in 1..<f.risers {
                let y = s.firstRough + Double(k - 1) * f.riser
                let x0 = Double(k - 1) * f.unitRun, x1 = Double(k) * f.unitRun
                let box = [p(x0, y), p(x1, y), p(x1, y + t), p(x0, y + t)]
                sk.stroke(box, closed: true, width: pickedStep == k - 1 ? 2 : 1, color: pickedStep == k - 1 ? Color.brand : Color.white.opacity(0.6), dashed: true, record: false)
            }
            sk.stroke([p(-f.unitRun * 0.3, 0), p(f.unitRun * 1.2, 0)], width: 1.5, color: Color.white.opacity(0.5), record: false)
            // Framing square triangle on the second step.
            if f.risers >= 3 {
                let y = s.firstRough + f.riser
                sk.dimension(p(f.unitRun * 1, y + f.riser * 0.2), p(f.unitRun * 2, y + f.riser * 0.2))
            }
            sk.dimension(p(f.unitRun * 1 + f.unitRun * 0.08, s.firstRough), p(f.unitRun * 1 + f.unitRun * 0.08, s.firstRough + f.riser))
            sk.dimension(p(-f.unitRun * 0.12, 0), p(-f.unitRun * 0.12, s.firstRough))
            if let e = s.lowerEdge, s.throat != nil {
                let mx = f.unitRun * Double(max(1, f.treads / 2))
                let inner = (mx, s.firstRough + (mx / f.unitRun - 1) * f.riser)
                // Perpendicular from the inner corner to the back edge.
                let len = f.stepPitch
                let nx = f.riser / len, ny = -f.unitRun / len
                let d = (inner.1 - (e.slope * inner.0 + e.offset)) * f.unitRun / len
                sk.stroke([p(inner.0, inner.1), p(inner.0 + nx * d, inner.1 + ny * d)], width: 1.5, color: .green, record: false)
            }
        }
    }
}

/// Little side views of the three top attachments.
struct TopCutIcon: View {
    let kind: TopAttachment
    var body: some View {
        Canvas { c, size in
            let w = size.width, h = size.height
            var floor = Path()
            floor.addRect(CGRect(x: w * 0.55, y: h * 0.18, width: w * 0.45, height: h * 0.16))
            c.fill(floor, with: .color(.gray.opacity(0.5)))
            var str = Path()
            let topY: CGFloat = kind == .floorIsTread ? h * 0.18 : (kind == .rim ? h * 0.34 : h * 0.5)
            str.move(to: CGPoint(x: w * 0.05, y: h * 0.95))
            str.addLine(to: CGPoint(x: w * 0.55, y: topY))
            if kind == .supported {
                str.addLine(to: CGPoint(x: w * 0.72, y: topY))
                var beam = Path()
                beam.addRect(CGRect(x: w * 0.55, y: topY, width: w * 0.2, height: h * 0.3))
                c.stroke(beam, with: .color(.gray), lineWidth: 1)
            } else {
                var rim = Path()
                rim.addRect(CGRect(x: w * 0.55, y: h * 0.34, width: w * 0.08, height: h * 0.4))
                c.stroke(rim, with: .color(.gray), lineWidth: 1)
            }
            c.stroke(str, with: .foreground, lineWidth: 2)
        }
    }
}

// MARK: Cutting sheet (white, printable)

enum StairSheet {
    @MainActor
    static func pdf(_ r: StairResult, store: CalculatorStore) -> URL? {
        let view = StairSheetView(r: r, store: store).frame(width: 612)
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(width: 612, height: nil)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(tx("Stair cutting sheet") + ".pdf")
        var ok = false
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            ctx.beginPDFPage(nil)
            draw(ctx)
            ctx.endPDFPage()
            ctx.closePDF()
            ok = true
        }
        return ok ? url : nil
    }
}

private struct StairSheetView: View {
    let r: StairResult
    let store: CalculatorStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tx("Stair cutting sheet")).font(.title2.bold())
            Text(kindName).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                row(tx("Total finished rise"), store.length(r.finishedRise))
                row(tx("Risers · treads"), "\(r.risers) · \(r.treads)")
                row(tx("Riser height"), store.length(r.riser))
                row(tx("Unit run"), store.length(r.unitRun))
                if r.input.nosing > 0 { row(tx("Tread depth (unit run + nosing)"), store.length(r.treadDepth)) }
                row(tx("Stair angle"), store.number(r.angle, places: 2) + "°")
                row(r.flights.count == 1 ? tx("Total run") : tx("Footprint"), r.flights.count == 1 ? store.length(r.totalRun)
                    : store.length(r.footprint.x) + " × " + store.length(r.footprint.y))
                if let le = r.landingElevation { row(tx("Landing height"), store.length(le) + " · " + tx("depth") + " " + store.length(r.input.landingDepth)) }
            }
            .font(.callout)
            SheetElevation(r: r).frame(height: 190)
            ForEach(Array(r.stringers.enumerated()), id: \.offset) { idx, s in
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.stringers.count == 1 ? tx("Stringer") : tx("Flight {0} stringer", "\(idx + 1)")).font(.headline)
                    Text(tx("Framing square") + ": " + tx("{0} rise × {1} run", store.length(s.flight.riser), store.length(s.flight.unitRun)))
                    Text(tx("First riser, rough (bottom cut)") + ": " + store.length(s.firstRough) + " · " + tx("Tread thickness") + ": "
                         + (r.input.treadThickness.map { store.length($0) } ?? tx("Not entered")))
                    Text(tx("Top") + ": " + tx(s.topCut) + (s.topHeight.map { " (" + store.length($0) + ")" } ?? ""))
                    if let th = s.throat { Text(tx("Throat (square to the edge)") + ": " + store.length(th)) }
                    if let st = s.stock { Text(tx("Board length needed") + ": " + store.length(st)) }
                    Text(r.steps(idx).enumerated().map { k, p in "\(k + 1): " + store.length(p.x) + " / " + store.length(p.finished) }.joined(separator: "   "))
                        .font(.caption)
                }
                .font(.callout)
            }
            if !r.warnings.isEmpty {
                Text(r.warnings.map { tx($0.rawValue) }.joined(separator: "\n")).font(.callout).foregroundStyle(.red)
            }
            Text(tx("Layout from the entered dimensions. Not a structural design; check local code.")).font(.caption).foregroundStyle(.gray)
        }
        .padding(36)
        .foregroundStyle(.black)
        .background(.white)
    }

    private var kindName: String {
        switch r.input.kind {
        case .straight: return tx("Straight")
        case .landing: return tx("Landing")
        case .lShaped: return tx("L-shaped")
        case .uShaped: return tx("U-shaped")
        }
    }



    private func row(_ a: String, _ b: String) -> some View {
        GridRow { Text(a).foregroundStyle(.gray); Text(b).bold() }
    }
}

/// Black-on-white elevation for the sheet.
private struct SheetElevation: View {
    let r: StairResult
    var body: some View {
        Canvas { c, size in
            var x0s: [Double] = [0]
            if r.flights.count == 2 { x0s.append(r.flights[0].run + r.input.landingDepth) }
            let total = (x0s.last ?? 0) + r.flights.last!.run
            let sc = min(size.width * 0.9 / max(total, 1), size.height * 0.85 / r.finishedRise)
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: 20 + x * sc, y: size.height - 10 - y * sc) }
            var path = Path()
            for (idx, f) in r.flights.enumerated() {
                let x0 = x0s[idx]
                path.move(to: p(x0, f.base))
                for k in 1...f.risers {
                    let x = x0 + Double(k - 1) * f.unitRun
                    path.addLine(to: p(x, f.base + Double(k) * f.riser))
                    if k < f.risers { path.addLine(to: p(x + f.unitRun, f.base + Double(k) * f.riser)) }
                }
                if idx == 0, r.flights.count == 2 { path.addLine(to: p(x0s[1], f.rise)) }
            }
            c.stroke(path, with: .color(.black), lineWidth: 1.5)
        }
    }
}
