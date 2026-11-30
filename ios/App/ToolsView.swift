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
        case .stairs: return "Steps, riser, tread, stringer"
        case .pitch: return "X/12, angle, slope, rafter"
        case .diagonal: return "Check a corner for square"
        case .layout: return "Stud and joist marks on center"
        case .even: return "Balusters, pickets, fence boards"
        case .panels: return "Split a wall into panels"
        case .rake: return tx("Rake, gable and multi-slope walls: studs and plates")
        case .concrete: return "Slabs, footings, post holes"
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

// MARK: - Stairs

enum StairType: String, CaseIterable, Identifiable {
    case straight = "Straight", landing = "Landing", lShaped = "L-shaped", uShaped = "U-shaped"
    var id: String { rawValue }
    var hasLanding: Bool { self != .straight }
    var isPlan: Bool { self == .lShaped || self == .uShaped }
}

/// Side view: your real number of steps, true proportions, the landing, and the stringer board.
struct StairShape {
    static let aspect = 1.35
    static let board = 0.05
    var profile: [Sketch.P] = []
    var bottom: [Sketch.P] = []
    var x0 = 0.12, y0 = 0.86, xe = 0.0, ye = 0.0, end = 0.0
    var landing: (x0: Double, x1: Double, y: Double)?
    var angle = 0.0
    var tread = 0.0
    var riser = 0.0

    init(result r: Tools.Stairs?, showLanding: Bool, landingAt: Int?, landingDepth: Double, metric: Bool) {
        let n = r?.risers ?? (showLanding ? 8 : 5)
        let rh = r?.riserHeight ?? 7.5
        let td = r?.treadDepth ?? (metric ? 280 / 25.4 : 10)
        var at: Int?
        var depth = landingDepth
        if let a = r?.landingAt {
            at = a
            depth = r?.landingDepth ?? depth
        } else if showLanding && n >= 3 {
            at = min(n - 1, max(1, landingAt ?? Int((Double(n) / 2).rounded())))
        }
        func width(_ i: Int) -> Double { (at != nil && i == at! - 1) ? depth : td }
        var run = 0.0
        for i in 0..<max(0, n - 1) { run += width(i) }
        run = max(run, td)
        let rise = Double(n) * rh
        let w = 300.0
        let h = w / Self.aspect
        let k = min(0.62 * w / run, 0.66 * h / rise)
        let sx = k / w
        let sy = k / h
        xe = x0 + run * sx
        ye = y0 - rise * sy
        var x = x0
        profile = [(x0, y0)]
        for i in 0..<n {
            let y = y0 - Double(i + 1) * rh * sy
            profile.append((x, y))
            let step = i < n - 1 ? width(i) * sx : min(0.08, 0.9 - x)
            profile.append((x + step, y))
            x += step
        }
        end = x
        let dx = Self.board
        if let at {
            var xx = x0
            for _ in 0..<(at - 1) { xx += td * sx }
            let l = (x0: xx, x1: xx + depth * sx, y: y0 - Double(at) * rh * sy)
            landing = l
            // Bottom edge of both stringers, and the underside of the landing.
            let th = 0.03
            let xl = x0 + dx + (y0 - l.y - th) / (y0 - l.y) * (l.x0 - x0)
            let xu = l.x1 + dx - th / max(1e-6, l.y - ye) * (xe - l.x1)
            bottom = [(xe + dx, ye), (xu, l.y + th), (xl, l.y + th), (x0 + dx, y0)]
        } else {
            bottom = [(xe + dx, ye), (x0 + dx, y0)]
        }
        angle = atan((rh * sy * h) / (td * sx * w)) * 180 / .pi
        tread = td * sx
        riser = rh * sy
    }
}

/// Top view of an L- or U-shaped stair: both flights, the square landing, and the walking line.
struct StairPlan {
    static let aspect = 1.6
    let u: Bool
    let n: Int, at: Int
    let td: Double, dep: Double, run1: Double, run2: Double, fx: Double, fy: Double
    let ox: Double, oy: Double, sx: Double, sy: Double

    init(u: Bool, risers: Int, landingAt: Int, tread: Double, landing: Double) {
        self.u = u
        n = risers
        at = landingAt
        td = tread
        dep = landing
        run1 = Double(max(0, at - 1)) * tread
        run2 = Double(max(0, n - at - 1)) * tread
        fx = u ? dep + max(run1, run2) : run1 + dep
        fy = u ? 2 * dep : run2 + dep
        let w = 300.0, h = w / Self.aspect
        let k = min(0.78 * w / max(fx, 1), 0.6 * h / max(fy, 1))
        sx = k / w
        sy = k / h
        ox = 0.5 - fx * sx / 2
        oy = (u ? 0.5 : 0.47) - fy * sy / 2
    }

    func X(_ v: Double) -> Double { ox + v * sx }
    func Y(_ v: Double) -> Double { oy + v * sy }
    var same: Bool { abs(run1 - run2) < 1e-6 }
}

struct StairsTool: View {
    @Environment(CalculatorStore.self) private var store
    @State private var risers: Int?
    @State private var type: StairType = .straight
    @State private var landingAt: Int?

