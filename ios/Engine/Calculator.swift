import Foundation

/// One calculation that produced an answer.
struct Step: Codable, Equatable {
    var tokens: [Token]
    var result: Quantity
}

/// A saved answer, plus every earlier step it was built from.
struct HistoryItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var date = Date()
    var tokens: [Token]
    var result: Quantity
    /// Earlier calculations this one continued from, oldest first (not including this one).
    var steps: [Step] = []

    var step: Step { Step(tokens: tokens, result: result) }
    /// The full working: earlier steps followed by this one.
    var allSteps: [Step] { steps + [step] }
}

enum Key: Equatable {
    case digit(Int)
    case dot
    case slash
    /// Between the whole number and its fraction: 1 [space] 5 / 16.
    case space
    case fraction(Int, Int)
    case unit(LengthUnit)
    case op(Op)
    case equals
    case clear
    case backspace
    case open
    case close
    case sqrt
    case square
    case power
    case pi
    case percent
    case convert   // ⇄ imperial ↔ metric
    case ans       // last answer
}

/// All calculator behaviour, kept free of UI so it can be tested on its own.
struct CalculatorState {
    static let historyLimit = 200
    static let stepLimit = 30

    var tokens: [Token] = []
    var result: Quantity?
    var showingResult = false
    var errorMessage: String?

    var lengthUnit: DisplayUnit = .feetInches {
        didSet {
            if lengthUnit.isMetric { metricLength = lengthUnit } else { imperialLength = lengthUnit }
        }
    }
    /// The last length display used in each system, so ⇄ goes back to it.
    var metricLength: DisplayUnit = .millimeters
    var imperialLength: DisplayUnit = .feetInches
    var areaUnit: DisplayUnit = .sqFeet
    var volumeUnit: DisplayUnit = .cuYards

    var history: [HistoryItem] = []
    /// The earlier steps behind the answer you're currently working from.
    var chain: [Step] = []
    /// The history entry for the result on screen.
    var currentItem: HistoryItem?

    /// Fixing a calculation: the number (or + − × ÷) tapped in it, which the keypad now changes.
    var editIndex: Int?
    /// The first key typed on a tapped number replaces it (tap the 7, type 6).
    var editFresh = true
    /// The saved calculation being corrected: "=" updates it instead of adding a new one.
    var editingItemID: UUID?

    // MARK: Display units

    func displayUnit(for dimension: Int) -> DisplayUnit {
        switch dimension {
        case 1: return lengthUnit
        case 2: return areaUnit
        case 3: return volumeUnit
        default: return .number
        }
    }

    mutating func select(_ unit: DisplayUnit) {
        switch unit.dimension {
        case 1: lengthUnit = unit
        case 2: areaUnit = unit
        case 3: volumeUnit = unit
        default: break
        }
    }

    /// ⇄: show answers in the other system (feet-inches ↔ mm, ft² ↔ m², yd³ ↔ m³).
    mutating func toggleSystem() {
        let toMetric = !lengthUnit.isMetric
        lengthUnit = toMetric ? metricLength : imperialLength
        areaUnit = toMetric ? .sqMeters : .sqFeet
        volumeUnit = toMetric ? .cuMeters : .cuYards
    }

    // MARK: Unit keys on an answer

    /// The unit keys that make up the current length display (lit up after "=").
    var selectedUnits: Set<LengthUnit> { Self.units(for: lengthUnit) }

    static func units(for display: DisplayUnit) -> Set<LengthUnit> {
        switch display {
        case .feetInches: return [.foot, .inch]
        case .feetDecimal: return [.foot]
        case .inches: return [.inch]
        case .millimeters: return [.millimeter]
        case .centimeters: return [.centimeter]
        case .centimetersMillimeters: return [.centimeter, .millimeter]
        case .meters: return [.meter]
        default: return []
        }
    }

    static func display(for units: Set<LengthUnit>) -> DisplayUnit? {
        let options: [DisplayUnit] = [.feetInches, .feetDecimal, .inches, .millimeters,
                                      .centimeters, .centimetersMillimeters, .meters]
        return options.first { Self.units(for: $0) == units }
    }

