import Foundation

/// Math for the construction tools. All lengths are in inches (convert for display).
enum Tools {

    // MARK: Stairs

    struct Stairs: Equatable {
        var risers: Int
        var riserHeight: Double
        var treads: Int
        var treadDepth: Double?
        var totalRun: Double?
        /// Without a landing: one stringer.
        var stringer: Double?
        /// The stair's angle: riser over tread, in degrees.
        var angle: Double?
        var overMaxRiser: Bool
        /// With a landing: which riser it sits on, its depth and height, and the two stringers.
        var landingAt: Int?
        var landingDepth: Double?
        var landingHeight: Double?
        var lowerStringer: Double?
        var upperStringer: Double?
    }

    /// Picks the fewest risers that stay under `maxRiser` (or uses `risers` if you set it).
    /// Give either the total run or a tread depth to get the run, stringer and angle.
    /// A landing (after riser `landingAt`, `landingDepth` deep) replaces one tread and splits the stair into two flights.
    static func stairs(totalRise: Double, totalRun: Double?, treadDepth: Double?, maxRiser: Double,
                       risers chosen: Int? = nil, landingAt: Int? = nil, landingDepth: Double? = nil) -> Stairs? {
        guard totalRise > 0, maxRiser > 0 else { return nil }
        let automatic = max(1, Int((totalRise / maxRiser - 1e-9).rounded(.up)))
        let risers = max(1, chosen ?? automatic)
        let riserHeight = totalRise / Double(risers)
        let treads = risers - 1
        var landing: (at: Int, depth: Double)?
        if let depth = landingDepth, depth > 0, risers >= 3 {
            landing = (min(risers - 1, max(1, landingAt ?? Int((Double(risers) / 2).rounded()))), depth)
        }
        let normalTreads = landing == nil ? treads : treads - 1
        let landingRun = landing?.depth ?? 0
        var tread: Double?
        var run: Double?
        if let r = totalRun, r > 0, normalTreads > 0 {
            let t = (r - landingRun) / Double(normalTreads)
            if t > 0 { tread = t; run = r }
        } else if let t = treadDepth, t > 0 {
            tread = t
            run = t * Double(normalTreads) + landingRun
        }
        var result = Stairs(risers: risers, riserHeight: riserHeight, treads: treads, treadDepth: tread,
                            totalRun: run, stringer: nil, angle: nil, overMaxRiser: riserHeight > maxRiser + 1e-9,
                            landingAt: landing?.at, landingDepth: landing?.depth)
        if let tread, let run {
            result.angle = atan(riserHeight / tread) * 180 / .pi
            if let landing {
                let below = Double(landing.at)
                let above = Double(risers - landing.at)
                result.landingHeight = below * riserHeight
                result.lowerStringer = ((below * riserHeight) * (below * riserHeight)
                                        + ((below - 1) * tread) * ((below - 1) * tread)).squareRoot()
                result.upperStringer = ((above * riserHeight) * (above * riserHeight)
                                        + ((above - 1) * tread) * ((above - 1) * tread)).squareRoot()
            } else {
                result.stringer = (run * run + totalRise * totalRise).squareRoot()
            }
        }
        return result
    }

    // MARK: Roof pitch

    struct Pitch: Equatable {
        var rise: Double
        var run: Double
        var rafter: Double
        var angle: Double           // degrees
        var perTwelve: Double       // inches of rise per 12 inches of run
        var percent: Double         // slope %
        var perMeter: Double        // mm of rise per 1000 mm of run
    }

    static func pitch(rise: Double, run: Double) -> Pitch? {
        guard run > 0, rise >= 0 else { return nil }
        let ratio = rise / run
        return Pitch(rise: rise, run: run, rafter: (rise * rise + run * run).squareRoot(),
                     angle: atan(ratio) * 180 / .pi, perTwelve: ratio * 12,
                     percent: ratio * 100, perMeter: ratio * 1000)
    }

