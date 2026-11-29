import SwiftUI

/// BuildKey brand colours.
extension ShapeStyle where Self == Color {
    /// Amber gold #FFAA00.
    static var brand: Color { Color(red: 1, green: 170 / 255, blue: 0) }
    /// Charcoal black #101113.
    static var charcoal: Color { Color(red: 16 / 255, green: 17 / 255, blue: 19 / 255) }
}

extension View {
    /// Charcoal behind lists and forms.
    func charcoalBackground() -> some View {
        scrollContentBackground(.hidden).background(Color.charcoal)
    }
}