    /// After "=", unit keys switch on and off: mm answer → tap in → inches → tap ft → feet and inches.
    /// A unit from the other system starts fresh with just that unit.
    mutating func toggleAnswerUnit(_ unit: LengthUnit) {
        var units = selectedUnits
        if units.isEmpty || units.contains(where: { $0.isMetric != unit.isMetric }) {
            units = [unit]
        } else if units.contains(unit) {
            guard units.count > 1 else {
                // Tapping the only unit again takes it off: 23 in → 23.
                if let r = result, r.dimension == 1 { replaceResult(Quantity(value: r.value / unit.inches, dimension: 0)) }
                return
            }
            units.remove(unit)
        } else {
            units.insert(unit)
        }
        lengthUnit = Self.display(for: units) ?? DisplayUnit.length(for: unit)
        if unit.isMetric != areaUnit.isMetric { areaUnit = unit.isMetric ? .sqMeters : .sqFeet }
        if unit.isMetric != volumeUnit.isMetric { volumeUnit = unit.isMetric ? .cuMeters : .cuYards }
    }

    /// How a value would show in the other system (the grey line under the answer).
    func otherSystemUnit(for dimension: Int) -> DisplayUnit? {
        switch dimension {
        case 1: return lengthUnit.isMetric ? imperialLength : metricLength
        case 2: return areaUnit.isMetric ? .sqFeet : .sqMeters
        case 3: return volumeUnit.isMetric ? .cuYards : .cuMeters
        default: return nil
        }
    }

    /// Working in a unit system: lengths in that unit, areas and volumes in the matching system.
    private mutating func adopt(_ unit: LengthUnit) {
        lengthUnit = DisplayUnit.length(for: unit)
        if unit.isMetric != areaUnit.isMetric { areaUnit = unit.isMetric ? .sqMeters : .sqFeet }
        if unit.isMetric != volumeUnit.isMetric { volumeUnit = unit.isMetric ? .cuMeters : .cuYards }
    }

    /// The live answer while typing (once there's more than a single measurement).
    var preview: Quantity? {
        guard !showingResult else { return nil }
        let isCalculation = tokens.contains { token in
            switch token {
            case .number, .unit, .answer: return false
            default: return true
            }
        }
        guard isCalculation else { return nil }
        return try? Evaluator.evaluate(tokens)
    }

    /// True when the last thing typed is a complete value (so ")", "²", "%" or "^" can follow).
    private var endsWithOperand: Bool {
        switch tokens.last {
        case .number(let s)?: return s.last?.isNumber == true || s.hasSuffix(".")
        case .unit?, .close?, .pi?, .answer?, .square?, .percent?: return true
        default: return false
        }
    }

    private var openBrackets: Int {
        tokens.reduce(0) { count, token in
            if case .open = token { return count + 1 }
            if case .close = token { return count - 1 }
            return count
        }
    }

    private var hasAnswerToken: Bool {
        tokens.contains { if case .answer = $0 { return true }; return false }
    }

    private var hasUnitToken: Bool {
        tokens.contains { if case .unit = $0 { return true }; return false }
    }

    // MARK: Keys

    mutating func press(_ key: Key) {
        errorMessage = nil
        if let i = editIndex, pressWhileFixing(key, at: i) { return }
        if showingResult {
            switch key {
            case .digit, .dot, .slash, .fraction, .open, .sqrt, .pi:
                startFresh()
            case .square, .power, .percent:
                continueFromResult()
            default:
                break
            }
        }

        switch key {
        case .digit(let d): typeDigit(d)
        case .dot: typeDot()
        case .slash: typeSlash()
        case .space: typeSpace()
        case .fraction(let n, let d): typeFraction(n, d)
        case .unit(let u): typeUnit(u)
        case .op(let op): typeOp(op)
        case .equals: equals()
        case .clear: clearAll()
        case .backspace: backspace()
        case .open: tokens.append(.open)
        case .close: if openBrackets > 0 && endsWithOperand { tokens.append(.close) }
        case .sqrt: tokens.append(.sqrt)
        case .pi: tokens.append(.pi)
        case .square: if endsWithOperand { tokens.append(.square) }
        case .percent:
            if endsWithOperand, tokens.last != .percent { tokens.append(.percent) }
        case .power: if endsWithOperand { tokens.append(.power) }
        case .convert: toggleSystem()
        case .ans: insertLastAnswer()
        }
    }

    /// Change the answer on screen (and the history entry it came from), e.g. when a unit is put on or taken off.
    private mutating func replaceResult(_ q: Quantity) {
        result = q
        guard var item = currentItem else { return }
        item.result = q
        currentItem = item
        if let i = history.firstIndex(where: { $0.id == item.id }) { history[i].result = q }
    }