    var body: some View {
        let values = store.toolValues
        let metric = store.isMetric
        let defaultMax = metric ? 200 / 25.4 : 7.75
        let defaultLanding = metric ? 900 / 25.4 : 36.0
        let maxRiser = values["stairs.max"]?.value ?? defaultMax
        let depth = values["stairs.landing"]?.value ?? defaultLanding
        let landingDepth: Double? = type.hasLanding ? depth : nil
        let r = values["stairs.rise"].flatMap {
            Tools.stairs(totalRise: $0.value, totalRun: type.isPlan ? nil : values["stairs.run"]?.value,
                         treadDepth: values["stairs.tread"]?.value, maxRiser: maxRiser, risers: risers,
                         landingAt: landingAt, landingDepth: landingDepth)
        }
        var order = [ToolField(key: "stairs.rise", title: type.isPlan ? "Total rise" : "Height")]
        if !type.isPlan { order.append(ToolField(key: "stairs.run", title: "Run")) }
        order.append(ToolField(key: "stairs.tread", title: "Tread"))
        if type.hasLanding { order.append(ToolField(key: "stairs.landing", title: "Landing depth")) }
        order.append(ToolField(key: "stairs.max", title: "Max riser"))

        return Form {
            Section {
                Picker("Stair type", selection: $type) {
                    ForEach(StairType.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                SystemPicker()
                if type.isPlan {
                    planDiagram(r, depth: depth, metric: metric)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                } else {
                    sideDiagram(r, depth: depth, metric: metric)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
            } footer: {
                Text(type.isPlan
                     ? "Seen from above. The landing is square, the same as the stair width."
                     : "Tap a measurement to enter it. Height is finished floor to finished floor. Add the run or a tread depth for the stringer and angle.")
            }
            if type.isPlan {
                Section {
                    MeasureField(title: "Total rise", key: "stairs.rise")
                    MeasureField(title: "Tread depth", key: "stairs.tread")
                }
            }
            if type.hasLanding {
                Section {
                    MeasureField(title: "Landing depth", key: "stairs.landing", placeholder: store.length(defaultLanding))
                    if let at = r?.landingAt {
                        CountStepper(title: "Landing after riser", value: at, range: 1...max(1, (r?.risers ?? 2) - 1)) { landingAt = $0 }
                    }
                }
            }
            if let r {
                if type.isPlan { planResults(r) } else { sideResults(r) }
            }
            Section {
                MeasureField(title: "Max riser", key: "stairs.max", placeholder: store.length(defaultMax))
            } footer: {
                Text("Landing height is from the floor to the top of the landing. Check your local code for riser, tread and landing limits.")
            }
        }
        .navigationTitle("Stairs")
        .charcoalBackground()
        .toolKeypad(order)
        .onDisappear { store.toolEdit = nil }
        .onChange(of: values["stairs.rise"]) { risers = nil }
        .onChange(of: values["stairs.max"]) { risers = nil }
        .onChange(of: type) { risers = nil }
    }

    // MARK: Side view

    private func sideDiagram(_ r: Tools.Stairs?, depth: Double, metric: Bool) -> some View {
        let shape = StairShape(result: r, showLanding: type.hasLanding, landingAt: landingAt, landingDepth: depth, metric: metric)
        let over = r?.overMaxRiser == true
        let right = max(shape.end, shape.xe + StairShape.board)
        let hx = right + 0.03
        return ToolDiagram(aspect: StairShape.aspect, labels: sideLabels(r, shape, heightX: hx)) { s in
            let outline = shape.profile + shape.bottom
            s.fill(outline, color: over ? Color.red.opacity(0.12) : nil)
            s.stroke(outline, closed: true, color: over ? Color.red : nil)
            s.stroke([(0.04, shape.y0), (right + 0.02, shape.y0)], width: 1.5)
            if shape.landing == nil {
                s.angleArc(at: (shape.x0 + StairShape.board, shape.y0), radius: 0.08, from: 0, to: shape.angle)
            }
            s.ext((right + 0.005, shape.ye), (hx + 0.03, shape.ye))
            s.dimension((hx, shape.ye), (hx, shape.y0))
            s.ext((shape.x0, shape.y0 + 0.02), (shape.x0, 0.97))
            s.ext((shape.xe, shape.ye + 0.02), (shape.xe, 0.97))
            s.dimension((shape.x0, 0.94), (shape.xe, 0.94))
        }
    }

    private func sideLabels(_ r: Tools.Stairs?, _ shape: StairShape, heightX: Double) -> [DiagramLabel] {
        func cl(_ v: Double, _ a: Double, _ b: Double) -> Double { max(a, min(b, v)) }
        var labels = [
            store.inputLabel("stairs.rise", "Height", cl(heightX, 0.1, 0.9), cl((shape.y0 + shape.ye) / 2, 0.15, 0.8)),
            store.inputLabel("stairs.run", "Run", cl((shape.x0 + shape.xe) / 2, 0.15, 0.85), 0.94),
            store.inputLabel("stairs.tread", "Tread", cl(shape.xe - 0.5 * shape.tread - 0.02, 0.12, 0.8), cl(shape.ye - 0.06, 0.08, 0.8)),
            store.resultLabel("riser", "Riser", cl(shape.x0 + shape.tread - 0.07, 0.1, 0.9), cl(shape.y0 - 1.5 * shape.riser, 0.1, 0.85),
                              r.map { store.length($0.riserHeight) }),
        ]
        if let l = shape.landing {
            labels.append(store.inputLabel("stairs.landing", "Landing", cl((l.x0 + l.x1) / 2, 0.15, 0.85), cl(l.y - 0.06, 0.1, 0.85)))
            labels.append(store.resultLabel("lower", "Lower stringer", cl((shape.x0 + l.x0) / 2 + 0.16, 0.12, 0.8),
                                            cl((shape.y0 + l.y) / 2 + 0.08, 0.1, 0.85), r?.lowerStringer.map { store.length($0) }))
            labels.append(store.resultLabel("upper", "Upper stringer", cl((l.x1 + shape.xe) / 2 + 0.16, 0.12, 0.8),
                                            cl((l.y + shape.ye) / 2 + 0.08, 0.08, 0.8), r?.upperStringer.map { store.length($0) }))
        } else {
            labels.append(store.resultLabel("angle", "Angle", shape.x0 + StairShape.board + 0.2, shape.y0 - 0.045,
                                            r?.angle.map { store.number($0, places: 1) + "°" }))
            labels.append(store.resultLabel("stringer", "Stringer", cl((shape.x0 + shape.xe) / 2 + 0.16, 0.12, 0.8),
                                            cl((shape.y0 + shape.ye) / 2 + 0.1, 0.1, 0.8), r?.stringer.map { store.length($0) }))
        }
        return labels
    }

    @ViewBuilder
    private func sideResults(_ r: Tools.Stairs) -> some View {
        Section("Steps") {
            CountStepper(title: "Risers", value: r.risers, range: 1...60) { risers = $0 }
            if r.overMaxRiser {
                Text("Risers are taller than your max. Add a riser.").font(.footnote).foregroundStyle(.red)
            }
            ResultRow("Treads", r.landingAt == nil ? "\(r.treads)" : "\(r.treads - 1) + landing")
            if let tread = r.treadDepth { ResultRow("Tread depth", store.length(tread)) }
            if let run = r.totalRun { ResultRow("Total run", store.length(run)) }
            if let angle = r.angle { ResultRow("Angle", store.number(angle, places: 1) + "°") }
            if let at = r.landingAt {
                ResultRow("Landing height", store.length(r.landingHeight ?? Double(at) * r.riserHeight), highlight: true)
            }
            if let lower = r.lowerStringer { ResultRow("Lower stringer", store.length(lower)) }
            if let upper = r.upperStringer { ResultRow("Upper stringer", store.length(upper)) }
        }
    }

    // MARK: Top view (L and U)

    private func planFor(_ r: Tools.Stairs?, depth: Double, metric: Bool) -> StairPlan {
        let n = r?.risers ?? 16
        let at = r?.landingAt ?? max(1, Int((Double(n) / 2).rounded()))
        return StairPlan(u: type == .uShaped, risers: n, landingAt: at,
                         tread: r?.treadDepth ?? (metric ? 280 / 25.4 : 10), landing: r?.landingDepth ?? depth)
    }

    private func planDiagram(_ r: Tools.Stairs?, depth: Double, metric: Bool) -> some View {
        let p = planFor(r, depth: depth, metric: metric)
        let known = r?.treadDepth != nil
        let run1 = known ? store.length(p.run1) : nil
        let run2 = known ? store.length(p.run2) : nil
        let dep = p.dep, td = p.td, w = p.dep
        var labels: [DiagramLabel] = []
        if p.u {
            let dy = p.Y(2 * w) + 0.1, ty = p.Y(0) - 0.1
            labels = [
                store.inputLabel("stairs.landing", "Landing", (p.X(0) + p.X(dep)) / 2, dy),
                store.resultLabel("run1", p.same ? "Run per flight" : "Lower run", (p.X(dep) + p.X(dep + p.run1)) / 2, dy, run1),
                store.inputLabel("stairs.tread", "Tread", (p.X(dep) + p.X(dep + td)) / 2, ty),
            ]
            if !p.same {
                labels.append(store.resultLabel("run2", "Upper run", (p.X(dep + td) + p.X(dep + p.run2)) / 2 + 0.1, ty, run2))
            }
        } else {
            let dy = p.Y(p.fy) + 0.1, rx = p.X(p.fx) + 0.08, ty = p.Y(p.run2) - 0.1
            labels = [
                store.resultLabel("run1", p.same ? "Run per flight" : "Lower run", (p.X(0) + p.X(p.run1)) / 2, dy, run1),
                store.inputLabel("stairs.landing", "Landing", (p.X(p.run1) + p.X(p.fx)) / 2, dy),
                store.inputLabel("stairs.tread", "Tread", (p.X(0) + p.X(td)) / 2, ty),
            ]
            if !p.same {
                labels.append(store.resultLabel("run2", "Upper run", rx, (p.Y(0) + p.Y(p.run2)) / 2, run2))
            }
        }
        return ToolDiagram(aspect: StairPlan.aspect, labels: labels) { s in
            let X = p.X, Y = p.Y
            if p.u {
                let dy = Y(2 * w) + 0.1, ty = Y(0) - 0.1
                s.fill([(X(0), Y(0)), (X(dep + p.run2), Y(0)), (X(dep + p.run2), Y(w)), (X(dep + p.run1), Y(w)),
                        (X(dep + p.run1), Y(2 * w)), (X(0), Y(2 * w))])
                s.stroke([(X(0), Y(0)), (X(dep), Y(0)), (X(dep), Y(2 * w)), (X(0), Y(2 * w))], closed: true)
                s.stroke([(X(dep), Y(0)), (X(dep + p.run2), Y(0)), (X(dep + p.run2), Y(w)), (X(dep), Y(w))])
                s.stroke([(X(dep), Y(w)), (X(dep + p.run1), Y(w)), (X(dep + p.run1), Y(2 * w)), (X(dep), Y(2 * w))])
                if p.at > 2 { for i in 1..<(p.at - 1) { s.stroke([(X(dep + Double(i) * td), Y(w)), (X(dep + Double(i) * td), Y(2 * w))], width: 1.2) } }
                if p.n - p.at > 2 { for i in 1..<(p.n - p.at - 1) { s.stroke([(X(dep + Double(i) * td), Y(0)), (X(dep + Double(i) * td), Y(w))], width: 1.2) } }
                s.walk([(X(dep + p.run1 - td / 2), Y(1.5 * w)), (X(dep / 2), Y(1.5 * w)), (X(dep / 2), Y(0.5 * w)),
                        (X(dep + p.run2 - td / 2), Y(0.5 * w))])
                for x in [X(0), X(dep), X(dep + p.run1)] { s.ext((x, Y(2 * w) + 0.03), (x, dy + 0.04)) }
                s.dimension((X(0), dy), (X(dep) - 0.002, dy))
                s.dimension((X(dep) + 0.002, dy), (X(dep + p.run1), dy))
                for x in [X(dep), X(dep + td)] { s.ext((x, Y(0) - 0.03), (x, ty - 0.04)) }
                s.dimension((X(dep), ty), (X(dep + td), ty))
                if !p.same {
                    s.ext((X(dep + p.run2), Y(0) - 0.03), (X(dep + p.run2), ty - 0.04))
                    s.dimension((X(dep + td) + 0.002, ty), (X(dep + p.run2), ty))
                }
            } else {
                let fx = p.fx, fy = p.fy, r2 = p.run2, r1 = p.run1
                let dy = Y(fy) + 0.1, rx = X(fx) + 0.08, ty = Y(r2) - 0.1
                s.fill([(X(0), Y(r2)), (X(r1), Y(r2)), (X(r1), Y(0)), (X(fx), Y(0)), (X(fx), Y(fy)), (X(0), Y(fy))])
                s.stroke([(X(0), Y(r2)), (X(r1), Y(r2)), (X(r1), Y(fy)), (X(0), Y(fy))], closed: true)
                s.stroke([(X(r1), Y(0)), (X(fx), Y(0)), (X(fx), Y(r2)), (X(r1), Y(r2))], closed: true)
                s.stroke([(X(r1), Y(r2)), (X(fx), Y(r2)), (X(fx), Y(fy)), (X(r1), Y(fy))], closed: true)
                if p.at > 2 { for i in 1..<(p.at - 1) { s.stroke([(X(Double(i) * td), Y(r2)), (X(Double(i) * td), Y(fy))], width: 1.2) } }
                if p.n - p.at > 2 { for i in 1..<(p.n - p.at - 1) { s.stroke([(X(r1), Y(r2 - Double(i) * td)), (X(fx), Y(r2 - Double(i) * td))], width: 1.2) } }
                s.walk([(X(td / 2), Y(r2 + dep / 2)), (X(r1 + dep / 2), Y(r2 + dep / 2)), (X(r1 + dep / 2), Y(td / 2))])
                for x in [X(0), X(r1), X(fx)] { s.ext((x, Y(fy) + 0.03), (x, dy + 0.04)) }
                s.dimension((X(0), dy), (X(r1) - 0.002, dy))
                s.dimension((X(r1) + 0.002, dy), (X(fx), dy))
                for x in [X(0), X(td)] { s.ext((x, Y(r2) - 0.03), (x, ty - 0.04)) }
                s.dimension((X(0), ty), (X(td), ty))
                if !p.same {
                    for y in [Y(0), Y(r2)] { s.ext((X(fx) + 0.02, y), (rx + 0.03, y)) }
                    s.dimension((rx, Y(0)), (rx, Y(r2)))
                }
            }
        }
    }

    @ViewBuilder
    private func planResults(_ r: Tools.Stairs) -> some View {
        let p = planFor(r, depth: r.landingDepth ?? 36, metric: store.isMetric)
        Section("Results") {
            ResultRow("Total risers", "\(r.risers) × \(store.length(r.riserHeight))", highlight: true)
            CountStepper(title: "Risers", value: r.risers, range: 3...60) { risers = $0 }
            if r.overMaxRiser {
                Text("Risers are taller than your max. Add a riser.").font(.footnote).foregroundStyle(.red)
            }
            ResultRow("Risers per flight", p.at == p.n - p.at ? "\(p.at)" : "\(p.at) + \(p.n - p.at)")
            if r.treadDepth != nil {
                if p.same {
                    ResultRow("Run per flight", store.length(p.run1))
                } else {
                    ResultRow("Lower run", store.length(p.run1))
                    ResultRow("Upper run", store.length(p.run2))
                }
            } else {
                ResultRow("Run per flight", "Add a tread depth")
            }
            ResultRow("Landing height", store.length(Double(p.at) * r.riserHeight), highlight: true)
            if let angle = r.angle { ResultRow("Angle", store.number(angle, places: 1) + "°") }
            if let lower = r.lowerStringer { ResultRow("Lower stringer", store.length(lower)) }
            if let upper = r.upperStringer { ResultRow("Upper stringer", store.length(upper)) }
        }
    }
}

// MARK: - Roof pitch

struct PitchTool: View {
    @Environment(CalculatorStore.self) private var store
    @State private var byAngle = false

    var body: some View {
        let values = store.toolValues
        let order: [ToolField] = byAngle
            ? [ToolField(key: "pitch.angle", title: "Angle", kind: .number), ToolField(key: "pitch.run", title: "Run")]
            : [ToolField(key: "pitch.rise", title: "Rise"), ToolField(key: "pitch.run", title: "Run")]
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
                let g = Gable(angle: p?.angle ?? 26.57)
                ToolDiagram(aspect: Gable.aspect, labels: [
                    store.inputLabel("pitch.run", "Run", (g.cx + g.right) / 2, g.dimY),
                    byAngle
                        ? store.resultLabel("rise", "Rise", g.riseX, (g.peak + g.eaveTop) / 2, p.map { store.length($0.rise) })
                        : store.inputLabel("pitch.rise", "Rise", g.riseX, (g.peak + g.eaveTop) / 2),
                    byAngle
                        ? store.inputLabel("pitch.angle", "Angle", g.left + 0.2, g.base - 0.05, kind: .number, suffix: "°")
                        : store.resultLabel("angle", "Angle", g.left + 0.2, g.base - 0.05, angleText),
                    store.resultLabel("rafter", "Rafter", (g.left + g.cx) / 2 - 0.07, (g.peak + g.eaveTop) / 2 - 0.08,
                                      p.map { store.length($0.rafter) }),
                    store.resultLabel("pitch", "Pitch", 0.13, 0.08, p.map { store.number($0.perTwelve, places: 2) + " / 12" }),
                ]) { s in
                    let roof: [Sketch.P] = [(g.left, g.base), (g.left, g.eaveTop), (g.cx, g.peak), (g.right, g.eaveTop), (g.right, g.base)]
                    let inner = g.peak + g.thickness * 1.4
                    s.fill(roof)
                    s.stroke(roof)
                    s.stroke([(g.left, g.base), (g.cx, inner), (g.right, g.base)], width: 2)
                    s.stroke([(g.left, g.base), (g.right, g.base)])
                    s.stroke([(g.cx, g.base), (g.cx, inner)], width: 2)
                    s.angleArc(at: (g.left, g.base), radius: 0.1, from: 0, to: g.degrees)
                    s.ext((g.cx, g.dimY - 0.04), (g.cx, g.peak - 0.03))
                    s.ext((g.right, g.dimY - 0.04), (g.right, g.eaveTop - 0.03))
                    s.dimension((g.cx, g.dimY), (g.right, g.dimY))
                    s.ext((g.cx + 0.03, g.peak), (g.riseX + 0.04, g.peak))
                    s.ext((g.right + 0.02, g.eaveTop), (g.riseX + 0.04, g.eaveTop))
                    s.dimension((g.riseX, g.peak), (g.riseX, g.eaveTop))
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
        .charcoalBackground()
        .toolKeypad(order)
        .onDisappear { store.toolEdit = nil }
    }
}

/// Where everything goes in the roof drawing: a gable at your real pitch, sized to fit.
struct Gable {
    static let aspect = 1.65
    let cx = 0.47, base = 0.74, thickness = 0.035
    let eaveTop: Double, half: Double, peak: Double, left: Double, right: Double, dimY: Double, riseX: Double, degrees: Double

    init(angle: Double) {
        degrees = min(80, max(3, angle))
        let a = degrees * .pi / 180
        eaveTop = base - thickness
        var half = 0.36
        var rise = half * tan(a) * Self.aspect
        if rise > 0.47 {
            rise = 0.47
            half = rise / (tan(a) * Self.aspect)
        }
        self.half = half
        peak = eaveTop - rise
        left = cx - half
        right = cx + half
        dimY = max(0.07, peak - 0.12)
        riseX = right + 0.07
    }
}

// MARK: - Diagonal / square

struct DiagonalTool: View {
    @Environment(CalculatorStore.self) private var store

    private static let keys = ["diag.a", "diag.b", "diag.c"]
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

    var body: some View {
        let values = store.toolValues
        // The 2 boxes you typed into most recently decide the 3rd, which always updates.
        let given = Array(store.diagonalOrder.filter { values[$0] != nil }.suffix(2))
        let solve = given.count == 2 ? Self.keys.first { !given.contains($0) } : nil
        let pick: (String) -> Double? = { given.contains($0) ? values[$0]?.value : nil }
        let t = solve == nil ? nil : Tools.triangle(sideA: pick("diag.a"), sideB: pick("diag.b"), diagonal: pick("diag.c"))
        let worked: [String: Double] = t.map { ["diag.a": $0.sideA, "diag.b": $0.sideB, "diag.c": $0.diagonal] } ?? [:]
        let measured = values["diag.measured"]?.value
        let off: Double? = (t != nil && measured != nil) ? measured! - t!.diagonal : nil
        let presets = store.isMetric ? Self.metricPresets : Self.imperialPresets
        let order = [ToolField(key: "diag.a", title: "Side A"), ToolField(key: "diag.b", title: "Side B"),
                     ToolField(key: "diag.c", title: "Diagonal"), ToolField(key: "diag.measured", title: "Measured diagonal")]

        return Form {
            Section {
                SystemPicker()
                ToolDiagram(aspect: 1.4, labels: [
                    label("diag.a", "Side A", 0.46, 0.9, solve: solve, worked: worked),
                    label("diag.b", "Side B", 0.88, 0.5, solve: solve, worked: worked),
                    label("diag.c", "Diagonal", 0.36, 0.4, solve: solve, worked: worked),
                ]) { s in
                    s.stroke([(0.12, 0.8), (0.12, 0.2), (0.8, 0.2)], width: 1.5, color: Color.measure, dashed: true)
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
                            store.toolEdit = nil
                            store.toolValues["diag.a"] = Quantity(value: preset.1, dimension: 1)
                            store.toolValues["diag.b"] = Quantity(value: preset.2, dimension: 1)
                            store.toolValues["diag.c"] = nil
                            store.diagonalOrder = ["diag.a", "diag.b"]
                        }
                        .buttonStyle(.bordered)
                        .font(.caption)
                    }
                }
                .tint(.brand)
            } footer: {
                Text("Fill in any 2 and the 3rd updates. Change a box and the other one keeps up.")
            }
            Section {
                MeasureField(title: "Measured diagonal", key: "diag.measured", placeholder: "Optional")
                if let off {
                    if abs(off) <= 1.0 / 32 {
                        ResultRow("Your corner", "Square", highlight: true)
                    } else {
                        ResultRow(off > 0 ? "Too long by" : "Too short by", store.length(abs(off)), warning: true)
                    }
                }
            } header: {
                Text("Check a corner for square")
            } footer: {
                Text("Measure corner to corner on site and enter it here to see how far out of square you are.")
            }
        }
        .navigationTitle("Diagonal / square")
        .charcoalBackground()
        .toolKeypad(order)
        .onDisappear { store.toolEdit = nil }
    }

    /// The box you didn't type in shows the worked-out value; you can still tap it to type over it.
    private func label(_ key: String, _ title: String, _ x: Double, _ y: Double,
                       solve: String?, worked: [String: Double]) -> DiagramLabel {
        if key == solve {
            let value = worked[key]
            return store.resultLabel(key, title, x, y, value.map { store.length($0) }, editKey: key,
                                     prefill: value.map { Quantity(value: $0, dimension: 1) })
        }
        return store.inputLabel(key, title, x, y)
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

// MARK: - Even spacing

struct EvenSpacingTool: View {
    @Environment(CalculatorStore.self) private var store
    @State private var pieces: Int?

    var body: some View {
        let values = store.toolValues
        let order = [ToolField(key: "even.length", title: "Between posts"), ToolField(key: "even.width", title: "Width"),
                     ToolField(key: "even.gap", title: "Max gap")]
        let r: Tools.EvenSpacing? = {
            guard let length = values["even.length"]?.value, let width = values["even.width"]?.value,
                  let gap = values["even.gap"]?.value else { return nil }
            return Tools.evenSpacing(length: length, pieceWidth: width, maxGap: gap, pieces: pieces)
        }()
        Form {
            Section {
                SystemPicker()
                ToolDiagram(aspect: 1.6, labels: [
                    store.inputLabel("even.length", "Between posts", 0.5, 0.93),
                    store.resultLabel("gap", "Gap", 0.154, 0.065, r.map { store.length($0.gap) }, bare: true),
                ]) { s in
                    s.rect(0.04, 0.2, 0.04, 0.64, fill: s.mid)
                    s.rect(0.92, 0.2, 0.04, 0.64, fill: s.mid)
                    s.rect(0.08, 0.26, 0.84, 0.035, fill: s.light)
                    s.rect(0.08, 0.725, 0.84, 0.035, fill: s.light)
                    for x in [0.228, 0.401, 0.574, 0.747] { s.rect(x, 0.295, 0.025, 0.43, fill: s.light) }
                    s.ext((0.08, 0.11), (0.08, 0.25))
                    s.ext((0.228, 0.11), (0.228, 0.25))
                    s.dimension((0.08, 0.14), (0.228, 0.14))
                    s.ext((0.08, 0.86), (0.08, 0.97))
                    s.ext((0.92, 0.86), (0.92, 0.97))
                    s.dimension((0.08, 0.93), (0.92, 0.93))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                MeasureField(title: "Width of each piece", key: "even.width")
                MeasureField(title: "Max gap", key: "even.gap")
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
        .charcoalBackground()
        .toolKeypad(order)
        .onDisappear { store.toolEdit = nil }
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
    @State private var shared = false

    var body: some View {
        let values = store.toolValues
        let columnPattern = Tools.pattern(store.toolText["panels.columns"] ?? "")
        let rowPattern = Tools.pattern(store.toolText["panels.rows"] ?? "")
        let columnSizes = columnPattern ?? Array(repeating: 1, count: columns)
        let rowSizes = rowPattern ?? Array(repeating: 1, count: rows)
        let width = values["panels.width"]?.value
        let height = values["panels.height"]?.value
        let moulding = values["panels.moulding"]?.value
        let trim = values["panels.trim"]?.value
        let boxes: Tools.WallPanels? = {
            guard !shared, let width, let height, let gap = values["panels.gap"]?.value else { return nil }
            return Tools.wallPanels(width: width, height: height, columns: columnSizes, rows: rowSizes,
                                    gap: gap, edge: values["panels.edge"]?.value)
        }()
        let grid: Tools.TrimGrid? = {
            guard shared, let width, let height, let trim else { return nil }
            return Tools.trimGrid(width: width, height: height, columns: columnSizes, rows: rowSizes, trim: trim)
        }()
        let ready = shared ? grid != nil : boxes != nil
        // The drawing uses your sizes once they work, or a sample wall until then.
        let drawW = ready ? width ?? 144 : 144.0
        let drawH = ready ? height ?? 96 : 96.0
        let mapX: (Double) -> Double = { 0.04 + 0.74 * $0 / drawW }
        let mapY: (Double) -> Double = { 0.05 + 0.75 * $0 / drawH }
        let sampleBoxes = boxes
            ?? Tools.wallPanels(width: 144, height: 96, columns: columnSizes, rows: rowSizes, gap: 5, edge: 7)
            ?? Tools.wallPanels(width: 144, height: 96, columns: [1, 1, 1], rows: [1], gap: 5, edge: 7)!
        let sampleGrid = grid
            ?? Tools.trimGrid(width: 144, height: 96, columns: columnSizes, rows: rowSizes, trim: 3.5)
            ?? Tools.trimGrid(width: 144, height: 96, columns: [1, 1, 1], rows: [1], trim: 3.5)!

        var labels: [DiagramLabel] = [
            store.inputLabel("panels.width", "Wall width", 0.41, 0.92),
            store.inputLabel("panels.height", "Height", 0.9, 0.43),
        ]
        if shared, let grid, grid.openingWidths.count <= 5 {
            for (i, w) in grid.openingWidths.enumerated() {
                labels.append(store.resultLabel("open\(i)", "Opening", mapX(grid.openingStarts[i] + w / 2),
                                                mapY(grid.rowStarts[0] + grid.openingHeights[0] / 2), store.length(w), bare: true))
            }
        } else if !shared, let boxes, boxes.columnWidths.count <= 5 {
            for (i, w) in boxes.columnWidths.enumerated() {
                labels.append(store.resultLabel("col\(i)", "Box", mapX(boxes.columnStarts[i] + w / 2),
                                                mapY(boxes.rowStarts[0] + boxes.rowHeights[0] / 2), store.length(w), bare: true))
            }
        }
        var order = [ToolField(key: "panels.width", title: "Wall width"), ToolField(key: "panels.height", title: "Height")]
        if shared {
            order.append(ToolField(key: "panels.trim", title: "Trim width"))
        } else {
            order += [ToolField(key: "panels.gap", title: "Space between boxes"), ToolField(key: "panels.edge", title: "Space at edges"),
                      ToolField(key: "panels.moulding", title: "Moulding width")]
        }

        return Form {
            Section {
                SystemPicker()
                ToolDiagram(aspect: 1.6, labels: labels) { s in
                    s.rect(0.04, 0.05, 0.74, 0.75, fill: s.light, width: 1.5)
                    if shared {
                        let g = sampleGrid
                        let t = ready ? trim ?? 3.5 : 3.5
                        for x in g.trimStarts {
                            s.rect(mapX(x), mapY(0), mapX(x + t) - mapX(x), 0.75, fill: s.mid, width: 1)
                        }
                        for y in g.railStarts {
                            s.rect(0.04, mapY(y), 0.74, mapY(y + t) - mapY(y), fill: s.mid, width: 1)
                        }
                    } else {
                        let b = sampleBoxes
                        let m = ready ? moulding ?? 0 : 1.75
                        for (c, x) in b.columnStarts.enumerated() {
                            for (r, y) in b.rowStarts.enumerated() {
                                let w = b.columnWidths[c], h = b.rowHeights[r]
                                s.rect(mapX(x), mapY(y), mapX(x + w) - mapX(x), mapY(y + h) - mapY(y), width: 2)
                                if m > 0, w > 2 * m, h > 2 * m {
                                    s.rect(mapX(x + m), mapY(y + m), mapX(x + w - m) - mapX(x + m),
                                           mapY(y + h - m) - mapY(y + m), width: 1)
                                }
                            }
                        }
                    }
                    s.dimension((0.04, 0.86), (0.78, 0.86))
                    s.dimension((0.84, 0.05), (0.84, 0.8))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                Picker("Style", selection: $shared) {
                    Text("Separate boxes").tag(false)
                    Text("Shared trim").tag(true)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(shared
                     ? "Shared trim: one grid of boards, the boxes share the trim between them (like board and batten)."
                     : "Separate boxes: each box is its own moulding frame, with wall showing between them.")
            }
            Section {
                if shared {
                    MeasureField(title: "Trim width", key: "panels.trim")
                } else {
                    MeasureField(title: "Space between boxes", key: "panels.gap")
                    MeasureField(title: "Space at edges", key: "panels.edge", placeholder: "Same as between")
                    MeasureField(title: "Moulding width", key: "panels.moulding", placeholder: "Optional")
                }
                if columnPattern == nil {
                    Stepper("Across: \(columns)", value: $columns, in: 1...20)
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
                Text("Height is the area you're paneling (e.g. top of baseboard to under the crown). Leave sizes empty for equal boxes; 1 2 1 makes the middle twice as wide.")
            }
            if let boxes {
                boxResults(boxes, moulding: moulding)
            }
            if let grid, let width, let trim {
                trimResults(grid, width: width, trim: trim)
            }
        }
        .navigationTitle("Wall panels")
        .charcoalBackground()
        .toolKeypad(order)
        .onDisappear { store.toolEdit = nil }
    }

    @ViewBuilder
    private func boxResults(_ b: Tools.WallPanels, moulding: Double?) -> some View {
        let m = moulding ?? 0
        Section {
            ForEach(Array(b.columnWidths.enumerated()), id: \.offset) { i, w in
                ResultRow(b.columnWidths.count == 1 ? "Box width" : "Box width, column \(i + 1)", store.length(w), highlight: true)
            }
            ForEach(Array(b.rowHeights.enumerated()), id: \.offset) { i, h in
                ResultRow(b.rowHeights.count == 1 ? "Box height" : "Box height, row \(i + 1)", store.length(h), highlight: true)
            }
            if m > 0 {
                ForEach(Array(b.columnWidths.enumerated()), id: \.offset) { i, w in
                    ResultRow(b.columnWidths.count == 1 ? "Opening inside, width" : "Opening inside, column \(i + 1)",
                              store.length(max(0, w - 2 * m)))
                }
                ForEach(Array(b.rowHeights.enumerated()), id: \.offset) { i, h in
                    ResultRow(b.rowHeights.count == 1 ? "Opening inside, height" : "Opening inside, row \(i + 1)",
                              store.length(max(0, h - 2 * m)))
                }
            }
        } header: {
            Text("Box sizes (outside)")
        }
        MarksSection(title: "Left edge of each box, from the left", marks: b.columnStarts)
        if b.rowStarts.count > 1 {
            MarksSection(title: "Top edge of each row, from the top", marks: b.rowStarts)
        }
        Section {
            ForEach(Array(b.columnWidths.enumerated()), id: \.offset) { _, w in
                ResultRow("Tops and bottoms", "\(2 * b.rowHeights.count) × \(store.length(w))")
            }
            ForEach(Array(b.rowHeights.enumerated()), id: \.offset) { _, h in
                ResultRow("Sides", "\(2 * b.columnWidths.count) × \(store.length(h))")
            }
            ResultRow("Total moulding", store.length(b.frameMoulding), highlight: true)
        } header: {
            Text("Cut list")
        } footer: {
            Text("Lengths are long point to long point (outside of the miters).")
        }
    }

    @ViewBuilder
    private func trimResults(_ g: Tools.TrimGrid, width: Double, trim: Double) -> some View {
        Section("Openings") {
            ForEach(Array(g.openingWidths.enumerated()), id: \.offset) { i, w in
                ResultRow(g.openingWidths.count == 1 ? "Opening width" : "Opening width, column \(i + 1)", store.length(w), highlight: true)
            }
            ForEach(Array(g.openingHeights.enumerated()), id: \.offset) { i, h in
                ResultRow(g.openingHeights.count == 1 ? "Opening height" : "Opening height, row \(i + 1)", store.length(h), highlight: true)
            }
        }
        MarksSection(title: "Left edge of each vertical trim, from the left", marks: g.trimStarts)
        if g.railStarts.count > 2 {
            MarksSection(title: "Top of each rail, from the top", marks: g.railStarts)
        }
        Section("Cut list") {
            ResultRow("Rails", "\(g.rails) × \(store.length(width))")
            ForEach(Array(g.verticalLengths.enumerated()), id: \.offset) { i, h in
                ResultRow(g.verticalLengths.count == 1 ? "Verticals" : "Verticals, row \(i + 1)",
                          "\(g.verticalsPerRow) × \(store.length(h))")
            }
            ResultRow("Total trim", store.length(g.total), highlight: true)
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
        let order: [ToolField] = (shape == .slab
            ? [ToolField(key: "concrete.length", title: "Length"), ToolField(key: "concrete.width", title: "Width"),
               ToolField(key: "concrete.depth", title: "Thickness")]
            : [ToolField(key: "concrete.diameter", title: "Diameter"), ToolField(key: "concrete.holeDepth", title: "Depth")])
            + [ToolField(key: "concrete.waste", title: "Extra for waste", kind: .number)]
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
                        store.inputLabel("concrete.width", "Width", 0.195, 0.75),
                        store.inputLabel("concrete.length", "Length", 0.635, 0.73),
                        store.inputLabel("concrete.depth", "Thickness", 0.89, 0.36),
                        store.resultLabel("volume", "Concrete", 0.46, 0.49, answer),
                    ]) { s in
                        let t = 0.077
                        let l: Sketch.P = (0.07, 0.54), f: Sketch.P = (0.38, 0.77), r: Sketch.P = (0.845, 0.45), b: Sketch.P = (0.54, 0.21)
                        func down(_ p: Sketch.P) -> Sketch.P { (p.0, p.1 + t) }
                        s.fill([l, f, r, b])
                        s.fill([l, f, down(f), down(l)], color: s.mid)
                        s.fill([f, r, down(r), down(f)], color: s.mid)
                        s.stroke([l, b, r, down(r), down(f), down(l)], closed: true)
                        s.stroke([l, f, r], width: 2)
                        s.stroke([f, down(f)], width: 2)
                        s.dimension((0.04, 0.64), (0.35, 0.87))
                        s.dimension((0.41, 0.89), (0.86, 0.57))
                        s.ext((0.86, 0.45), (0.91, 0.45))
                        s.ext((0.86, 0.527), (0.91, 0.527))
                        s.dimension((0.89, 0.45), (0.89, 0.527))
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                case .round:
                    ToolDiagram(aspect: 1.6, labels: [
                        store.inputLabel("concrete.diameter", "Diameter", 0.5, 0.1),
                        store.inputLabel("concrete.holeDepth", "Depth", 0.79, 0.53),
                        store.resultLabel("volume", "Concrete", 0.5, 0.52, answer),
                    ]) { s in
                        s.fill([(0.3, 0.26), (0.7, 0.26), (0.7, 0.8), (0.3, 0.8)], color: s.light)
                        s.ellipse(0.5, 0.8, 0.2, 0.07, fill: s.light)
                        s.fill([(0.3, 0.26), (0.7, 0.26), (0.7, 0.8), (0.3, 0.8)], color: s.light)
                        s.stroke([(0.3, 0.26), (0.3, 0.8)])
                        s.stroke([(0.7, 0.26), (0.7, 0.8)])
                        s.ellipse(0.5, 0.26, 0.2, 0.07, fill: s.mid)
                        s.dimension((0.3, 0.1), (0.7, 0.1))
                        s.dimension((0.79, 0.26), (0.79, 0.8))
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
        .charcoalBackground()
        .toolKeypad(order)
        .onDisappear { store.toolEdit = nil }
    }
}
