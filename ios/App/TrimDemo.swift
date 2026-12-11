import SwiftUI

/// Screens for automated screenshots on the build machine. Only used when the app is launched with
/// `-trimDemo <screen>`; normal launches never see this.
enum TrimDemo {
    static var screen: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-trimDemo"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static func sampleOrder() -> TrimOrder {
        func item(_ t: TrimTemplate, _ name: String, _ count: Int, _ colour: TrimColour = .black) -> TrimItem {
            var i = TrimItem(template: t, profile: t.profile)
            i.description = name
            i.material.thickness = 0.032
            i.material.colour = colour
            i.quantity.runs = [TrimRun(groups: [PieceGroup(count: count, length: 120)])]
            return i
        }
        var order = TrimOrder(projectName: "Siding project", jobsite: "123 Main St", company: "Example Construction",
                              supplier: "Metal shop", orderNumber: "A-1024")
        var base = item(.baseFlashing, "Base flashing", 12)
        base.quantity.overlap = 2
        order.items = [base, item(.windowHead, "Window head", 6, .white), item(.outsideCorner, "Outside corner", 4),
                       item(.parapetCap, "Parapet cap", 8)]
        return order
    }
}

struct TrimDemoRoot: View {
    @Environment(TrimStore.self) private var trims
    @Environment(CalculatorStore.self) private var calc
    let screen: String
    @State private var orderID: UUID?
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let id = orderID, let order = trims.order(id) {
                    switch screen {
                    case "home": TrimHomeView()
                    case "order": TrimOrderView(orderID: id).navigationDestination(for: TrimRoute.self) { TrimHomeView.destination($0) }
                    case "export":
                        TrimPDFPreview(url: pdf(order)).ignoresSafeArea(edges: .bottom)
                    case "material", "quantity":
                        TrimItemScreen(orderID: id, itemID: order.items[0].id, startTab: 1)
                    default: TrimItemScreen(orderID: id, itemID: order.items[screen == "cap" || screen == "keypad" ? 3 : 0].id)
                    }
                } else {
                    ProgressView()
                }
            }
        }
        .environment(\.trimPush) { routes in routes.forEach { path.append($0) } }
        .onAppear {
            guard orderID == nil else { return }
            trims.library.orders.removeAll { $0.projectName == "Siding project" }
            trims.library.orders.insert(TrimDemo.sampleOrder(), at: 0)
            let order = trims.library.orders[0]
            orderID = order.id
            if screen == "keypad" {
                calc.toolValues["trim.seg.1"] = Quantity(value: order.items[3].profile.segments[1].length, dimension: 1)
                calc.beginEdit("trim.seg.1", title: tx("Section {0}", "2"), kind: .length)
            }
        }
    }

    private func pdf(_ order: TrimOrder) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("demo.pdf")
        try? TrimPDF.make(order, options: TrimPDFOptions(language: .device)).write(to: url)
        return url
    }
}

/// Wall Framing screenshots: the spec's example walls.
struct WallDemoRoot: View {
    @Environment(CalculatorStore.self) private var store
    let screen: String
    @State private var ready = false

