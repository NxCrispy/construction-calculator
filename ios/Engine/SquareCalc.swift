import Foundation

// Diagonal / square: solve a right triangle, check a corner with a measured diagonal, compare a layout's two diagonals.
// Inches throughout, nothing rounded. Tolerances compare the exact (unrounded) difference.

enum SquareIssue: String, Equatable {
    case notPositive = "Measurements must be more than 0."
    case diagonalTooShort = "The diagonal must be longer than the other side."
    case notTriangle = "These three measurements can't make a triangle."
}

enum SquareCalc {
    enum Side: String, CaseIterable { case run, rise, diagonal }

    /// The missing side of a right triangle. `solve` says which one is worked out; the other two are used as given.
    static func rightTriangle(run: Double?, rise: Double?, diagonal: Double?, solve: Side) -> (Double?, SquareIssue?) {
        switch solve {
        case .diagonal:
            guard let a = run, let b = rise else { return (nil, nil) }
            guard a > 0, b > 0 else { return (nil, .notPositive) }
            return (hypot(a, b), nil)
        case .run, .rise:
            guard let c = diagonal, let k = solve == .run ? rise : run else { return (nil, nil) }
            guard c > 0, k > 0 else { return (nil, .notPositive) }
            guard c > k * (1 + 1e-12) else { return (nil, .diagonalTooShort) }
            return (((c - k) * (c + k)).squareRoot(), nil)
        }
    }

    /// Within tolerance, using the exact difference. A tolerance of 0 means exact (to floating-point noise).
    static func within(_ difference: Double, tolerance: Double) -> Bool {
        abs(difference) <= max(0, tolerance) + 1e-9
    }

    struct Corner: Equatable {
        var target: Double
        var measured: Double?
        /// Measured − target. Positive: diagonal too long, close the corner. Negative: too short, open it.
        var error: Double? { measured.map { $0 - target } }
        /// Corner angle from the three sides (law of cosines), when they make a triangle.
        var angle: Double?
        var angleError: Double? { angle.map { $0 - 90 } }
    }

    static func corner(sideA a: Double?, sideB b: Double?, measured: Double?) -> (Corner?, SquareIssue?) {
        guard let a, let b else { return (nil, nil) }
        guard a > 0, b > 0 else { return (nil, .notPositive) }
        var c = Corner(target: hypot(a, b), measured: nil, angle: nil)
        guard let d = measured else { return (c, nil) }
        guard d > 0 else { return (nil, .notPositive) }
        guard d > abs(a - b), d < a + b else { return (nil, .notTriangle) }
        c.measured = d
        let cosine = min(1, max(-1, (a * a + b * b - d * d) / (2 * a * b)))
        c.angle = acos(cosine) * 180 / .pi
        return (c, nil)
    }

    struct Layout: Equatable {
        var target: Double?
        var d1: Double?
        var d2: Double?
        /// |D1 − D2| when both are measured.
        var difference: Double? { (d1 != nil && d2 != nil) ? abs(d1! - d2!) : nil }
        var d1Error: Double? { target.flatMap { t in d1.map { $0 - t } } }
        var d2Error: Double? { target.flatMap { t in d2.map { $0 - t } } }
        /// 1 when D1 is longer, 2 when D2 is, 0 when they're equal.
        var longer: Int? { (d1 != nil && d2 != nil) ? (d1! > d2! ? 1 : (d2! > d1! ? 2 : 0)) : nil }
    }

    static func layout(length: Double?, width: Double?, d1: Double?, d2: Double?) -> (Layout?, SquareIssue?) {
        for v in [length, width, d1, d2] { if let v, v <= 0 { return (nil, .notPositive) } }
        var target: Double?
        if let l = length, let w = width { target = hypot(l, w) }
        guard target != nil || (d1 != nil && d2 != nil) || d1 != nil || d2 != nil else { return (nil, nil) }
        return (Layout(target: target, d1: d1, d2: d2), nil)
    }
}
