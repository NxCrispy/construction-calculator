import SwiftUI

@main
struct BuildCalcApp: App {
    @State private var store = CalculatorStore()

    var body: some Scene {
        WindowGroup {
            CalculatorView()
                .environment(store)
                .tint(.brand)
                .preferredColorScheme(.dark)
        }
    }
}
