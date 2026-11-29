import SwiftUI

enum Tool: String, CaseIterable, Identifiable, Hashable {
    case stairs = "Stairs"
    case pitch = "Roof pitch"
    case diagonal = "Diagonal / square"
    case layout = "Layout marks"
    case even = "Even spacing"
    case panels = "Wall panels"
    case rake = "Rake wall"
    case concrete = "Concrete"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .stairs: return "stairs"
        case .pitch: return "angle"
        case .diagonal: return "triangle"
        case .layout: return "ruler"
        case .even: return "rectangle.split.3x1"
        case .panels: return "square.grid.3x2"
        case .rake: return "house"
        case .concrete: return "cube"
        }
    }

    var subtitle: String {
        switch self {
        case .stairs: return "Steps, riser, tread, stringer"
        case .pitch: return "X/12, angle, slope, rafter"
        case .diagonal: return "Check a corner for square"
        case .layout: return "Stud and joist marks on center"
        case .even: return "Balusters, pickets, fence boards"
        case .panels: return "Split a wall into panels"
        case .rake: return "Stud lengths on a sloped wall"
        case .concrete: return "Slabs, footings, post holes"
        }
    }
}

struct ToolsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Tool.allCases) { tool in
                NavigationLink(value: tool) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tool.rawValue)
                            Text(tool.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: tool.icon).foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle("Tools")
            .navigationDestination(for: Tool.self) { tool in
                switch tool {
                case .stairs: StairsTool()
                case .pitch: PitchTool()
                case .diagonal: DiagonalTool()
                case .layout: LayoutTool()
                case .even: EvenSpacingTool()
                case .panels: WallPanelsTool()
                case .rake: RakeWallTool()
                case .concrete: ConcreteTool()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .tint(.orange)
    }
}

// MARK: - Stairs

struct StairsTool: View {
    @Environment(CalculatorStore.self) private var store
    @State private var risers: Int?

    var body: some View {
        let values = store.toolValues
        let defaultMax = store.isMetric ? 200 / 25.4 : 7.75
        let maxRiser = values["stairs.max"]?.value ?? defaultMax
        let r = values["stairs.rise"].flatMap {
            Tools.stairs(totalRise: $0.value, totalRun: values["stairs.run"]?.value,
                         treadDepth: values["stairs.tread"]?.value, maxRiser: maxRiser, risers: risers)
        }
        Form {
            Section {
                SystemPicker()
                ToolDiagram(aspect: 1.35, labels: [
                    store.inputLabel("stairs.rise", "Height", 0.87, 0.52),
                    store.inputLabel("stairs.run", "Run", 0.45, 0.92),
                    store.inputLabel("stairs.tread", "Tread", 0.58, 0.1),
                    store.resultLabel("riser", "Riser", 0.17, 0.58, r.map { store.length($0.riserHeight) }),
                    store.resultLabel("stringer", "Stringer", 0.4, 0.36, r?.stringer.map { store.length($0) }),
                    store.resultLabel("angle", "Angle", 0.3, 0.77, r?.angle.map { store.number($0, places: 1) + "°" }),
                ]) { s in
                    var profile: [Sketch.P] = [(0.12, 0.85)]
                    for i in 0..<5 {
                        let x = 0.12 + Double(i) * 0.132
                        let y = 0.85 - Double(i + 1) * 0.13
                        profile.append((x, y))
                        profile.append((x + 0.132, y))
                    }
                    s.fill(profile + [(0.78, 0.85)])
                    s.stroke(profile)
                    s.stroke([(0.04, 0.85), (0.8, 0.85)], width: 1.5)
                    s.stroke([(0.12, 0.85), (0.78, 0.2)], width: 1.5, color: .orange, dashed: true)
                    s.angleArc(at: (0.12, 0.85), radius: 0.09, from: 0, to: 36)
                    s.dimension((0.86, 0.2), (0.86, 0.85))
                    s.dimension((0.12, 0.92), (0.78, 0.92))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            } footer: {
                Text("Tap a box to enter it. Height is finished floor to finished floor. Add the run or a tread depth for the stringer and angle.")
            }
            if let r {
                Section("Steps") {
                    CountStepper(title: "Risers", value: r.risers, range: 1...60) { risers = $0 }
                    if r.overMaxRiser {
                        Text("Risers are taller than your max. Add a riser.").font(.footnote).foregroundStyle(.red)
                    }
                    ResultRow("Treads", "\(r.treads)")
                    if let tread = r.treadDepth { ResultRow("Tread depth", store.length(tread)) }
                    if let run = r.totalRun { ResultRow("Total run", store.length(run)) }
                }
            }
            Section {
                MeasureField(title: "Max riser", key: "stairs.max", placeholder: store.length(defaultMax))
            } footer: {
                Text("Check your local code for riser and tread limits.")
            }
        }
        .navigationTitle("Stairs")
        .onChange(of: values["stairs.rise"]) { risers = nil }
        .onChange(of: values["stairs.max"]) { risers = nil }
    }
}

// MARK: - Roof pitch

struct PitchTool: View {
    @Environment(CalculatorStore.self) private var store
    @State private var byAngle = false