    var body: some View {
        NavigationStack {
            if ready { WallFramingTool() } else { ProgressView() }
        }
        .onAppear {
            guard !ready else { return }
            let d = UserDefaults.standard
            func set(_ k: String, _ v: Double) { store.toolValues[k] = Quantity(value: v, dimension: 1) }
            store.isMetric = false
            d.set(0, forKey: "wall.rakeMode")
            d.set(0, forKey: "wall.gableMode")
            d.set(false, forKey: "wall.highLeft")
            d.set(screen == "wall-lumber" ? LumberSize.custom.rawValue : LumberSize.x4.rawValue, forKey: "wall.lumber")
            if screen == "wall-lumber" { set("wall.width", 1.75); set("wall.depth", 5.5) }
            switch screen {
            case "wall-gable":
                d.set(WallKind.gable.rawValue, forKey: "wall.kind")
                set("wall.length", 288); set("wall.end", 96); set("wall.peak", 168)
            case "wall-asym":
                d.set(WallKind.asymmetric.rawValue, forKey: "wall.kind")
                set("wall.length", 288); set("wall.left", 96); set("wall.right", 120); set("wall.peak", 192); set("wall.peakAt", 192)
            case "wall-custom":
                d.set(WallKind.custom.rawValue, forKey: "wall.kind")
                d.set(3, forKey: "wall.sections")
                set("wall.start", 96)
                set("wall.s.0.run", 72); set("wall.s.0.end", 144)
                set("wall.s.1.run", 96); set("wall.s.1.end", 144)
                set("wall.s.2.run", 120); set("wall.s.2.end", 108)
            case "wall-openings", "wall-cutlist", "wall-materials", "wall-editor":
                // The spec's example: 9 ft 2×6 wall, a 61 1/4 × 49 1/4 window at 37 in with a 3/8 outward sill, and a door.
                d.set(WallKind.rake.rawValue, forKey: "wall.kind")
                d.set(LumberSize.x6.rawValue, forKey: "wall.lumber")
                d.set(0, forKey: "wall.entry")
                d.set(screen == "wall-cutlist" ? 2 : (screen == "wall-materials" ? 3 : 1), forKey: "wall.tab")
                set("wall.length", 168); set("wall.low", 108); set("wall.high", 108)
                var w = WallOpening(tag: "W01")
                w.exactRO = true
                w.headerName = "2×8"
                var door = WallOpening(tag: "D01", kind: .door)
                door.exactRO = true
                door.headerName = "2×8"
                set(w.key + "rw", 61.25); set(w.key + "rh", 49.25); set(w.key + "pos", 37); set(w.key + "drop", 0.375); set(w.key + "hd", 7.25)
                set(door.key + "rw", 38); set(door.key + "rh", 82.5); set(door.key + "pos", 120); set(door.key + "hd", 7.25)
                d.set((try? JSONEncoder().encode([w, door])).flatMap { String(data: $0, encoding: .utf8) }, forKey: "wall.openings")
            default:
                d.set(WallKind.rake.rawValue, forKey: "wall.kind")
                d.set("[]", forKey: "wall.openings")
                set("wall.length", 168); set("wall.low", 120); set("wall.high", 144)
            }
            ready = true
        }
    }
}

/// Concrete screenshots: the spec's test pours.
struct ConcreteDemoRoot: View {
    @Environment(CalculatorStore.self) private var store
    let screen: String
    @State private var ready = false

