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
            default:
                d.set(WallKind.rake.rawValue, forKey: "wall.kind")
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
            if ready { ConcreteTool() } else { ProgressView() }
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