    var body: some View {
        let values = store.toolValues
        let p: Tools.Pitch? = {
            guard let run = values["pitch.run"]?.value else { return nil }
            if byAngle { return values["pitch.angle"].flatMap { Tools.pitch(angle: $0.value, run: run) } }
            return values["pitch.rise"].flatMap { Tools.pitch(rise: $0.value, run: run) }
        }()
        let angleText = p.map { store.number($0.angle, places: 1) + "°" }
        Form {
            Section {
                SystemPicker()
                Picker("Enter", selection: $byAngle) {
                    Text("Rise and run").tag(false)
                    Text("Angle and run").tag(true)
                }
                .pickerStyle(.segmented)
                ToolDiagram(aspect: 1.5, labels: [
                    byAngle
                        ? store.resultLabel("rise", "Rise", 0.88, 0.52, p.map { store.length($0.rise) })
                        : store.inputLabel("pitch.rise", "Rise", 0.88, 0.52),
                    store.inputLabel("pitch.run", "Run", 0.47, 0.9),
                    byAngle
                        ? store.inputLabel("pitch.angle", "Angle", 0.33, 0.7, kind: .number, suffix: "°")
                        : store.resultLabel("angle", "Angle", 0.33, 0.7, angleText),
                    store.resultLabel("rafter", "Rafter", 0.42, 0.42, p.map { store.length($0.rafter) }),
                    store.resultLabel("pitch", "Pitch", 0.2, 0.2, p.map { store.number($0.perTwelve, places: 2) + " / 12" }),
                ]) { s in
                    s.fill([(0.12, 0.8), (0.82, 0.8), (0.82, 0.24)])
                    s.stroke([(0.12, 0.8), (0.82, 0.8), (0.82, 0.24)], closed: true)
                    s.rightAngle(at: (0.82, 0.8), towardX: -1, towardY: -1)
                    s.angleArc(at: (0.12, 0.8), radius: 0.12, from: 0, to: 28)
                    s.dimension((0.9, 0.24), (0.9, 0.8))
                    s.dimension((0.12, 0.9), (0.82, 0.9))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            } footer: {
                Text("Run is the level distance. For a gable roof, use half the span.")
            }
            if let p {
                Section("More") {
                    ResultRow("Slope", store.number(p.percent, places: 1) + "%")
                    ResultRow("Rise per metre", store.number(p.perMeter, places: 0) + " mm")
                    ResultRow("Rise per foot", store.length(p.perTwelve))
                }
            }
        }
        .navigationTitle("Roof pitch")
    }
}

// MARK: - Diagonal / square

struct DiagonalTool: View {
    @Environment(CalculatorStore.self) private var store