    /// Keep calculating with the answer on screen.
    private mutating func continueFromResult() {
        guard let result else { return }
        tokens = [.answer(result)]
        chain = Array((currentItem?.allSteps ?? []).suffix(Self.stepLimit))
        showingResult = false
        self.result = nil
        currentItem = nil
    }

    private mutating func startFresh() {
        tokens = []
        chain = []
        result = nil
        currentItem = nil
        showingResult = false
        editIndex = nil
        editingItemID = nil
    }

    // MARK: Fixing a calculation

    /// Back from the answer to the calculation that gave it, to fix it ("=" then updates that saved entry).
    mutating func reopen() {
        guard showingResult else { return }
        let fixable = tokens.contains { if case .number = $0 { return true }; return false }
        guard fixable else { return }
        if let item = currentItem, item.tokens == tokens { editingItemID = item.id }
        showingResult = false
        result = nil
        currentItem = nil
    }

    /// Taps a number (or its unit) or a + − × ÷ in the calculation: the keypad now changes that one.
    /// Tapping it again lets go.
    mutating func selectToken(_ index: Int) {
        errorMessage = nil
        if showingResult { reopen() }
        guard tokens.indices.contains(index) else { return }
        var j = index
        if case .unit = tokens[j], j > 0, case .number = tokens[j - 1] { j -= 1 }
        switch tokens[j] {
        case .number, .op:
            editIndex = editIndex == j ? nil : j
            editFresh = true
        default:
            editIndex = nil
        }
    }

    /// The tapped number's text and whether the next key starts it over.
    private mutating func fixedNumber(_ s: String) -> String {
        if editFresh { editFresh = false; return "" }
        return s
    }

    /// Keys while a tapped number or sign is selected. Returns false to let the key work as usual.
    private mutating func pressWhileFixing(_ key: Key, at i: Int) -> Bool {
        guard tokens.indices.contains(i), !showingResult else { editIndex = nil; return false }
        switch (tokens[i], key) {
        case (.number(let old), .digit(let d)):
            tokens[i] = .number(fixedNumber(old) + String(d))
        case (.number(let old), .dot):
            let s = fixedNumber(old)
            if !s.contains("."), !s.contains("/") { tokens[i] = .number(s.isEmpty ? "0." : s + ".") }
        case (.number(let s), .slash):
            if !editFresh, !s.contains("/"), !s.contains("."), s.last?.isNumber == true { tokens[i] = .number(s + "/") }
        case (.number(let s), .space):
            if !editFresh, !s.isEmpty, s.allSatisfy(\.isNumber) { tokens[i] = .number(s + " ") }
        case (.number(let old), .fraction(let n, let d)):
            let s = fixedNumber(old)
            let f = "\(n)/\(d)"
            if s.isEmpty {
                tokens[i] = .number(f)
            } else if s.contains("/") {
                let parts = s.split(separator: " ")
                tokens[i] = .number(parts.count == 2 ? String(parts[0]) + " " + f : f)
            } else if !s.contains(".") {
                tokens[i] = .number(s + " " + f)
            }
        case (.number(let s), .unit(let u)):
            guard s.last?.isNumber == true else { return true }
            editFresh = false
            if i + 1 < tokens.count, case .unit(let old) = tokens[i + 1] {
                if old == u { tokens.remove(at: i + 1) } else { tokens[i + 1] = .unit(u) }
            } else {
                tokens.insert(.unit(u), at: i + 1)
            }
        case (.number(var s), .backspace):
            editFresh = false
            if !s.isEmpty { s.removeLast() }
            while s.hasSuffix(" ") { s.removeLast() }
            if s.isEmpty { removeTerm(at: i) } else { tokens[i] = .number(s) }
        case (.op, .op(let op)):
            tokens[i] = .op(op)
            editIndex = nil
        case (_, .equals):
            editIndex = nil
            return false
        case (_, .clear):
            return false
        case (_, .convert):
            return false
        default:
            // Anything else just lets go of the selection.
            editIndex = nil
        }
        return true
    }

    /// Deletes a whole number (with its unit and the sign joining it) from the calculation.
    private mutating func removeTerm(at i: Int) {
        var end = i + 1
        if end < tokens.count, case .unit = tokens[end] { end += 1 }
        var start = i
        if start > 0, case .op = tokens[start - 1] {
            start -= 1
        } else if end < tokens.count, case .op = tokens[end] {
            end += 1
        }
        tokens.removeSubrange(start..<end)
        editIndex = nil
    }

