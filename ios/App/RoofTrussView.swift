import SwiftUI
import UniformTypeIdentifiers

// Trusses: identify the type, see the roof's truss geometry (outline only), lay out the placement schedule
// (T01, T02…) with check-offs, and keep the approved schedule and drawings with the roof. Never a truss design.

extension TrussKind {
    var title: String {
        switch self {
        case .kingPost: return tx("King post")
        case .queenPost: return tx("Queen post")
        case .fink: return tx("Fink / W")
        case .howe: return tx("Howe")
        case .scissor: return tx("Scissor")
        case .attic: return tx("Attic")
        case .mono: return tx("Mono")
        case .gambrel: return tx("Gambrel")
        case .raisedHeel: return tx("Raised heel")
        }
    }
}

/// A truss silhouette, for telling types apart (not a web layout to build from).
struct TrussIcon: View {
    let kind: TrussKind
    var body: some View {
        Canvas { c, size in
            let w = size.width, h = size.height
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: w * x, y: h * y) }
            var path = Path()
            func l(_ pts: [(Double, Double)]) { path.addLines(pts.map { p($0.0, $0.1) }) }
            func m(_ a: (Double, Double), _ b: (Double, Double)) { path.move(to: p(a.0, a.1)); path.addLine(to: p(b.0, b.1)) }
            switch kind {
            case .kingPost: l([(0.05, 0.9), (0.5, 0.15), (0.95, 0.9), (0.05, 0.9)]); m((0.5, 0.15), (0.5, 0.9))
            case .queenPost: l([(0.05, 0.9), (0.5, 0.15), (0.95, 0.9), (0.05, 0.9)]); m((0.3, 0.48), (0.7, 0.48)); m((0.3, 0.48), (0.3, 0.9)); m((0.7, 0.48), (0.7, 0.9))
            case .fink: l([(0.05, 0.9), (0.5, 0.15), (0.95, 0.9), (0.05, 0.9)]); m((0.27, 0.53), (0.4, 0.9)); m((0.4, 0.9), (0.5, 0.15)); m((0.5, 0.15), (0.6, 0.9)); m((0.6, 0.9), (0.73, 0.53))
            case .howe: l([(0.05, 0.9), (0.5, 0.15), (0.95, 0.9), (0.05, 0.9)]); m((0.5, 0.15), (0.5, 0.9)); m((0.27, 0.53), (0.27, 0.9)); m((0.73, 0.53), (0.73, 0.9)); m((0.27, 0.53), (0.5, 0.9)); m((0.73, 0.53), (0.5, 0.9))
            case .scissor: l([(0.05, 0.9), (0.5, 0.15), (0.95, 0.9), (0.5, 0.55), (0.05, 0.9)]); m((0.5, 0.15), (0.5, 0.55))
            case .attic: l([(0.05, 0.9), (0.5, 0.15), (0.95, 0.9), (0.05, 0.9)]); m((0.3, 0.48), (0.7, 0.48)); m((0.3, 0.48), (0.3, 0.9)); m((0.7, 0.48), (0.7, 0.9))
            case .mono: l([(0.05, 0.9), (0.95, 0.15), (0.95, 0.9), (0.05, 0.9)])
            case .gambrel: l([(0.05, 0.9), (0.18, 0.4), (0.5, 0.15), (0.82, 0.4), (0.95, 0.9), (0.05, 0.9)])
            case .raisedHeel: l([(0.05, 0.9), (0.05, 0.65), (0.5, 0.15), (0.95, 0.65), (0.95, 0.9), (0.05, 0.9)])
            }
            c.stroke(path, with: .color(.brand), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        }
    }
}

struct RoofTrussView: View {
    @Environment(CalculatorStore.self) private var store
    let projectID: UUID
    @State private var attaching = false
    @State private var loaded = false

    private var project: RoofProject? { store.roofProjects.first { $0.id == projectID } }
    private var plan: TrussPlan { project?.trusses ?? TrussPlan() }
    private func v(_ k: String) -> Double? { store.toolValues[k]?.value }
    private func set(_ change: (inout TrussPlan) -> Void) { store.updateRoof(projectID) { change(&$0.trusses) } }