    var body: some View {
        let values = store.toolValues
        let a = values["diag.a"]?.value
        let b = values["diag.b"]?.value
        let c = values["diag.c"]?.value
        let t = Tools.triangle(sideA: a, sideB: b, diagonal: c)
        let presets = store.isMetric ? Self.metricPresets : Self.imperialPresets
        Form {
            Section {
                SystemPicker()
                ToolDiagram(aspect: 1.4, labels: [
                    label("diag.a", "Side A", 0.46, 0.9, entered: a, computed: t?.sideA),
                    label("diag.b", "Side B", 0.88, 0.5, entered: b, computed: t?.sideB),
                    label("diag.c", "Diagonal", 0.4, 0.42, entered: c, computed: t?.diagonal),
                ]) { s in
                    s.stroke([(0.12, 0.8), (0.12, 0.2), (0.8, 0.2)], width: 1.5, color: .secondary, dashed: true)
                    s.fill([(0.12, 0.8), (0.8, 0.8), (0.8, 0.2)])
                    s.stroke([(0.12, 0.8), (0.8, 0.8), (0.8, 0.2), (0.12, 0.8)])
                    s.rightAngle(at: (0.8, 0.8), towardX: -1, towardY: -1)
                    s.dimension((0.12, 0.9), (0.8, 0.9))
                    s.dimension((0.88, 0.2), (0.88, 0.8))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                HStack(spacing: 8) {
                    ForEach(presets, id: \.0) { preset in
                        Button(preset.0) {
                            store.toolValues["diag.a"] = Quantity(value: preset.1, dimension: 1)
                            store.toolValues["diag.b"] = Quantity(value: preset.2, dimension: 1)
                            store.toolValues["diag.c"] = nil
                        }
                        .buttonStyle(.bordered)
                        .font(.caption)
                    }
                }
                .tint(.orange)
            } footer: {
                Text("Fill in two to get the third. Fill in all three to check if a corner is square.")
            }
            if let t, let off = t.outOfSquare {
                Section("Square check") {
                    ResultRow("Square diagonal", store.length(t.diagonal), highlight: true)
                    if abs(off) <= 1.0 / 32 {
                        ResultRow("Your corner", "Square")
                    } else {
                        ResultRow(off > 0 ? "Diagonal too long by" : "Diagonal too short by", store.length(abs(off)), warning: true)
                    }
                }
            }
        }
        .navigationTitle("Diagonal / square")
    }

    /// Quick 3-4-5 triangles: (label, side A in inches, side B in inches).
    private static let imperialPresets: [(String, Double, Double)] = [
        ("3 · 4 · 5 ft", 36.0, 48.0),
        ("6 · 8 · 10 ft", 72.0, 96.0),
        ("9 · 12 · 15 ft", 108.0, 144.0),
    ]
    private static let mm: Double = 1.0 / 25.4
    private static let metricPresets: [(String, Double, Double)] = [
        ("0.6 · 0.8 · 1 m", 600.0 * mm, 800.0 * mm),
        ("1.2 · 1.6 · 2 m", 1200.0 * mm, 1600.0 * mm),
        ("3 · 4 · 5 m", 3000.0 * mm, 4000.0 * mm),
    ]

    /// Shows what you typed, or the worked-out value as an answer you can still type over.
    private func label(_ key: String, _ title: String, _ x: Double, _ y: Double,
                       entered: Double?, computed: Double?) -> DiagramLabel {
        if entered == nil, let computed {
            return store.resultLabel(key, title, x, y, store.length(computed), editKey: key)
        }
        return store.inputLabel(key, title, x, y)
    }
}

// MARK: - Layout marks

struct LayoutTool: View {
    @Environment(CalculatorStore.self) private var store

