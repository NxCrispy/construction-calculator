import SwiftUI

enum Tool: String, CaseIterable, Identifiable, Hashable {
    case stairs = "Stairs"
    case pitch = "Roof pitch"
    case diagonal = "Diagonal / square"
    case layout = "Layout marks"
    case even = "Even spacing"
    case panels = "Wall panels"
    case rake = "Wall framing"
    case concrete = "Concrete"
    case trim = "Trim Designer"

    var id: String { rawValue }

    var title: String { self == .trim ? tx("Trim Designer") : (self == .rake ? tx("Wall framing") : rawValue) }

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
        case .trim: return "pencil.and.ruler"
        }
    }

    var subtitle: String {
        switch self {
        case .stairs: return tx("Straight, landing, L, U: risers, stringer layout")
        case .pitch: return tx("Pitch, angle, rafter, overhang, cut angles")
        case .diagonal: return tx("Missing side, check a corner, square a layout")
        case .layout: return "Stud and joist marks on center"
        case .even: return tx("Balusters, pickets, slats: level or stairs")
        case .panels: return tx("Picture frames, grids, board and batten, slats")
        case .rake: return tx("Rake, gable and multi-slope walls: studs and plates")
        case .concrete: return tx("Slabs, footings, walls, stairs, piers")
        case .trim: return tx("Sheet metal flashing: draw, dimension, order")
        }
    }
}

struct ToolsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            List(Tool.allCases) { tool in
                NavigationLink(value: tool) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tool.title)
                            Text(tool.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: tool.icon).foregroundStyle(.brand)
                    }
                }
            }
            .navigationTitle("Tools")
            .charcoalBackground()
            .navigationDestination(for: Tool.self) { tool in
                switch tool {
                case .stairs: StairsTool()
                case .pitch: PitchTool()
                case .diagonal: DiagonalTool()
                case .layout: LayoutTool()
                case .even: EvenSpacingTool()
                case .panels: WallPanelsTool()
                case .rake: WallFramingTool()
                case .concrete: ConcreteTool()
                case .trim: TrimHomeView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .environment(\.trimPush) { routes in routes.forEach { path.append($0) } }
        .tint(.brand)
    }
}

// MARK: - Layout marks

struct LayoutTool: View {
    @Environment(CalculatorStore.self) private var store