    var body: some View {
        let model = project.flatMap { RoofModel.make($0.inputs).0 }
        Form {
            library
            if let model, [.gable, .asymGable, .shed, .gambrel].contains(model.inputs.template) {
                geometry(model)
                placement(model)
            } else if model != nil {
                Section { Text(tx("Truss placement here is for gable, single-slope and gambrel roofs. For other shapes, follow the manufacturer's placement plan.")).foregroundStyle(.secondary) }
            }
            approved
        }
        .navigationTitle(tx("Trusses"))
        .charcoalBackground()
        .toolKeypad([ToolField(key: "rt.sp", title: tx("Spacing")), ToolField(key: "rt.first", title: tx("First truss centre")),
                     ToolField(key: "rt.heel", title: tx("Heel height (from the approved drawing)"))])
        .onAppear {
            guard !loaded else { return }
            loaded = true
            for (k, val) in [("rt.sp", plan.spacing), ("rt.first", plan.firstCentre), ("rt.heel", plan.heel)] {
                store.toolValues[k] = val.map { Quantity(value: $0, dimension: 1) }
            }
        }
        .onChange(of: v("rt.sp")) { _, x in set { $0.spacing = x } }
        .onChange(of: v("rt.first")) { _, x in set { $0.firstCentre = x } }
        .onChange(of: v("rt.heel")) { _, x in set { $0.heel = x } }
        .fileImporter(isPresented: $attaching, allowedContentTypes: [.pdf, .image]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), let b = BlueprintFiles.save(data, name: url.deletingPathExtension().lastPathComponent, ext: url.pathExtension.isEmpty ? "pdf" : url.pathExtension) {
                set { $0.drawings.append(b) }
            }
        }
        .onDisappear { store.toolEdit = nil }
    }

    private var library: some View {
        Section {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(TrussKind.allCases) { k in
                    Button { set { $0.kind = k } } label: {
                        VStack(spacing: 4) {
                            TrussIcon(kind: k).frame(height: 34)
                            Text(k.title).font(.caption2).foregroundStyle(plan.kind == k ? Color.brand : .secondary).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .padding(6)
                        .background(plan.kind == k ? Color.brand.opacity(0.15) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))
        } header: { Text(tx("Type")) } footer: {
            Text(tx("For identification only. Webs, plates, lumber grades and connections come from the approved truss drawings, never from a span and a pitch. Never cut, notch or drill a truss without the maker's or engineer's approval."))
        }
    }

    private func geometry(_ m: RoofModel) -> some View {
        let heel = plan.heel ?? 0
        return Section {
            CopyRow(title: tx("Span (outside of walls)"), value: store.length(m.width))
            CopyRow(title: tx("Height above the plate, at the peak"), value: store.length(m.ridgeHeight + heel))
            ForEach(m.planes.filter { $0.pitch > 0 }.prefix(2)) { p in
                CopyRow(title: tx("Top chord angle, plane {0}", p.id), value: store.number(atan(p.pitch / 12) * 180 / .pi, places: 2) + "°")
            }
            if m.inputs.eave1 > 0 { CopyRow(title: tx("Overhang (level)"), value: store.length(m.inputs.eave1)) }
            MeasureField(title: tx("Heel height (from the approved drawing)"), key: "rt.heel", placeholder: tx("Not given"))
        } header: { Text(tx("Geometry")) } footer: {
            Text(tx("Outline geometry from the roof. Check it against the approved truss drawing before ordering or installing."))
        }
    }

    private func placement(_ m: RoofModel) -> some View {
        let xs = plan.positions(length: m.length)
        return Section {
            HStack(spacing: 6) {
                ForEach([("24\"", 24.0), ("16\"", 16), ("19.2\"", 19.2)], id: \.0) { name, val in
                    Button(name) { store.toolValues["rt.sp"] = Quantity(value: val, dimension: 1) }
                        .buttonStyle(.bordered).tint(abs(plan.spacingValue - val) < 1e-6 ? .brand : .gray)
                }
            }
            MeasureField(title: tx("Spacing"), key: "rt.sp", placeholder: store.length(24))
            MeasureField(title: tx("First truss centre"), key: "rt.first", placeholder: store.length(plan.spacingValue))
            Picker(tx("Layout from"), selection: Binding(get: { plan.fromEnd2 }, set: { on in set { $0.fromEnd2 = on } })) {
                Text(tx("End 1")).tag(false)
                Text(tx("End 2")).tag(true)
            }
            .pickerStyle(.segmented)
            CopyRow(title: tx("Trusses"), value: "\(xs.count)", big: true)
            ForEach(Array(xs.enumerated()), id: \.offset) { n, x in
                HStack {
                    Text(TrussPlan.mark(n)).foregroundStyle(Color.brand).monospacedDigit()
                    Spacer()
                    Text(store.length(x)).monospacedDigit()
                }
                .font(.callout)
            }
            WorkListButton(list: workList(xs), label: tx("Placement check-off, full screen"))
        } header: { Text(tx("Placement")) } footer: {
            Text(tx("Centres from the end, a truss flush at each end (gable-end trusses). Confirm the end offsets and the sequence with the approved placement plan."))
        }
    }

    private var approved: some View {
        Section {
            ForEach(Array(plan.approved.enumerated()), id: \.element.id) { n, a in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        TextField(tx("Mark"), text: Binding(get: { a.mark }, set: { s in set { $0.approved[n].mark = s } }))
                            .frame(maxWidth: 90).fontWeight(.semibold)
                        Picker("", selection: Binding(get: { a.kind }, set: { k in set { $0.approved[n].kind = k } })) {
                            ForEach(TrussKind.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.menu)
                        Spacer()
                        Stepper("× \(a.quantity)", value: Binding(get: { a.quantity }, set: { q in set { $0.approved[n].quantity = max(0, q) } }))
                            .fixedSize()
                    }
                    TextField(tx("Notes from the drawing (span, heel, bearing…)"), text: Binding(get: { a.notes }, set: { s in set { $0.approved[n].notes = s } }))
                        .font(.callout)
                }
            }
            .onDelete { idx in set { $0.approved.remove(atOffsets: idx) } }
            Button { set { $0.approved.append(ApprovedTruss(mark: TrussPlan.mark(plan.approved.count))) } } label: { Label(tx("Add a line from the approved schedule"), systemImage: "plus") }
            ForEach(plan.drawings) { d in Label(d.name, systemImage: "doc.richtext").foregroundStyle(.secondary) }
            Button { attaching = true } label: { Label(tx("Attach the approved truss drawings"), systemImage: "paperclip") }
            if !plan.approved.isEmpty {
                CopyRow(title: tx("Total trusses, approved schedule"), value: "\(plan.approved.reduce(0) { $0 + $1.quantity })")
            }
        } header: { Text(tx("Approved schedule")) } footer: {
            Text(tx("Typed in from the manufacturer's approved drawings and kept apart from the app's own geometry. The originals stay with this roof."))
        }
    }

    private func workList(_ xs: [Double]) -> WorkList {
        let items = xs.enumerated().map { n, x in
            WorkItem(id: TrussPlan.mark(n), number: TrussPlan.mark(n), value: store.length(x), caption: tx("Centre from the end"), details: [], tag: nil)
        }
        let text = xs.enumerated().map { TrussPlan.mark($0.offset) + "\t" + store.length($0.element) }.joined(separator: "\n")
        return WorkList(title: tx("Truss placement"), reference: tx("Centres from the end you laid out from."), items: items, text: text,
                        storageKey: WorkList.key("roofTruss", [projectID.uuidString] + xs.map { "\($0)" }))
    }
}