    static func pitch(angle: Double, run: Double) -> Pitch? {
        guard angle > 0, angle < 90 else { return nil }
        return pitch(rise: run * tan(angle * .pi / 180), run: run)
    }

    // MARK: Diagonal / square check

    struct Triangle: Equatable {
        var sideA: Double
        var sideB: Double
        var diagonal: Double
        /// When all three were entered: measured diagonal minus the square diagonal.
        var outOfSquare: Double?
    }

    /// Leave one value empty to work it out. Enter all three to check a corner for square.
    static func triangle(sideA: Double?, sideB: Double?, diagonal: Double?) -> Triangle? {
        switch (sideA, sideB, diagonal) {
        case let (a?, b?, measured):
            guard a > 0, b > 0 else { return nil }
            let square = (a * a + b * b).squareRoot()
            return Triangle(sideA: a, sideB: b, diagonal: square, outOfSquare: measured.map { $0 - square })
        case let (a?, nil, c?):
            guard a > 0, c > a else { return nil }
            return Triangle(sideA: a, sideB: (c * c - a * a).squareRoot(), diagonal: c, outOfSquare: nil)
        case let (nil, b?, c?):
            guard b > 0, c > b else { return nil }
            return Triangle(sideA: (c * c - b * b).squareRoot(), sideB: b, diagonal: c, outOfSquare: nil)
        default:
            return nil
        }
    }

    // MARK: Layout marks

    /// Marks from the start for studs, joists or boards on centers.
    /// With a piece width, marks are to the leading edge (center − half the width),
    /// the first piece sits at 0 and the last piece's edge is at length − width.
    static func layoutMarks(length: Double, spacing: Double, pieceWidth: Double? = nil) -> [Double] {
        guard length > 0, spacing > 0 else { return [] }
        let w = max(0, pieceWidth ?? 0)
        let last = length - w
        guard last >= 0 else { return [] }
        var marks: [Double] = [0]
        var k = 1
        while true {
            let mark = Double(k) * spacing - w / 2
            if mark >= last - 1e-9 { break }
            marks.append(mark)
            k += 1
            if k > 10_000 { break }
        }
        if last > 1e-9 { marks.append(last) }
        return marks
    }

    // MARK: Even spacing

    struct EvenSpacing: Equatable {
        var pieces: Int
        var gap: Double
        var onCenter: Double
        /// Leading edge of each piece, measured from the start.
        var marks: [Double]
        var overMaxGap: Bool
    }

    /// Fits pieces between two ends with equal gaps (a gap at each end too).
    static func evenSpacing(length: Double, pieceWidth: Double, maxGap: Double, pieces chosen: Int? = nil) -> EvenSpacing? {
        guard length > 0, pieceWidth >= 0, maxGap > 0 else { return nil }
        let automatic = max(0, Int(((length - maxGap) / (pieceWidth + maxGap) - 1e-9).rounded(.up)))
        let n = max(0, chosen ?? automatic)
        let gap = (length - Double(n) * pieceWidth) / Double(n + 1)
        guard gap >= 0 else { return nil }
        let marks = (0..<n).map { gap + Double($0) * (pieceWidth + gap) }
        return EvenSpacing(pieces: n, gap: gap, onCenter: pieceWidth + gap, marks: marks,
                           overMaxGap: gap > maxGap + 1e-9)
    }

    // MARK: Rake wall

    struct RakeStud: Equatable {
        var number: Int
        var position: Double    // from the low end
        var length: Double
    }

    struct RakeWall: Equatable {
        var studs: [RakeStud]
        var topPlate: Double
        var angle: Double       // degrees
    }

