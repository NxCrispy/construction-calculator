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
            let item = HistoryItem(tokens: tokens, result: q, steps: hasAnswerToken ? chain : [])
            history.insert(item, at: 0)
            if history.count > Self.historyLimit { history.removeLast(history.count - Self.historyLimit) }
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
            // Go back to editing the calculation.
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
    }

    mutating func delete(_ item: HistoryItem) {
        history.removeAll { $0.id == item.id }
    }
}