    var body: some View {
        let values = store.toolValues
        let marks: [Double] = {
            guard let length = values["layout.length"]?.value, let spacing = values["layout.spacing"]?.value else { return [] }
            return Tools.layoutMarks(length: length, spacing: spacing, pieceWidth: values["layout.width"]?.value)
        }()
        Form {
            Section {
                SystemPicker()
                ToolDiagram(aspect: 2.0, labels: [
                    store.inputLabel("layout.length", "Length", 0.5, 0.89),
                    store.inputLabel("layout.spacing", "On center", 0.36, 0.43),
                    store.inputLabel("layout.width", "Width", 0.14, 0.27),
                    store.resultLabel("pieces", "Pieces", 0.78, 0.43, marks.isEmpty ? nil : "\(marks.count)"),
                ]) { s in
                    s.rect(0.04, 0.1, 0.92, 0.05, fill: s.mid)
                    s.rect(0.04, 0.72, 0.92, 0.05, fill: s.mid)
                    for x in [0.04, 0.24, 0.44, 0.64, 0.92] {
                        s.rect(x, 0.15, 0.04, 0.57, fill: s.light)
                    }
                    s.dimension((0.26, 0.6), (0.46, 0.6))
                    s.dimension((0.04, 0.89), (0.96, 0.89))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                PresetRow(key: "layout.spacing")
            } footer: {
                Text("Width is optional (1 1/2 in, 38 mm): marks then go to the edge of each piece so centers land on spacing. Pieces at both ends are included.")
            }
            if !marks.isEmpty {
                MarksSection(title: "Marks from the start", marks: marks)
            }
        }
        .navigationTitle("Layout marks")
    }
}

// MARK: - Even spacing

struct EvenSpacingTool: View {
    @Environment(CalculatorStore.self) private var store
    @State private var pieces: Int?

    var body: some View {
        let values = store.toolValues
        let r: Tools.EvenSpacing? = {
            guard let length = values["even.length"]?.value, let width = values["even.width"]?.value,
                  let gap = values["even.gap"]?.value else { return nil }
            return Tools.evenSpacing(length: length, pieceWidth: width, maxGap: gap, pieces: pieces)
        }()
        Form {
            Section {
                SystemPicker()
                ToolDiagram(aspect: 2.0, labels: [
                    store.inputLabel("even.length", "Between posts", 0.5, 0.9),
                    store.inputLabel("even.width", "Width", 0.5, 0.09),
                    store.inputLabel("even.gap", "Max gap", 0.79, 0.09),
                    store.resultLabel("gap", "Gap", 0.43, 0.46, r.map { store.length($0.gap) }),
                ]) { s in
                    s.rect(0.03, 0.14, 0.04, 0.68, fill: s.mid)
                    s.rect(0.93, 0.14, 0.04, 0.68, fill: s.mid)
                    s.rect(0.07, 0.2, 0.86, 0.04, fill: s.light)
                    s.rect(0.07, 0.7, 0.86, 0.04, fill: s.light)
                    for x in [0.21, 0.36, 0.5, 0.64, 0.79] {
                        s.rect(x - 0.0125, 0.24, 0.025, 0.46, fill: s.light)
                    }
                    s.dimension((0.3725, 0.58), (0.4875, 0.58))
                    s.dimension((0.07, 0.9), (0.93, 0.9))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            } footer: {
                Text("Equal gaps between every piece and at both ends. For balusters, use your code's max opening.")
            }
            if let r {
                Section("Result") {
                    CountStepper(title: "Pieces", value: r.pieces, range: 0...500) { pieces = $0 }
                    if r.overMaxGap {
                        Text("Gap is over your max. Add a piece.").font(.footnote).foregroundStyle(.red)
                    }
                    ResultRow("On center", store.length(r.onCenter))
                }
                if !r.marks.isEmpty {
                    MarksSection(title: "Edge of each piece from the start", marks: r.marks)
                }
            }
        }
        .navigationTitle("Even spacing")
        .onChange(of: values["even.length"]) { pieces = nil }
        .onChange(of: values["even.width"]) { pieces = nil }
        .onChange(of: values["even.gap"]) { pieces = nil }
    }
}

// MARK: - Wall panels

struct WallPanelsTool: View {
    @Environment(CalculatorStore.self) private var store
    @State private var columns = 3
    @State private var rows = 1