    private mutating func clearAll() {
        startFresh()
        errorMessage = nil
    }

    private var lastNumber: String? {
        if case .number(let s)? = tokens.last { return s }
        return nil
    }

    private mutating func setLastNumber(_ s: String) {
        if lastNumber != nil { tokens[tokens.count - 1] = .number(s) } else { tokens.append(.number(s)) }
    }

    private mutating func replaceTrailingAnswer() {
        if case .answer? = tokens.last {
            tokens.removeLast()
            if !hasAnswerToken { chain = [] }
        }
    }

    private mutating func typeDigit(_ d: Int) {
        replaceTrailingAnswer()
        setLastNumber((lastNumber ?? "") + String(d))
    }

    private mutating func typeDot() {
        replaceTrailingAnswer()
        if let s = lastNumber {
            guard !s.contains("."), !s.contains("/") else { return }
            setLastNumber(s + ".")
        } else {
            setLastNumber("0.")
        }
    }

    private mutating func typeSlash() {
        guard let s = lastNumber, !s.contains("/"), !s.contains("."), s.last?.isNumber == true else { return }
        setLastNumber(s + "/")
    }

    /// A whole number gets a space, so the next digits are its fraction's top: "1" → "1 " → "1 5/16".
    private mutating func typeSpace() {
        guard let s = lastNumber, !s.isEmpty, s.allSatisfy(\.isNumber) else { return }
        setLastNumber(s + " ")
    }

    private mutating func typeFraction(_ n: Int, _ d: Int) {
        replaceTrailingAnswer()
        let fraction = "\(n)/\(d)"
        guard let s = lastNumber else {
            tokens.append(.number(fraction))
            return
        }
        guard !s.contains(".") else { return }
        if s.contains("/") {
            // Tapping a fraction again swaps it: "7 3/8" → "7 5/16".
            let parts = s.split(separator: " ")
            let whole = parts.count == 2 ? String(parts[0]) : ""
            setLastNumber(whole.isEmpty ? fraction : whole + " " + fraction)
        } else {
            setLastNumber(s + " " + fraction)
        }
    }

    private mutating func typeUnit(_ u: LengthUnit) {
        if showingResult {
            // After "=", a unit key converts the answer.
            switch result?.dimension {
            case 0?:
                // A plain answer (5 + 4 + 6 + 8 = 23) takes the unit: 23 in.
                guard let plain = result else { break }
                replaceResult(Quantity(value: plain.value * u.inches, dimension: 1))
                adopt(u)
                lengthUnit = Self.display(for: [u]) ?? lengthUnit // shown in just that unit: 10 → ft → 10 ft
            case 1?: toggleAnswerUnit(u)
            case 2?: areaUnit = DisplayUnit.area(for: u)
            case 3?: volumeUnit = DisplayUnit.volume(for: u)
            default: break
            }
            return
        }
        switch tokens.last {
        case .number(let s)?:
            guard s.last?.isNumber == true else { return }
            if !hasUnitToken && !hasAnswerToken { adopt(u) }
            tokens.append(.unit(u))
        case .unit(let last)? where last == u:
            // Tapping the same unit again takes it off: 8 in → 8.
            tokens.removeLast()
        case .unit?:
            tokens[tokens.count - 1] = .unit(u)
            if tokens.filter({ if case .unit = $0 { return true }; return false }).count == 1 && !hasAnswerToken { adopt(u) }
        case .answer(let q)?:
            if q.dimension == 1 && selectedUnits == [u] {
                // ...and tapping it again takes it off.
                tokens[tokens.count - 1] = .answer(Quantity(value: q.value / u.inches, dimension: 0))
            } else if q.dimension == 0 {
                // A plain answer you're building on takes the unit too.
                tokens[tokens.count - 1] = .answer(Quantity(value: q.value * u.inches, dimension: 1))
                adopt(u)
            } else if q.dimension == 1 {
                adopt(u)
            }
        default:
            break
        }
    }

