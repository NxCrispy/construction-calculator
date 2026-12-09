import SwiftUI
import UIKit

/// When set, the calculator is used to type a value for a tool field.
struct ValueInput {
    enum Kind { case length, number }
    let title: String
    let kind: Kind
    let use: (Quantity) -> Void
}

struct CalculatorView: View {
    @Environment(CalculatorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Set when typing a value for a tool field (shows Cancel / Use instead of History / Settings).
    var input: ValueInput? = nil
    @State private var showHistory = false
    @State private var showSettings = false
    @State private var showTools = false
    /// "2nd" swaps the unit keys for ( ) √ x² xⁿ π %.
    @State private var second = false
    /// The fraction key swaps the number keys for 1/16 … 15/16.
    @State private var showFractions = false

    /// Units on the keypad (meters can still appear in old history, but aren't typed).
    private static let units: [LengthUnit] = [.foot, .inch, .millimeter, .centimeter]

    private static let functions: [(title: String, key: Key, name: String)] = [
        ("(", .open, "Open bracket"),
        (")", .close, "Close bracket"),
        ("√", .sqrt, "Square root"),
        ("x²", .square, "Squared"),
        ("xⁿ", .power, "To the power of"),
        ("π", .pi, "Pi"),
        ("%", .percent, "Percent"),
    ]

    var body: some View {
        GeometryReader { geo in
            let keyHeight = min(74, max(46, geo.size.height * 0.085))
            VStack(spacing: 10) {
                topBar
                // Free version: a small banner under the top bar, away from the keys.
                if input == nil { AdBannerSlot(compact: true) }
                Spacer(minLength: 0)
                display
                unitRow(height: keyHeight * 0.72)
                keypad(keyHeight: keyHeight)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)
        }
        .background(Color.charcoal.ignoresSafeArea())
        .sheet(isPresented: $showHistory) { HistoryView() }
        .sheet(isPresented: $showSettings) { SettingsView() }

    }

    // MARK: Top bar

    @ViewBuilder
    private var topBar: some View {
        if let input {
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Text(input.title).font(.headline)
                Spacer()
                Button("Use") { use(input) }.fontWeight(.semibold)
            }
            .tint(.brand)
            .padding(.horizontal, 6)
            .padding(.top, 12)
        } else {
            HStack {
                Button { showHistory = true } label: {
                    Image(systemName: "clock.arrow.circlepath").padding(8)
                }
                .accessibilityLabel("History")
                Spacer()
                SectionSwitcher()
                Spacer()
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").padding(8)
                }
                .accessibilityLabel("Settings")
            }
            .font(.title3)
            .foregroundStyle(.secondary)
            .padding(.top, 4)
        }
    }

    /// Hands the typed value back to the tool field. A plain number counts as inches (or mm in metric).
    private func use(_ input: ValueInput) {
        let state = store.state
        var value: Quantity?
        if state.showingResult {
            value = state.result
        } else if !state.tokens.isEmpty {
            value = try? Evaluator.evaluate(state.tokens)
        }
        guard var q = value else {
            store.state.errorMessage = state.tokens.isEmpty ? "Type a value first" : CalcError.incomplete.message
            return
        }
        switch input.kind {
        case .length:
            if q.dimension == 0 {
                q = Quantity(value: q.value * (store.isMetric ? LengthUnit.millimeter.inches : 1), dimension: 1)
            }
            guard q.dimension == 1 else {
                store.state.errorMessage = "Enter a length"
                return
            }
        case .number:
            guard q.dimension == 0 else {
                store.state.errorMessage = "Enter a number without units"
                return
            }
        }
        input.use(q)
        dismiss()
    }

    // MARK: Display

    private var display: some View {
        let state = store.state
        let expression = store.expression(state.tokens)
        let topLine: String
        let mainLine: String
        var approximate = false
        var otherLine: String?

        if state.showingResult, let result = state.result {
            let formatted = store.text(result)
            topLine = expression + " ="
            mainLine = formatted.text
            approximate = !formatted.exact
            otherLine = store.otherSystemText(result)
        } else {
            topLine = state.preview.map { "= " + store.text($0).text } ?? " "
            mainLine = expression.isEmpty ? "0" : expression + Self.nextDigitsCue(state.tokens)
        }

        return VStack(alignment: .trailing, spacing: 4) {
            if state.showingResult {
                // Tap the calculation to fix a number in it.
                Button { store.reopen() } label: {
                    FittedMeasure(text: topLine, sizes: [17, 15, 13])
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the calculation to fix a number")
            } else if state.preview != nil {
                // The live answer while typing: big enough to read at a glance.
                FittedMeasure(text: topLine, sizes: [28, 24, 20, 17])
                    .foregroundStyle(Color.brand.opacity(0.85))
            } else {
                FittedMeasure(text: topLine, sizes: [17, 15, 13])
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if approximate {
                    Text("≈")
                        .font(.system(size: 28, weight: .light, design: .rounded))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("about")
                }
                if state.showingResult || state.tokens.isEmpty {
                    FittedMeasure(text: mainLine, sizes: [46, 40, 34, 29, 25])
                        .foregroundStyle(state.showingResult ? Color.brand : Color.primary)
                } else {
                    TokenLine(pieces: store.expressionPieces(state.tokens), selected: state.editIndex,
                              sizes: [46, 40, 34, 29, 25]) { store.selectToken($0) }
                }
            }
            if state.editIndex != nil {
                Text("Type the new value · = to finish").font(.caption).foregroundStyle(Color.brand)
            } else if state.editingItemID != nil && !state.showingResult {
                Text("Tap a number to fix it · = saves the correction").font(.caption).foregroundStyle(.secondary)
            }
            // The answer in the other system (metric under feet, feet under mm). Tap to switch.
            Button { store.press(.convert) } label: {
                FittedMeasure(text: otherLine ?? " ", sizes: [17, 15, 13])
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(otherLine == nil)
            .accessibilityHint("Switch between imperial and metric")
            if let error = state.errorMessage {
                Text(error)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .contextMenu {
            Button { store.copyMeasure(mainLine, state.showingResult ? state.result : state.preview) } label: { Label("Copy", systemImage: "doc.on.doc") }
            if let otherLine {
                Button { store.copy(otherLine) } label: { Label("Copy \(otherLine)", systemImage: "doc.on.doc") }
            }
        }
        .animation(.snappy(duration: 0.15), value: mainLine)
    }

    // MARK: Units / 2nd row

    private func unitRow(height: CGFloat) -> some View {
        HStack(spacing: second ? 5 : 8) {
            Button("2nd") {
                second.toggle()
                if store.haptics { UISelectionFeedbackGenerator().selectionChanged() }
            }
            .buttonStyle(KeyStyle(kind: second ? .selected : .unit, height: height))
            .accessibilityLabel(second ? "Show units" : "Show more functions")

            if second {
                ForEach(Self.functions, id: \.title) { item in
                    Button(item.title) { store.press(item.key) }
                        .buttonStyle(KeyStyle(kind: .unit, height: height))
                        .accessibilityLabel(item.name)
                }
            } else {
                ForEach(Self.units) { unit in
                    Button(unit.rawValue) { store.press(.unit(unit)) }
                        .buttonStyle(KeyStyle(kind: litUnits.contains(unit) ? .selected : .unit, height: height))
                        .accessibilityLabel(unitName(unit))
                }
            }
        }
        .animation(.snappy(duration: 0.15), value: second)
    }

    /// After "=", the units the answer is shown in are lit up.
    private var litUnits: Set<LengthUnit> {
        guard store.state.showingResult, store.state.result?.dimension == 1 else { return [] }
        return store.state.selectedUnits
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

    /// After space or /, shows where the next digits go: "1 _", "1 5/_".
    static func nextDigitsCue(_ tokens: [Token]) -> String {
        guard case .number(let n)? = tokens.last else { return "" }
        return n.hasSuffix(" ") ? " _" : n.hasSuffix("/") ? "_" : ""
    }

    /// 1/16 to 15/16, reduced: 2/16 shows as 1/8.
    private static let sixteenths: [(Int, Int)] = (1...15).map { n in
        var (a, b) = (n, 16)
        while b != 0 { (a, b) = (b, a % b) }
        return (n / a, 16 / a)
    }

    private func keypad(keyHeight: CGFloat) -> some View {
        let showingResult = store.state.showingResult
        let isEmpty = store.state.tokens.isEmpty
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                key(isEmpty && !showingResult ? "AC" : "C", .function, keyHeight) { store.press(.clear) }
                if store.typedFractions {
                    // 1 [space] 5 / 16: typed the way you say it.
                    HStack(spacing: 6) {
                        key(.function, keyHeight, label: "Space, before a fraction", action: { store.press(.space) }) {
                            Text("space").font(.system(size: 15, weight: .medium, design: .rounded)).minimumScaleFactor(0.7).lineLimit(1)
                        }
                        key("/", .function, keyHeight, label: "Fraction bar") { store.press(.slash) }
                    }
                } else {
                key(showFractions ? .selected : .function, keyHeight,
                    label: showFractions ? "Close fractions" : "Fractions", action: {
                    showFractions.toggle()
                    if store.haptics { UISelectionFeedbackGenerator().selectionChanged() }
                }) {
                    FractionKeyIcon()
                }
                }
                key(systemImage: "delete.left", .function, keyHeight, label: "Delete") { store.press(.backspace) }
                key("÷", .op, keyHeight) { store.press(.op(.divide)) }
            }
            if showFractions && !store.typedFractions {
                // Tap a fraction: it's added to the number you're typing (7 → 7 3/8) and the grid closes.
                ForEach(0..<4, id: \.self) { row in
                    GridRow {
                        ForEach(0..<4, id: \.self) { column in
                            let index = row * 4 + column
                            if index < Self.sixteenths.count {
                                let fraction = Self.sixteenths[index]
                                key(.fraction, keyHeight, label: "\(fraction.0) over \(fraction.1)", action: {
                                    store.press(.fraction(fraction.0, fraction.1))
                                    showFractions = false
                                }) {
                                    StackedFraction(top: "\(fraction.0)", bottom: "\(fraction.1)", size: min(18, keyHeight * 0.3))
                                }
                            } else {
                                // Any other fraction: type the top number first, tap this, then the bottom number.
                                key(.function, keyHeight, label: "Other fraction", action: {
                                    store.press(.slash)
                                    showFractions = false
                                }) {
                                    StackedFraction(top: "x", bottom: "y", size: min(18, keyHeight * 0.3))
                                }
                            }
                        }
                    }
                }
            } else {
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
                    key(".", .digit, keyHeight, label: "Decimal point") { store.press(.dot) }
                    digit(0, keyHeight)
                    key("ans", .function, keyHeight, label: "Last answer") { store.press(.ans) }
                    key("=", .equals, keyHeight, label: "Equals") { store.press(.equals) }
                }
            }
        }
        .animation(.snappy(duration: 0.15), value: showFractions)
    }

    private func key<Content: View>(_ kind: KeyStyle.Kind, _ height: CGFloat, label: String,
                                    action: @escaping () -> Void,
                                    @ViewBuilder content: () -> Content) -> some View {
        Button(action: action, label: content)
            .buttonStyle(KeyStyle(kind: kind, height: height))
            .accessibilityLabel(label)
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
    enum Kind { case digit, fraction, function, op, equals, unit, selected }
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
        case .digit, .op, .equals: return .system(size: 28, weight: .regular, design: .rounded)
        case .function: return .system(size: 21, weight: .regular, design: .rounded)
        case .fraction: return .system(size: 22, weight: .regular, design: .rounded)
        case .unit, .selected: return .system(size: 18, weight: .medium, design: .rounded)
        }
    }

    private var foreground: Color {
        switch kind {
        case .op, .equals, .selected: return .white
        default: return .primary
        }
    }

    private var background: Color {
        switch kind {
        case .digit, .fraction: return Color(.secondarySystemBackground)
        case .function, .unit: return Color(.tertiarySystemFill)
        case .op, .equals, .selected: return Color.brand
        }
    }
}