    var body: some View {
        let values = store.toolValues
        let columnPattern = Tools.pattern(store.toolText["panels.columns"] ?? "")
        let rowPattern = Tools.pattern(store.toolText["panels.rows"] ?? "")
        let columnSizes = columnPattern ?? Array(repeating: 1, count: columns)
        let rowSizes = rowPattern ?? Array(repeating: 1, count: rows)
        let width = values["panels.width"]?.value
        let height = values["panels.height"]?.value
        let gap = values["panels.gap"]?.value
        let result: Tools.WallPanels? = {
            guard let width, let height, let gap else { return nil }
            return Tools.wallPanels(width: width, height: height, columns: columnSizes, rows: rowSizes,
                                    gap: gap, edge: values["panels.edge"]?.value)
        }()
        // The drawing uses your sizes once they work, or a sample wall until then.
        let drawW = result == nil ? 144.0 : width ?? 144
        let drawH = result == nil ? 96.0 : height ?? 96
        let drawing = result
            ?? Tools.wallPanels(width: 144, height: 96, columns: columnSizes, rows: rowSizes, gap: 5, edge: 7)
            ?? Tools.wallPanels(width: 144, height: 96, columns: [1, 1, 1], rows: [1], gap: 5, edge: 7)!
        let mapX: (Double) -> Double = { 0.05 + 0.78 * $0 / drawW }
        let mapY: (Double) -> Double = { 0.05 + 0.75 * $0 / drawH }
        var labels: [DiagramLabel] = [
            store.inputLabel("panels.width", "Wall width", 0.44, 0.91),
            store.inputLabel("panels.height", "Height", 0.88, 0.43),
        ]
        if let result, result.columnWidths.count <= 5 {
            for (index, w) in result.columnWidths.enumerated() {
                labels.append(store.resultLabel("col\(index)", "Panel", mapX(result.columnStarts[index] + w / 2),
                                                mapY(result.rowStarts[0] + result.rowHeights[0] / 2), store.length(w)))
            }
        }
        return Form {
            Section {
                SystemPicker()
                ToolDiagram(aspect: 1.6, labels: labels) { s in
                    s.rect(0.05, 0.05, 0.78, 0.75, fill: s.light)
                    for (column, x) in drawing.columnStarts.enumerated() {
                        for (row, y) in drawing.rowStarts.enumerated() {
                            let x0 = mapX(x)
                            let y0 = mapY(y)
                            s.rect(x0, y0, mapX(x + drawing.columnWidths[column]) - x0,
                                   mapY(y + drawing.rowHeights[row]) - y0, width: 2)
                        }
                    }
                    s.dimension((0.05, 0.91), (0.83, 0.91))
                    s.dimension((0.9, 0.05), (0.9, 0.8))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            } footer: {
                Text("Height is the area you're paneling (e.g. top of baseboard to under the crown).")
            }
            Section {
                MeasureField(title: "Space between panels", key: "panels.gap")
                MeasureField(title: "Space at edges", key: "panels.edge", placeholder: "Same as between")
                if columnPattern == nil {
                    Stepper("Panels across: \(columns)", value: $columns, in: 1...20)
                }
                TextField("Sizes across, e.g. 1 2 1", text: Binding(
                    get: { store.toolText["panels.columns"] ?? "" },
                    set: { store.toolText["panels.columns"] = $0 }))
                    .keyboardType(.numbersAndPunctuation)
                if rowPattern == nil {
                    Stepper("Rows: \(rows)", value: $rows, in: 1...10)
                }
                TextField("Sizes top to bottom, e.g. 2 1", text: Binding(
                    get: { store.toolText["panels.rows"] ?? "" },
                    set: { store.toolText["panels.rows"] = $0 }))
                    .keyboardType(.numbersAndPunctuation)
            } header: {
                Text("Layout")
            } footer: {
                Text("For board and batten, the space is your batten width. Leave sizes empty for equal panels; 1 2 1 makes the middle twice as wide, 2 1 makes the top row twice as tall.")
            }
            if let result {
                Section("Panel sizes") {
                    ForEach(Array(result.columnWidths.enumerated()), id: \.offset) { index, w in
                        ResultRow(result.columnWidths.count == 1 ? "Width" : "Width, column \(index + 1)", store.length(w), highlight: true)
                    }
                    ForEach(Array(result.rowHeights.enumerated()), id: \.offset) { index, h in
                        ResultRow(result.rowHeights.count == 1 ? "Height" : "Height, row \(index + 1)", store.length(h), highlight: true)
                    }
                }
                MarksSection(title: "Left edge of each column, from the left", marks: result.columnStarts)
                if result.rowStarts.count > 1 {
                    MarksSection(title: "Top edge of each row, from the top", marks: result.rowStarts)
                }
                Section("Material") {
                    ResultRow("Picture-frame moulding", store.length(result.frameMoulding))
                    ResultRow("Battens", "\(result.verticalBattens) up, \(result.horizontalBattens) across")
                    ResultRow("Batten length total", store.length(result.battenLength))
                }
            }
        }
        .navigationTitle("Wall panels")
    }
}

// MARK: - Rake wall

struct RakeWallTool: View {
    @Environment(CalculatorStore.self) private var store

