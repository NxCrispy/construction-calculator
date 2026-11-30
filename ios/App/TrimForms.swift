import SwiftUI

/// Shared helpers for forms that edit one trim.
private struct TrimBinder {
    let trims: TrimStore
    let orderID: UUID
    let itemID: UUID

    var item: TrimItem { trims.item(orderID, itemID) ?? TrimItem() }

    func bind<T>(_ kp: WritableKeyPath<TrimItem, T>, undoable: Bool = true) -> Binding<T> {
        Binding(get: { item[keyPath: kp] }, set: { v in trims.updateItem(orderID, itemID, undoable: undoable) { $0[keyPath: kp] = v } })
    }

    func checkpoint() { trims.checkpoint(orderID, itemID) }
    func change(_ edit: (inout TrimItem) -> Void) { trims.updateItem(orderID, itemID, edit) }
}

// MARK: - Material

/// Which part of a form to show: the details page shows the basics of both, then one "More" switch for the rest.
enum TrimFormPart { case basic, notes, extra }

// MARK: - Details (material and quantity on one page)

struct TrimDetailsForm: View {
    @Environment(CalculatorStore.self) private var calc
    let orderID: UUID
    let itemID: UUID
    /// Only what goes on the order form is shown; everything else is under "More".
    @AppStorage("trimDetailsMore") private var more = false

