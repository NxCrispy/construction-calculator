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
}

enum CalcError: Error, Equatable {
    case incomplete
    case badNumber
    case divideByZero
    case mismatchedUnits
    case unsupportedUnits

    var message: String {
        switch self {
        case .incomplete: return "Finish the calculation"
        case .badNumber: return "Check that number"
        case .divideByZero: return "Can't divide by zero"
        case .mismatchedUnits: return "Can't add a length to an area or volume"
        case .unsupportedUnits: return "That unit combination isn't supported"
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

    private struct Item {
        var quantity: Quantity
        /// The unit in use just before this operand; a bare number added to a length takes this unit.
        var context: LengthUnit?
    }

    static func evaluate(_ tokens: [Token]) throws -> Quantity {
        var items: [Item] = []
        var ops: [Op] = []
        var current: [Token] = []
        var negate = false
        var lastUnit: LengthUnit?
        let firstUnit: LengthUnit? = tokens.lazy.compactMap { token -> LengthUnit? in
            if case .unit(let u) = token { return u }
            return nil
        }.first

        func finishOperand() throws {
            guard !current.isEmpty else { throw CalcError.incomplete }
            var item = try resolve(current, lastUnit: &lastUnit)
            if negate { item.quantity.value = -item.quantity.value }
            items.append(item)
            current = []
            negate = false
        }

        for token in tokens {
            if case .op(let op) = token {
                if current.isEmpty {
                    // An operand was expected: only a minus sign (negative number) makes sense here.
                    guard op == .subtract else { throw CalcError.incomplete }
                    negate.toggle()
                    continue
                }
                try finishOperand()
                ops.append(op)
            } else {
                current.append(token)
            }
        }
        try finishOperand()

        // × and ÷ first, left to right.
        var terms: [Item] = [items[0]]
        var addOps: [Op] = []
        for (index, op) in ops.enumerated() {
            let rhs = items[index + 1]
            switch op {
            case .multiply, .divide:
                var lhs = terms.removeLast()
                lhs.quantity = try combine(lhs.quantity, rhs.quantity, op)
                terms.append(lhs)
            case .add, .subtract:
                terms.append(rhs)
                addOps.append(op)
            }
        }

        // Then + and −.
        var total = terms[0]
        for (index, op) in addOps.enumerated() {
            total.quantity = try addOrSubtract(total, terms[index + 1], subtract: op == .subtract, fallback: firstUnit)
        }
        return total.quantity
    }

    private static func resolve(_ tokens: [Token], lastUnit: inout LengthUnit?) throws -> Item {
        let context = lastUnit
        if tokens.count == 1, case .answer(let q) = tokens[0] {
            return Item(quantity: q, context: context)
        }
        var total = 0.0
        var pending: Double?
        var previousUnit: LengthUnit?
        for token in tokens {
            switch token {
            case .number(let text):
                guard pending == nil else { throw CalcError.badNumber }
                pending = try parseNumber(text)
            case .unit(let unit):
                guard let p = pending else { throw CalcError.badNumber }
                total += p * unit.inches
                pending = nil
                previousUnit = unit
                lastUnit = unit
            case .answer, .op:
                throw CalcError.badNumber
            }
        }
        if let p = pending {
            guard let prev = previousUnit else {
                return Item(quantity: Quantity(value: p, dimension: 0), context: context)
            }
            let unit = prev.smallerUnit
            total += p * unit.inches
            lastUnit = unit
        }
        return Item(quantity: Quantity(value: total, dimension: 1), context: context)
    }

    private static func combine(_ a: Quantity, _ b: Quantity, _ op: Op) throws -> Quantity {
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

    private static func addOrSubtract(_ lhs: Item, _ rhs: Item, subtract: Bool, fallback: LengthUnit?) throws -> Quantity {
        var a = lhs.quantity
        var b = rhs.quantity
        if a.dimension == 0 && b.dimension == 1 { a = try promote(a, lhs.context ?? fallback) }
        if b.dimension == 0 && a.dimension == 1 { b = try promote(b, rhs.context ?? fallback) }
        guard a.dimension == b.dimension else { throw CalcError.mismatchedUnits }
        return Quantity(value: subtract ? a.value - b.value : a.value + b.value, dimension: a.dimension)
    }

    private static func promote(_ q: Quantity, _ unit: LengthUnit?) throws -> Quantity {
        guard let unit else { throw CalcError.mismatchedUnits }
        return Quantity(value: q.value * unit.inches, dimension: 1)
    }
}

// MARK: - Display

/// Every way a result can be shown.
enum DisplayUnit: String, CaseIterable, Codable, Identifiable {
    case number, fraction
    case feetInches, inches, feetDecimal, millimeters, centimeters, meters
    case sqFeet, sqInches, sqMeters, sqCentimeters
    case cuYards, cuFeet, cuMeters, liters

    var id: String { rawValue }

    var dimension: Int {
        switch self {
        case .number, .fraction: return 0
        case .feetInches, .inches, .feetDecimal, .millimeters, .centimeters, .meters: return 1
        case .sqFeet, .sqInches, .sqMeters, .sqCentimeters: return 2
        case .cuYards, .cuFeet, .cuMeters, .liters: return 3
        }
    }

    var isMetric: Bool {
        switch self {
        case .millimeters, .centimeters, .meters, .sqMeters, .sqCentimeters, .cuMeters, .liters: return true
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

    static func format(_ q: Quantity, as unit: DisplayUnit, precision: Int) -> Formatted {
        let v = q.value
        let in2 = 0.0254 * 0.0254
        let in3 = in2 * 0.0254
        switch unit {
        case .number: return decimal(v, places: 6, suffix: "")
        case .fraction: return fraction(v, denominator: precision, style: .plain)
        case .feetInches: return fraction(v, denominator: precision, style: .feetInches)
        case .inches: return fraction(v, denominator: precision, style: .inches)
        case .feetDecimal: return decimal(v / 12, places: 3, suffix: " ft")
        case .millimeters: return decimal(v * 25.4, places: 1, suffix: " mm")
        case .centimeters: return decimal(v * 2.54, places: 2, suffix: " cm")
        case .meters: return decimal(v * 0.0254, places: 3, suffix: " m")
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

    static func fraction(_ x: Double, denominator: Int, style: FractionStyle) -> Formatted {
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
            return Formatted(text: sign + part(n / d, n % d) + "\"", exact: exact)
        case .feetInches:
            let perFoot = 12 * d
            let feet = n / perFoot
            let rest = n % perFoot
            let inchText = part(rest / d, rest % d) + "\""
            let text = feet > 0 ? "\(feet)' \(inchText)" : inchText
            return Formatted(text: sign + text, exact: exact)
        }
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int {
        var (x, y) = (a, b)
        while y != 0 { (x, y) = (y, x % y) }
        return max(x, 1)
    }

    /// The typed calculation as readable text, e.g. "5 ft 7 3/8 in + 25 cm".
    static func expression(_ tokens: [Token], answerText: (Quantity) -> String) -> String {
        var out = ""
        var previous: Token?
        for token in tokens {
            switch token {
            case .number(let s):
                if !out.isEmpty && !out.hasSuffix(" ") && !out.hasSuffix("−") { out += " " }
                out += s
            case .unit(let u):
                out += " " + u.rawValue
            case .op(let op):
                let unary: Bool
                switch previous {
                case nil, .op?: unary = op == .subtract
                default: unary = false
                }
                if unary {
                    if !out.isEmpty && !out.hasSuffix(" ") { out += " " }
                    out += "−"
                } else {
                    out += " \(op.rawValue) "
                }
            case .answer(let q):
                if !out.isEmpty && !out.hasSuffix(" ") && !out.hasSuffix("−") { out += " " }
                out += answerText(q)
            }
            previous = token
        }
        return out.trimmingCharacters(in: .whitespaces)
    }
}