    var body: some View {
        NavigationStack {
            if ready && screen == "concrete-pour" {
                ConcretePourView(answerMetric: .constant(true))
            } else if ready { ConcreteTool() } else { ProgressView() }
        }
        .onAppear {
            guard !ready else { return }
            let d = UserDefaults.standard
            func set(_ k: String, _ v: Double) { store.toolValues[k] = Quantity(value: v, dimension: 1) }
            d.set(true, forKey: "cc.migrated")
            d.set(1, forKey: "cc.qty")
            store.isMetric = false
            set("cc.waste", 10)
            switch screen {
            case "concrete-stairs":
                d.set(ConcreteKind.stairSolid.rawValue, forKey: "cc.kind")
                d.set(4, forKey: "cc.risers"); d.set("tread", forKey: "cc.stairTop")
                set("cc.tread", 10); set("cc.riser", 7.5); set("cc.swid", 48)
            case "concrete-fill":
                d.set(ConcreteKind.stairFill.rawValue, forKey: "cc.kind")
                d.set(4, forKey: "cc.risers")
                set("cc.tread", 10); set("cc.riser", 7.5); set("cc.swid", 48); set("cc.sthk", 4)
            case "concrete-mono":
                d.set(ConcreteKind.mono.rawValue, forKey: "cc.kind")
                d.set("NESW", forKey: "cc.edges")
                set("cc.len", 360); set("cc.wid", 240); set("cc.thick", 4); set("cc.ewid", 16); set("cc.edep", 20)
            case "concrete-wall":
                d.set(ConcreteKind.wallStraight.rawValue, forKey: "cc.kind")
                d.set(2, forKey: "cc.openings")
                set("cc.wlen", 393.7); set("cc.whei", 98.43); set("cc.wthk", 7.874); set("cc.owid", 39.37); set("cc.ohei", 39.37)
            case "concrete-pad":
                d.set(ConcreteKind.pierOnPad.rawValue, forKey: "cc.kind")
                set("cc.ca", 12); set("cc.phei", 48); set("cc.pad", 30); set("cc.padt", 10)
            case "concrete-run":
                d.set(ConcreteKind.wallRun.rawValue, forKey: "cc.kind"); d.set(3, forKey: "cc.wallCount"); d.set("outside", forKey: "cc.reference")
                set("cc.wl0", 96); set("cc.wl1", 240); set("cc.wl2", 96); set("cc.whei", 48); set("cc.wthk", 8)
            case "concrete-stepped":
                d.set(ConcreteKind.footStepped.rawValue, forKey: "cc.kind"); d.set(3, forKey: "cc.stepCount")
                set("cc.fwid", 20); set("cc.sl0", 120); set("cc.sd0", 8); set("cc.sl1", 96); set("cc.sd1", 8); set("cc.sl2", 72); set("cc.sd2", 10)
            case "concrete-strips":
                d.set(ConcreteKind.mono.rawValue, forKey: "cc.kind"); d.set("NESW", forKey: "cc.edges"); d.set(2, forKey: "cc.monoStrips")
                set("cc.len", 360); set("cc.wid", 240); set("cc.thick", 4); set("cc.ewid", 16); set("cc.edep", 20)
            case "concrete-pour":
                let items = [PourItem(name: "Footings · Perimeter", detail: "10 m × 8 m", net: ConcreteUnits.fromM3(5.1)),
                             PourItem(name: "Walls · Foundation", detail: "30 ft × 20 ft", net: 519.111111 * 1728),
                             PourItem(name: "Slabs · Rectangle", detail: "6 m × 4 m", net: ConcreteUnits.fromM3(3.6))]
                d.set(try? JSONEncoder().encode(items), forKey: "cc.pour")
                store.toolValues["cc.inc"] = Quantity(value: 0.25, dimension: 0)
                store.toolValues["cc.truck"] = Quantity(value: 8, dimension: 0)
                store.toolValues["cc.price"] = Quantity(value: 245, dimension: 0)
            case "concrete-post":
                d.set(ConcreteKind.postHole.rawValue, forKey: "cc.kind")
                d.set(2, forKey: "cc.post")
                set("cc.hdia", 12); set("cc.hdep", 48); set("cc.grav", 6); set("cc.post", 3.5); set("cc.embed", 36)
            default:
                d.set(ConcreteKind.slabRect.rawValue, forKey: "cc.kind")
                set("cc.len", 90); set("cc.wid", 80); set("cc.thick", 10)
            }
            ready = true
        }
    }
}

/// Wall panel screenshots: the spec's tests A and B, plus battens and slats.
struct PanelsDemoRoot: View {
    @Environment(CalculatorStore.self) private var store
    let screen: String
    @State private var ready = false

