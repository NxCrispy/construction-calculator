import Foundation

// MARK: - Units

/// Length units you can type. Everything is stored internally in inches.
enum LengthUnit: String, CaseIterable, Codable, Identifiable {
    case foot = "ft"
    case inch = "in"
    case millimeter = "mm"
    case centimeter = "cm"
    case meter = "m"

    var id: String { rawValue }

    /// How many inches one of this unit is.
    var inches: Double {
        switch self {
        case .foot: return 12
        case .inch: return 1
        case .millimeter: return 1 / 25.4
        case .centimeter: return 10 / 25.4
        case .meter: return 1000 / 25.4
        }
    }

    var isMetric: Bool { self == .millimeter || self == .centimeter || self == .meter }

    /// What a bare number right after this unit means: 5 ft 6 → 6 in, 2 m 50 → 50 cm.
    var smallerUnit: LengthUnit {
        switch self {
        case .foot, .inch: return .inch
        case .meter: return .centimeter
        case .centimeter, .millimeter: return .millimeter
        }
    }
}

enum Op: String, Codable {
    case add = "+"
    case subtract = "−"
    case multiply = "×"
    case divide = "÷"
}

/// A value with a dimension: 0 = plain number, 1 = length, 2 = area, 3 = volume.
/// `value` is in inches, square inches or cubic inches.
struct Quantity: Equatable, Codable {
    var value: Double
    var dimension: Int
}

/// What the keypad builds. Using tokens (not free text) keeps entry unambiguous.
enum Token: Equatable, Codable {
    case number(String)      // "7", "2.5", "3/8", "7 3/8"
    case unit(LengthUnit)
    case op(Op)
    case answer(Quantity)    // a previous result you're working from
    case open                // (
    case close               // )
    case sqrt                // √ (applies to what follows)
    case square              // ² (applies to what's before)
    case power               // ^ (x to the power of n)
    case pi                  // π
    case percent             // %
}

enum CalcError: Error, Equatable {
    case incomplete
    case badNumber
    case divideByZero
    case mismatchedUnits
    case unsupportedUnits
    case syntax
    case negativeRoot

    var message: String {
        switch self {
        case .incomplete: return "Finish the calculation"
        case .badNumber: return "Check that number"
        case .divideByZero: return "Can't divide by zero"
        case .mismatchedUnits: return "Can't add a length to an area or volume"
        case .unsupportedUnits: return "That unit combination isn't supported"
        case .syntax: return "Check the brackets"
        case .negativeRoot: return "Can't take √ of a negative"
        }
    }
}

// MARK: - Evaluation

enum Evaluator {

    /// Parses "7", "2.5", ".5", "3/8" or "7 3/8".
    static func parseNumber(_ text: String) throws -> Double {
        let parts = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        switch parts.count {
        case 1:
            return try parseSimple(parts[0])
        case 2:
            guard isDigits(parts[0]), parts[1].contains("/") else { throw CalcError.badNumber }
            return try parseSimple(parts[0]) + parseSimple(parts[1])
        default:
            throw CalcError.badNumber
        }
    }

