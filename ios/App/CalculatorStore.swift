import SwiftUI
import Observation
import UIKit

/// Connects the calculator to the screen: settings, saving, haptics and text formatting.
@Observable
final class CalculatorStore {
    private static let historyKey = "history.v1"
    private static let unitsKey = "displayUnits.v1"

    var state: CalculatorState {
        didSet {
            guard persistent else { return }
            if oldValue.history != state.history { saveHistory() }
            if oldValue.lengthUnit != state.lengthUnit || oldValue.areaUnit != state.areaUnit
                || oldValue.volumeUnit != state.volumeUnit { saveUnits() }
        }
    }

    /// Fractions round to the nearest 1/precision of an inch.
    var precision: Int {
        didSet { UserDefaults.standard.set(precision, forKey: "precision") }
    }

    var haptics: Bool {
        didSet { UserDefaults.standard.set(haptics, forKey: "haptics") }
    }

    /// Show feet and inches as ' and " instead of ft and in.
    var useMarks: Bool {
        didSet { UserDefaults.standard.set(useMarks, forKey: "useMarks") }
    }

    /// Values typed into the tools (kept while the app is open).
    var toolValues: [String: Quantity] = [:]
    var toolText: [String: String] = [:]

    /// False for the keypad used to fill in a tool field: it doesn't save history or units.
    @ObservationIgnored private let persistent: Bool
    @ObservationIgnored private let tap = UIImpactFeedbackGenerator(style: .light)
    @ObservationIgnored private let notify = UINotificationFeedbackGenerator()

    init(persistent: Bool = true) {
        self.persistent = persistent
        let defaults = UserDefaults.standard
        var state = CalculatorState()
        if let data = defaults.data(forKey: Self.historyKey),
           let history = try? JSONDecoder().decode([HistoryItem].self, from: data) {
            state.history = history
        }
        if let units = defaults.stringArray(forKey: Self.unitsKey), units.count == 3 {
            state.lengthUnit = DisplayUnit(rawValue: units[0]) ?? .feetInches
            state.areaUnit = DisplayUnit(rawValue: units[1]) ?? .sqFeet
            state.volumeUnit = DisplayUnit(rawValue: units[2]) ?? .cuYards
        }
        self.state = state
        let savedPrecision = defaults.integer(forKey: "precision")
        precision = [2, 4, 8, 16, 32, 64].contains(savedPrecision) ? savedPrecision : 16
        haptics = defaults.object(forKey: "haptics") as? Bool ?? true
        useMarks = defaults.bool(forKey: "useMarks")
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(state.history) {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
    }

    private func saveUnits() {
        UserDefaults.standard.set([state.lengthUnit.rawValue, state.areaUnit.rawValue, state.volumeUnit.rawValue],
                                  forKey: Self.unitsKey)
    }

    // MARK: Actions

    func press(_ key: Key) {
        state.press(key)
        guard haptics else { return }
        if state.errorMessage != nil {
            notify.notificationOccurred(.error)
        } else {
            tap.impactOccurred()
        }
    }

    func useAnswer(_ item: HistoryItem) {
        state.useAnswer(from: item)
        if haptics { tap.impactOccurred() }
    }

    func edit(_ item: HistoryItem) {
        state.edit(item)
        if haptics { tap.impactOccurred() }
    }

    func copy(_ text: String) {
        UIPasteboard.general.string = text
        if haptics { notify.notificationOccurred(.success) }
    }

    // MARK: Text

    func text(_ q: Quantity) -> Formatted {
        MeasureFormat.format(q, as: state.displayUnit(for: q.dimension), precision: precision, marks: useMarks)
    }

    func text(_ q: Quantity, as unit: DisplayUnit) -> Formatted {
        MeasureFormat.format(q, as: unit, precision: precision, marks: useMarks)
    }

    func expression(_ tokens: [Token]) -> String {
        MeasureFormat.expression(tokens, marks: useMarks) { self.text($0).text }
    }

    /// The answer in the other system, e.g. "2435.2 mm" under 7' 11 7/8". Nil for plain numbers.
    func otherSystemText(_ q: Quantity) -> String? {
        guard let unit = state.otherSystemUnit(for: q.dimension) else {
            // Plain numbers: show the fraction if it's a neat one (0.625 → 5/8).
            let fraction = text(q, as: .fraction)
            let number = text(q, as: .number)
            return fraction.exact && fraction.text != number.text ? fraction.text : nil
        }
        let formatted = text(q, as: unit)
        return (formatted.exact ? "" : "≈ ") + formatted.text
    }

    // MARK: Tools

    var isMetric: Bool {
        get { state.lengthUnit.isMetric }
        set { if newValue != isMetric { state.toggleSystem() } }
    }

    /// A length (in inches) in the user's current units, e.g. "7 ft 11 7/8 in" or "2435.2 mm".
    func length(_ inches: Double) -> String {
        text(Quantity(value: inches, dimension: 1)).text
    }

    /// A plain number with up to `places` decimals.
    func number(_ value: Double, places: Int = 2) -> String {
        MeasureFormat.decimal(value, places: places, suffix: "").text
    }

    /// What's on screen right now: the answer after "=", or the live answer while typing.
    var shownQuantity: Quantity? {
        state.showingResult ? state.result : state.preview
    }
}

