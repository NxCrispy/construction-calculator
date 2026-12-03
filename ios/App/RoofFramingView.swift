import SwiftUI

// Roof framing screens: a roof project's framing plan (tap a member for its cut), the framing detail,
// the cut list with stock boards, each rafter's cutting diagram, and the stand-alone Rafters & cuts calculator.

extension CalculatorStore {
    func copyLabel(_ id: String, _ title: String, _ p: Sketch.P, _ inches: Double, bare: Bool = false) -> DiagramLabel {
        var l = resultLabel(id, title, p.0, p.1, length(inches), bare: bare)
        l.copy = Quantity(value: inches, dimension: 1)
        return l
    }
    func angleText(_ a: Double) -> String { number(a, places: 1) + "°" }
}

extension CutGroup: Hashable {
    func hash(into h: inout Hasher) { h.combine(ids) }
}

extension RoofMember {
    var title: String {
        switch self {
        case .common: return tx("Common rafter")
        case .hip: return tx("Hip rafter")
        case .valley: return tx("Valley rafter")
        case .jack: return tx("Jack rafter")
        case .fly: return tx("Fly rafter")
        case .valleyJack: return tx("Valley jack")
        case .upper: return tx("Upper rafter")
        case .cripple: return tx("Cripple rafter")
        case .trimmer: return tx("Trimmer rafter")
        }
    }
}

extension CutHand {
    var title: String { self == .left ? tx("Long point on the left") : tx("Long point on the right") }
}

// MARK: - Lumber picker

struct LumberPicker: View {
    @Environment(CalculatorStore.self) private var store
    let title: String
    let thicknessKey: String
    let depthKey: String

    var body: some View {
        let t = store.toolValues[thicknessKey]?.value ?? 1.5, d = store.toolValues[depthKey]?.value ?? 7.25
        let match = Lumber.presets.firstIndex { abs($0.size.thickness - t) < 1e-6 && abs($0.size.depth - d) < 1e-6 }
        Picker(title, selection: Binding(get: { match ?? -1 }, set: { i in
            guard i >= 0 else { return }
            store.endEdit()
            store.toolValues[thicknessKey] = Quantity(value: Lumber.presets[i].size.thickness, dimension: 1)
            store.toolValues[depthKey] = Quantity(value: Lumber.presets[i].size.depth, dimension: 1)
        })) {
            ForEach(Lumber.presets.indices, id: \.self) { i in
                Text(store.isMetric ? Lumber.presets[i].metric : Lumber.presets[i].name).tag(i)
            }
            Text(tx("Custom")).tag(-1)
        }
        .pickerStyle(.menu)
        MeasureField(title: tx("Thickness (actual)"), key: thicknessKey)
        MeasureField(title: tx("Depth (actual)"), key: depthKey)
    }
}

// MARK: - Project framing

struct RoofFramingView: View {
    @Environment(CalculatorStore.self) private var store
    let id: UUID
    @State private var selected: String?
    @State private var showDetail = false
    @State private var opened: CutGroup?
    @AppStorage("rf.installOrder") private var installOrder = false

    private var project: RoofProject? { store.roofProjects.first { $0.id == id } }
    private func v(_ k: String) -> Double? { store.toolValues[k]?.value }

    private var detail: FramingDetail {
        var d = project?.framing ?? FramingDetail()
        for (k, path) in CalculatorStore.framingKeys { d[keyPath: path] = v(k) }
        d.rafter = Lumber(thickness: v("rp.f.rt") ?? 1.5, depth: v("rp.f.rd") ?? 7.25)
        d.hip = Lumber(thickness: v("rp.f.ht") ?? 1.5, depth: v("rp.f.hd") ?? 9.25)
        return d
    }

    private var fields: [ToolField] {
        var f = [ToolField(key: "rp.f.rt", title: tx("Rafter thickness")), ToolField(key: "rp.f.rd", title: tx("Rafter depth"))]
        if isHip { f += [ToolField(key: "rp.f.ht", title: tx("Hip thickness")), ToolField(key: "rp.f.hd", title: tx("Hip depth"))] }
        f += [ToolField(key: "rp.f.sp", title: tx("Spacing")), ToolField(key: "rp.f.first", title: tx("First rafter centre"))]
        if detail.ridgeBoard && !isShed { f.append(ToolField(key: "rp.f.ridge", title: tx("Ridge board thickness"))) }
        if detail.birdsmouth { f += [ToolField(key: "rp.f.seat", title: tx("Seat (bearing)")), ToolField(key: "rp.f.notch", title: tx("Approved notch limit"))] }
        f += [ToolField(key: "rp.f.kerf", title: tx("Saw kerf")), ToolField(key: "rp.f.trim", title: tx("End trim, each piece"))]
        return f
    }

    private var isHip: Bool { project.map { $0.inputs.template == .hip || $0.inputs.template == .pyramid } ?? false }
    private var isShed: Bool { project?.inputs.template == .shed }

    private func setDetail(_ change: (inout FramingDetail) -> Void) { store.updateRoof(id) { change(&$0.framing) } }

