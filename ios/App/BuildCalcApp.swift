import SwiftUI

@main
struct BuildCalcApp: App {
    @State private var store = CalculatorStore()
    @State private var trims = TrimStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if let demo = TrimDemo.screen, demo.hasPrefix("stairs-") {
                    StairsDemoRoot(screen: demo)
                } else if let demo = TrimDemo.screen, demo.hasPrefix("diag-") {
                    DiagDemoRoot(screen: demo)
                } else if let demo = TrimDemo.screen, demo.hasPrefix("even-") {
                    EvenDemoRoot(screen: demo)
                } else if let demo = TrimDemo.screen, demo.hasPrefix("roof-") {
                    RoofDemoRoot(screen: demo)
                } else if let demo = TrimDemo.screen, demo.hasPrefix("panels-") {
                    PanelsDemoRoot(screen: demo)
                } else if let demo = TrimDemo.screen, demo.hasPrefix("concrete-") {
                    ConcreteDemoRoot(screen: demo)
                } else if let demo = TrimDemo.screen, demo.hasPrefix("nav-") {
                    NavDemoRoot(screen: demo)
                } else if let demo = TrimDemo.screen, demo.hasPrefix("layout-") {
                    LayoutDemoRoot(screen: demo)
                } else if let demo = TrimDemo.screen, demo.hasPrefix("wall-") {
                    WallDemoRoot(screen: demo)
                } else if let demo = TrimDemo.screen {
                    TrimDemoRoot(screen: demo)
                } else {
                    RootView()
                }
            }
                .environment(store)
                .environment(trims)
                .task { await Purchases.shared.load(); Ads.shared.start() }
                .tint(.brand)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await Purchases.shared.load(); Ads.shared.start() }
            }
            // Never lose trim work: save as soon as the app leaves the screen.
            if phase != .active { trims.saveNow() }
        }
    }
}