    var body: some View {
        Form {
            TrimMaterialForm(orderID: orderID, itemID: itemID, part: .basic)
            TrimQuantityForm(orderID: orderID, itemID: itemID, part: .basic)
            TrimMaterialForm(orderID: orderID, itemID: itemID, part: .notes)
            Section {
                Toggle(tx("More"), isOn: $more)
            } footer: {
                if !more { Text(tx("Thickness, colour code, finish, shop data, several lengths, overlaps and waste.")) }
            }
            if more {
                TrimQuantityForm(orderID: orderID, itemID: itemID, part: .extra)
                TrimMaterialForm(orderID: orderID, itemID: itemID, part: .extra)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        // Scrolling the page puts the number keypad away too.
        .simultaneousGesture(DragGesture(minimumDistance: 24).onChanged { _ in if calc.toolEdit != nil { calc.endEdit() } })
        .charcoalBackground()
    }
}

struct TrimMaterialForm: View {
    @Environment(TrimStore.self) private var trims
    @Environment(CalculatorStore.self) private var calc
    let orderID: UUID
    let itemID: UUID
    var part: TrimFormPart = .basic

    var body: some View {
        let b = TrimBinder(trims: trims, orderID: orderID, itemID: itemID)
        let item = b.item
        let m = item.material
        let fab = item.fabrication
        let f = calc.trimFormat(trims.library.settings)
        let presets = trims.library.thicknessPresets[m.material.rawValue] ?? []
        Group {
          if part == .basic {
            Section(tx("Trim")) {
                TextField(tx("Description"), text: b.bind(\.description, undoable: false))
                TextField(tx("Installation location"), text: b.bind(\.location, undoable: false))
            }
            Section {
                Picker(tx("Material"), selection: b.bind(\.material.material)) {
                    ForEach(TrimMaterial.allCases) { Text(TrimNames.material($0, .device)).tag($0) }
                }
                if m.material == .custom {
                    TextField(tx("Material name"), text: b.bind(\.material.customMaterial, undoable: false))
                }
                if !TrimGauge.available(m.material).isEmpty {
                    // Type the gauge (26 → 26 ga); the thickness comes from this material's chart.
                    TrimValueRow(title: tx("Gauge"), key: "trim.gauge", text: TrimGauge.label(m), placeholder: tx("Enter"),
                                 kind: .number, current: TrimGauge.label(m).flatMap { Double($0.filter(\.isNumber)) }, onBegin: b.checkpoint)
                } else {
                    thicknessRow(b, m, f)
                }
                Picker(tx("Colour"), selection: b.bind(\.material.colour)) {
                    ForEach(TrimColour.allCases) { Text(TrimNames.colour($0, .device)).tag($0) }
                }
                if m.colour == .custom {
                    TextField(tx("Colour name"), text: b.bind(\.material.customColour, undoable: false))
                }
            }
          }
          if part == .notes {
            Section {
                TextField(tx("Notes for this trim"), text: b.bind(\.notes, undoable: false), axis: .vertical)
            }
          }
            if part == .extra {
                Section {
                    if !TrimGauge.available(m.material).isEmpty { thicknessRow(b, m, f) }
                    if !presets.isEmpty || m.thickness != nil {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(presets, id: \.self) { t in
                                    Button(f.thickness(t)) { b.change { $0.material.thickness = t } }
                                        .buttonStyle(.bordered)
                                        .tint(m.thickness == t ? .brand : .gray)
                                        .contextMenu {
                                            Button(tx("Remove preset"), role: .destructive) {
                                                trims.library.thicknessPresets[m.material.rawValue]?.removeAll { $0 == t }
                                            }
                                        }
                                }
                                if let t = m.thickness, !presets.contains(t) {
                                    Button(tx("Save {0} as a preset", f.thickness(t))) {
                                        trims.library.thicknessPresets[m.material.rawValue, default: []].append(t)
                                        trims.library.thicknessPresets[m.material.rawValue]?.sort()
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                    TextField(tx("Gauge"), text: b.bind(\.material.gauge, undoable: false),
                              prompt: Text(TrimGauge.label(m) ?? tx("Gauge (as your supplier lists it)")))
                    TextField(tx("Grade or alloy"), text: b.bind(\.material.grade, undoable: false))
                    TextField(tx("Manufacturer colour code"), text: b.bind(\.material.colourCode, undoable: false))
                    Picker(tx("Finish"), selection: b.bind(\.material.gloss)) {
                        ForEach(TrimGloss.allCases) { Text(TrimNames.gloss($0, .device)).tag($0) }
                    }
                    TextField(tx("Texture"), text: b.bind(\.material.texture, undoable: false))
                    Picker(tx("Coating"), selection: b.bind(\.material.coating)) {
                        ForEach(CoatingSides.allCases) { Text(TrimNames.coating($0, .device)).tag($0) }
                    }
                    Picker(tx("Protective film"), selection: Binding(
                        get: { m.protectiveFilm.map { $0 ? 1 : 2 } ?? 0 },
                        set: { v in b.change { $0.material.protectiveFilm = v == 0 ? nil : v == 1 } })) {
                        Text(tx("Not specified")).tag(0)
                        Text(tx("Yes")).tag(1)
                        Text(tx("No")).tag(2)
                    }
                    TextField(tx("Material notes"), text: b.bind(\.material.notes, undoable: false), axis: .vertical)
                } footer: {
                    Text(tx("Each material has its own gauge chart (nominal thicknesses); check with your supplier."))
                }
                Section {
                    TrimValueRow(title: tx("Inside bend radius"), key: "trim.radius", text: fab.insideRadius.map { f.thickness($0) },
                                 placeholder: tx("Not specified"), current: fab.insideRadius, onBegin: b.checkpoint)
                    TrimValueRow(title: tx("K-factor"), key: "trim.k", text: fab.kFactor.map { MeasureFormat.decimal($0, places: 3, suffix: "").text },
                                 placeholder: tx("Not specified"), kind: .number, current: fab.kFactor, onBegin: b.checkpoint)
                    TrimValueRow(title: tx("Hem allowance (per closed hem)"), key: "trim.hemallow", text: fab.hemAllowance.map { f.thickness($0) },
                                 placeholder: tx("Not specified"), current: fab.hemAllowance, onBegin: b.checkpoint)
                    TrimValueRow(title: tx("Maximum stock width"), key: "trim.maxwidth", text: fab.maxStockWidth.map { f.short($0) },
                                 placeholder: tx("Not specified"), current: fab.maxStockWidth, onBegin: b.checkpoint)
                    TrimValueRow(title: tx("Minimum flange"), key: "trim.minflange", text: fab.minFlange.map { f.short($0) },
                                 placeholder: tx("Not specified"), current: fab.minFlange, onBegin: b.checkpoint)
                    TrimValueRow(title: tx("Maximum piece length"), key: "trim.maxpiece", text: fab.maxPieceLength.map { f.long($0) },
                                 placeholder: tx("Not specified"), current: fab.maxPieceLength, onBegin: b.checkpoint)
                    let estimate = TrimFabrication.estimate(item)
                    HStack {
                        Text(tx("Flat width"))
                        Spacer()
                        if let w = estimate.width {
                            Text("≈ " + f.short(w)).foregroundStyle(.brand)
                        } else {
                            Text(tx("Needs shop data")).foregroundStyle(.secondary)
                        }
                    }
                    if estimate.width == nil && !estimate.missing.isEmpty {
                        Text(tx("Missing: {0}", estimate.missing.map { tx($0) }.joined(separator: ", "))).font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text(tx("Shop data (optional)"))
                } footer: {
                    Text(tx("Only used for a flat-width estimate and checks. It's an estimate, not a verified flat pattern — your shop's numbers come first."))
                }
                Section {
                    HStack {
                        Text(tx("Revision"))
                        Spacer()
                        Text("\(item.revision)").foregroundStyle(.secondary)
                    }
                } footer: {
                    Text(tx("The revision goes up when a trim is changed after it was exported."))
                }
            }
        }
    }

    private func thicknessRow(_ b: TrimBinder, _ m: MaterialSpec, _ f: TrimFormat) -> some View {
        TrimValueRow(title: tx("Thickness"), key: "trim.thick", text: m.thickness.map { f.thickness($0) },
                     placeholder: tx("Not specified"), current: m.thickness, onBegin: b.checkpoint)
    }
}

// MARK: - Quantity

struct TrimQuantityForm: View {
    @Environment(TrimStore.self) private var trims
    @Environment(CalculatorStore.self) private var calc
    let orderID: UUID
    let itemID: UUID
    var part: TrimFormPart = .basic
    /// Simple by default: how many pieces of what length (or a total length). Runs, overlaps and waste are under "More".
    @AppStorage("trimDetailsMore") private var more = false

    var body: some View {
        let b = TrimBinder(trims: trims, orderID: orderID, itemID: itemID)
        let item = b.item
        let q = item.quantity
        let s = TrimOrderMath.summarize(q)
        let f = calc.trimFormat(trims.library.settings)
        Group {
          if part == .basic {
            Section {
                Picker(tx("Order by"), selection: Binding(get: { q.method }, set: { m in
                    calc.endEdit()
                    b.change { $0.quantity.method = m; Self.ensurePieces(&$0.quantity) }
                })) {
                    ForEach(OrderMethod.allCases.filter { more || q.method == .coverage || $0 != .coverage }) {
                        Text(TrimNames.method($0, .device)).tag($0)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                if more { Text(methodHelp(q.method)) }
            }
            switch q.method {
            case .linear:
                Section {
                    TrimValueRow(title: tx("Total length"), key: "trim.qty.linear", text: q.linearTotal.map { f.long($0) },
                                 current: q.linearTotal, onBegin: b.checkpoint)
                }
            case .pieces:
                ForEach(q.runs.indices, id: \.self) { r in
                    runSection(b, q, r, f)
                }
                if more {
                    Section {
                        Button(tx("Add a separate run"), systemImage: "plus") { b.change { $0.quantity.runs.append(TrimRun()) } }
                    } footer: {
                        Text(tx("Overlaps are only taken off between pieces of the same run."))
                    }
                }
            case .coverage:
                Section {
                    TrimValueRow(title: tx("Stock piece length"), key: "trim.qty.stock", text: q.stockLength.map { f.long($0) },
                                 current: q.stockLength, onBegin: b.checkpoint)
                    stockChips(f) { len in b.change { $0.quantity.stockLength = len } }
                }
                ForEach(q.runs.indices, id: \.self) { r in
                    Section {
                        TextField(tx("Run name (optional)"), text: b.bind(\.quantity.runs[r].name, undoable: false))
                        TrimValueRow(title: tx("Installed length needed"), key: "trim.qty.r.\(r).req",
                                     text: q.runs[r].required.map { f.long($0) }, current: q.runs[r].required, onBegin: b.checkpoint)
                        if r < s.stockPieces.count, s.stockPieces[r] > 0 {
                            Text(tx("{0} pcs × {1}", "\(s.stockPieces[r])", f.long(q.stockLength ?? 0))).foregroundStyle(.brand)
                        }
                        if q.runs.count > 1 {
                            Button(tx("Remove run"), role: .destructive) { b.change { $0.quantity.runs.remove(at: r) } }
                        }
                    } header: {
                        Text(q.runs[r].name.isEmpty ? tx("Run {0}", "\(r + 1)") : q.runs[r].name)
                    }
                }
                Section {
                    Button(tx("Add a separate run"), systemImage: "plus") { b.change { $0.quantity.runs.append(TrimRun()) } }
                }
            }
            Section {
                total(tx("Total ordered"), f.long(s.orderedWithWaste), bold: true)
                ForEach(Array(TrimValidation.quantityIssues(q, maxPiece: item.fabrication.maxPieceLength).enumerated()), id: \.offset) { _, issue in
                    Label(issue.text(.device), systemImage: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(issue.severity == .error ? Color.red : Color.brand)
                }
            }
          }
            if part == .extra {
                Section(tx("Joints and waste")) {
                    if q.method != .linear {
                        TrimValueRow(title: tx("Overlap per joint"), key: "trim.qty.overlap", text: f.short(q.overlap),
                                     current: q.overlap, onBegin: b.checkpoint)
                    }
                    TrimValueRow(title: tx("Waste allowance"), key: "trim.qty.waste", text: f.percent(q.wastePercent),
                                 kind: .number, current: q.wastePercent, onBegin: b.checkpoint)
                }
                Section(tx("Totals")) {
                    if q.method != .linear { total(tx("Total pieces"), "\(s.pieces)") }
                    total(tx("Before waste"), f.linear(s.ordered))
                    if q.method != .linear && s.joints > 0 {
                        total(tx("Joints"), "\(s.joints) × \(f.short(q.overlap)) = \(f.short(s.overlapTotal))")
                        total(tx("Installed coverage"), f.long(s.coverage))
                    }
                    if let excess = s.excess { total(tx("Extra over what's needed"), f.long(excess)) }
                }
            }
        }
        .onAppear {
            // Pieces always has a row to fill in (a trim could have been saved with none).
            if q.method == .pieces, q.runs.first?.groups.isEmpty ?? true {
                trims.updateItem(orderID, itemID, undoable: false) { Self.ensurePieces(&$0.quantity) }
            }
        }
    }

    /// Pieces always starts with one row: 0 pieces of 10' (sheets are 10' long).
    static func ensurePieces(_ q: inout TrimQuantity) {
        guard q.method == .pieces else { return }
        if q.runs.isEmpty { q.runs = [TrimRun()] }
        if q.runs[0].groups.isEmpty { q.runs[0].groups = [PieceGroup(count: 0, length: 120)] }
    }

    private func methodHelp(_ m: OrderMethod) -> String {
        switch m {
        case .linear: return tx("A total length; the supplier cuts it.")
        case .pieces: return tx("Pieces of set lengths. Mix lengths, and split into runs.")
        case .coverage: return tx("The installed length you need; BuildKey works out the stock pieces.")
        }
    }

    private func total(_ title: String, _ value: String, bold: Bool = false) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.brand).fontWeight(bold ? .semibold : .regular)
        }
    }

    @ViewBuilder
    private func runSection(_ b: TrimBinder, _ q: TrimQuantity, _ r: Int, _ f: TrimFormat) -> some View {
        Section {
            if q.runs.count > 1 {
                TextField(tx("Run name (optional)"), text: b.bind(\.quantity.runs[r].name, undoable: false))
            }
            ForEach(q.runs[r].groups.indices, id: \.self) { g in
                let group = q.runs[r].groups[g]
                Stepper(value: Binding(get: { group.count }, set: { v in b.change { $0.quantity.runs[r].groups[g].count = max(0, v) } }),
                        in: 0...9999) {
                    HStack {
                        Text(tx("Pieces"))
                        Spacer()
                        Text("\(group.count)").foregroundStyle(.brand).monospacedDigit()
                    }
                }
                TrimValueRow(title: tx("Length each"), key: "trim.qty.r.\(r).g.\(g).len", text: f.long(group.length),
                             current: group.length, onBegin: b.checkpoint)
                stockChips(f) { len in b.change { $0.quantity.runs[r].groups[g].length = len } }
                if q.runs[r].groups.count > 1 {
                    Button(tx("Remove this length"), role: .destructive) { b.change { $0.quantity.runs[r].groups.remove(at: g) } }
                        .font(.footnote)
                }
            }
            if more { Button(tx("Add a piece length"), systemImage: "plus") {
                // Sheets are 10' long: start new pieces at 10' when that's one of the stock lengths.
                let presets = trims.library.stockPresets
                let length = presets.contains(120) ? 120 : (presets.first ?? 120)
                b.change { $0.quantity.runs[r].groups.append(PieceGroup(count: 1, length: length)) }
            } }
            if q.runs.count > 1 {
                Button(tx("Remove run"), role: .destructive) { b.change { $0.quantity.runs.remove(at: r) } }
            }
        } header: {
            Text(q.runs.count > 1 ? (q.runs[r].name.isEmpty ? tx("Run {0}", "\(r + 1)") : q.runs[r].name) : tx("Pieces"))
        }
    }

    /// Stock length presets (editable: long-press to remove, save the current length to add).
    private func stockChips(_ f: TrimFormat, set: @escaping (Double) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(trims.library.stockPresets, id: \.self) { len in
                    Button(f.long(len)) { set(len) }
                        .buttonStyle(.bordered)
                        .contextMenu {
                            Button(tx("Remove preset"), role: .destructive) { trims.library.stockPresets.removeAll { $0 == len } }
                        }
                }
                if more { Menu {
                    ForEach([72.0, 96, 120, 126, 144, 168, 192, 240], id: \.self) { len in
                        if !trims.library.stockPresets.contains(len) {
                            Button(f.long(len)) { trims.library.stockPresets.append(len); trims.library.stockPresets.sort() }
                        }
                    }
                } label: {
                    Label(tx("Preset"), systemImage: "plus")
                }
                .buttonStyle(.bordered) }
            }
        }
    }
}