    var body: some View {
        let d = detail
        let model = project.flatMap { RoofModel.make($0.inputs).0 }
        Form {
            if let model {
                let framing = RoofFraming.make(model, d)
                let list = RoofCutList.make(framing, d)
                Section {
                    FramingPlanDrawing(model: model, framing: framing, selected: $selected)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    if let sel = selected, let m = framing.members.first(where: { $0.id == sel }), let cut = m.cut {
                        Button { opened = list.groups.first { $0.ids.contains(sel) } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.id + " · " + m.member.title).foregroundStyle(Color.brand).fontWeight(.semibold)
                                    Text(tx("Plane {0}", m.plane) + " · " + store.length(cut.overall)).font(.callout).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(tx("Cutting diagram")).font(.callout)
                                Image(systemName: "chevron.right").font(.caption)
                            }
                        }
                    }
                } footer: { Text(tx("Tap a rafter on the plan to pick it out.")) }
                summary(framing, list)
                if installOrder { install(framing, list) } else { pieces(list) }
                stock(list, d)
                offcuts(list)
            } else {
                Text(tx("Finish this roof's measurements first.")).foregroundStyle(.secondary)
            }
            settings(d)
        }
        .navigationTitle(tx("Roof framing"))
        .charcoalBackground()
        .toolKeypad(fields)
        .onChange(of: d) { _, new in store.updateRoof(id) { $0.framing = new } }
        .navigationDestination(item: $opened) { g in RafterCutScreen(cut: g.cut, title: g.ids.count == 1 ? g.ids[0] : g.ids[0] + "–" + g.ids.last!, group: g) }
        .onAppear { store.loadRoof(id) }
        .onDisappear { store.toolEdit = nil }
    }

    private func summary(_ f: RoofFraming, _ list: RoofCutList) -> some View {
        Section {
            ForEach([RoofMember.common, .upper, .trimmer, .hip, .valley, .jack, .valleyJack, .cripple, .fly], id: \.self) { m in
                if f.count(m) > 0 { CopyRow(title: m.title, value: "\(f.count(m))") }
            }
            if f.ridge > 0 { CopyRow(title: tx("Ridge, theoretical"), value: store.length(f.ridge)) }
            WorkListButton(list: workList(list), label: tx("Cut list, full screen"))
        } header: { Text(tx("Framing")) } footer: {
            Text((f.note.map { tx($0) + " " } ?? "") + tx("Geometry from your detail only: member sizes, spans, notches and connections must come from the approved design."))
        }
    }

    private var orderPicker: some View {
        Picker(tx("Order"), selection: $installOrder) {
            Text(tx("By piece")).tag(false)
            Text(tx("Install order")).tag(true)
        }
        .pickerStyle(.segmented)
    }

    /// Every member in the order it usually goes up, step by step.
    private func install(_ f: RoofFraming, _ list: RoofCutList) -> some View {
        Section {
            orderPicker
            ForEach(f.installOrder) { step in
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(step.number). " + tx(step.title)).fontWeight(.semibold)
                    ForEach(step.members, id: \.id) { m in
                        Button { opened = list.groups.first { $0.ids.contains(m.id) } } label: {
                            HStack {
                                Text(m.id).foregroundStyle(Color.brand).monospacedDigit().frame(width: 52, alignment: .leading)
                                Text(tx("Plane {0}", m.plane)).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                if let c = m.cut { Text(store.length(c.overall)).monospacedDigit().foregroundStyle(.primary) }
                            }
                            .font(.callout)
                        }
                    }
                }
            }
        } header: { Text(tx("Pieces")) } footer: { Text(tx("A usual order: your crew and the design may differ. Jacks go up in pairs, one each side, so the hip stays straight.")) }
    }

    /// What's left on the boards after cutting: keep these for blocking or the short jacks of the next roof.
    private func offcuts(_ list: RoofCutList) -> some View {
        Group {
            if !list.offcuts.isEmpty {
                Section {
                    ForEach(Array(list.offcuts.keys).sorted { $0.depth < $1.depth }, id: \.self) { lumber in
                        let left = list.offcuts[lumber] ?? []
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(lumber.name(metric: store.isMetric) ?? (store.length(lumber.thickness) + " × " + store.length(lumber.depth))).fontWeight(.semibold)
                                Spacer()
                                Text(store.length(left.reduce(0, +))).foregroundStyle(.secondary).monospacedDigit()
                            }
                            Text(left.map { store.length($0) }.joined(separator: " · ")).font(.callout).monospacedDigit()
                        }
                    }
                } header: { Text(tx("Offcuts")) } footer: {
                    Text(tx("Left on the boards after cutting, {0} and longer. Short jacks are already cut from leftovers where they fit.", store.length(RoofCutList.keepOffcut)))
                }
            }
        }
    }

    private func pieces(_ list: RoofCutList) -> some View {
        Section {
            orderPicker
            ForEach(list.groups) { g in
                Button { opened = g } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(idsText(g.ids)).font(.callout.weight(.semibold)).foregroundStyle(Color.brand)
                            Text(g.member.title + (g.hand.map { " · " + ($0 == .left ? tx("left") : tx("right")) } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("× \(g.count)").foregroundStyle(.secondary)
                        Text(store.length(g.cut.overall)).monospacedDigit().foregroundStyle(.primary).frame(minWidth: 96, alignment: .trailing)
                    }
                }
            }
        } header: { Text(tx("Pieces")) } footer: { Text(tx("Length is long point to long point. Tap a piece for its cutting diagram.")) }
    }

    private func idsText(_ ids: [String]) -> String {
        ids.count <= 3 ? ids.joined(separator: ", ") : ids.prefix(2).joined(separator: ", ") + " … " + ids.last!
    }

    private func stock(_ list: RoofCutList, _ d: FramingDetail) -> some View {
        Section {
            ForEach(Array(list.boards.keys).sorted { $0.depth < $1.depth }, id: \.self) { lumber in
                let boards = list.boards[lumber] ?? []
                let byStock = Dictionary(grouping: boards, by: \.stock).sorted { $0.key > $1.key }
                VStack(alignment: .leading, spacing: 4) {
                    Text(lumber.name(metric: store.isMetric) ?? (store.length(lumber.thickness) + " × " + store.length(lumber.depth))).fontWeight(.semibold)
                    ForEach(byStock, id: \.key) { stock, b in
                        HStack {
                            Text(store.length(stock)).monospacedDigit()
                            Spacer()
                            Text("× \(b.count)").foregroundStyle(Color.brand).monospacedDigit()
                        }
                        .font(.callout)
                    }
                }
            }
            if !list.tooLong.isEmpty {
                Label(tx("Longer than your longest stock, not spliced: {0}", list.tooLong.joined(separator: ", ")), systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(.orange)
            }
            StockLengthsPicker(lengths: d.stockLengths) { new in setDetail { $0.stockLengths = new } }
        } header: { Text(tx("Boards to buy")) } footer: {
            Text(tx("Packed with the saw kerf and end trim: a good packing, not a guaranteed minimum. Pieces are never joined to fit shorter stock."))
        }
    }

    private func settings(_ d: FramingDetail) -> some View {
        Group {
            Section {
                LumberPicker(title: tx("Rafters"), thicknessKey: "rp.f.rt", depthKey: "rp.f.rd")
                if isHip { LumberPicker(title: tx("Hips"), thicknessKey: "rp.f.ht", depthKey: "rp.f.hd") }
            } header: { Text(tx("Lumber")) } footer: {
                Text(tx("Actual sizes are used for every cut. The size itself must come from your span tables or engineer."))
            }
            Section {
                RoofSpacingPresets(key: "rp.f.sp")
                MeasureField(title: tx("Spacing"), key: "rp.f.sp", placeholder: store.length(16))
                MeasureField(title: tx("First rafter centre"), key: "rp.f.first", placeholder: store.length(d.spacingValue))
                Picker(tx("Layout from"), selection: Binding(get: { d.fromEnd2 }, set: { on in setDetail { $0.fromEnd2 = on } })) {
                    Text(tx("End 1")).tag(false)
                    Text(tx("End 2")).tag(true)
                }
                .pickerStyle(.segmented)
            } header: { Text(tx("Layout")) } footer: {
                Text(isHip ? tx("Sides are laid out from the corner; ends from the king common in the middle.")
                     : tx("A rafter flush with each gable end, the rest on centres from the end you pick."))
            }
            Section {
                if !isShed {
                    Toggle(tx("Ridge board"), isOn: Binding(get: { d.ridgeBoard }, set: { on in setDetail { $0.ridgeBoard = on } }))
                    if d.ridgeBoard { MeasureField(title: tx("Ridge board thickness"), key: "rp.f.ridge", placeholder: store.length(1.5)) }
                }
                Toggle(tx("Birdsmouth"), isOn: Binding(get: { d.birdsmouth }, set: { on in setDetail { $0.birdsmouth = on } }))
                if d.birdsmouth {
                    MeasureField(title: tx("Seat (bearing)"), key: "rp.f.seat", placeholder: store.length(3.5))
                    MeasureField(title: tx("Approved notch limit"), key: "rp.f.notch", placeholder: tx("None given"))
                }
                if isHip {
                    Picker(tx("Hip top"), selection: Binding(get: { d.hipTop }, set: { t in setDetail { $0.hipTop = t } })) {
                        Text(tx("Dropped")).tag(HipTop.drop)
                        Text(tx("Backed")).tag(HipTop.backing)
                    }
                    Picker(tx("Hip at the ridge"), selection: Binding(get: { d.hipAtRidge }, set: { t in setDetail { $0.hipAtRidge = t } })) {
                        Text(tx("Against the ridge end")).tag(HipAtRidge.ridgeEnd)
                        Text(tx("Theoretical point")).tag(HipAtRidge.theoretical)
                    }
                }
            } header: { Text(tx("Detail")) } footer: {
                Text(tx("Enter the detail you're building to. The app doesn't decide whether a notch or connection is allowed."))
            }
            Section {
                MeasureField(title: tx("Saw kerf"), key: "rp.f.kerf", placeholder: store.length(0.125))
                MeasureField(title: tx("End trim, each piece"), key: "rp.f.trim", placeholder: "0")
            } header: { Text(tx("Cut list")) }
        }
    }

    private func workList(_ list: RoofCutList) -> WorkList {
        var items: [WorkItem] = []
        var text: [String] = [(project?.name ?? "") + " — " + tx("Roof framing")]
        for g in list.groups {
            let c = g.cut
            var details: [WorkItem.Detail] = [
                .init(name: tx("Lumber"), value: c.lumber.name(metric: store.isMetric) ?? store.length(c.lumber.depth)),
                .init(name: tx("Top edge: heel line to top cut"), value: store.length(c.shortened + c.longFace * c.multiplier)),
            ]
            if c.overhang > 0 { details.append(.init(name: tx("Top edge: tail cut to heel line"), value: store.length(c.tail))) }
            if let seat = c.seat, let heel = c.heel { details.append(.init(name: tx("Seat · heel"), value: store.length(seat) + " · " + store.length(heel))) }
            details.append(.init(name: tx("Plumb cut from square"), value: store.angleText(c.plumbFromSquare)))
            if let ch = c.cheek { details.append(.init(name: c.doubleCheek ? tx("Double cheek, from square") : tx("Cheek, from square"), value: store.angleText(ch))) }
            if let hand = c.hand { details.append(.init(name: tx("Hand"), value: hand.title)) }
            items.append(WorkItem(id: g.ids.joined(separator: ","), number: idsText(g.ids), value: store.length(c.overall),
                                  caption: tx("Long point to long point") + " · × \(g.count)", details: details,
                                  tag: g.member.title))
            text.append(idsText(g.ids) + "\t× \(g.count)\t" + store.length(c.overall) + "\t" + g.member.title + (g.hand.map { "\t" + $0.title } ?? ""))
        }
        return WorkList(title: tx("Roof framing"), reference: tx("Lengths long point to long point, marks along the top edge."),
                        items: items, text: text.joined(separator: "\n"),
                        storageKey: WorkList.key("roof", [id.uuidString] + list.groups.map { "\($0.length)\($0.count)" }))
    }
}