/// The fraction key: a box over 16.
struct FractionKeyIcon: View {
    var body: some View {
        VStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 2)
                .stroke(lineWidth: 2)
                .frame(width: 15, height: 10)
            Rectangle()
                .frame(width: 22, height: 2)
            Text("16")
                .font(.system(size: 14, weight: .medium, design: .rounded))
        }
    }
}

/// A fraction written top over bottom, like 3 over 8.
struct StackedFraction: View {
    let top: String
    let bottom: String
    var size: CGFloat = 18

    var body: some View {
        let wider = top.count >= bottom.count ? top : bottom
        VStack(spacing: 2) {
            Text(top)
            // The bar is as wide as the longer number.
            Text(wider)
                .hidden()
                .frame(height: 1.5)
                .overlay(Rectangle().frame(height: 1.5))
            Text(bottom)
        }
        .font(.system(size: size, weight: .regular, design: .rounded))
        .lineLimit(1)
    }
}

// MARK: - Calculation you can tap to fix

/// The calculation being typed, one piece per number or sign: tap one to change it (it lights up).
/// Uses the largest size that fits; a long one scrolls sideways and keeps the picked piece in view.
struct TokenLine: View {
    let pieces: [(text: String, index: Int?)]
    let selected: Int?
    let sizes: [CGFloat]
    let onTap: (Int) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(sizes, id: \.self) { size in row(size) }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    row(sizes.last ?? 25)
                }
                .defaultScrollAnchor(.trailing)
                .onChange(of: selected) { _, new in
                    if let new { withAnimation { proxy.scrollTo(new, anchor: .center) } }
                }
            }
        }
    }

    private func row(_ size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { k, piece in
                let hot = piece.index != nil && piece.index == selected
                MeasureLine(text: piece.text, size: size)
                    .foregroundStyle(hot ? Color.brand : Color.primary)
                    .background(hot ? Color.brand.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                    .onTapGesture { if let i = piece.index { onTap(i) } }
                    .id(piece.index ?? -(k + 1))
            }
        }
        .fixedSize()
    }
}

