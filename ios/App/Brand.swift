import SwiftUI

/// BuildKey brand colours.
extension ShapeStyle where Self == Color {
    /// Amber gold #FFAA00.
    static var brand: Color { Color(red: 1, green: 170 / 255, blue: 0) }
    /// Charcoal black #101113.
    static var charcoal: Color { Color(red: 16 / 255, green: 17 / 255, blue: 19 / 255) }
    /// Every measurement line in the drawings.
    static var measure: Color { Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255) }
    /// Behind the tool drawings (and behind their text, so lines don't run through it).
    static var drawing: Color { Color(red: 22 / 255, green: 23 / 255, blue: 26 / 255) }
}

extension View {
    /// Charcoal behind lists and forms.
    func charcoalBackground() -> some View {
        scrollContentBackground(.hidden).background(Color.charcoal)
    }
}