struct RoofSpacingPresets: View {
    @Environment(CalculatorStore.self) private var store
    let key: String
    var body: some View {
        let values: [(String, Double)] = store.isMetric
            ? [("300", 300 / 25.4), ("400", 400 / 25.4), ("450", 450 / 25.4), ("600", 600 / 25.4)]
            : [("12\"", 12), ("16\"", 16), ("19.2\"", 19.2), ("24\"", 24)]
        HStack(spacing: 6) {
            ForEach(values, id: \.0) { name, v in
                let on = store.toolValues[key].map { abs($0.value - v) < 1e-6 } ?? (abs(v - 16) < 1e-9)
                Button {
                    store.endEdit()
                    store.toolValues[key] = Quantity(value: v, dimension: 1)
                } label: {
                    Text(name).font(.subheadline.monospacedDigit()).frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(on ? Color.brand.opacity(0.22) : Color.white.opacity(0.06)))
                        .overlay(Capsule().stroke(on ? Color.brand : Color.clear, lineWidth: 1))
                        .foregroundStyle(on ? Color.brand : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The stock lengths you can buy: tap to turn each on or off.
struct StockLengthsPicker: View {
    @Environment(CalculatorStore.self) private var store
    let lengths: [Double]
    let set: ([Double]) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tx("Stock lengths")).font(.subheadline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(stride(from: 96.0, through: 288, by: 24)), id: \.self) { l in
                        let on = lengths.contains { abs($0 - l) < 1e-6 }
                        Button {
                            var new = lengths.filter { abs($0 - l) > 1e-6 }
                            if !on { new.append(l) }
                            if !new.isEmpty { set(new.sorted()) }
                        } label: {
                            Text(store.number(l / 12, places: 0) + "′").font(.subheadline.monospacedDigit())
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Capsule().fill(on ? Color.brand.opacity(0.22) : Color.white.opacity(0.06)))
                                .overlay(Capsule().stroke(on ? Color.brand : Color.clear, lineWidth: 1))
                                .foregroundStyle(on ? Color.brand : Color.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Framing plan

struct FramingPlanDrawing: View {
    @Environment(CalculatorStore.self) private var store
    let model: RoofModel
    let framing: RoofFraming
    @Binding var selected: String?
    let aspect = 1.6

    var body: some View {
        let pts = model.points.map { ($0.x, $0.y) }
        let d = 0.06 * max(model.length, model.width)
        let f = RoofDrawing.Fit(pts, pad: (d, d, d, d), aspect: aspect)
        var labels: [DiagramLabel] = []
        if let sel = selected, let m = framing.members.first(where: { $0.id == sel }) {
            let mid = f.p((m.from.x + m.to.x) / 2, (m.from.y + m.to.y) / 2)
            labels.append(store.resultLabel("member", m.id, mid.0, mid.1, m.id, bare: true))
        }
        return ToolDiagram(aspect: aspect, labels: labels, onTap: { tap in pick(tap, f) }) { s in
            for p in model.planes {
                s.fill(model.outline(p).map { f.p($0.x, $0.y) }, color: RoofDrawing.tint(p.id).opacity(0.08))
            }
            for e in model.edges where e.kind == .eave || e.kind == .rake || e.kind == .high {
                s.stroke([f.p(model.points[e.a].x, model.points[e.a].y), f.p(model.points[e.b].x, model.points[e.b].y)], width: 1, color: .white.opacity(0.45))
            }
            for m in framing.members {
                let on = m.id == selected
                let color: Color = m.member == .hip ? .brand : (m.member == .jack ? Color(red: 0.42, green: 0.72, blue: 0.86) : .brand.opacity(0.75))
                s.stroke([f.p(m.from.x, m.from.y), f.p(m.to.x, m.to.y)], width: on ? 4 : (m.member == .hip ? 2.5 : 1.2), color: on ? .white : color)
            }
            for e in model.edges where e.kind == .ridge {
                s.stroke([f.p(model.points[e.a].x, model.points[e.a].y), f.p(model.points[e.b].x, model.points[e.b].y)], width: 3)
            }
        }
    }

    /// The member closest to the tap, if it's near enough.
    private func pick(_ tap: CGPoint, _ f: RoofDrawing.Fit) {
        let q = (Double(tap.x) * aspect, Double(tap.y))
        var best: (String, Double)?
        for m in framing.members {
            let a = f.p(m.from.x, m.from.y), b = f.p(m.to.x, m.to.y)
            let ax = a.0 * aspect, bx = b.0 * aspect
            let dx = bx - ax, dy = b.1 - a.1
            let t = max(0, min(1, ((q.0 - ax) * dx + (q.1 - a.1) * dy) / max(dx * dx + dy * dy, 1e-12)))
            let px = ax + t * dx, py = a.1 + t * dy
            let dist = ((q.0 - px) * (q.0 - px) + (q.1 - py) * (q.1 - py)).squareRoot()
            if dist < (best?.1 ?? 0.04) { best = (m.id, dist) }
        }
        selected = best?.0 == selected ? nil : best?.0
    }
}

// MARK: - One rafter

struct RafterCutScreen: View {
    let cut: RafterCut
    let title: String
    var group: CutGroup?
    var body: some View {
        Form { RafterCutDetail(cut: cut, group: group) }
            .navigationTitle(title)
            .charcoalBackground()
    }
}

/// A rafter's cutting diagram and every measurement for marking it.
struct RafterCutDetail: View {
    @Environment(CalculatorStore.self) private var store
    let cut: RafterCut
    var group: CutGroup?

    var body: some View {
        Section {
            RafterBoardDrawing(cut: cut).listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            if cut.cheek != nil || cut.bottomCheek != nil {
                CutEnd3DDrawing(cut: cut).frame(height: 170).listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            }
            if (cut.member == .hip || cut.member == .valley), cut.backing != nil || cut.drop != nil {
                HipEndDrawing(cut: cut).frame(height: 150).listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            }
            if cut.cheek != nil {
                CheekTopDrawing(cut: cut).frame(height: 110).listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            }
            ForEach(cut.issues, id: \.self) { i in
                Label(tx(i.rawValue), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red)
            }
        } header: { Text(cut.member.title + (group.map { " × \($0.count)" } ?? "")) } footer: {
            Text(tx("Side view of the board, top edge up, ridge end on the right. Shaded: wood cut away. Tap a measurement to copy it."))
        }
        Section {
            CopyRow(title: tx("Cut length, long point to long point"), value: store.length(cut.overall), big: true)
            CopyRow(title: tx("Top edge: heel line to top cut"), value: store.length(cut.shortened + cut.longFace * cut.multiplier))
            if cut.overhang > 0 { CopyRow(title: tx("Top edge: tail cut to heel line"), value: store.length(cut.tail)) }
            CopyRow(title: tx("Theoretical length (centreline)"), value: store.length(cut.lineLength))
            if cut.deduction != 0 { CopyRow(title: tx("Deduction at the top, along the slope"), value: store.length(abs(cut.deduction))) }
            CopyRow(title: tx("Run · rise"), value: store.length(cut.run) + " · " + store.length(cut.rise))
        } header: { Text(tx("Lengths")) } footer: {
            Text(tx("Theoretical: wall line to the centre of what it meets. The cut length uses your lumber, ridge and detail."))
        }
        if let seat = cut.seat, let heel = cut.heel {
            Section {
                CopyRow(title: tx("Seat cut (level)"), value: store.length(seat))
                CopyRow(title: tx("Heel cut (plumb)"), value: store.length(heel))
                if let hh = cut.highHeel { CopyRow(title: tx("High wall: inside heel"), value: store.length(hh)) }
                CopyRow(title: tx("Height above plate"), value: store.length(cut.hap))
                if let r = cut.remaining { CopyRow(title: tx("Wood left over the notch"), value: store.length(r)) }
            } header: { Text(tx("Birdsmouth")) } footer: {
                Text(cut.member == .hip ? tx("At the corner the heel is cut to fit both walls. Check the notch against your approved detail.")
                     : tx("Check the notch against your approved detail."))
            }
        }
        Section {
            CopyRow(title: tx("Roof angle"), value: store.angleText(cut.angle))
            CopyRow(title: tx("Plumb cut, from square"), value: store.angleText(cut.plumbFromSquare))
            CopyRow(title: tx("Level cut, from square"), value: store.angleText(cut.levelFromSquare))
            if let ch = cut.cheek {
                if let ch2 = cut.cheek2 {
                    CopyRow(title: tx("Cheek, side-plane face, from square"), value: store.angleText(ch))
                    CopyRow(title: tx("Cheek, end-plane face, from square"), value: store.angleText(ch2))
                } else {
                    CopyRow(title: cut.doubleCheek ? tx("Double cheek, on the top edge from square") : tx("Cheek, on the top edge from square"), value: store.angleText(ch))
                }
            }
            if let bc = cut.bottomCheek { CopyRow(title: tx("Bottom cheek (against the valley), from square"), value: store.angleText(bc)) }
            if cut.bottomDeduction > 0 { CopyRow(title: tx("Deduction at the bottom, along the slope"), value: store.length(cut.bottomDeduction * cut.multiplier)) }
            if let hand = cut.hand { CopyRow(title: tx("Hand"), value: hand.title) }
            if let b = cut.backing {
                if let b2 = cut.backing2 {
                    CopyRow(title: tx("Backing bevel, side-plane face"), value: store.angleText(b))
                    CopyRow(title: tx("Backing bevel, end-plane face"), value: store.angleText(b2))
                } else {
                    CopyRow(title: tx("Backing bevel"), value: store.angleText(b))
                }
            }
            if let d = cut.drop { CopyRow(title: cut.member == .valley ? tx("Valley edges below the planes") : tx("Hip drop"), value: store.length(d)) }
            CopyRow(title: tx("Plumb cut length"), value: store.length(cut.plumbDepth))
        } header: { Text(tx("Cuts")) } footer: {
            Text(cut.cheek == nil
                 ? tx("Angles on the board. On a miter saw with the board flat and its edge on the fence, the plumb cut is the angle from square.")
                 : tx("Angles drawn on the board. A cheek on a plumb line is a compound cut: saw settings depend on your saw and how the board sits, so mark the lines and check them."))
        }
    }
}

/// The board, flat, at true scale. A long board is drawn with a break in the middle so both ends stay readable.
struct RafterBoardDrawing: View {
    @Environment(CalculatorStore.self) private var store
    let cut: RafterCut
    let aspect = 2.2

    var body: some View {
        let pts = cut.outline
        let L = pts.map(\.0).max() ?? 1
        let D = cut.lumber.depth
        // Ends shown at full size; the middle squeezed into a short gap.
        let notchEnd = (cut.seat ?? 0) + cut.tail + D * 1.4
        let leftEnd = min(L, max(notchEnd, D * 2.2))
        let rightStart = max(leftEnd, L - D * 2)
        let broken = rightStart - leftEnd > D * 1.5
        let gap = broken ? D * 0.8 : 0
        func ax(_ a: Double) -> Double {
            guard broken else { return a }
            if a <= leftEnd { return a }
            if a >= rightStart { return leftEnd + gap + (a - rightStart) }
            return leftEnd + gap * (a - leftEnd) / (rightStart - leftEnd)
        }
        let width = ax(L)
        let pad = D * 1.6
        let f = RoofDrawing.Fit([(0, 0), (width, D)], pad: (pad * 0.3, pad * 0.3, pad, pad * 0.8), aspect: aspect)
        func p(_ a: Double, _ u: Double) -> Sketch.P { f.p(ax(a), u) }
        var labels: [DiagramLabel] = [store.copyLabel("overall", tx("Cut length"), f.p(width / 2, -pad * 0.62), cut.overall)]
        // Heel and tail marks along the top edge.
        let heelTop = boardPoint(0, cut.hap)
        let topCut = boardPoint(cut.run - cut.deductionLevel + cut.longFace, cut.hap + (cut.run - cut.deductionLevel + cut.longFace) * cut.slope)
        labels.append(store.copyLabel("top", tx("Heel to top cut"), p((heelTop.0 + topCut.0) / 2, D + pad * 0.45), cut.shortened + cut.longFace * cut.multiplier))
        if cut.overhang > 0 { labels.append(store.copyLabel("tail", tx("Tail"), p(heelTop.0 / 2, D + pad * 0.45), cut.tail)) }
        if let seat = cut.seat, seat > 0 { labels.append(store.copyLabel("seat", tx("Seat"), p(heelTop.0 + seat * 0.6, -pad * 0.25), seat)) }
        return ToolDiagram(aspect: aspect, labels: labels) { s in
            // Stock blank with the cut-away parts shaded, then the finished board.
            s.fill([p(0, 0), p(L, 0), p(L, D), p(0, D)], color: Color.white.opacity(0.12))
            s.fill(pts.map { p($0.0, $0.1) }, color: Color.drawing)
            s.fill(pts.map { p($0.0, $0.1) }, color: Color.brand.opacity(0.28))
            s.stroke(pts.map { p($0.0, $0.1) }, closed: true, width: 2)
            s.stroke([p(0, 0), p(L, 0), p(L, D), p(0, D)], closed: true, width: 0.8, color: .white.opacity(0.35), dashed: true)
            if broken {
                for a in [leftEnd + gap * 0.35, leftEnd + gap * 0.65] {
                    let x = f.p(a, 0).0
                    s.stroke([(x - 0.008, f.p(0, -D * 0.15).1), (x + 0.008, f.p(0, D * 0.3).1), (x - 0.008, f.p(0, D * 0.7).1), (x + 0.008, f.p(0, D * 1.15).1)],
                             width: 1.2, color: .white)
                }
            }
            // Plumb lines at the heel and the top cut, dashed, on the top edge marks.
            s.ext(p(heelTop.0, D + pad * 0.1), p(heelTop.0, D + pad * 0.55))
            s.ext(p(topCut.0, D + pad * 0.1), p(topCut.0, D + pad * 0.55))
            s.dimension(p(heelTop.0, D + pad * 0.4), p(topCut.0, D + pad * 0.4))
            if cut.overhang > 0 {
                s.ext(p(0, D + pad * 0.1), p(0, D + pad * 0.55))
                s.dimension(p(boardPoint(-cut.overhang, cut.hap - cut.overhang * cut.slope).0, D + pad * 0.4), p(heelTop.0, D + pad * 0.4))
            }
            s.ext(p(0, -pad * 0.1), p(0, -pad * 0.75))
            s.ext(p(L, -pad * 0.1), p(L, -pad * 0.75))
            s.dimension(p(0, -pad * 0.6), p(L, -pad * 0.6))
        }
    }

    /// A point in the rafter's elevation (level x from the heel line, height from the plate) on the flat board.
    private func boardPoint(_ x: Double, _ y: Double) -> (Double, Double) {
        let M = cut.multiplier, c = 1 / M, s = cut.slope / M
        let xt = -cut.overhang
        let minAlong = xt * c + (cut.hap + xt * cut.slope - cut.plumbDepth) * s     // the tail's long point
        let bottom = (cut.hap - cut.plumbDepth) * c
        return (x * c + y * s - minAlong, -x * s + y * c - bottom)
    }
}

/// Top of the board at the upper end: a single cheek (jack) or a double cheek (hip, valley).
struct CheekTopDrawing: View {
    let cut: RafterCut
    var body: some View {
        Canvas { c, size in
            guard let ch = cut.cheek else { return }
            let w = size.width, h = size.height
            let t = min(h * 0.5, 46.0)
            let off = t * tan(ch * .pi / 180)
            let y0 = h / 2 - t / 2, y1 = h / 2 + t / 2
            let end = w * 0.72
            var board = Path()
            board.move(to: CGPoint(x: w * 0.1, y: y0))
            if cut.doubleCheek {
                board.addLine(to: CGPoint(x: end - off / 2, y: y0))
                board.addLine(to: CGPoint(x: end, y: h / 2))
                board.addLine(to: CGPoint(x: end - off / 2, y: y1))
            } else {
                let longTop = cut.hand != .left
                board.addLine(to: CGPoint(x: longTop ? end : end - off, y: y0))
                board.addLine(to: CGPoint(x: longTop ? end - off : end, y: y1))
            }
            board.addLine(to: CGPoint(x: w * 0.1, y: y1))
            c.fill(board, with: .color(.brand.opacity(0.28)))
            c.stroke(board, with: .color(.brand), lineWidth: 2)
            c.draw(Text(tx("Top of the board")).font(.caption2).foregroundStyle(.white.opacity(0.7)), at: CGPoint(x: w * 0.3, y: y0 - 10))
            c.draw(Text(String(format: "%.1f°", ch)).font(.caption.weight(.semibold)).foregroundStyle(Color.brand), at: CGPoint(x: end + 34, y: h / 2))
        }
        .background(Color.drawing, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// The top end of a cheek-cut member in 3D: the plumb cut with its cheek (or two), so you can see which way it leans.
struct CutEnd3DDrawing: View {
    let cut: RafterCut

    private struct P3 { var x, y, z: Double }

    var body: some View {
        Canvas { c, size in
            let th = atan(cut.slope)
            let a = P3(x: cos(th), y: 0, z: sin(th))            // along the board
            let n = P3(x: -sin(th), y: 0, z: cos(th))           // up through the board's depth
            let t = cut.lumber.thickness, D = cut.lumber.depth
            let Lb = D * 2.2
            let top = cut.cheek != nil
            let phi = cut.planAngle * .pi / 180
            // Vertical cut planes through the board's centre at the end, by their plan direction.
            let centre = P3(x: Lb * a.x + D / 2 * n.x, y: 0, z: Lb * a.z + D / 2 * n.z)
            var traces: [(Double, Double)] = []
            if !top && cut.bottomCheek == nil { traces = [(0, 1)] }
            else if cut.doubleCheek { traces = [(cos(phi), sin(phi)), (cos(phi), -sin(phi))] }
            else { traces = [(cos(phi), (cut.hand == .left ? -1 : 1) * sin(phi))] }
            func end(_ w: Double, _ h: Double) -> P3 {
                // Where the long edge at (w, h) meets the nearest cut plane.
                let o = P3(x: h * n.x, y: w, z: h * n.z)
                var best = Double.infinity
                for (dx, dy) in traces {
                    let mx = -dy, my = dx
                    let den = mx * a.x
                    guard abs(den) > 1e-9 else { continue }
                    let s = (mx * (centre.x - o.x) + my * (centre.y - o.y)) / den
                    best = min(best, s)
                }
                if !best.isFinite { best = Lb }
                return P3(x: o.x + best * a.x, y: o.y, z: o.z + best * a.z)
            }
            func start(_ w: Double, _ h: Double) -> P3 { P3(x: h * n.x, y: w, z: h * n.z) }
            // Camera: turned 35° about the vertical, looking down 22°.
            let yaw = -35.0 * .pi / 180, pitch = 22.0 * .pi / 180
            func proj(_ p: P3) -> CGPoint {
                let x1 = p.x * cos(yaw) - p.y * sin(yaw), y1 = p.x * sin(yaw) + p.y * cos(yaw)
                return CGPoint(x: x1, y: -(p.z * cos(pitch) - y1 * sin(pitch)))
            }
            var corners: [P3] = []
            for w in [-t / 2, t / 2] { for h in [0, D] { corners += [start(w, h), end(w, h)] } }
            let mid = traces.count == 2 ? [end(0, 0), end(0, D)] : []
            let all = (corners + mid).map(proj)
            let minX = all.map(\.x).min()!, maxX = all.map(\.x).max()!, minY = all.map(\.y).min()!, maxY = all.map(\.y).max()!
            let k = min((size.width - 40) / (maxX - minX), (size.height - 30) / (maxY - minY))
            let ox = (size.width - (maxX - minX) * k) / 2 - minX * k, oy = (size.height - (maxY - minY) * k) / 2 - minY * k
            func S(_ p: P3) -> CGPoint { let q = proj(p); return CGPoint(x: q.x * k + ox, y: q.y * k + oy) }
            func face(_ pts: [P3], _ op: Double) {
                var path = Path()
                path.addLines(pts.map(S)); path.closeSubpath()
                c.fill(path, with: .color(Color.brand.opacity(op)))
                c.stroke(path, with: .color(Color.brand), lineWidth: 1.5)
            }
            let near = -t / 2, far = t / 2
            // The far side first, then the top, the near side and the end.
            face([start(far, 0), end(far, 0), end(far, D), start(far, D)], 0.12)
            if traces.count == 2 {
                face([end(near, D), end(0, D), end(far, D), start(far, D), start(near, D)], 0.32)
                face([start(near, 0), end(near, 0), end(near, D), start(near, D)], 0.22)
                face([end(0, 0), end(far, 0), end(far, D), end(0, D)], 0.45)
                face([end(near, 0), end(0, 0), end(0, D), end(near, D)], 0.55)
            } else {
                face([start(near, D), end(near, D), end(far, D), start(far, D)], 0.32)
                face([start(near, 0), end(near, 0), end(near, D), start(near, D)], 0.22)
                face([end(near, 0), end(far, 0), end(far, D), end(near, D)], 0.5)
            }
            let label = cut.doubleCheek ? tx("Double cheek") : (top ? tx("Cheek at the top") : tx("Cheek at the bottom"))
            c.draw(Text(label).font(.caption2).foregroundStyle(.white.opacity(0.7)), at: CGPoint(x: 60, y: 12))
        }
        .background(Color.drawing, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Looking down a hip or valley: its top edges bevelled to the two roof planes, and how far it sits below them.
struct HipEndDrawing: View {
    @Environment(CalculatorStore.self) private var store
    let cut: RafterCut
    var body: some View {
        Canvas { c, size in
            let t = cut.lumber.thickness, D = min(cut.lumber.depth, t * 2.4)
            let k = min((size.width - 120) / t, (size.height - 40) / D)
            let w = t * k, h = D * k
            let x0 = (size.width - w) / 2, y0 = (size.height - h) / 2 + 6
            let b1 = (cut.backing ?? 0) * .pi / 180, b2 = (cut.backing2 ?? cut.backing ?? 0) * .pi / 180
            let r1 = w / 2 * tan(b1), r2 = w / 2 * tan(b2)
            let hip = cut.member == .hip
            var p = Path()
            if hip {
                p.move(to: CGPoint(x: x0, y: y0 + r1)); p.addLine(to: CGPoint(x: x0 + w / 2, y: y0)); p.addLine(to: CGPoint(x: x0 + w, y: y0 + r2))
            } else {
                p.move(to: CGPoint(x: x0, y: y0)); p.addLine(to: CGPoint(x: x0 + w / 2, y: y0 + max(r1, r2))); p.addLine(to: CGPoint(x: x0 + w, y: y0))
            }
            p.addLine(to: CGPoint(x: x0 + w, y: y0 + h)); p.addLine(to: CGPoint(x: x0, y: y0 + h)); p.closeSubpath()
            c.fill(p, with: .color(Color.brand.opacity(0.28)))
            c.stroke(p, with: .color(Color.brand), lineWidth: 2)
            // The roof planes over it (unbacked hips: the planes touch the outside corners).
            var roof = Path()
            let lift = hip ? 0 : max(r1, r2)
            roof.move(to: CGPoint(x: x0 - 40, y: y0 + r1 * (1 + 80 / w) - lift * 0)); roof.addLine(to: CGPoint(x: x0 + w / 2, y: y0 + (hip ? 0 : lift)))
            roof.addLine(to: CGPoint(x: x0 + w + 40, y: y0 + r2 * (1 + 80 / w)))
            if !hip {
                roof = Path()
                roof.move(to: CGPoint(x: x0 - 40, y: y0 - r1 * 80 / w)); roof.addLine(to: CGPoint(x: x0 + w / 2, y: y0 + max(r1, r2)))
                roof.addLine(to: CGPoint(x: x0 + w + 40, y: y0 - r2 * 80 / w))
            }
            c.stroke(roof, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            if let b = cut.backing {
                c.draw(Text(String(format: "%.1f°", b)).font(.caption.weight(.semibold)).foregroundStyle(Color.brand), at: CGPoint(x: x0 - 28, y: y0 + h / 2))
            }
            if let b2 = cut.backing2 {
                c.draw(Text(String(format: "%.1f°", b2)).font(.caption.weight(.semibold)).foregroundStyle(Color.brand), at: CGPoint(x: x0 + w + 28, y: y0 + h / 2))
            }
            let label = hip ? tx("Hip end, looking down its length") : tx("Valley end, looking down its length")
            c.draw(Text(label).font(.caption2).foregroundStyle(.white.opacity(0.7)), at: CGPoint(x: size.width / 2, y: 10))
            if let d = cut.drop, d > 0 {
                c.draw(Text(tx("Drop") + " " + store.length(d)).font(.caption2).foregroundStyle(.white.opacity(0.8)), at: CGPoint(x: size.width / 2, y: size.height - 8))
            }
        }
        .background(Color.drawing, in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Stand-alone rafter calculator

struct RafterCalculatorView: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("rc.member") private var memberRaw = RoofMember.common.rawValue
    @AppStorage("rc.birdsmouth") private var birdsmouth = true
    @AppStorage("rc.ridgeBoard") private var ridgeBoard = true
    @AppStorage("rc.hipTop") private var hipTopRaw = HipTop.drop.rawValue
    @AppStorage("rc.hand") private var rightHand = true

    private var member: RoofMember { RoofMember(rawValue: memberRaw) ?? .common }
    private func v(_ k: String) -> Double? { store.toolValues[k]?.value }

    private var detail: FramingDetail {
        var d = FramingDetail()
        d.rafter = Lumber(thickness: v("rc.rt") ?? 1.5, depth: v("rc.rd") ?? 7.25)
        d.hip = Lumber(thickness: v("rc.ht") ?? 1.5, depth: v("rc.hd") ?? 9.25)
        d.ridgeBoard = ridgeBoard
        d.ridgeThickness = v("rc.ridge")
        d.birdsmouth = birdsmouth
        d.seat = v("rc.seat")
        d.maxNotch = v("rc.notch")
        d.hipTop = HipTop(rawValue: hipTopRaw) ?? .drop
        return d
    }

    private var cut: RafterCut? {
        guard let p = v("rc.p"), let run = v("rc.run"), run > 0 else { return nil }
        let o = v("rc.over") ?? 0
        switch member {
        case .common, .fly, .upper, .cripple, .trimmer: return RafterCut.make(member, run: run, pitch: p, overhang: o, detail: detail)
        case .valleyJack: return RafterCut.valleyJack(run: run, pitch: p, detail: detail, valleyThickness: detail.hip.thickness, planAngle: 45, hand: rightHand ? .right : .left)
        case .hip, .valley: return RafterCut.hipOrValley(member, commonRun: run, pitch: p, overhang: o, detail: detail)
        case .jack: return RafterCut.make(.jack, run: run, pitch: p, overhang: o, detail: detail, hand: rightHand ? .right : .left)
        }
    }

    private var fields: [ToolField] {
        var f = [ToolField(key: "rc.p", title: tx("Pitch (per 12)"), kind: .number),
                 ToolField(key: "rc.run", title: member == .jack ? tx("Distance from the corner") : tx("Common run")),
                 ToolField(key: "rc.over", title: tx("Overhang (level)")),
                 ToolField(key: "rc.rt", title: tx("Rafter thickness")), ToolField(key: "rc.rd", title: tx("Rafter depth"))]
        if member == .hip || member == .valley || member == .jack { f += [ToolField(key: "rc.ht", title: tx("Hip thickness")), ToolField(key: "rc.hd", title: tx("Hip depth"))] }
        if ridgeBoard { f.append(ToolField(key: "rc.ridge", title: tx("Ridge board thickness"))) }
        if birdsmouth { f += [ToolField(key: "rc.seat", title: tx("Seat (bearing)")), ToolField(key: "rc.notch", title: tx("Approved notch limit"))] }
        return f
    }

    var body: some View {
        Form {
            Section {
                SystemPicker()
                Picker(tx("Member"), selection: $memberRaw) {
                    Text(tx("Common rafter")).tag(RoofMember.common.rawValue)
                    Text(tx("Hip rafter")).tag(RoofMember.hip.rawValue)
                    Text(tx("Valley rafter")).tag(RoofMember.valley.rawValue)
                    Text(tx("Hip jack")).tag(RoofMember.jack.rawValue)
                }
                .pickerStyle(.menu)
                MeasureField(title: tx("Pitch (per 12)"), key: "rc.p", kind: .number, suffix: " / 12")
                PitchPresets(key: "rc.p")
                MeasureField(title: member == .jack ? tx("Distance from the corner") : tx("Common run"), key: "rc.run")
                MeasureField(title: tx("Overhang (level)"), key: "rc.over", placeholder: "0")
                if member == .jack {
                    Picker(tx("Hand"), selection: $rightHand) {
                        Text(tx("Long point left")).tag(false)
                        Text(tx("Long point right")).tag(true)
                    }
                    .pickerStyle(.segmented)
                }
            } header: { Text(tx("Rafter")) } footer: {
                Text(member == .jack ? tx("Jack's centre, measured along the wall from the corner. Regular hip, equal pitches.")
                     : (member == .common ? tx("Run: level, wall line to the ridge centre.") : tx("Regular hip or valley: equal pitches, square corner. Enter the commons' run.")))
            }
            if let cut { RafterCutDetail(cut: cut) }
            Section {
                LumberPicker(title: tx("Rafters"), thicknessKey: "rc.rt", depthKey: "rc.rd")
                if member != .common { LumberPicker(title: tx("Hips"), thicknessKey: "rc.ht", depthKey: "rc.hd") }
                Toggle(tx("Ridge board"), isOn: $ridgeBoard)
                if ridgeBoard { MeasureField(title: tx("Ridge board thickness"), key: "rc.ridge", placeholder: store.length(1.5)) }
                Toggle(tx("Birdsmouth"), isOn: $birdsmouth)
                if birdsmouth {
                    MeasureField(title: tx("Seat (bearing)"), key: "rc.seat", placeholder: store.length(3.5))
                    MeasureField(title: tx("Approved notch limit"), key: "rc.notch", placeholder: tx("None given"))
                }
                if member == .hip {
                    Picker(tx("Hip top"), selection: $hipTopRaw) {
                        Text(tx("Dropped")).tag(HipTop.drop.rawValue)
                        Text(tx("Backed")).tag(HipTop.backing.rawValue)
                    }
                }
            } header: { Text(tx("Detail")) } footer: {
                Text(tx("Enter the detail you're building to. The app doesn't decide whether a notch or connection is allowed."))
            }
        }
        .navigationTitle(tx("Rafters & cuts"))
        .charcoalBackground()
        .toolKeypad(fields)
        .onAppear {
            // Real sizes to start from, so the boxes aren't empty.
            for (k, val) in [("rc.rt", 1.5), ("rc.rd", 7.25), ("rc.ht", 1.5), ("rc.hd", 9.25)] where store.toolValues[k] == nil {
                store.toolValues[k] = Quantity(value: val, dimension: 1)
            }
        }
        .onDisappear { store.toolEdit = nil }
    }
}
