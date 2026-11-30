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
                        TrimItemScreen(orderID: id, itemID: order.items[0].id, startTab: screen == "material" ? 1 : 2)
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
