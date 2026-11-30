import Foundation

// Even spacing for balusters, pickets, slats and battens: level runs and stair railings (vertical pieces).
// L = clear span, W = piece width, N = pieces, G = clear gap, C = centre to centre. Inches; nothing rounded here.

enum SpacingIssue: String, Equatable {
    case missingSpan = "Enter the distance between posts."
    case missingWidth = "Enter the piece width."
    case maxGap = "Enter a maximum gap greater than zero."
    case quantity = "Enter how many pieces."
    case tooWide = "Pieces are too wide for this opening."
    case tooMany = "Too many pieces for the available space."
    case stairs = "Invalid stair measurements."
    case flushNeedsTwo = "Flush ends need at least 2 pieces."
}

struct SpacingLayout: Equatable {
    var span: Double
    var width: Double
    var count: Int
    var gap: Double
    var flush: Bool
    var maxGap: Double?
    /// Gaps between and at the ends.
    var gaps: Int { flush ? max(0, count - 1) : count + 1 }
    var centres: Double { width + gap }
    func edge(_ i: Int) -> Double { (flush ? 0 : gap) + Double(i) * centres }        // i from 0
    func centre(_ i: Int) -> Double { edge(i) + width / 2 }
    func farEdge(_ i: Int) -> Double { edge(i) + width }
    var firstCentre: Double? { count > 0 ? centre(0) : nil }
    var lastCentre: Double? { count > 0 ? centre(count - 1) : nil }
    var occupied: Double { Double(count) * width }
    var open: Double { span - occupied }
    var withinMax: Bool { maxGap.map { gap <= $0 + 1e-9 } ?? true }
}

struct StairRail: Equatable {
    var run: Double
    var rise: Double
    var sloped: Double { (run * run + rise * rise).squareRoot() }
    var angle: Double { atan2(rise, run) * 180 / .pi }
    /// Horizontal distance → along the rail.
    func along(_ horizontal: Double) -> Double { horizontal * sloped / run }

    enum Given: String, CaseIterable { case runRise, slopedAngle, slopedRise, runAngle }

    static func make(_ given: Given, run: Double?, rise: Double?, sloped: Double?, angle: Double?) -> StairRail? {
        switch given {
        case .runRise:
            guard let run, let rise, run > 0, rise >= 0 else { return nil }
            return StairRail(run: run, rise: rise)
        case .slopedAngle:
            guard let s = sloped, let a = angle, s > 0, a >= 0, a < 90 else { return nil }
            return StairRail(run: s * cos(a * .pi / 180), rise: s * sin(a * .pi / 180))
        case .slopedRise:
            guard let s = sloped, let rise, s > 0, rise >= 0, rise < s else { return nil }
            return StairRail(run: (s * s - rise * rise).squareRoot(), rise: rise)
        case .runAngle:
            guard let run, let a = angle, run > 0, a >= 0, a < 90 else { return nil }
            return StairRail(run: run, rise: run * tan(a * .pi / 180))
        }
    }
}

enum EvenSpacing {
    enum Method: Equatable { case maxGap(Double), quantity(Int, check: Double?) }

    static func layout(span L: Double?, width W: Double?, method: Method, flush: Bool = false) -> (SpacingLayout?, SpacingIssue?) {
        guard let L, L > 0 else { return (nil, .missingSpan) }
        guard let W, W > 0 else { return (nil, .missingWidth) }
        let n: Int
        var maxGap: Double?
        switch method {
        case .maxGap(let g):
            guard g > 0 else { return (nil, .maxGap) }
            maxGap = g
            // The 1e-9 keeps an exact fit (e.g. 48 / 5.5 = 8) from adding a piece.
            if flush {
                n = max(2, Int(((L + g) / (W + g) - 1e-9).rounded(.up)))
            } else {
                n = max(0, Int(((L - g) / (W + g) - 1e-9).rounded(.up)))
            }
        case .quantity(let q, let check):
            guard q >= 0 else { return (nil, .quantity) }
            guard !flush || q >= 2 else { return (nil, .flushNeedsTwo) }
            n = q
            maxGap = check
        }
        guard Double(n) * W <= L + 1e-9 else {
            if case .maxGap = method { return (nil, .tooWide) }
            return (nil, .tooMany)
        }
        let gap = flush ? (L - Double(n) * W) / Double(n - 1) : (L - Double(n) * W) / Double(n + 1)
        guard gap >= -1e-12, gap.isFinite else { return (nil, .tooMany) }
        return (SpacingLayout(span: L, width: W, count: n, gap: max(0, gap), flush: flush, maxGap: maxGap), nil)
    }

    /// Marks rounded to `step` (e.g. 1/16 in). Each is rounded from its own exact position, never added up.
    /// Returns the rounded marks and the largest clear gap they would leave.
    static func rounded(_ l: SpacingLayout, step: Double) -> (marks: [Double], largestGap: Double) {
        guard step > 0, l.count > 0 else { return ([], l.span) }
        let marks = (0..<l.count).map { (l.edge($0) / step).rounded() * step }
        var largest = max(marks[0], l.span - (marks[l.count - 1] + l.width))
        if l.flush { largest = 0 }
        for i in 1..<max(1, l.count) where i < marks.count { largest = max(largest, marks[i] - marks[i - 1] - l.width) }
        return (marks, largest)
    }
}