    private mutating func typeOp(_ op: Op) {
        if showingResult, result != nil {
            continueFromResult()
            tokens.append(.op(op))
            return
        }
        switch tokens.last {
        case nil:
            if op == .subtract { tokens.append(.op(op)) }
        case .op(let previous)?:
            let beforePrevious: Token? = tokens.count >= 2 ? tokens[tokens.count - 2] : nil
            let previousIsUnary: Bool = {
                guard previous == .subtract else { return false }
                switch beforePrevious {
                case nil, .op?, .open?, .sqrt?, .power?: return true
                default: return false
                }
            }()
            if previousIsUnary { return }
            if op == .subtract && (previous == .multiply || previous == .divide) {
                tokens.append(.op(op)) // negative number: 3 × −2
            } else {
                tokens[tokens.count - 1] = .op(op)
            }
        case .number(let s)?:
            guard s.last?.isNumber == true || s.hasSuffix(".") else { return }
            tokens.append(.op(op))
        case .open?, .sqrt?, .power?:
            // A value is expected next: only a minus sign (negative number) fits.
            if op == .subtract { tokens.append(.op(op)) }
        default:
            tokens.append(.op(op))
        }
    }

    private mutating func equals() {
        guard !showingResult, !tokens.isEmpty else { return }
        if tokens.count == 1, case .answer(let q) = tokens[0] {
            // Just showing an answer you picked: no new history entry.
            if let last = chain.last {
                currentItem = HistoryItem(tokens: last.tokens, result: last.result, steps: Array(chain.dropLast()))
            } else {
                currentItem = HistoryItem(tokens: tokens, result: q)
            }
            result = q
            showingResult = true
            return
        }
        do {
            let q = try Evaluator.evaluate(tokens)
            var item = HistoryItem(tokens: tokens, result: q, steps: hasAnswerToken ? chain : [])
            if let id = editingItemID, let k = history.firstIndex(where: { $0.id == id }) {
                // A corrected calculation replaces the saved one.
                history[k].tokens = tokens
                history[k].result = q
                item = history[k]
            } else {
                history.insert(item, at: 0)
                if history.count > Self.historyLimit { history.removeLast(history.count - Self.historyLimit) }
            }
            editingItemID = nil
            editIndex = nil
            result = q
            currentItem = item
            showingResult = true
        } catch let error as CalcError {
            errorMessage = error.message
        } catch {
            errorMessage = CalcError.badNumber.message
        }
    }

    private mutating func backspace() {
        if showingResult {
            // Go back to editing the calculation (= then corrects the saved one).
            if let item = currentItem, item.tokens == tokens { editingItemID = item.id }
            showingResult = false
            result = nil
            currentItem = nil
            return
        }
        guard let last = tokens.last else { return }
        if case .number(var s) = last {
            s.removeLast()
            while s.hasSuffix(" ") { s.removeLast() }
            if s.isEmpty { tokens.removeLast() } else { tokens[tokens.count - 1] = .number(s) }
        } else {
            tokens.removeLast()
            if case .answer = last, !hasAnswerToken { chain = [] }
        }
    }

    // MARK: History

    /// ans: puts just the last answer in, to keep building on it. After + − × ÷ it goes into the calculation
    /// (23 + ans → 23 + 23); otherwise it starts a new one from the answer.
    private mutating func insertLastAnswer() {
        guard let item = history.first else { return }
        useAnswer(from: item)
    }

    /// True when the next thing has to be a value (after + − × ÷, "(", √ or ^).
    private var expectsValue: Bool {
        switch tokens.last {
        case .op?, .open?, .sqrt?, .power?: return true
        default: return false
        }
    }

    /// Start a new calculation from a saved answer (or add it into the one you're typing).
    mutating func useAnswer(from item: HistoryItem) {
        errorMessage = nil
        if !showingResult, expectsValue {
            tokens.append(.answer(item.result))
            chain = Array((chain + item.allSteps).suffix(Self.stepLimit))
        } else {
            startFresh()
            tokens = [.answer(item.result)]
            chain = Array(item.allSteps.suffix(Self.stepLimit))
        }
    }

    /// Put a saved calculation back on screen to change it.
    mutating func edit(_ item: HistoryItem) {
        startFresh()
        errorMessage = nil
        tokens = item.tokens
        chain = item.steps
        editingItemID = item.id
    }

    /// Starts from a measurement brought from a tool.
    mutating func load(_ q: Quantity) {
        startFresh()
        errorMessage = nil
        tokens = [.answer(q)]
    }

    mutating func delete(_ item: HistoryItem) {
        history.removeAll { $0.id == item.id }
    }
}

// MARK: - Pasting a measurement

