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

    var title: String {
        switch self {
        case .trim: return tx("Trim Designer")
        case .rake: return tx("Wall framing")
        case .even: return tx("Baluster spacing")   // was Even spacing; the raw value stays for saved settings
        case .pitch: return tx("Roof Builder")      // was Roof pitch; the raw value stays for saved settings
        default: return tx(rawValue)
        }
    }

    var icon: String {
        switch self {
        case .stairs: return "stairs"
        case .pitch: return "house.lodge"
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
        case .pitch: return tx("Pitch & slope, roof projects, area, materials")
        case .diagonal: return tx("Missing side, check a corner, square a layout")
        case .layout: return "Stud and joist marks on center"
        case .even: return tx("Railings, stairs, fences: even gaps and marks")
        case .panels: return tx("Picture frames, grids, board and batten, slats")
        case .rake: return tx("Rake, gable and multi-slope walls: studs and plates")
        case .concrete: return tx("Slabs, footings, walls, stairs, piers")
        case .trim: return tx("Sheet metal flashing: draw, dimension, order")
        }
    }
}

struct ToolsView: View {
    @Environment(CalculatorStore.self) private var store
    @State private var path = NavigationPath()
    @State private var editing = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !editing, path.isEmpty, let last = store.lastTool {
                    Section(tx("Continue working")) {
                        Button { open(last) } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(last.title).foregroundStyle(Color.brand).fontWeight(.semibold)
                                    Text(tx("Right where you left it")).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: { Image(systemName: last.icon).foregroundStyle(.brand) }
                        }
                        .listRowBackground(Color.brand.opacity(0.14))
                    }
                }
                if !editing, !store.favouriteTools.isEmpty {
                    Section(tx("Favourites")) { chips(store.favouriteTools) }
                }
                let recent = store.recentTools.filter { $0 != store.lastTool && !store.favouriteTools.contains($0) }.prefix(3)
                if !editing, !recent.isEmpty {
                    Section(tx("Recent")) { chips(Array(recent)) }
                }
                Section {
                    ForEach(store.orderedTools) { tool in
                        if editing {
                            HStack {
                                Image(systemName: tool.icon).foregroundStyle(.brand).frame(width: 28)
                                Text(tool.title)
                                Spacer()
                                Button { store.toggleFavourite(tool) } label: {
                                    Image(systemName: store.favouriteTools.contains(tool) ? "star.fill" : "star")
                                        .foregroundStyle(store.favouriteTools.contains(tool) ? Color.brand : .secondary)
                                        .frame(width: 44, height: 36)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(store.favouriteTools.contains(tool) ? tx("Remove from favourites") : tx("Add to favourites"))
                            }
                        } else {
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
                    }
                    .onMove { store.orderedTools.move(fromOffsets: $0, toOffset: $1) }
                } header: {
                    Text(tx("All tools"))
                } footer: {
                    if editing { Text(tx("Star the tools you use most. Drag to reorder.")) }
                }
                if !editing {
                    Section(tx("Community")) { CommunityRows() }
                }
            }
            .environment(\.editMode, .constant(editing ? .active : .inactive))
            .navigationTitle(tx("Tools"))
            .charcoalBackground()
            .navigationDestination(for: Tool.self) { tool in
                ToolScreen(tool: tool) { destination(tool) }
            }
            .toolbar {
                ToolbarItem(placement: .principal) { SectionSwitcher() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(editing ? tx("Done") : tx("Edit")) { withAnimation { editing.toggle() } }
                        .fontWeight(editing ? .semibold : .regular)
                }
            }
        }
        .environment(\.trimPush) { routes in routes.forEach { path.append($0) } }
        .tint(.brand)
        .onAppear { if let t = store.toolRequest { open(t) } }
        .onChange(of: store.toolRequest) { _, t in if let t { open(t) } }
        .onChange(of: path.count) { _, n in if n == 0 { store.inTool = false } }
    }

    /// Straight into a tool, replacing whatever tool screen was open.
    private func open(_ t: Tool) {
        editing = false
        var p = NavigationPath()
        p.append(t)
        path = p
        store.toolRequest = nil
    }

    private func chips(_ tools: [Tool]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tools) { t in
                    Button { open(t) } label: {
                        VStack(spacing: 5) {
                            Image(systemName: t.icon).font(.title3).foregroundStyle(.brand)
                            Text(t.title).font(.caption).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.center)
                        }
                        .frame(width: 96, height: 70)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
    }

    @ViewBuilder
    private func destination(_ tool: Tool) -> some View {
        switch tool {
        case .stairs: StairsTool()
        case .pitch: RoofBuilderView()
        case .diagonal: DiagonalTool()
        case .layout: LayoutTool()
        case .even: EvenSpacingTool()
        case .panels: WallPanelsTool()
        case .rake: WallFramingTool()
        case .concrete: ConcreteTool()
        case .trim: TrimHomeView()
        }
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