// MARK: - Report and exports

enum RoofReport {
    /// A printable report: overview with the plan, framing schedule, materials, trusses. Ink-friendly.
    @MainActor static func pdf(_ p: RoofProject, store: CalculatorStore) -> URL? {
        guard let m = RoofModel.make(p.inputs).0 else { return nil }
        var pages: [AnyView] = []
        let header = { (title: String) -> AnyView in
            AnyView(VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.title2.bold())
                Text(title + " · " + p.inputs.template.title + " · " + tx("Revision {0}", p.modified.formatted(date: .abbreviated, time: .shortened))).font(.caption)
            })
        }
        func row(_ cells: [String], bold: Bool = false) -> some View {
            HStack(spacing: 8) { ForEach(Array(cells.enumerated()), id: \.offset) { _, c in Text(c).frame(maxWidth: .infinity, alignment: .leading) } }
                .font(.system(size: 9, weight: bold ? .bold : .regular))
        }
        // Overview.
        let traced = p.inputs.template == .custom
        var facts: [(String, String)] = [
            (tx("Sloped roof area"), store.area(m.totalArea)), (tx("Less openings"), store.area(m.netArea)),
            (tx("Footprint"), store.area(m.footprint)), (tx("Roofing squares"), store.number(m.netArea / 14_400, places: 2)),
            (tx("Roof planes ({0})", "\(m.planes.count)"), m.planes.map { $0.id + " " + store.number($0.pitch, places: 2) + "/12" }.joined(separator: ", ")),
        ]
        for k in [RoofEdgeKind.ridge, .hip, .valley, .eave, .rake, .breakLine, .high] where m.count(k) > 0 {
            facts.append((TraceText.edge(k) + " (\(m.count(k)))", store.length(m.total(k))))
        }
        facts.append((tx("Units"), store.isMetric ? tx("Metric") : tx("Imperial")))
        facts.append((tx("Source"), traced ? (p.inputs.traced?.blueprint != nil ? tx("Traced on a blueprint") : tx("Drawn by hand")) + " · " + ((p.inputs.traced?.confirmed ?? false) ? tx("Confirmed") : tx("Not confirmed")) : tx("Entered dimensions")))
        pages.append(AnyView(VStack(alignment: .leading, spacing: 10) {
            header(tx("Roof overview"))
            ReportPlan(model: m).frame(height: 300).border(Color.black.opacity(0.3))
            ForEach(Array(facts.enumerated()), id: \.offset) { _, f in row([f.0, f.1]) }
            Text(tx("Geometric quantities from the roof model: no structural design, code approval or product approval is implied. Lengths are full precision, rounded only for display.")).font(.system(size: 8)).padding(.top, 6)
        }))
        // Framing.
        if p.inputs.template.framed {
            let f = RoofFraming.make(m, p.framing)
            let list = RoofCutList.make(f, p.framing)
            if !list.groups.isEmpty {
                for chunk in stride(from: 0, to: list.groups.count, by: 30).map({ Array(list.groups[$0..<min($0 + 30, list.groups.count)]) }) {
                    pages.append(AnyView(VStack(alignment: .leading, spacing: 4) {
                        header(tx("Framing schedule"))
                        row([tx("IDs"), tx("Member"), "×", tx("Lumber"), tx("Cut length"), tx("Seat · heel"), tx("Plumb"), tx("Cheek")], bold: true)
                        ForEach(chunk) { g in
                            let c = g.cut
                            row([g.ids.count > 2 ? g.ids[0] + "…" + g.ids.last! : g.ids.joined(separator: ","), g.member.title + (g.hand.map { " " + ($0 == .left ? "L" : "R") } ?? ""), "\(g.count)",
                                 c.lumber.name(metric: store.isMetric) ?? store.length(c.lumber.depth), store.length(c.overall),
                                 c.seat.map { store.length($0) + " · " + store.length(c.heel ?? 0) } ?? "—", store.angleText(c.plumbFromSquare), c.cheek.map { store.angleText($0) } ?? "—"])
                        }
                        Text(tx("Lengths long point to long point. Detail used: ridge {0}, seat {1}. Check against the approved framing detail.", store.length(p.framing.ridgeT), store.length(p.framing.seatLength))).font(.system(size: 8)).padding(.top, 6)
                    }))
                }
            }
        }
        // Materials.
        let t = RoofTakeoff.make(m, store.roofTakeoffSettings, framing: p.inputs.template.framed ? RoofFraming.make(m, p.framing) : nil, detail: p.inputs.template.framed ? p.framing : nil)
        let prices = store.roofPrices
        pages.append(AnyView(VStack(alignment: .leading, spacing: 4) {
            header(tx("Material takeoff"))
            row([tx("Item"), tx("Quantity"), tx("Covers"), tx("Price each"), tx("Subtotal")], bold: true)
            ForEach(t.lines) { l in
                row([l.displayTitle, "\(l.quantity) " + l.unit.title, [l.area.map { store.area($0, places: 0) }, l.length.map { store.length($0) }].compactMap { $0 }.joined(separator: " · "),
                     prices[l.id].map { store.number($0, places: 2) + " $" } ?? "", prices[l.id].map { store.number($0 * Double(l.quantity), places: 2) + " $" } ?? ""])
            }
            if let c = RoofTakeoff.cost(t.lines, prices: prices, tax: store.toolValues["rm.tax"]?.value ?? 0) {
                row(["", "", "", tx("Total material cost"), store.number(c.total, places: 2) + " $"], bold: true)
            }
            Text(tx("Estimate with your product coverages and waste. Not an installation layout.")).font(.system(size: 8)).padding(.top, 6)
        }))
        // Trusses.
        if [.gable, .asymGable, .shed, .gambrel].contains(p.inputs.template), p.trusses.spacing != nil || !p.trusses.approved.isEmpty {
            let xs = p.trusses.positions(length: m.length)
            pages.append(AnyView(VStack(alignment: .leading, spacing: 4) {
                header(tx("Truss placement"))
                Text(p.trusses.kind.title + " · " + tx("{0} trusses", "\(xs.count)")).font(.system(size: 10, weight: .bold))
                ForEach(Array(xs.enumerated()).prefix(60), id: \.offset) { n, x in row([TrussPlan.mark(n), store.length(x)]) }
                if !p.trusses.approved.isEmpty {
                    Text(tx("Approved schedule")).font(.system(size: 10, weight: .bold)).padding(.top, 6)
                    ForEach(p.trusses.approved) { a in row([a.mark, a.kind.title, "× \(a.quantity)", a.notes]) }
                }
                Text(tx("Placement from the roof geometry. The approved truss drawings govern.")).font(.system(size: 8)).padding(.top, 6)
            }))
        }
        let safe = p.name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe + " — " + tx("Roof") + ".pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return nil }
        for page in pages {
            let content = page.padding(36).frame(width: 612, height: 792, alignment: .topLeading).foregroundStyle(.black).background(.white)
                .environment(store).environment(\.colorScheme, .light)
            let r = ImageRenderer(content: content)
            r.proposedSize = ProposedViewSize(width: 612, height: 792)
            r.render { _, draw in
                ctx.beginPDFPage(nil)
                draw(ctx)
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
        return url
    }

    static func csv(_ name: String, _ text: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-") + ".csv")
        return (try? text.data(using: .utf8)?.write(to: url)) != nil ? url : nil
    }
}

