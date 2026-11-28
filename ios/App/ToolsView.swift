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
        let result = values["stairs.rise"].flatMap {
            Tools.stairs(totalRise: $0.value, totalRun: values["stairs.run"]?.value,
                         treadDepth: values["stairs.tread"]?.value, maxRiser: maxRiser, risers: risers)
        }
        Form {
            Section { SystemPicker() }
            Section {
                MeasureField(title: "Total height", key: "stairs.rise")
                MeasureField(title: "Total run", key: "stairs.run", placeholder: "Optional")
                MeasureField(title: "Tread depth", key: "stairs.tread", placeholder: "Optional")
                MeasureField(title: "Max riser", key: "stairs.max", placeholder: store.length(defaultMax))
            } footer: {
                Text("Height is finished floor to finished floor. Add the run or a tread depth to get the stringer and angle. Check your local code for riser and tread limits.")
            }
            if let r = result {
                Section("Steps") {
                    CountStepper(title: "Risers", value: r.risers, range: 1...60) { risers = $0 }
                    ResultRow("Riser height", store.length(r.riserHeight), highlight: true, warning: r.overMaxRiser)
                    if r.overMaxRiser {
                        Text("Taller than your max riser. Add a riser.").font(.footnote).foregroundStyle(.red)
                    }
                    ResultRow("Treads", "\(r.treads)")
                    if let tread = r.treadDepth { ResultRow("Tread depth", store.length(tread)) }
                    if let run = r.totalRun { ResultRow("Total run", store.length(run)) }
                    if let stringer = r.stringer { ResultRow("Stringer length", store.length(stringer)) }
                    if let angle = r.angle { ResultRow("Angle", store.number(angle, places: 1) + "°") }
                }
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
        let run = values["pitch.run"]?.value
        let result: Tools.Pitch? = {
            guard let run else { return nil }
            if byAngle { return values["pitch.angle"].flatMap { Tools.pitch(angle: $0.value, run: run) } }
            return values["pitch.rise"].flatMap { Tools.pitch(rise: $0.value, run: run) }
        }()
        Form {
            Section { SystemPicker() }
            Section {
                Picker("Enter", selection: $byAngle) {
                    Text("Rise and run").tag(false)
                    Text("Angle and run").tag(true)
                }
                .pickerStyle(.segmented)
                if byAngle {
                    MeasureField(title: "Angle", key: "pitch.angle", kind: .number, suffix: "°")
                } else {
                    MeasureField(title: "Rise", key: "pitch.rise")
                }
                MeasureField(title: "Run", key: "pitch.run")
            } footer: {
                Text("Run is the level distance; use half the span for a gable roof.")
            }
            if let p = result {
                Section("Result") {
                    ResultRow("Pitch", store.number(p.perTwelve, places: 2) + " / 12", highlight: true)
                    ResultRow("Angle", store.number(p.angle, places: 2) + "°")
                    ResultRow("Slope", store.number(p.percent, places: 1) + "%")
                    ResultRow("Rise per metre", store.number(p.perMeter, places: 0) + " mm")
                    if byAngle { ResultRow("Rise", store.length(p.rise)) }
                    ResultRow("Rafter length", store.length(p.rafter))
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
        let result = Tools.triangle(sideA: a, sideB: b, diagonal: c)
        Form {
            Section { SystemPicker() }
            Section {
                MeasureField(title: "Side A", key: "diag.a", placeholder: "Optional")
                MeasureField(title: "Side B", key: "diag.b", placeholder: "Optional")
                MeasureField(title: "Diagonal", key: "diag.c", placeholder: "Optional")
            } footer: {
                Text("Leave one empty to work it out. Fill in all three to check if a corner is square.")
            }
            if let t = result {
                Section("Result") {
                    if let off = t.outOfSquare {
                        ResultRow("Square diagonal", store.length(t.diagonal), highlight: true)
                        let tolerance = 1.0 / 32
                        if abs(off) <= tolerance {
                            ResultRow("Your corner", "Square")
                        } else {
                            ResultRow(off > 0 ? "Diagonal too long by" : "Diagonal too short by",
                                      store.length(abs(off)), warning: true)
                        }
                    } else if a != nil && b != nil {
                        ResultRow("Diagonal", store.length(t.diagonal), highlight: true)
                    } else if a != nil {
                        ResultRow("Side B", store.length(t.sideB), highlight: true)
                    } else {
                        ResultRow("Side A", store.length(t.sideA), highlight: true)
                    }
                }
            }
        }
        .navigationTitle("Diagonal / square")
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
            Section { SystemPicker() }
            Section {
                MeasureField(title: "Length", key: "layout.length")
                MeasureField(title: "Spacing on center", key: "layout.spacing")
                PresetRow(key: "layout.spacing")
                MeasureField(title: "Piece width", key: "layout.width", placeholder: "Optional")
            } footer: {
                Text("With a piece width (1 1/2 in, 38 mm), marks are to the edge of each piece so the centers land on spacing. Pieces at both ends are included.")
            }
            if !marks.isEmpty {
                Section("Result") {
                    ResultRow("Pieces needed", "\(marks.count)", highlight: true)
                }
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
        let result: Tools.EvenSpacing? = {
            guard let length = values["even.length"]?.value, let width = values["even.width"]?.value,
                  let gap = values["even.gap"]?.value else { return nil }
            return Tools.evenSpacing(length: length, pieceWidth: width, maxGap: gap, pieces: pieces)
        }()
        Form {
            Section { SystemPicker() }
            Section {
                MeasureField(title: "Length between ends", key: "even.length")
                MeasureField(title: "Piece width", key: "even.width")
                MeasureField(title: "Max gap", key: "even.gap")
            } footer: {
                Text("Equal gaps between every piece and at both ends. For balusters, use your code's max opening.")
            }
            if let r = result {
                Section("Result") {
                    CountStepper(title: "Pieces", value: r.pieces, range: 0...500) { pieces = $0 }
                    ResultRow("Gap", store.length(r.gap), highlight: true, warning: r.overMaxGap)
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
        @Bindable var store = store
        let values = store.toolValues
        let columnPattern = Tools.pattern(store.toolText["panels.columns"] ?? "")
        let rowPattern = Tools.pattern(store.toolText["panels.rows"] ?? "")
        let columnSizes = columnPattern ?? Array(repeating: 1, count: columns)
        let rowSizes = rowPattern ?? Array(repeating: 1, count: rows)
        let width = values["panels.width"]?.value
        let height = values["panels.height"]?.value
        let result: Tools.WallPanels? = {
            guard let width, let height, let gap = values["panels.gap"]?.value else { return nil }
            return Tools.wallPanels(width: width, height: height, columns: columnSizes, rows: rowSizes,
                                    gap: gap, edge: values["panels.edge"]?.value)
        }()
        Form {
            Section { SystemPicker() }
            Section {
                MeasureField(title: "Wall width", key: "panels.width")
                MeasureField(title: "Height to panel", key: "panels.height")
                MeasureField(title: "Space between panels", key: "panels.gap")
                MeasureField(title: "Space at edges", key: "panels.edge", placeholder: "Same as between")
            } footer: {
                Text("Height is the area you're paneling (e.g. top of baseboard to under the crown). For board and batten, the space is your batten width.")
            }
            Section {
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
                Text("Leave sizes empty for equal panels. 1 2 1 makes the middle panel twice as wide; 2 1 makes the top row twice as tall.")
            }
            if let r = result, let width, let height {
                Section {
                    PanelDiagram(wallWidth: width, wallHeight: height, panels: r)
                        .frame(height: 170)
                        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                }
                Section("Panel sizes") {
                    ForEach(Array(r.columnWidths.enumerated()), id: \.offset) { index, w in
                        ResultRow(r.columnWidths.count == 1 ? "Width" : "Width, column \(index + 1)",
                                  store.length(w), highlight: true)
                    }
                    ForEach(Array(r.rowHeights.enumerated()), id: \.offset) { index, h in
                        ResultRow(r.rowHeights.count == 1 ? "Height" : "Height, row \(index + 1)",
                                  store.length(h), highlight: true)
                    }
                }
                MarksSection(title: "Left edge of each column, from the left", marks: r.columnStarts)
                if r.rowStarts.count > 1 {
                    MarksSection(title: "Top edge of each row, from the top", marks: r.rowStarts)
                }
                Section("Material") {
                    ResultRow("Picture-frame moulding", store.length(r.frameMoulding))
                    ResultRow("Battens", "\(r.verticalBattens) up, \(r.horizontalBattens) across")
                    ResultRow("Batten length total", store.length(r.battenLength))
                }
            }
        }
        .navigationTitle("Wall panels")
    }
}

/// A small drawing of the wall with each panel outlined.
struct PanelDiagram: View {
    let wallWidth: Double
    let wallHeight: Double
    let panels: Tools.WallPanels

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / wallWidth, size.height / wallHeight)
            let w = wallWidth * scale
            let h = wallHeight * scale
            let origin = CGPoint(x: (size.width - w) / 2, y: (size.height - h) / 2)
            context.fill(Path(CGRect(origin: origin, size: CGSize(width: w, height: h))),
                         with: .color(Color.gray.opacity(0.18)))
            for (column, x) in panels.columnStarts.enumerated() {
                for (row, y) in panels.rowStarts.enumerated() {
                    let rect = CGRect(x: origin.x + x * scale, y: origin.y + y * scale,
                                      width: panels.columnWidths[column] * scale,
                                      height: panels.rowHeights[row] * scale)
                    context.stroke(Path(rect), with: .color(.orange), lineWidth: 2)
                }
            }
        }
        .accessibilityLabel("Drawing of the wall panels")
    }
}

// MARK: - Rake wall

struct RakeWallTool: View {
    @Environment(CalculatorStore.self) private var store

    var body: some View {
        let values = store.toolValues
        let result: Tools.RakeWall? = {
            guard let low = values["rake.low"]?.value, let high = values["rake.high"]?.value,
                  let length = values["rake.length"]?.value, let spacing = values["rake.spacing"]?.value else { return nil }
            return Tools.rakeWall(lowHeight: low, highHeight: high, wallLength: length, spacing: spacing,
                                  plates: values["rake.plates"]?.value ?? 0)
        }()
        Form {
            Section { SystemPicker() }
            Section {
                MeasureField(title: "Low side height", key: "rake.low")
                MeasureField(title: "High side height", key: "rake.high")
                MeasureField(title: "Wall length", key: "rake.length")
                MeasureField(title: "Stud spacing", key: "rake.spacing")
                PresetRow(key: "rake.spacing")
                MeasureField(title: "Plates (total)", key: "rake.plates", placeholder: "Optional")
            } footer: {
                Text("Heights are the full wall height. Plates is the total thickness of bottom and top plates to take off (e.g. 3 × 1 1/2 in = 4 1/2 in). Stud lengths are at each stud's mark from the low end.")
            }
            if let r = result {
                Section("Result") {
                    ResultRow("Pitch", store.number(r.angle, places: 1) + "°")
                    ResultRow("Top plate length", store.length(r.topPlate), highlight: true)
                    ResultRow("Studs", "\(r.studs.count)")
                }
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
        let result: Tools.Concrete? = {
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
        Form {
            Section {
                SystemPicker()
            } footer: {
                Text("Type sizes in any unit (ft, in, mm, cm). This only changes how sizes show.")
            }
            Section {
                Picker("Shape", selection: $shape) {
                    ForEach(Tools.ConcreteShape.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                switch shape {
                case .slab:
                    MeasureField(title: "Length", key: "concrete.length")
                    MeasureField(title: "Width", key: "concrete.width")
                    MeasureField(title: "Thickness", key: "concrete.depth")
                case .round:
                    MeasureField(title: "Diameter", key: "concrete.diameter")
                    MeasureField(title: "Depth", key: "concrete.holeDepth")
                    Stepper("Holes: \(holes)", value: $holes, in: 1...200)
                }
                MeasureField(title: "Extra for waste", key: "concrete.waste", kind: .number, suffix: "%", placeholder: "10%")
                Picker("Bag size", selection: $bag) {
                    ForEach(Tools.Bag.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            if let c = result {
                let volume = Quantity(value: c.volume, dimension: 3)
                let metric = store.text(volume, as: .cuMeters).text
                let imperial = store.text(volume, as: .cuYards).text + "  ·  " + store.text(volume, as: .cuFeet).text
                Section {
                    Picker("Answer in", selection: $answerMetric) {
                        Text("m³").tag(true)
                        Text("yd³").tag(false)
                    }
                    .pickerStyle(.segmented)
                    ResultRow("Concrete", answerMetric ? metric : imperial, highlight: true)
                    ResultRow(answerMetric ? "Imperial" : "Metric", answerMetric ? imperial : metric)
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