    var body: some View {
        let values = store.toolValues
        let r: Tools.RakeWall? = {
            guard let low = values["rake.low"]?.value, let high = values["rake.high"]?.value,
                  let length = values["rake.length"]?.value, let spacing = values["rake.spacing"]?.value else { return nil }
            return Tools.rakeWall(lowHeight: low, highHeight: high, wallLength: length, spacing: spacing,
                                  plates: values["rake.plates"]?.value ?? 0)
        }()
        Form {
            Section {
                SystemPicker()
                ToolDiagram(aspect: 1.8, labels: [
                    store.inputLabel("rake.low", "Low side", 0.1, 0.66),
                    store.inputLabel("rake.high", "High side", 0.86, 0.5),
                    store.inputLabel("rake.length", "Length", 0.47, 0.91),
                    store.inputLabel("rake.spacing", "On center", 0.32, 0.72),
                    store.resultLabel("plate", "Top plate", 0.45, 0.22, r.map { store.length($0.topPlate) }),
                    store.resultLabel("pitch", "Pitch", 0.62, 0.6, r.map { store.number($0.angle, places: 1) + "°" }),
                ]) { s in
                    s.fill([(0.08, 0.8), (0.86, 0.8), (0.86, 0.16), (0.08, 0.5)])
                    for x in [0.24, 0.4, 0.56, 0.72] {
                        let top = 0.5 - (x - 0.08) / 0.78 * 0.34
                        s.stroke([(x, 0.8), (x, top)], width: 1.5)
                    }
                    s.stroke([(0.08, 0.8), (0.86, 0.8), (0.86, 0.16), (0.08, 0.5)], closed: true)
                    s.dimension((0.08, 0.91), (0.86, 0.91))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                PresetRow(key: "rake.spacing")
                MeasureField(title: "Plates (total)", key: "rake.plates", placeholder: "Optional")
            } footer: {
                Text("Heights are the full wall height. Plates is the total thickness to take off (e.g. 3 × 1 1/2 in = 4 1/2 in). Stud lengths are at each stud's mark from the low end.")
            }
            if let r {
                Section("Stud lengths") {
                    ForEach(r.studs, id: \.number) { stud in
                        HStack {
                            Text("\(stud.number).").foregroundStyle(.secondary).monospacedDigit()
                            Text("at " + store.length(stud.position)).foregroundStyle(.secondary)
                            Spacer()
                            Text(store.length(stud.length)).monospacedDigit()
                        }
                    }
                }
            }
        }
        .navigationTitle("Rake wall")
    }
}

// MARK: - Concrete

struct ConcreteTool: View {
    @Environment(CalculatorStore.self) private var store
    @State private var shape: Tools.ConcreteShape = .slab
    @State private var bag: Tools.Bag = .kg30
    @State private var holes = 1
    /// The answer can be metric even if you typed feet and inches (and the other way round).
    @State private var answerMetric = true