    private static func isDigits(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func parseSimple(_ s: String) throws -> Double {
        if s.contains("/") {
            let pieces = s.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard pieces.count == 2, isDigits(pieces[0]), isDigits(pieces[1]),
                  let n = Double(pieces[0]), let d = Double(pieces[1]) else { throw CalcError.badNumber }
            guard d != 0 else { throw CalcError.divideByZero }
            return n / d
        }
        var t = s
        if t.hasSuffix(".") { t.removeLast() }
        guard !t.isEmpty, t.filter({ $0 == "." }).count <= 1,
              t.allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == "." }) else { throw CalcError.badNumber }
        if t.hasPrefix(".") { t = "0" + t }
        guard let v = Double(t) else { throw CalcError.badNumber }
        return v
    }

    /// Works out the whole calculation. A missing ")" at the end is closed automatically.
    static func evaluate(_ tokens: [Token]) throws -> Quantity {
        let firstUnit: LengthUnit? = tokens.lazy.compactMap { token -> LengthUnit? in
            if case .unit(let u) = token { return u }
            return nil
        }.first
        var parser = Parser(tokens: tokens, firstUnit: firstUnit)
        let value = try parser.parseExpression()
        guard parser.index == tokens.count else { throw CalcError.syntax }
        guard value.plain.value.isFinite else { throw CalcError.badNumber }
        return value.plain
    }

    fileprivate struct Value {
        var quantity: Quantity
        /// The unit in use just before this value; a bare number added to a length takes this unit.
        var context: LengthUnit?
        /// Typed with %: means quantity/100, or a share of the value it's added to.
        var percent = false

        var plain: Quantity {
            percent ? Quantity(value: quantity.value / 100, dimension: quantity.dimension) : quantity
        }
    }

    /// expression := term (("+" | "−") term)*
    /// term       := unary (("×" | "÷") unary | unary)*      (2(3 + 4) and 2π multiply)
    /// unary      := "−" unary | power
    /// power      := postfix ("^" unary)?
    /// postfix    := primary ("²" | "%")*
    /// primary    := measurement | answer | π | "(" expression ")" | "√" power
    fileprivate struct Parser {
        let tokens: [Token]
        let firstUnit: LengthUnit?
        var index = 0
        var lastUnit: LengthUnit?

        init(tokens: [Token], firstUnit: LengthUnit?) {
            self.tokens = tokens
            self.firstUnit = firstUnit
        }

        var peek: Token? { index < tokens.count ? tokens[index] : nil }

        mutating func parseExpression() throws -> Value {
            var lhs = try parseTerm()
            while case .op(let op)? = peek, op == .add || op == .subtract {
                index += 1
                let rhs = try parseTerm()
                lhs = try addOrSubtract(lhs, rhs, subtract: op == .subtract)
            }
            return lhs
        }

        mutating func parseTerm() throws -> Value {
            var lhs = try parseUnary()
            while true {
                if case .op(let op)? = peek, op == .multiply || op == .divide {
                    index += 1
                    let rhs = try parseUnary()
                    lhs = Value(quantity: try Evaluator.combine(lhs.plain, rhs.plain, op), context: lhs.context)
                } else if startsOperand(peek) {
                    let rhs = try parseUnary()
                    lhs = Value(quantity: try Evaluator.combine(lhs.plain, rhs.plain, .multiply), context: lhs.context)
                } else {
                    return lhs
                }
            }
        }

        private func startsOperand(_ token: Token?) -> Bool {
            switch token {
            case .number?, .open?, .sqrt?, .pi?, .answer?: return true
            default: return false
            }
        }

        mutating func parseUnary() throws -> Value {
            if case .op(let op)? = peek, op == .subtract || op == .add {
                index += 1
                var value = try parseUnary()
                if op == .subtract { value.quantity.value = -value.quantity.value }
                return value
            }
            return try parsePower()
        }

        mutating func parsePower() throws -> Value {
            let base = try parsePostfix()
            guard case .power? = peek else { return base }
            index += 1
            let exponent = try parseUnary()
            return Value(quantity: try Evaluator.raise(base.plain, exponent.plain), context: base.context)
        }

        mutating func parsePostfix() throws -> Value {
            var value = try parsePrimary()
            while let token = peek {
                if case .square = token {
                    index += 1
                    value = Value(quantity: try Evaluator.raise(value.plain, Quantity(value: 2, dimension: 0)), context: value.context)
                } else if case .percent = token {
                    index += 1
                    guard !value.percent else { throw CalcError.syntax }
                    value.percent = true
                } else {
                    break
                }
            }
            return value
        }

        mutating func parsePrimary() throws -> Value {
            guard let token = peek else { throw CalcError.incomplete }
            let context = lastUnit
            switch token {
            case .open:
                index += 1
                let inner = try parseExpression()
                if case .close? = peek {
                    index += 1
                } else if peek != nil {
                    throw CalcError.syntax
                }
                return Value(quantity: inner.plain, context: context)
            case .sqrt:
                index += 1
                let inner = try parsePower()
                return Value(quantity: try Evaluator.root(inner.plain), context: context)
            case .pi:
                index += 1
                return Value(quantity: Quantity(value: .pi, dimension: 0), context: context)
            case .answer(let q):
                index += 1
                return Value(quantity: q, context: context)
            case .number, .unit:
                return try parseMeasurement()
            case .close, .square, .power, .percent:
                throw CalcError.syntax
            case .op:
                throw CalcError.incomplete
            }
        }

        /// "5 ft 7 3/8 in", "25 cm", "2 m 50" or a plain number.
        mutating func parseMeasurement() throws -> Value {
            let context = lastUnit
            var total = 0.0
            var pending: Double?
            var previousUnit: LengthUnit?
            loop: while let token = peek {
                switch token {
                case .number(let text):
                    guard pending == nil else { throw CalcError.badNumber }
                    pending = try Evaluator.parseNumber(text)
                    index += 1
                case .unit(let unit):
                    guard let p = pending else { throw CalcError.badNumber }
                    total += p * unit.inches
                    pending = nil
                    previousUnit = unit
                    lastUnit = unit
                    index += 1
                default:
                    break loop
                }
            }
            if let p = pending {
                guard let prev = previousUnit else {
                    return Value(quantity: Quantity(value: p, dimension: 0), context: context)
                }
                let unit = prev.smallerUnit
                total += p * unit.inches
                lastUnit = unit
            }
            return Value(quantity: Quantity(value: total, dimension: 1), context: context)
        }

        private func addOrSubtract(_ lhs: Value, _ rhs: Value, subtract: Bool) throws -> Value {
            var a = lhs.plain
            var b = rhs.plain
            if rhs.percent {
                // 100 ft + 10% = 110 ft
                guard rhs.quantity.dimension == 0 else { throw CalcError.unsupportedUnits }
                b = Quantity(value: a.value * rhs.quantity.value / 100, dimension: a.dimension)
            }
            if a.dimension == 0 && b.dimension == 1 { a = try promote(a, lhs.context ?? firstUnit) }
            if b.dimension == 0 && a.dimension == 1 { b = try promote(b, rhs.context ?? firstUnit) }
            guard a.dimension == b.dimension else { throw CalcError.mismatchedUnits }
            let value = subtract ? a.value - b.value : a.value + b.value
            return Value(quantity: Quantity(value: value, dimension: a.dimension), context: lhs.context)
        }

        private func promote(_ q: Quantity, _ unit: LengthUnit?) throws -> Quantity {
            guard let unit else { throw CalcError.mismatchedUnits }
            return Quantity(value: q.value * unit.inches, dimension: 1)
        }
    }

    static func combine(_ a: Quantity, _ b: Quantity, _ op: Op) throws -> Quantity {
        if op == .multiply {
            let dimension = a.dimension + b.dimension
            guard dimension <= 3 else { throw CalcError.unsupportedUnits }
            return Quantity(value: a.value * b.value, dimension: dimension)
        }
        guard b.value != 0 else { throw CalcError.divideByZero }
        let dimension = a.dimension - b.dimension
        guard dimension >= 0 else { throw CalcError.unsupportedUnits }
        return Quantity(value: a.value / b.value, dimension: dimension)
    }

    /// x², xⁿ. Lengths only take whole powers up to volume: (3 ft)³ = 27 ft³.
    static func raise(_ base: Quantity, _ exponent: Quantity) throws -> Quantity {
        guard exponent.dimension == 0 else { throw CalcError.unsupportedUnits }
        let n = exponent.value
        if base.dimension == 0 {
            let value = Foundation.pow(base.value, n)
            guard value.isFinite else { throw CalcError.badNumber }
            return Quantity(value: value, dimension: 0)
        }
        guard n >= 0, n == n.rounded(), n <= 3 else { throw CalcError.unsupportedUnits }
        let dimension = base.dimension * Int(n)
        guard dimension <= 3 else { throw CalcError.unsupportedUnits }
        return Quantity(value: Foundation.pow(base.value, n), dimension: dimension)
    }

    /// √ of a number, or of an area to get a length: √(120 ft²) = 10.95 ft.
    static func root(_ q: Quantity) throws -> Quantity {
        guard q.dimension % 2 == 0 else { throw CalcError.unsupportedUnits }
        guard q.value >= 0 else { throw CalcError.negativeRoot }
        return Quantity(value: q.value.squareRoot(), dimension: q.dimension / 2)
    }
}