    /// Stud lengths along a sloped wall. Marks are measured from the left end and land on the stud's edge
    /// (15 1/4, 31 1/4… for 16 in on center with 1 1/2 in studs). Each length is the stud's long point
    /// (the tall side of its angled top cut), minus the plates.
    static func rakeWall(lowHeight: Double, highHeight: Double, wallLength: Double,
                         spacing: Double, plates: Double = 0, studWidth: Double = 0, highOnLeft: Bool = false) -> RakeWall? {
        guard lowHeight > 0, highHeight >= lowHeight, wallLength > 0, spacing > 0 else { return nil }
        let rise = highHeight - lowHeight
        let w = max(0, studWidth)
        let positions = layoutMarks(length: wallLength, spacing: spacing, pieceWidth: w)
        let studs = positions.enumerated().map { index, x in
            // Height measured from the low end; the long point is the stud edge nearer the high end.
            let fromLow = highOnLeft ? wallLength - x : x + w
            return RakeStud(number: index + 1, position: x, length: lowHeight + rise * fromLow / wallLength - plates)
        }
        guard studs.allSatisfy({ $0.length > 0 }) else { return nil }
        return RakeWall(studs: studs, topPlate: (wallLength * wallLength + rise * rise).squareRoot(),
                        angle: atan(rise / wallLength) * 180 / .pi)
    }

    // MARK: Concrete

    enum ConcreteShape: String, CaseIterable, Identifiable {
        case slab = "Slab / footing"
        case round = "Round hole"
        var id: String { rawValue }
    }

    /// Bag sizes and roughly how much mixed concrete each makes (cubic feet). Check the bag.
    enum Bag: String, CaseIterable, Identifiable {
        case lb40 = "40 lb"
        case lb60 = "60 lb"
        case lb80 = "80 lb"
        case kg30 = "30 kg"
        var id: String { rawValue }
        var cubicFeet: Double {
            switch self {
            case .lb40: return 0.30
            case .lb60: return 0.45
            case .lb80: return 0.60
            case .kg30: return 0.50
            }
        }
    }

    struct Concrete: Equatable {
        var volume: Double          // cubic inches, waste included
        var bags: Int
    }

    /// Slab or footing: length × width × depth. Round hole: π r² × depth. Times `count`, plus waste %.
    static func concrete(shape: ConcreteShape, length: Double?, width: Double?, diameter: Double?,
                         depth: Double, count: Int = 1, wastePercent: Double = 10, bag: Bag) -> Concrete? {
        guard depth > 0, count > 0, wastePercent >= 0 else { return nil }
        let one: Double
        switch shape {
        case .slab:
            guard let length, let width, length > 0, width > 0 else { return nil }
            one = length * width * depth
        case .round:
            guard let diameter, diameter > 0 else { return nil }
            one = .pi * (diameter / 2) * (diameter / 2) * depth
        }
        let volume = one * Double(count) * (1 + wastePercent / 100)
        let bags = Int((volume / 1728 / bag.cubicFeet - 1e-9).rounded(.up))
        return Concrete(volume: volume, bags: bags)
    }

    // MARK: Wall panels (picture-frame moulding, board and batten)

    struct WallPanels: Equatable {
        var columnWidths: [Double]
        var rowHeights: [Double]
        /// Left edge of each column of panels, from the left end of the wall.
        var columnStarts: [Double]
        /// Top edge of each row of panels, from the top of the area.
        var rowStarts: [Double]
        /// Total moulding to frame every panel (picture-frame style).
        var frameMoulding: Double
        /// Battens: verticals and horizontals between and around the panels.
        var verticalBattens: Int
        var horizontalBattens: Int
        var battenLength: Double
    }