    var body: some View {
        let values = store.toolValues
        let order = [ToolField(key: "layout.length", title: "Length"), ToolField(key: "layout.spacing", title: "On center"),
                     ToolField(key: "layout.width", title: "Width")]
        let marks: [Double] = {
            guard let length = values["layout.length"]?.value, let spacing = values["layout.spacing"]?.value else { return [] }
            return Tools.layoutMarks(length: length, spacing: spacing, pieceWidth: values["layout.width"]?.value)
        }()
        Form {
            Section {
                SystemPicker()
                ToolDiagram(aspect: 2.0, labels: [
                    store.inputLabel("layout.length", "Length", 0.5, 0.89),
                    store.inputLabel("layout.spacing", "On center", 0.495, 0.6),
                    store.inputLabel("layout.width", "Width", 0.2, 0.3),
                    store.resultLabel("pieces", "Pieces", 0.79, 0.43, marks.isEmpty ? nil : "\(marks.count)"),
                ]) { s in
                    s.rect(0.04, 0.1, 0.92, 0.05, fill: s.mid)
                    s.rect(0.04, 0.72, 0.92, 0.05, fill: s.mid)
                    for x in [0.04, 0.33, 0.62, 0.92] {
                        s.rect(x, 0.15, 0.04, 0.57, fill: s.light)
                    }
                    s.dimension((0.35, 0.6), (0.64, 0.6))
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
        .charcoalBackground()
        .toolKeypad(order)
        .onDisappear { store.toolEdit = nil }
    }
}

// MARK: - Rake wall

struct RakeWallTool: View {
    @Environment(CalculatorStore.self) private var store
    @State private var highOnLeft = false

    var body: some View {
        let values = store.toolValues
        let defaultWidth = store.isMetric ? 38 / 25.4 : 1.5
        let order = [ToolField(key: "rake.low", title: "Low side"), ToolField(key: "rake.high", title: "High side"),
                     ToolField(key: "rake.length", title: "Length"), ToolField(key: "rake.spacing", title: "On center"),
                     ToolField(key: "rake.width", title: "Stud width"), ToolField(key: "rake.plates", title: "Plates (total)")]
        let r: Tools.RakeWall? = {
            guard let low = values["rake.low"]?.value, let high = values["rake.high"]?.value,
                  let length = values["rake.length"]?.value, let spacing = values["rake.spacing"]?.value else { return nil }
            return Tools.rakeWall(lowHeight: low, highHeight: high, wallLength: length, spacing: spacing,
                                  plates: values["rake.plates"]?.value ?? 0,
                                  studWidth: values["rake.width"]?.value ?? defaultWidth, highOnLeft: highOnLeft)
        }()
        // The drawing flips when the high side is on the left.
        let fx: (Double) -> Double = { highOnLeft ? 0.98 - $0 : $0 }
        return Form {
            Section {
                SystemPicker()
                Picker("High side", selection: $highOnLeft) {
                    Text("High side left").tag(true)
                    Text("High side right").tag(false)
                }
                .pickerStyle(.segmented)
                ToolDiagram(aspect: 1.8, labels: [
                    store.inputLabel("rake.low", "Low side", fx(0.09), 0.65),
                    store.inputLabel("rake.high", "High side", fx(0.9), 0.48),
                    store.inputLabel("rake.length", "Length", 0.49, 0.91),
                    store.resultLabel("plate", "Top plate", fx(0.52), 0.2, r.map { store.length($0.topPlate) }),
                    store.resultLabel("pitch", "Pitch", fx(0.27), 0.3, r.map { store.number($0.angle, places: 1) + "°" }),
                ]) { s in
                    let wall: [Sketch.P] = [(fx(0.18), 0.8), (fx(0.8), 0.8), (fx(0.8), 0.16), (fx(0.18), 0.5)]
                    s.fill(wall)
                    for x in [0.304, 0.428, 0.552, 0.676] {
                        let top = 0.5 - (x - 0.18) / 0.62 * 0.34
                        s.stroke([(fx(x), 0.8), (fx(x), top)], width: 1.5)
                    }
                    s.stroke(wall, closed: true)
                    s.ext((0.18, 0.83), (0.18, 0.95))
                    s.ext((0.8, 0.83), (0.8, 0.95))
                    s.dimension((0.18, 0.91), (0.8, 0.91))
                    s.ext((fx(0.05), 0.5), (fx(0.16), 0.5))
                    s.ext((fx(0.05), 0.8), (fx(0.16), 0.8))
                    s.dimension((fx(0.09), 0.5), (fx(0.09), 0.8))
                    s.ext((fx(0.82), 0.16), (fx(0.94), 0.16))
                    s.ext((fx(0.82), 0.8), (fx(0.94), 0.8))
                    s.dimension((fx(0.9), 0.16), (fx(0.9), 0.8))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                MeasureField(title: "On center", key: "rake.spacing")
                PresetRow(key: "rake.spacing")
                MeasureField(title: "Stud width", key: "rake.width", placeholder: store.length(defaultWidth))
                MeasureField(title: "Plates (total)", key: "rake.plates", placeholder: "Optional")
            } footer: {
                Text("Heights are the full wall height. Plates is the total thickness to take off (e.g. 3 × 1 1/2 in = 4 1/2 in). Marks are from the left end, on the edge of each stud.")
            }
            if let r {
                Section {
                    ForEach(r.studs, id: \.number) { stud in
                        HStack {
                            Text("\(stud.number).").foregroundStyle(.secondary).monospacedDigit()
                            Text("at " + markText(stud.position)).foregroundStyle(.secondary)
                            Spacer()
                            Text(store.length(stud.length)).monospacedDigit()
                        }
                    }
                } header: {
                    Text("Stud lengths (long point)")
                } footer: {
                    Text("Each length is the long side of the stud's angled top cut.")
                }
            }
        }
        .navigationTitle("Rake wall")
        .charcoalBackground()
        .toolKeypad(order)
        .onDisappear { store.toolEdit = nil }
    }

    /// Layout marks read off the tape in inches (15 1/4, 31 1/4…), or mm in metric.
    private func markText(_ inches: Double) -> String {
        store.isMetric ? store.length(inches) : store.text(Quantity(value: inches, dimension: 1), as: .inches).text
    }
}