/// The roof plan in black and white, for the report.
struct ReportPlan: View {
    let model: RoofModel
    var body: some View {
        Canvas { c, size in
            let xs = model.points.map(\.x), ys = model.points.map(\.y)
            guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return }
            let k = min((size.width - 40) / max(x1 - x0, 1), (size.height - 40) / max(y1 - y0, 1))
            func p(_ q: RoofPoint) -> CGPoint { CGPoint(x: 20 + (q.x - x0) * k + ((size.width - 40) - (x1 - x0) * k) / 2, y: size.height - 20 - (q.y - y0) * k - ((size.height - 40) - (y1 - y0) * k) / 2) }
            for pl in model.planes {
                var path = Path()
                let pts = model.outline(pl).map(p)
                path.move(to: pts[0]); pts.dropFirst().forEach { path.addLine(to: $0) }; path.closeSubpath()
                c.stroke(path, with: .color(.black), lineWidth: 1)
                let cx = pts.map(\.x).reduce(0, +) / CGFloat(pts.count), cy = pts.map(\.y).reduce(0, +) / CGFloat(pts.count)
                c.draw(Text(pl.id + " " + String(format: "%g", pl.pitch) + "/12").font(.system(size: 9, weight: .bold)).foregroundStyle(.black), at: CGPoint(x: cx, y: cy))
            }
            for e in model.edges where [.ridge, .hip, .valley].contains(e.kind) {
                var path = Path(); path.move(to: p(model.points[e.a])); path.addLine(to: p(model.points[e.b]))
                c.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: 2, dash: e.kind == .valley ? [4, 3] : []))
            }
        }
    }
}