// MARK: - Measurement text with stacked fractions

/// A measurement or calculation on one line: numbers full size, units small, fractions stacked (3 over 8).
/// Uses the largest size that fits; if even the smallest doesn't, it scrolls and keeps the end in view.
struct FittedMeasure: View {
    let text: String
    let sizes: [CGFloat]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(sizes, id: \.self) { size in
                MeasureLine(text: text, size: size)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                MeasureLine(text: text, size: sizes.last ?? 17)
            }
            .defaultScrollAnchor(.trailing)
        }
    }
}

struct MeasureLine: View {
    let text: String
    let size: CGFloat

    var body: some View {
        // On small lines (the grey ones), keep units and fractions big enough to read.
        let unitScale: CGFloat = size < 24 ? 0.78 : 0.55
        let fractionScale: CGFloat = size < 24 ? 0.66 : 0.46
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(Array(MeasureText.segments(text).enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .plain(let s):
                    Text(s).font(.system(size: size, weight: .regular, design: .rounded))
                case .unit(let s):
                    Text(s).font(.system(size: size * unitScale, weight: .regular, design: .rounded))
                case .fraction(let top, let bottom):
                    StackedFraction(top: top, bottom: bottom, size: size * fractionScale)
                        .padding(.horizontal, size * 0.04)
                        // Line the fraction bar up with the middle of the numbers.
                        .alignmentGuide(.firstTextBaseline) { d in d.height / 2 + size * 0.36 }
                }
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

enum MeasureText {
    enum Segment: Equatable {
        case plain(String)
        case unit(String)
        case fraction(String, String)
    }

    private static let fractionPattern = try! NSRegularExpression(pattern: "(\\d+)/(\\d+)")
    // ' and " stay full size; word units (ft, in, mm…) are drawn smaller.
    private static let unitWords = ["ft²", "ft³", "in²", "yd³", "cm²", "m²", "m³", "ft", "in", "mm", "cm", "m", "L"]

    /// Splits "7 ft 11 7/8 in" into numbers, small units and stacked fractions.
    static func segments(_ text: String) -> [Segment] {
        var result: [Segment] = []
        let ns = text as NSString
        var cursor = 0
        for match in fractionPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if match.range.location > cursor {
                result += unitSegments(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)))
            }
            result.append(.fraction(ns.substring(with: match.range(at: 1)), ns.substring(with: match.range(at: 2))))
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            result += unitSegments(ns.substring(from: cursor))
        }
        return result
    }