enum PastedMeasure {
    /// Turns copied text into keypad presses: "7' 3 1/2\"", "12 ft - 3 1/2 in", "2435.2 mm", "16".
    /// Returns nil for text that isn't a measurement.
    static func keys(_ text: String) -> [Key]? {
        var t = text.lowercased()
            .replacingOccurrences(of: "\u{2212}", with: "-").replacingOccurrences(of: "\u{2032}", with: "'")
            .replacingOccurrences(of: "\u{2033}", with: "\"").replacingOccurrences(of: "\u{201D}", with: "\"")
            .replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "≈", with: "")
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count < 120 else { return nil }
        var keys: [Key] = []
        var i = t.startIndex
        func peekWord() -> String {
            var j = i
            var w = ""
            while j < t.endIndex, t[j].isLetter { w.append(t[j]); j = t.index(after: j) }
            return w
        }
        while i < t.endIndex {
            let c = t[i]
            if c == " " { i = t.index(after: i); continue }
            if c.isNumber || c == "." {
                // A number, maybe "3 1/2" or "1/2" or "2.5".
                var num = ""
                while i < t.endIndex, t[i].isNumber || t[i] == "." { num.append(t[i]); i = t.index(after: i) }
                if i < t.endIndex, t[i] == "/" {
                    i = t.index(after: i)
                    var den = ""
                    while i < t.endIndex, t[i].isNumber { den.append(t[i]); i = t.index(after: i) }
                    guard let n = Int(num), let d = Int(den), d > 0 else { return nil }
                    keys.append(.fraction(n, d))
                    continue
                }
                for ch in num { keys.append(ch == "." ? .dot : .digit(Int(String(ch))!)) }
                // "3 1/2": a fraction right after a whole number joins it.
                var j = i
                while j < t.endIndex, t[j] == " " { j = t.index(after: j) }
                if j < t.endIndex, t[j].isNumber {
                    var k = j
                    var top = ""
                    while k < t.endIndex, t[k].isNumber { top.append(t[k]); k = t.index(after: k) }
                    if k < t.endIndex, t[k] == "/" {
                        k = t.index(after: k)
                        var den = ""
                        while k < t.endIndex, t[k].isNumber { den.append(t[k]); k = t.index(after: k) }
                        if let n = Int(top), let d = Int(den), d > 0 { keys.append(.fraction(n, d)); i = k }
                    }
                }
                continue
            }
            switch c {
            case "'": keys.append(.unit(.foot)); i = t.index(after: i); continue
            case "\"": keys.append(.unit(.inch)); i = t.index(after: i); continue
            case "+": keys.append(.op(.add)); i = t.index(after: i); continue
            case "-": keys.append(.op(.subtract)); i = t.index(after: i); continue
            case "×", "*": keys.append(.op(.multiply)); i = t.index(after: i); continue
            case "÷": keys.append(.op(.divide)); i = t.index(after: i); continue
            default: break
            }
            if c.isLetter {
                let w = peekWord()
                let units: [String: LengthUnit] = ["ft": .foot, "feet": .foot, "foot": .foot, "pi": .foot, "pieds": .foot, "pied": .foot,
                                                   "in": .inch, "inch": .inch, "inches": .inch, "po": .inch, "pouce": .inch, "pouces": .inch,
                                                   "mm": .millimeter, "cm": .centimeter, "m": .meter]
                guard let u = units[w] else { return nil }
                keys.append(.unit(u))
                i = t.index(i, offsetBy: w.count)
                continue
            }
            return nil
        }
        return keys.isEmpty ? nil : keys
    }

    /// The measurement in copied text, worked out (nil if it isn't one).
    static func value(_ text: String) -> Quantity? {
        guard let keys = keys(text) else { return nil }
        var state = CalculatorState()
        for k in keys { state.press(k) }
        guard state.errorMessage == nil, !state.tokens.isEmpty else { return nil }
        return try? Evaluator.evaluate(state.tokens)
    }
}

// MARK: - Saved tool calculations

/// A tool's measurements and settings, saved by name to reopen later.
struct SavedToolCalc: Codable, Identifiable, Equatable {
    enum Setting: Codable, Equatable { case bool(Bool), int(Int), double(Double), string(String) }
    var id = UUID()
    var name: String
    /// The tool's key prefixes ("cc.", "wall."…).
    var prefixes: [String]
    var created = Date()
    var modified = Date()
    var values: [String: Quantity]
    var typedFeet: [String: Bool] = [:]
    var settings: [String: Setting] = [:]
    /// A one-line summary of the inputs, for the list.
    var summary: String = ""
}