    var body: some View {
        NavigationStack {
            if ready { WallPanelsTool() } else { ProgressView() }
        }
        .onAppear {
            guard !ready else { return }
            let d = UserDefaults.standard
            func set(_ k: String, _ v: Double) { store.toolValues[k] = Quantity(value: v, dimension: 1) }
            store.isMetric = false
            d.set(true, forKey: "wp.defaults")
            set("wp.width", 144); set("wp.height", 96)
            store.toolValues["wp.waste"] = Quantity(value: 10, dimension: 0)
            set("wp.kerf", 0.125)
            switch screen {
            case "panels-grid-install":
                d.set("grid", forKey: "wp.style"); d.set(5, forKey: "wp.gCols"); d.set(3, forKey: "wp.gRows")
                d.set("equal", forKey: "wp.gPreset"); set("wp.trim", 3); d.set(2, forKey: "wp.view")
            case "panels-grid":
                d.set("grid", forKey: "wp.style"); d.set(3, forKey: "wp.gCols"); d.set(2, forKey: "wp.gRows")
                d.set("equal", forKey: "wp.gPreset"); set("wp.trim", 3); d.set(1, forKey: "wp.view")
            case "panels-batten":
                d.set("batten", forKey: "wp.style"); set("wp.batten", 3); set("wp.space", 16); set("wp.trail", 3.5); set("wp.brail", 5.5)
                d.set(1, forKey: "wp.view")
            case "panels-slats":
                d.set("slats", forKey: "wp.style"); set("wp.slat", 1.5); set("wp.sgap", 0.75); d.set(2, forKey: "wp.view")
            default:
                d.set("frames", forKey: "wp.style"); d.set(3, forKey: "wp.cols"); d.set(1, forKey: "wp.rows")
                d.set("custom", forKey: "wp.preset"); d.set("1 3 1", forKey: "wp.colRatios"); set("wp.hgap", 3); set("wp.edge", 12)
                set("wp.mould", 1.75); d.set(1, forKey: "wp.view")
            }
            ready = true
        }
    }
}

/// Roof pitch screenshots: the spec's 24' span 6/12 with an overhang, and 480 in run with 336 in rise.
struct RoofDemoRoot: View {
    @Environment(CalculatorStore.self) private var store
    let screen: String
    @State private var ready = false

    var body: some View {
        NavigationStack {
            if ready { PitchTool() } else { ProgressView() }
        }
        .onAppear {
            guard !ready else { return }
            let d = UserDefaults.standard
            store.isMetric = false
            if screen == "roof-span" {
                d.set(RoofMode.pitchRun.rawValue, forKey: "roof.mode"); d.set(true, forKey: "roof.span")
                d.set(true, forKey: "roof.overhang"); d.set(true, forKey: "roof.ridge")
                store.toolValues["pitch.p"] = Quantity(value: 6, dimension: 0)
                store.toolValues["pitch.span"] = Quantity(value: 288, dimension: 1)
                store.toolValues["pitch.over"] = Quantity(value: 18, dimension: 1)
                store.toolValues["pitch.ridge"] = Quantity(value: 1.5, dimension: 1)
            } else {
                d.set(RoofMode.riseRun.rawValue, forKey: "roof.mode"); d.set(false, forKey: "roof.span")
                d.set(false, forKey: "roof.overhang"); d.set(false, forKey: "roof.ridge")
                store.toolValues["pitch.rise"] = Quantity(value: 336, dimension: 1)
                store.toolValues["pitch.run"] = Quantity(value: 480, dimension: 1)
            }
            ready = true
        }
    }
}

/// Even spacing screenshots: the spec's level railing (test A) and stair railing (test B).
struct EvenDemoRoot: View {
    @Environment(CalculatorStore.self) private var store
    let screen: String
    @State private var ready = false

    var body: some View {
        NavigationStack {
            if ready { EvenSpacingTool() } else { ProgressView() }
        }
        .onAppear {
            guard !ready else { return }
            let d = UserDefaults.standard
            func set(_ k: String, _ v: Double) { store.toolValues[k] = Quantity(value: v, dimension: 1) }
            store.isMetric = false
            d.set(false, forKey: "even.fixed"); d.set(false, forKey: "even.flush")
            set("even.width", 1.5); set("even.gap", 4)
            if screen == "even-stairs" {
                d.set(true, forKey: "even.stairs"); d.set(StairRail.Given.runRise.rawValue, forKey: "even.given"); d.set(true, forKey: "even.along")
                set("even.run", 48); set("even.rise", 36)
            } else {
                d.set(false, forKey: "even.stairs"); set("even.length", 60)
            }
            ready = true
        }
    }
}

/// Diagonal / square screenshots: the spec's three examples.
struct DiagDemoRoot: View {
    @Environment(CalculatorStore.self) private var store
    let screen: String
    @State private var ready = false