    private static func unitSegments(_ text: String) -> [Segment] {
        var result: [Segment] = []
        var plain = ""
        var index = text.startIndex
        while index < text.endIndex {
            let rest = text[index...]
            let before: Character? = index == text.startIndex ? nil : text[text.index(before: index)]
            let startsUnit = before == nil || before == " " || before?.isNumber == true || before == ")"
            if startsUnit, let unit = unitWords.first(where: { word in
                guard rest.hasPrefix(word) else { return false }
                let end = text.index(index, offsetBy: word.count)
                return end == text.endIndex || !text[end].isLetter
            }) {
                if !plain.isEmpty { result.append(.plain(plain)); plain = "" }
                result.append(.unit(unit))
                index = text.index(index, offsetBy: unit.count)
            } else {
                plain.append(text[index])
                index = text.index(after: index)
            }
        }
        if !plain.isEmpty { result.append(.plain(plain)) }
        return result
    }
}

/// The calculator keypad, opened to fill in one tool field.
struct ValueInputSheet: View {
    let input: ValueInput
    let current: Quantity?
    @State private var store = CalculatorStore(persistent: false)

    var body: some View {
        CalculatorView(input: input)
            .environment(store)
            .tint(.brand)
            .onAppear {
                if let current, store.state.tokens.isEmpty {
                    store.state.tokens = [.answer(current)]
                }
            }
    }
}