    /// Splits a wall into panels. `columns` and `rows` are relative sizes: [1, 1, 1] is three equal
    /// panels, [1, 2, 1] makes the middle one twice as wide. `gap` is the space between panels
    /// (the batten width for board and batten); `edge` is the space at the sides, top and bottom.
    static func wallPanels(width: Double, height: Double, columns: [Double], rows: [Double],
                           gap: Double, edge: Double? = nil) -> WallPanels? {
        guard width > 0, height > 0, gap >= 0, !columns.isEmpty, !rows.isEmpty,
              columns.allSatisfy({ $0 > 0 }), rows.allSatisfy({ $0 > 0 }) else { return nil }
        let e = max(0, edge ?? gap)
        let freeWidth = width - 2 * e - Double(columns.count - 1) * gap
        let freeHeight = height - 2 * e - Double(rows.count - 1) * gap
        guard freeWidth > 0, freeHeight > 0 else { return nil }
        let columnTotal = columns.reduce(0, +)
        let rowTotal = rows.reduce(0, +)
        let widths = columns.map { freeWidth * $0 / columnTotal }
        let heights = rows.map { freeHeight * $0 / rowTotal }

        func starts(_ sizes: [Double]) -> [Double] {
            var position = e
            return sizes.map { size in
                defer { position += size + gap }
                return position
            }
        }

        let frame = widths.reduce(0) { sum, w in sum + heights.reduce(0) { $0 + 2 * (w + $1) } }
        let verticals = columns.count + 1
        let horizontals = rows.count + 1
        return WallPanels(columnWidths: widths, rowHeights: heights,
                          columnStarts: starts(widths), rowStarts: starts(heights),
                          frameMoulding: frame, verticalBattens: verticals, horizontalBattens: horizontals,
                          battenLength: Double(verticals) * height + Double(horizontals) * width)
    }

    struct TrimGrid: Equatable {
        var openingWidths: [Double]
        var openingHeights: [Double]
        /// Left edge of each opening and top edge of each row of openings.
        var openingStarts: [Double]
        var rowStarts: [Double]
        /// Left edge of each vertical trim, and top edge of each rail.
        var trimStarts: [Double]
        var railStarts: [Double]
        var rails: Int
        /// Verticals in each row: how many and how long (they fit between the rails).
        var verticalsPerRow: Int
        var verticalLengths: [Double]
        var total: Double
    }

    /// Shared trim (board and batten): one trim width around the edges and between openings.
    /// Rails run the full width; verticals fit between the rails.
    static func trimGrid(width: Double, height: Double, columns: [Double], rows: [Double], trim: Double) -> TrimGrid? {
        guard width > 0, height > 0, trim >= 0, !columns.isEmpty, !rows.isEmpty,
              columns.allSatisfy({ $0 > 0 }), rows.allSatisfy({ $0 > 0 }) else { return nil }
        let freeWidth = width - Double(columns.count + 1) * trim
        let freeHeight = height - Double(rows.count + 1) * trim
        guard freeWidth > 0, freeHeight > 0 else { return nil }
        let widths = columns.map { freeWidth * $0 / columns.reduce(0, +) }
        let heights = rows.map { freeHeight * $0 / rows.reduce(0, +) }
        var trims: [Double] = [0]
        for w in widths { trims.append(trims[trims.count - 1] + trim + w) }
        var rails: [Double] = [0]
        for h in heights { rails.append(rails[rails.count - 1] + trim + h) }
        let verticals = columns.count + 1
        return TrimGrid(openingWidths: widths, openingHeights: heights,
                        openingStarts: widths.indices.map { trims[$0] + trim },
                        rowStarts: heights.indices.map { rails[$0] + trim },
                        trimStarts: trims, railStarts: rails, rails: rows.count + 1,
                        verticalsPerRow: verticals, verticalLengths: heights,
                        total: Double(rows.count + 1) * width + heights.reduce(0) { $0 + Double(verticals) * $1 })
    }

    /// Reads a size pattern like "1 2 1" or "2,1". Empty or invalid → nil.
    static func pattern(_ text: String) -> [Double]? {
        let parts = text.split(whereSeparator: { $0 == " " || $0 == "," || $0 == ":" || $0 == "-" })
        let values = parts.compactMap { Double($0) }
        guard !values.isEmpty, values.count == parts.count, values.allSatisfy({ $0 > 0 }) else { return nil }
        return values
    }
}