// MARK: - Display

/// Every way a result can be shown.
enum DisplayUnit: String, CaseIterable, Codable, Identifiable {
    case number, fraction
    case feetInches, inches, feetDecimal, millimeters, centimeters, meters
    case centimetersMillimeters // 171 cm 1.3 mm
    case sqFeet, sqInches, sqMeters, sqCentimeters
    case cuYards, cuFeet, cuMeters, liters

    var id: String { rawValue }

    var dimension: Int {
        switch self {
        case .number, .fraction: return 0
        case .feetInches, .inches, .feetDecimal, .millimeters, .centimeters, .meters, .centimetersMillimeters: return 1
        case .sqFeet, .sqInches, .sqMeters, .sqCentimeters: return 2
        case .cuYards, .cuFeet, .cuMeters, .liters: return 3
        }
    }

    var isMetric: Bool {
        switch self {
        case .millimeters, .centimeters, .meters, .centimetersMillimeters, .sqMeters, .sqCentimeters, .cuMeters, .liters: return true
        default: return false
        }
    }

    static func options(for dimension: Int) -> [DisplayUnit] {
        allCases.filter { $0.dimension == dimension }
    }

    /// The length display you get after typing or pressing a unit key.
    static func length(for unit: LengthUnit) -> DisplayUnit {
        switch unit {
        case .foot: return .feetInches
        case .inch: return .inches
        case .millimeter: return .millimeters
        case .centimeter: return .centimeters
        case .meter: return .meters
        }
    }