/// Export menu for a roof project: PDF report and CSV files, made when asked.
struct RoofExportSection: View {
    @Environment(CalculatorStore.self) private var store
    let projectID: UUID
    @State private var files: [URL] = []

    var body: some View {
        Section {
            Button(files.isEmpty ? tx("Make the report (PDF) and CSV files") : tx("Update the files"), systemImage: "printer") { make() }
            ForEach(files, id: \.self) { url in
                ShareLink(item: url) { Label(url.lastPathComponent, systemImage: url.pathExtension == "pdf" ? "doc.richtext" : "tablecells") }
            }
        } header: { Text(tx("Export")) } footer: {
            Text(tx("Report: overview with the plan, framing schedule, materials and trusses, ink-friendly. CSV opens in Excel or Numbers."))
        }
    }

    @MainActor private func make() {
        store.endEdit()
        guard let p = store.roofProjects.first(where: { $0.id == projectID }), let m = RoofModel.make(p.inputs).0 else { return }
        var out: [URL] = []
        if let pdf = RoofReport.pdf(p, store: store) { out.append(pdf) }
        if p.inputs.template.framed {
            let list = RoofCutList.make(RoofFraming.make(m, p.framing), p.framing)
            if !list.groups.isEmpty, let u = RoofReport.csv(p.name + " — " + tx("Cut list"), RoofCSV.cutList(list)) { out.append(u) }
        }
        let t = RoofTakeoff.make(m, store.roofTakeoffSettings)
        if let u = RoofReport.csv(p.name + " — " + tx("Materials"), RoofCSV.takeoff(t, prices: store.roofPrices)) { out.append(u) }
        files = out
    }
}
