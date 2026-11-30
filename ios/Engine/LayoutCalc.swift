import Foundation

// Layout marks: studs, joists, rafters or strapping on centres along a plate, with end pieces, a first centre carried
// over from another wall, sheet joints checked against the pieces, and marks read off one tape hooked at the start.

/// Which side of a piece the mark goes on, read from the end the tape is hooked on.
enum LayoutMarkAt: Int, CaseIterable {
    case near = 0     // the edge facing the tape's hook (mark the line, X past it)
    case centre = 1
    case far = 2
}

struct LayoutPiece: Equatable {
    enum Kind: Equatable { case end, field }
    var number: Int
    /// Centre of the piece, from the start end.
    var centre: Double
    var kind: Kind
    /// A sheet edge lands on this piece.
    var carriesJoint = false
}

enum LayoutIssue: Equatable {
    case missingLength, missingSpacing
    case tooShort          // the plate is shorter than the pieces at its ends
    case spacingTooSmall   // pieces would touch
}

struct LayoutPlan: Equatable {
    var length: Double
    var spacing: Double
    var width: Double
    var pieces: [LayoutPiece]
    /// Sheet joints from the start end, and the ones with no piece under them.
    var joints: [Double]
    var missedJoints: [Double]

    var count: Int { pieces.count }

    /// Tape reading for a piece, hooked at the start end.
    func mark(_ piece: LayoutPiece, at: LayoutMarkAt) -> Double {
        switch at {
        case .near: return piece.centre - width / 2
        case .centre: return piece.centre
        case .far: return piece.centre + width / 2
        }
    }

    /// Clear space between each piece and the one before it (0 for the first).
    var clearSpaces: [Double] {
        pieces.indices.map { i in i == 0 ? 0 : pieces[i].centre - pieces[i - 1].centre - width }
    }

    /// The narrowest clear space, usually the last bay before the end piece.
    var smallestSpace: Double? { clearSpaces.dropFirst().min() }
}

enum LayoutCalc {
    /// - Parameters:
    ///   - firstCentre: centre of the first piece on spacing, from the start end. Default: one spacing, so sheet edges
    ///     (48", 96") land on centres. Use it to carry layout over from the wall before.
    ///   - ends: a piece flush at each end; `doubleEnds` puts two.
    ///   - sheet: sheet width to check joints against (48" plywood, 1220 mm); nil skips the check.
    static func plan(length: Double?, spacing: Double?, width: Double = 1.5, firstCentre: Double? = nil, ends: Bool = true,
                     doubleEnds: Bool = false, sheet: Double? = nil) -> (LayoutPlan?, LayoutIssue?) {
        guard let L = length, L > 0 else { return (nil, .missingLength) }
        guard let s = spacing, s > 0 else { return (nil, .missingSpacing) }
        let w = max(0, width)
        if w > 0, s <= w + 1e-9 { return (nil, .spacingTooSmall) }
        let endCount = ends ? (doubleEnds ? 2 : 1) : 0
        if Double(endCount * 2) * w > L + 1e-9 { return (nil, .tooShort) }

        var centres: [(Double, LayoutPiece.Kind)] = []
        for k in 0..<endCount { centres.append((w / 2 + Double(k) * w, .end)) }
        // Room left for pieces on spacing, between the end pieces.
        let low = Double(endCount) * w, high = L - Double(endCount) * w
        let first = firstCentre ?? s
        // Grid of centres first + k·s (k may be negative when the first centre is far in).
        let kMin = Int(((low + w / 2 - first) / s - 1e-9).rounded(.up))
        var k = kMin
        while true {
            let c = first + Double(k) * s
            if c + w / 2 > high + 1e-9 { break }
            if c - w / 2 >= low - 1e-9 { centres.append((c, .field)) }
            k += 1
            if k - kMin > 20_000 { break }
        }
        for k in (0..<endCount).reversed() { centres.append((L - w / 2 - Double(k) * w, .end)) }
        // One plate shorter than two pieces leaves a single end piece.
        centres.sort { $0.0 < $1.0 }
        var pieces: [LayoutPiece] = []
        for (c, kind) in centres where !(pieces.last.map { abs($0.centre - c) < 1e-9 } ?? false) {
            pieces.append(LayoutPiece(number: pieces.count + 1, centre: c, kind: kind))
        }

        var joints: [Double] = []
        var missed: [Double] = []
        if let sw = sheet, sw > 0 {
            var j = sw
            while j < L - 1e-9 {
                joints.append(j)
                // A sheet edge needs at least half an inch of the piece on each side (or lands on its centre when thin).
                let reach = max(w / 2 - 0.5, 0) + 1e-6
                if let i = pieces.firstIndex(where: { abs($0.centre - j) <= reach }) {
                    pieces[i].carriesJoint = true
                } else {
                    missed.append(j)
                }
                j += sw
            }
        }
        return (LayoutPlan(length: L, spacing: s, width: w, pieces: pieces, joints: joints, missedJoints: missed), nil)
    }
}