    var body: some View {
        NavigationStack {
            if ready { DiagonalTool() } else { ProgressView() }
        }
        .onAppear {
            guard !ready else { return }
            let d = UserDefaults.standard
            func set(_ k: String, _ v: Double) { store.toolValues[k] = Quantity(value: v, dimension: 1) }
            store.isMetric = false
            d.set(0.125, forKey: "diag.tol")
            switch screen {
            case "diag-corner":
                d.set(1, forKey: "diag.mode"); set("diag.sa", 36); set("diag.sb", 48); set("diag.measured", 60.5)
            case "diag-layout":
                d.set(2, forKey: "diag.mode"); set("diag.len", 192); set("diag.wid", 144); set("diag.d1", 240.25); set("diag.d2", 239.75)
            default:
                d.set(0, forKey: "diag.mode"); d.set("diagonal", forKey: "diag.solve"); set("diag.a", 144); set("diag.b", 108)
            }
            ready = true
        }
    }
}

/// Stairs screenshots: the spec's 49 in example, the 7/8 landing, an L in plan and the stringer layout.
struct StairsDemoRoot: View {
    @Environment(CalculatorStore.self) private var store
    let screen: String
    @State private var ready = false

    var body: some View {
        NavigationStack {
            if ready {
                if screen == "stairs-stringer" { StringerLayoutView() } else { StairsTool() }
            } else { ProgressView() }
        }
        .onAppear {
            guard !ready else { return }
            let d = UserDefaults.standard
            func set(_ k: String, _ v: Double) { store.toolValues[k] = Quantity(value: v, dimension: 1) }
            store.isMetric = false
            d.set(false, forKey: "st.fit"); d.set(0, forKey: "st.shift"); d.set(false, forKey: "st.rough")
            set("stairs.tread", 10)
            switch screen {
            case "stairs-landing":
                d.set("landing", forKey: "st.kind"); d.set(15, forKey: "st.risers"); set("stairs.rise", 105); set("stairs.landing", 36)
            case "stairs-l":
                d.set("lShaped", forKey: "st.kind"); d.set(15, forKey: "st.risers"); set("stairs.rise", 105); set("stairs.landing", 36)
                set("stairs.width", 36); d.set(true, forKey: "st.plan"); d.set(true, forKey: "st.right")
            default:
                d.set("straight", forKey: "st.kind"); d.set(7, forKey: "st.risers"); set("stairs.rise", 49)
                set("stairs.tt", 1); d.set(11.25, forKey: "st.board"); d.set("floorIsTread", forKey: "st.top")
            }
            ready = true
        }
    }
}

/// Layout marks screenshot: 12 ft plate, 16 in on centre, carried over first centre, 4 ft sheets.
struct LayoutDemoRoot: View {
    @Environment(CalculatorStore.self) private var store
    let screen: String
    @State private var ready = false

    var body: some View {
        NavigationStack {
            if ready { LayoutTool() } else { ProgressView() }
        }
        .onAppear {
            guard !ready else { return }
            let d = UserDefaults.standard
            func set(_ k: String, _ v: Double) { store.toolValues[k] = Quantity(value: v, dimension: 1) }
            store.isMetric = false
            d.set(false, forKey: "layout.fromRight"); d.set(1, forKey: "layout.ends"); d.set(true, forKey: "layout.checkSheets")
            set("layout.length", 144); set("layout.spacing", 16)
            if screen == "layout-miss" { set("layout.spacing", 19.2) }
            ready = true
        }
    }
}

/// Navigation screenshots: the calculator with the Calculator / Tools switch, the Tools list, and a tool.
struct NavDemoRoot: View {
    @Environment(CalculatorStore.self) private var store
    let screen: String
    @State private var ready = false

