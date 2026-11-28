import SwiftUI
import UIKit

struct CalculatorView: View {
    @Environment(CalculatorStore.self) private var store
    @State private var showHistory = false
    @State private var showSettings = false
    /// "2nd" swaps the unit keys for ( ) √ x² xⁿ π %.
    @State private var second = false

    private static let fractions: [(Int, Int)] = [
        (1, 16), (1, 8), (3, 16), (1, 4), (5, 16), (3, 8), (7, 16), (1, 2),
        (9, 16), (5, 8), (11, 16), (3, 4), (13, 16), (7, 8), (15, 16)
    ]

    var body: some View {
        GeometryReader { geo in
            let keyHeight = min(72, max(44, geo.size.height * 0.08))
            VStack(spacing: 10) {
                topBar
                Spacer(minLength: 0)
                display
                conversions
                fractionRow
                unitRow(height: keyHeight * 0.72)
                keypad(keyHeight: keyHeight)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)
        }
        .sheet(isPresented: $showHistory) { HistoryView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack {
            Button { showHistory = true } label: {
                Label("History", systemImage: "clock.arrow.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(.secondarySystemBackground), in: Capsule())
            }
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "gearshape")
                    .font(.title3)
                    .padding(8)
            }
            .accessibilityLabel("Settings")
        }
        .tint(.orange)
        .padding(.top, 4)
    }

    // MARK: Display

    private var display: some View {
        let state = store.state
        let expression = store.expression(state.tokens)
        let topLine: String
        let mainLine: String
        var approximate = false

        if state.showingResult, let result = state.result {
            let formatted = store.text(result)
            topLine = expression + " ="
            mainLine = formatted.text
            approximate = !formatted.exact
        } else {
            if let preview = state.preview {
                let formatted = store.text(preview)
                topLine = "= " + formatted.text
            } else {
                topLine = " "
            }
            mainLine = expression.isEmpty ? "0" : expression
        }

        return VStack(alignment: .trailing, spacing: 4) {
            Text(topLine)
                .font(.title3)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.trailing)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if approximate {
                    Text("≈")
                        .font(.system(size: 34, weight: .regular, design: .rounded))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("about")
                }
                Text(mainLine)
                    .font(.system(size: 58, weight: .semibold, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.3)
                    .multilineTextAlignment(.trailing)
                    .contentTransition(.numericText())
            }
            if let error = state.errorMessage {
                Text(error)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.red)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .contentShape(Rectangle())
        .contextMenu {
            Button { store.copy(mainLine) } label: { Label("Copy", systemImage: "doc.on.doc") }
        }
        .animation(.snappy(duration: 0.15), value: mainLine)
    }

    // MARK: Conversions