    var body: some View {
        let values = store.toolValues
        let waste = values["concrete.waste"]?.value ?? 10
        let c: Tools.Concrete? = {
            switch shape {
            case .slab:
                guard let depth = values["concrete.depth"]?.value else { return nil }
                return Tools.concrete(shape: .slab, length: values["concrete.length"]?.value,
                                      width: values["concrete.width"]?.value, diameter: nil,
                                      depth: depth, wastePercent: waste, bag: bag)
            case .round:
                guard let depth = values["concrete.holeDepth"]?.value else { return nil }
                return Tools.concrete(shape: .round, length: nil, width: nil,
                                      diameter: values["concrete.diameter"]?.value,
                                      depth: depth, count: holes, wastePercent: waste, bag: bag)
            }
        }()
        let volume = c.map { Quantity(value: $0.volume, dimension: 3) }
        let metric = volume.map { store.text($0, as: .cuMeters).text }
        let imperial = volume.map { store.text($0, as: .cuYards).text }
        let answer = answerMetric ? metric : imperial
        Form {
            Section {
                Picker("Shape", selection: $shape) {
                    ForEach(Tools.ConcreteShape.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Answer in", selection: $answerMetric) {
                    Text("Answer in m³").tag(true)
                    Text("Answer in yd³").tag(false)
                }
                .pickerStyle(.segmented)
                switch shape {
                case .slab:
                    ToolDiagram(aspect: 1.6, labels: [
                        store.inputLabel("concrete.length", "Length", 0.75, 0.68),
                        store.inputLabel("concrete.width", "Width", 0.24, 0.67),
                        store.inputLabel("concrete.depth", "Thickness", 0.11, 0.42),
                        store.resultLabel("volume", "Concrete", 0.52, 0.42, answer),
                    ]) { s in
                        s.fill([(0.15, 0.45), (0.48, 0.65), (0.48, 0.77), (0.15, 0.57)], color: s.mid)
                        s.fill([(0.48, 0.65), (0.88, 0.42), (0.88, 0.54), (0.48, 0.77)], color: s.mid)
                        s.fill([(0.15, 0.45), (0.55, 0.22), (0.88, 0.42), (0.48, 0.65)])
                        s.stroke([(0.15, 0.45), (0.55, 0.22), (0.88, 0.42), (0.88, 0.54), (0.48, 0.77), (0.15, 0.57)], closed: true)
                        s.stroke([(0.15, 0.45), (0.48, 0.65), (0.88, 0.42)], width: 2)
                        s.stroke([(0.48, 0.65), (0.48, 0.77)], width: 2)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                case .round:
                    ToolDiagram(aspect: 1.6, labels: [
                        store.inputLabel("concrete.diameter", "Diameter", 0.5, 0.1),
                        store.inputLabel("concrete.holeDepth", "Depth", 0.84, 0.5),
                        store.resultLabel("volume", "Concrete", 0.5, 0.52, answer),
                    ]) { s in
                        s.fill([(0.3, 0.26), (0.7, 0.26), (0.7, 0.8), (0.3, 0.8)], color: s.light)
                        s.ellipse(0.5, 0.8, 0.2, 0.07, fill: s.light)
                        s.fill([(0.3, 0.26), (0.7, 0.26), (0.7, 0.8), (0.3, 0.8)], color: s.light)
                        s.stroke([(0.3, 0.26), (0.3, 0.8)])
                        s.stroke([(0.7, 0.26), (0.7, 0.8)])
                        s.ellipse(0.5, 0.26, 0.2, 0.07, fill: s.mid)
                        s.dimension((0.76, 0.26), (0.76, 0.8))
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    Stepper("Holes: \(holes)", value: $holes, in: 1...200)
                }
            } footer: {
                Text("Type sizes in any unit (ft, in, mm, cm). The answer shows in the unit you pick.")
            }
            Section {
                MeasureField(title: "Extra for waste", key: "concrete.waste", kind: .number, suffix: "%", placeholder: "10%")
                Picker("Bag size", selection: $bag) {
                    ForEach(Tools.Bag.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            if let c {
                Section {
                    ResultRow("Concrete", answer ?? "", highlight: true)
                    ResultRow(answerMetric ? "In yd³" : "In m³", (answerMetric ? imperial : metric) ?? "")
                    ResultRow("Bags (\(bag.rawValue))", "\(c.bags)")
                } header: {
                    Text("Result")
                } footer: {
                    Text("Includes \(store.number(waste, places: 0))% extra. Bag counts use typical yields; check the bag you buy.")
                }
            }
        }
        .navigationTitle("Concrete")
    }
}