    var body: some View {
        Group { if ready { RootView() } else { ProgressView() } }
            .onAppear {
                guard !ready else { return }
                store.favouriteTools = [.rake, .trim, .layout]
                store.recentTools = [.rake, .concrete, .pitch, .trim]
                store.lastTool = .rake
                store.inTool = false
                for k: Key in [.digit(1), .digit(2), .unit(.foot), .op(.subtract), .digit(3), .fraction(1, 2), .unit(.inch)] { store.state.press(k) }
                if screen == "nav-tools" { store.go(to: .tools) }
                if screen.hasPrefix("nav-roof") { roofDemo() }
                if screen == "nav-tool" { store.switchTool(to: .layout) }
                ready = true
            }
    }

    /// Roof Builder screenshots: nav-roof-home, nav-roof-plan, nav-roof-3d, nav-roof-section.
    private func roofDemo() {
        func make(_ t: RoofTemplate, _ name: String, _ change: (inout RoofInputs) -> Void) -> UUID {
            let id = store.newRoof(t)
            store.updateRoof(id) { p in p.name = name; change(&p.inputs) }
            return id
        }
        let hip = make(.hip, "Chalet") { $0.length = 480; $0.width = 288; $0.pitch = 6; $0.eave1 = 18 }
        let asym = make(.asymGable, "Atelier") { $0.length = 360; $0.width = 288; $0.pitch = 6; $0.pitch2 = 12; $0.eave1 = 12; $0.eave2 = 12 }
        let gable = make(.gable, "Garage") { $0.length = 480; $0.width = 288; $0.pitch = 6; $0.eave1 = 18; $0.eave2 = 18; $0.gable1 = 12; $0.gable2 = 12 }
        let room = make(.shed, "Solarium") { $0.length = 192; $0.width = 144; $0.pitchFromWalls = true; $0.frontHeight = 96; $0.backHeight = 120; $0.eave1 = 12; $0.eave2 = 12 }
        let view = ["nav-roof-plan": "plan", "nav-roof-3d": "iso", "nav-roof-section": "section", "nav-roof-shed": "section"][screen] ?? "plan"
        UserDefaults.standard.set(view, forKey: "roof.view")
        store.switchTool(to: .pitch)
        let open = ["nav-roof-plan": gable, "nav-roof-3d": hip, "nav-roof-section": asym, "nav-roof-shed": room][screen]
        if let open { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.openRoofRequest = open } }
        if screen == "nav-roof-framing" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.loadRoof(hip); store.roofRouteRequest = .framing(hip) }
        }
        if screen == "nav-roof-wing" {
            let t = make(.wing, "Maison en T") { $0.length = 480; $0.width = 288; $0.pitch = 6; $0.wingWidth = 192; $0.wingLength = 144 }
            UserDefaults.standard.set("iso", forKey: "roof.view")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.openRoofRequest = t }
        }
        if screen == "nav-roof-dormer" || screen == "nav-roof-install" {
            let cape = make(.gable, "Cap Cod") {
                $0.length = 480; $0.width = 288; $0.pitch = 12; $0.eave1 = 12; $0.eave2 = 12
                $0.dormers = [RoofDormer(kind: .gable, plane: "A", width: 72, fromEnd: 72, setBack: 24, wallHeight: 48, pitch: 9),
                              RoofDormer(kind: .gable, plane: "A", width: 72, fromEnd: 336, setBack: 24, wallHeight: 48, pitch: 9),
                              RoofDormer(kind: .shed, plane: "B", width: 192, fromEnd: 144, setBack: 24, wallHeight: 60, pitch: 3)]
            }
            UserDefaults.standard.set("iso", forKey: "roof.view")
            UserDefaults.standard.set(screen == "nav-roof-install", forKey: "rf.installOrder")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if screen == "nav-roof-dormer" { store.openRoofRequest = cape } else { store.loadRoof(cape); store.roofRouteRequest = .framing(cape) }
            }
        }
        if screen == "nav-roof-order-l" {
            // 40 × 24 main, a 16 ft wing 12 ft out, 6/12, 12 in overhang.
            UserDefaults.standard.set(0, forKey: "mo.entry"); UserDefaults.standard.set(false, forKey: "mo.split")
            UserDefaults.standard.set(true, forKey: "mo.wing"); UserDefaults.standard.set(10.0, forKey: "mo.waste")
            for (k, v, d) in [("mo.w", 288.0, 1), ("mo.l", 480, 1), ("mo.p", 6, 0), ("mo.oh", 12, 1), ("mo.ww", 192, 1), ("mo.wp", 144, 1)] {
                store.toolValues[k] = Quantity(value: v, dimension: d)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.roofRouteRequest = .materialOrder }
        }
        if screen == "nav-roof-order" {
            // The brief's example: 30 × 40 ft at 6/12 with a 12 in overhang, 10% waste.
            UserDefaults.standard.set(0, forKey: "mo.entry"); UserDefaults.standard.set(false, forKey: "mo.split")
            UserDefaults.standard.set(10.0, forKey: "mo.waste")
            UserDefaults.standard.set(false, forKey: "mo.wing")
            store.toolValues["mo.w"] = Quantity(value: 360, dimension: 1)
            store.toolValues["mo.l"] = Quantity(value: 480, dimension: 1)
            store.toolValues["mo.p"] = Quantity(value: 6, dimension: 0)
            store.toolValues["mo.oh"] = Quantity(value: 12, dimension: 1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.roofRouteRequest = .materialOrder }
        }
        if screen == "nav-roof-blueprint" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.roofRouteRequest = .readBlueprint }
        }
        if screen == "nav-roof-truss" {
            store.updateRoof(gable) { $0.trusses.spacing = 24; $0.trusses.kind = .fink }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.roofRouteRequest = .trusses(gable) }
        }
        if screen == "nav-roof-trace" || screen == "nav-roof-review" {
            // An L-shaped roof drawn by hand: a 40' × 24' gable with a 16' × 12' wing… kept simple: a traced hip.
            var t = TracedRoof()
            let pts = [(0.0, 0.0), (480, 0), (480, 288), (0, 288), (144, 144), (336, 144)].map { TracePoint(x: $0.0, y: $0.1) }
            t.points = pts
            func L(_ a: Int, _ b: Int, _ k: RoofEdgeKind) -> TraceLine { TraceLine(a: pts[a].id, b: pts[b].id, kind: k) }
            t.lines = [L(0, 1, .eave), L(1, 2, .eave), L(2, 3, .eave), L(3, 0, .eave), L(0, 4, .hip), L(3, 4, .hip), L(1, 5, .hip), L(2, 5, .hip), L(4, 5, .ridge)]
            for (n, f) in t.faces().faces.enumerated() { t.planes.append(TracePlane(key: TracedRoof.key(f), pitch: n == 0 ? nil : 6, source: n == 1 ? .detected : .manual)) }
            let drawn = store.newRoof(.custom)
            store.updateRoof(drawn) { $0.name = "Chalet (drawn)"; $0.inputs.traced = t }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.roofRouteRequest = screen == "nav-roof-trace" ? .trace(drawn) : .review(drawn) }
        }
        if screen == "nav-roof-mat" {
            UserDefaults.standard.set(true, forKey: "rmf.ice"); UserDefaults.standard.set(true, forKey: "rmf.ridgevent")
            store.toolValues["rm.$.sheathing"] = Quantity(value: 24.5, dimension: 0)
            store.toolValues["rm.$.shingles"] = Quantity(value: 39.99, dimension: 0)
            store.toolValues["rm.tax"] = Quantity(value: 14.975, dimension: 0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.roofRouteRequest = .materials(gable) }
        }
        if screen == "nav-roof-sheath" {
            UserDefaults.standard.set(true, forKey: "rmf.layout")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.roofRouteRequest = .sheathing(hip) }
        }
        if screen == "nav-roof-rafter" {
            for (k, v, dim) in [("rc.p", 6.0, 0), ("rc.run", 144, 1), ("rc.over", 18, 1)] { store.toolValues[k] = Quantity(value: v, dimension: dim) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.roofRouteRequest = .rafters }
        }
    }
}