    static func area(for unit: LengthUnit) -> DisplayUnit {
        switch unit {
        case .foot: return .sqFeet
        case .inch: return .sqInches
        case .meter: return .sqMeters
        case .centimeter, .millimeter: return .sqCentimeters
        }
    }

    static func volume(for unit: LengthUnit) -> DisplayUnit {
        switch unit {
        case .foot, .inch: return .cuFeet
        case .meter: return .cuMeters
        case .centimeter, .millimeter: return .liters
        }
    }
}

struct Formatted: Equatable {
    let text: String
    /// False when the shown value is rounded (e.g. to the nearest 1/16").
    let exact: Bool
}

enum MeasureFormat {

    /// `marks`: write feet and inches as ' and " (5' 7 3/8") instead of words (5 ft 7 3/8 in).
    static func format(_ q: Quantity, as unit: DisplayUnit, precision: Int, marks: Bool = false) -> Formatted {
        let v = q.value
        let in2 = 0.0254 * 0.0254
        let in3 = in2 * 0.0254
        switch unit {
        case .number: return decimal(v, places: 6, suffix: "")
        case .fraction: return fraction(v, denominator: precision, style: .plain)
        case .feetInches: return fraction(v, denominator: precision, style: .feetInches, marks: marks)
        case .inches: return fraction(v, denominator: precision, style: .inches, marks: marks)
        case .feetDecimal: return decimal(v / 12, places: 3, suffix: marks ? "'" : " ft")
        case .millimeters: return decimal(v * 25.4, places: 1, suffix: " mm")
        case .centimeters: return decimal(v * 2.54, places: 2, suffix: " cm")
        case .meters: return decimal(v * 0.0254, places: 3, suffix: " m")
        case .centimetersMillimeters: return centimetersAndMillimeters(v)
        case .sqFeet: return decimal(v / 144, places: 2, suffix: " ft²")
        case .sqInches: return decimal(v, places: 1, suffix: " in²")
        case .sqMeters: return decimal(v * in2, places: 3, suffix: " m²")
        case .sqCentimeters: return decimal(v * 6.4516, places: 1, suffix: " cm²")
        case .cuYards: return decimal(v / 46656, places: 2, suffix: " yd³")
        case .cuFeet: return decimal(v / 1728, places: 2, suffix: " ft³")
        case .cuMeters: return decimal(v * in3, places: 3, suffix: " m³")
        case .liters: return decimal(v * in3 * 1000, places: 1, suffix: " L")
        }
    }