    @ViewBuilder
    private var conversions: some View {
        if let q = store.shownQuantity, q.dimension > 0 || store.state.showingResult {
            let selected = store.state.displayUnit(for: q.dimension)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.conversions(for: q)) { option in
                        let isSelected = option.unit == selected
                        Button {
                            store.state.select(option.unit)
                        } label: {
                            Text((option.text.exact ? "" : "≈ ") + option.text.text)
                                .font(.callout.weight(isSelected ? .semibold : .regular))
                                .monospacedDigit()
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                                .background(isSelected ? Color.orange : Color(.secondarySystemBackground), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { store.copy(option.text.text) } label: { Label("Copy", systemImage: "doc.on.doc") }
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
            .scrollClipDisabled()
        } else {
            Color.clear.frame(height: 34)
        }
    }

    // MARK: Fractions and units

    private var fractionRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(Self.fractions.enumerated()), id: \.offset) { _, fraction in
                    Button {
                        store.press(.fraction(fraction.0, fraction.1))
                    } label: {
                        Text("\(fraction.0)/\(fraction.1)")
                            .font(.system(.callout, design: .rounded).weight(fraction.1 <= 8 ? .semibold : .regular))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(fraction.0) over \(fraction.1)")
                }
            }
        }
        .frame(height: 38)
    }

    private static let functions: [(title: String, key: Key, name: String)] = [
        ("(", .open, "Open bracket"),
        (")", .close, "Close bracket"),
        ("√", .sqrt, "Square root"),
        ("x²", .square, "Squared"),
        ("xⁿ", .power, "To the power of"),
        ("π", .pi, "Pi"),
        ("%", .percent, "Percent"),
    ]

    private func unitRow(height: CGFloat) -> some View {
        HStack(spacing: second ? 5 : 8) {
            Button("2nd") {
                second.toggle()
                if store.haptics { UISelectionFeedbackGenerator().selectionChanged() }
            }
            .buttonStyle(KeyStyle(kind: second ? .secondOn : .unit, height: height))
            .accessibilityLabel(second ? "Show units" : "Show more functions")

            if second {
                ForEach(Self.functions, id: \.title) { item in
                    Button(item.title) { store.press(item.key) }
                        .buttonStyle(KeyStyle(kind: .unit, height: height))
                        .accessibilityLabel(item.name)
                }
            } else {
                ForEach(LengthUnit.allCases) { unit in
                    Button(unit.rawValue) { store.press(.unit(unit)) }
                        .buttonStyle(KeyStyle(kind: .unit, height: height))
                        .accessibilityLabel(unitName(unit))
                }
            }
        }
        .animation(.snappy(duration: 0.15), value: second)
    }

    private func unitName(_ unit: LengthUnit) -> String {
        switch unit {
        case .foot: return "feet"
        case .inch: return "inches"
        case .millimeter: return "millimeters"
        case .centimeter: return "centimeters"
        case .meter: return "meters"
        }
    }

    // MARK: Keypad

    private func keypad(keyHeight: CGFloat) -> some View {
        let showingResult = store.state.showingResult
        let isEmpty = store.state.tokens.isEmpty
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                key(isEmpty && !showingResult ? "AC" : "C", .function, keyHeight) { store.press(.clear) }
                key(systemImage: "delete.left", .function, keyHeight, label: "Delete") { store.press(.backspace) }
                key("a/b", .function, keyHeight, label: "Fraction") { store.press(.slash) }
                key("÷", .op, keyHeight) { store.press(.op(.divide)) }
            }
            GridRow {
                digit(7, keyHeight); digit(8, keyHeight); digit(9, keyHeight)
                key("×", .op, keyHeight) { store.press(.op(.multiply)) }
            }
            GridRow {
                digit(4, keyHeight); digit(5, keyHeight); digit(6, keyHeight)
                key("−", .op, keyHeight) { store.press(.op(.subtract)) }
            }
            GridRow {
                digit(1, keyHeight); digit(2, keyHeight); digit(3, keyHeight)
                key("+", .op, keyHeight) { store.press(.op(.add)) }
            }
            GridRow {
                digit(0, keyHeight).gridCellColumns(2)
                key(".", .digit, keyHeight, label: "Decimal point") { store.press(.dot) }
                key("=", .equals, keyHeight, label: "Equals") { store.press(.equals) }
            }
        }
    }

    private func digit(_ d: Int, _ height: CGFloat) -> some View {
        key("\(d)", .digit, height) { store.press(.digit(d)) }
    }

    private func key(_ title: String, _ kind: KeyStyle.Kind, _ height: CGFloat, label: String? = nil,
                     action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(KeyStyle(kind: kind, height: height))
            .accessibilityLabel(label ?? title)
    }

    private func key(systemImage: String, _ kind: KeyStyle.Kind, _ height: CGFloat, label: String,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: systemImage) }
            .buttonStyle(KeyStyle(kind: kind, height: height))
            .accessibilityLabel(label)
    }
}

struct KeyStyle: ButtonStyle {
    enum Kind { case digit, function, op, equals, unit, secondOn }
    let kind: Kind
    let height: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(font)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .foregroundStyle(foreground)
            .background(background, in: RoundedRectangle(cornerRadius: height * 0.3, style: .continuous))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }

    private var font: Font {
        switch kind {
        case .digit, .op, .equals: return .system(size: 28, weight: .medium, design: .rounded)
        case .function: return .system(size: 21, weight: .medium, design: .rounded)
        case .unit, .secondOn: return .system(size: 19, weight: .semibold, design: .rounded)
        }
    }

    private var foreground: Color {
        switch kind {
        case .op, .equals, .secondOn: return .white
        case .unit: return .orange
        default: return .primary
        }
    }

    private var background: Color {
        switch kind {
        case .digit: return Color(.secondarySystemBackground)
        case .function: return Color(.tertiarySystemFill)
        case .op: return Color.orange.opacity(0.85)
        case .equals: return Color.orange
        case .unit: return Color.orange.opacity(0.14)
        case .secondOn: return Color.orange
        }
    }
}