    /// Whole centimeters plus the rest in mm, to 0.1 mm: "171 cm 1.3 mm".
    static func centimetersAndMillimeters(_ inches: Double) -> Formatted {
        let totalMM = abs(inches) * 25.4
        let tenths = (totalMM * 10).rounded()
        let exact = abs(tenths / 10 - totalMM) <= 1e-9 * max(1, totalMM)
        let t = Int(tenths)
        let cm = t / 100
        let mmTenths = t % 100
        var parts: [String] = []
        if cm > 0 { parts.append("\(cm) cm") }
        if mmTenths > 0 || cm == 0 { parts.append(decimal(Double(mmTenths) / 10, places: 1, suffix: " mm").text) }
        let sign = (inches < 0 && t > 0) ? "-" : ""
        return Formatted(text: sign + parts.joined(separator: " "), exact: exact)
    }

    static func decimal(_ x: Double, places: Int, suffix: String) -> Formatted {
        var s = String(format: "%.\(places)f", x)
        let exact = abs((Double(s) ?? x) - x) <= 1e-9 * max(1, abs(x))
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        if s == "-0" { s = "0" }
        return Formatted(text: s + suffix, exact: exact)
    }

    enum FractionStyle { case plain, inches, feetInches }

    static func fraction(_ x: Double, denominator: Int, style: FractionStyle, marks: Bool = false) -> Formatted {
        let d = max(1, denominator)
        let magnitude = abs(x)
        let units = (magnitude * Double(d)).rounded()
        let exact = abs(units / Double(d) - magnitude) <= 1e-9 * max(1, magnitude)
        let n = Int(units)
        let sign = (x < 0 && n > 0) ? "-" : ""

        func part(_ whole: Int, _ remainder: Int) -> String {
            guard remainder > 0 else { return "\(whole)" }
            let g = gcd(remainder, d)
            let fractionText = "\(remainder / g)/\(d / g)"
            return whole == 0 ? fractionText : "\(whole) \(fractionText)"
        }

        switch style {
        case .plain:
            return Formatted(text: sign + part(n / d, n % d), exact: exact)
        case .inches:
            return Formatted(text: sign + part(n / d, n % d) + (marks ? "\"" : " in"), exact: exact)
        case .feetInches:
            // "7 ft 11 7/8 in", "5 ft", "3/8 in"  —  or with marks: 7' 11 7/8", 5', 3/8"
            let perFoot = 12 * d
            let feet = n / perFoot
            let rest = n % perFoot
            let inchText = part(rest / d, rest % d) + (marks ? "\"" : " in")
            let feetText = marks ? "\(feet)'" : "\(feet) ft"
            let text: String
            if feet == 0 { text = inchText } else if rest == 0 { text = feetText } else { text = feetText + " " + inchText }
            return Formatted(text: sign + text, exact: exact)
        }
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int {
        var (x, y) = (a, b)
        while y != 0 { (x, y) = (y, x % y) }
        return max(x, 1)
    }

    /// The typed calculation as readable text, e.g. "5 ft 7 3/8 in + 25 cm" or "√(12 ft × 10 ft)".
    static func expression(_ tokens: [Token], marks: Bool = false, answerText: (Quantity) -> String) -> String {
        var out = ""
        var tight = true // the next piece attaches without a space
        var previous: Token?

        func add(_ piece: String) {
            if !tight && !out.isEmpty && !out.hasSuffix(" ") { out += " " }
            out += piece
        }

        for token in tokens {
            switch token {
            case .number(let s): add(s); tight = false
            case .answer(let q): add(answerText(q)); tight = false
            case .pi: add("π"); tight = false
            case .unit(let u):
                switch (marks, u) {
                case (true, .foot): out += "'"
                case (true, .inch): out += "\""
                default: out += " " + u.rawValue
                }
                tight = false
            case .open: add("("); tight = true
            case .sqrt: add("√"); tight = true
            case .close: out += ")"; tight = false
            case .square: out += "²"; tight = false
            case .percent: out += "%"; tight = false
            case .power: out += "^"; tight = true
            case .op(let op):
                let unary: Bool
                switch previous {
                case nil, .op?, .open?, .sqrt?, .power?: unary = op == .subtract
                default: unary = false
                }
                if unary {
                    add("−")
                } else {
                    out += " \(op.rawValue) "
                }
                tight = true
            }
            previous = token
        }
        return out.trimmingCharacters(in: .whitespaces)
    }
}
