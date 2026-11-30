import Foundation

// Stairs & stringers: straight, straight with a landing, L and U. One finished riser height for the whole stair.
// x is horizontal from the face of the bottom riser, y is up from the finished lower floor. Inches; nothing rounded.
//
// References kept apart on purpose:
//  • total rise: finished floor to finished floor        • total run: treads × unit run (landing adds its depth)
//  • pitch line: along the nosings, one flight's steps   • envelope diagonal: √(rise² + run²) of the whole flight
//  • stringer profile and stock: from the cut layout (board depth, end cuts), never the envelope diagonal

enum StairKind: String, CaseIterable, Identifiable {
    case straight, landing, lShaped, uShaped
    var id: String { rawValue }
    var twoFlights: Bool { self != .straight }
}

enum StairIssue: String, Equatable {
    case rise = "Enter the total rise."
    case run = "Enter the run or the unit run."
    case risers = "There must be at least 2 risers (3 with a landing)."
    case noRoom = "The landing is longer than the space."
    case treadThickness = "The tread is as thick as the riser."
    case negative = "Measurements can't be negative."
}

enum StairWarning: String, Equatable {
    case riserOverMax = "Riser exceeds the selected maximum."
    case runUnderMin = "Unit run is below the selected minimum."
    case headroom = "Headroom is below the selected minimum."
    case landing = "Landing is smaller than the stair width."
    case throat = "The stringer needs a deeper board."
}

enum TopAttachment: String, CaseIterable, Identifiable {
    /// Plumb cut against the header; the upper floor is the last tread; stringer top level with the upper subfloor.
    case floorIsTread
    /// Plumb cut against the rim/header, with the top of the stringer at the top of the rim (below the subfloor).
    case rim
    /// Sits on a ledger or beam under the upper structure with a level seat cut.
    case supported
    var id: String { rawValue }
}

struct StairInput: Equatable {
    var kind: StairKind = .straight
    /// Finished floor to finished floor. With `roughRise`, this is worked out from the finishes.
    var rise: Double?
    var roughRise: Double?
    var lowerFinish: Double = 0
    var upperFinish: Double = 0
    /// One of these two: the space available (fit) or the unit run (set).
    var availableRun: Double?
    var unitRun: Double?
    var risers: Int?
    /// Moves risers from flight 1 to flight 2 (negative) or the other way (positive).
    var shift = 0
    var maxRiser: Double = 7.75
    var minRun: Double = 10
    /// Optional: prefer risers near this height when picking the count.
    var targetRiser: Double?
    var landingDepth: Double = 36
    var landingWidth: Double?
    var width: Double = 36
    var gap: Double = 0
    var turnRight = true
    var nosing: Double = 0
    var treadThickness: Double?
    var boardDepth: Double?
    var minThroat: Double = 3.5
    var bearsOnSubfloor = false
    var top: TopAttachment = .floorIsTread
    var subfloor: Double?        // rim attachment: from the upper subfloor down to the top of the rim
    var seatDrop: Double?        // supported: from the upper subfloor down to the top of the support
    var seatLength: Double?
    // Headroom (straight runs): the floor structure above and how long the opening is, from the top riser back.
    var structure: Double?
    var opening: Double?
    var minHeadroom: Double = 80
}

struct StairFlight: Equatable {
    var risers: Int
    var riser: Double
    var unitRun: Double
    /// Height of the floor this flight starts from.
    var base: Double
    var treads: Int { risers - 1 }
    var rise: Double { Double(risers) * riser }
    var run: Double { Double(treads) * unitRun }
    var stepPitch: Double { hypot(riser, unitRun) }
    /// Along the nosings, over the flight's tread intervals.
    var pitchLine: Double { Double(treads) * stepPitch }
    var envelope: Double { hypot(rise, run) }
    var angle: Double { atan2(riser, unitRun) * 180 / .pi }
}

struct Stringer: Equatable {
    var flight: StairFlight
    var treadThickness: Double
    var boardDepth: Double?
    /// Rough (cut) first riser: finished riser − tread thickness (+ lower finish when it bears on the subfloor).
    var firstRough: Double
    /// Top of the stringer (rough) above its bearing at the bottom, when the top cut is known.
    var topHeight: Double?
    var topCut: String
    var seatLength: Double?
    /// Perpendicular wood left under the notches.
    var throat: Double? {
        boardDepth.map { $0 - flight.riser * flight.unitRun / flight.stepPitch }
    }
    /// The finished cut outline (x right, y up, from the bottom riser face at the bearing).
    var profile: [(Double, Double)] {
        let h = flight.riser, u = flight.unitRun, n = flight.risers
        var p: [(Double, Double)] = [(0, 0), (0, firstRough)]
        for k in 1..<n {
            let y = firstRough + Double(k - 1) * h
            p.append((Double(k) * u, y))
            if k < n - 1 { p.append((Double(k) * u, y + h)) }
        }
        let xTop = Double(n - 1) * u
        if let topHeight {
            if let seat = seatLength {
                p.append((xTop, topHeight)); p.append((xTop + seat, topHeight))
            } else {
                p.append((xTop, topHeight))
            }
        }
        return p
    }
    /// Lower edge line y = slope·x + offset (the board's back edge), when the board depth is known.
    var lowerEdge: (slope: Double, offset: Double)? {
        guard let d = boardDepth else { return nil }
        let h = flight.riser, u = flight.unitRun
        // Top edge through the outer (nosing) corners: y = (h/u)x + firstRough; back edge D/cos θ below.
        return (h / u, firstRough - d * flight.stepPitch / u)
    }
    static func == (a: Stringer, b: Stringer) -> Bool {
        a.flight == b.flight && a.treadThickness == b.treadThickness && a.boardDepth == b.boardDepth && a.firstRough == b.firstRough
            && a.topHeight == b.topHeight && a.topCut == b.topCut && a.seatLength == b.seatLength
    }
    /// The full cut piece (profile, then back along the lower edge), when the board and both end cuts are known.
    var outline: [(Double, Double)]? {
        guard let e = lowerEdge, let topHeight, seatLength == nil else { return nil }
        var pts = profile
        let xEnd = pts.last!.0
        let yEndLow = e.slope * xEnd + e.offset
        guard yEndLow < topHeight else { return nil }
        pts.append((xEnd, yEndLow))
        let xFloor = -e.offset / e.slope            // back edge meets the bearing line
        if xFloor > 0 { pts.append((xFloor, 0)) } else { pts.append((0, e.offset)) }
        return pts
    }
    /// Board length needed: the cut piece measured along the board.
    var stock: Double? {
        guard let o = outline else { return nil }
        let u = flight.unitRun / flight.stepPitch, v = flight.riser / flight.stepPitch
        let along = o.map { $0.0 * u + $0.1 * v }
        return (along.max() ?? 0) - (along.min() ?? 0)
    }
}

struct StairPlanBox: Equatable {
    var x: Double, y: Double, w: Double, h: Double
}

struct StairResult: Equatable {
    var input: StairInput
    var finishedRise: Double
    var riser: Double
    var unitRun: Double
    var risers: Int
    var recommended: Int
    var flights: [StairFlight]
    var stringers: [Stringer]
    var warnings: [StairWarning] = []
    var suggestion: Int?
    var treads: Int { flights.reduce(0) { $0 + $1.treads } }
    var landingElevation: Double? { flights.count == 2 ? flights[0].rise : nil }
    var angle: Double { atan2(riser, unitRun) * 180 / .pi }
    var treadDepth: Double { unitRun + input.nosing }
    /// Horizontal length along the walking direction (straight types) or the plan size (L, U).
    var footprint: (x: Double, y: Double) {
        let w = input.width
        switch input.kind {
        case .straight: return (flights[0].run, w)
        case .landing: return (flights[0].run + input.landingDepth + flights[1].run, w)
        case .lShaped:
            let lw = input.landingWidth ?? w
            return (lw + flights[1].run, flights[0].run + input.landingDepth)
        case .uShaped:
            return (2 * w + input.gap, max(flights[0].run, flights[1].run) + input.landingDepth)
        }
    }
    var totalRun: Double { input.kind == .straight ? flights[0].run : (input.kind == .landing ? footprint.x : flights.reduce(0) { $0 + $1.run }) }
    var envelope: Double? { input.kind == .straight ? hypot(finishedRise, flights[0].run) : nil }

    /// Plan view rectangles: flight 1, landing, flight 2 (x across, y away from the bottom step).
    var plan: (flight1: StairPlanBox, landing: StairPlanBox?, flight2: StairPlanBox?) {
        let w = input.width, f1 = flights[0]
        switch input.kind {
        case .straight:
            return (StairPlanBox(x: 0, y: 0, w: w, h: f1.run), nil, nil)
        case .landing:
            return (StairPlanBox(x: 0, y: 0, w: w, h: f1.run), StairPlanBox(x: 0, y: f1.run, w: w, h: input.landingDepth),
                    StairPlanBox(x: 0, y: f1.run + input.landingDepth, w: w, h: flights[1].run))
        case .lShaped:
            let lw = input.landingWidth ?? w
            let land = StairPlanBox(x: 0, y: f1.run, w: lw, h: input.landingDepth)
            let f2 = input.turnRight ? StairPlanBox(x: lw, y: f1.run, w: flights[1].run, h: input.landingDepth)
                : StairPlanBox(x: -flights[1].run, y: f1.run, w: flights[1].run, h: input.landingDepth)
            return (StairPlanBox(x: 0, y: 0, w: w, h: f1.run), land, f2)
        case .uShaped:
            let total = 2 * w + input.gap, top = max(f1.run, flights[1].run)
            let x2 = input.turnRight ? w + input.gap : -(w + input.gap)
            let f1Box = StairPlanBox(x: 0, y: top - f1.run, w: w, h: f1.run)
            let f2Box = StairPlanBox(x: x2, y: top - flights[1].run, w: w, h: flights[1].run)
            return (f1Box, StairPlanBox(x: input.turnRight ? 0 : x2, y: top, w: total, h: input.landingDepth), f2Box)
        }
    }

    /// Steps of a flight from its bottom riser: horizontal position, finished and rough elevation (from full precision).
    func steps(_ f: Int) -> [(x: Double, finished: Double, rough: Double)] {
        let fl = flights[f]
        let t = input.treadThickness ?? 0
        return (1...fl.risers).map { k in (Double(k - 1) * fl.unitRun, Double(k) * fl.riser, Double(k) * fl.riser - (k < fl.risers ? t : 0)) }
    }

    /// Vertical clearance from the nosing line to the underside of the structure at the edge of the opening (straight).
    /// Checked on the flight that reaches the upper floor; the opening runs back from its top riser.
    var headroom: Double? {
        guard let s = input.structure, let o = input.opening, s >= 0, o >= 0 else { return nil }
        let f = flights[flights.count - 1]
        let edge = f.run - o
        guard edge > 0 else {
            // The opening is longer than the top flight: with two flights the lower one can be under the floor too.
            if flights.count == 2, input.kind == .landing {
                let back = edge + input.landingDepth          // ≤ 0 means past the landing as well
                if back > 0 { return (finishedRise - s) - f.base }
                let f1 = flights[0]
                let x = f1.run + back
                guard x > 0 else { return .infinity }
                return (finishedRise - s) - (f1.riser + f1.riser / f1.unitRun * x)
            }
            return .infinity
        }
        let nosing = f.base + f.riser + f.riser / f.unitRun * edge
        return (finishedRise - s) - nosing
    }
    /// Shortest opening (from the top riser back, along the top flight) that gives the minimum headroom.
    var openingNeeded: Double? {
        guard let s = input.structure else { return nil }
        let f = flights[flights.count - 1]
        let x = ((finishedRise - s - input.minHeadroom) - f.base - f.riser) * f.unitRun / f.riser
        return max(0, f.run - x)
    }
}

struct StringerCount: Equatable {
    var count: Int
    var spacing: Double
}

enum StairCalc {
    /// Finished rise from a rough floor-to-floor and the floor finishes.
    static func finishedRise(rough: Double, lower: Double, upper: Double) -> Double { rough + upper - lower }

    /// Fewest risers under the max, then the nearby counts are compared (riser near target, run comfortable).
    static func recommend(rise: Double, input i: StairInput, fixedRun: Double?) -> Int {
        let landing = i.kind.twoFlights
        let lowest = max(landing ? 3 : 2, Int((rise / i.maxRiser - 1e-9).rounded(.up)))
        var best = lowest
        var bestScore = Double.infinity
        for n in lowest...(lowest + 3) {
            let h = rise / Double(n)
            guard h <= i.maxRiser + 1e-9 else { continue }
            // Fewest risers wins unless a target riser or a fixed run makes another count better.
            var score = i.targetRiser.map { abs(h - $0) } ?? Double(n - lowest) * 0.01
            if let L = fixedRun {
                let treads = Double(n - (landing ? 2 : 1))
                let space = L - (i.kind == .landing ? i.landingDepth : 0)
                let u = space / max(treads, 1)
                if u < i.minRun - 1e-9 { score += 100 + (i.minRun - u) }
                score += abs(2 * h + u - 25) * 0.3
            }
            if score < bestScore - 1e-9 { best = n; bestScore = score }
        }
        return best
    }

    static func solve(_ i: StairInput) -> (StairResult?, StairIssue?) {
        var rise: Double
        if let r = i.roughRise {
            guard r > 0 else { return (nil, .rise) }
            rise = finishedRise(rough: r, lower: i.lowerFinish, upper: i.upperFinish)
        } else {
            guard let r = i.rise, r > 0 else { return (nil, .rise) }
            rise = r
        }
        guard rise > 0 else { return (nil, .rise) }
        guard i.availableRun != nil || i.unitRun != nil else { return (nil, .run) }
        if let a = i.availableRun, a <= 0 { return (nil, .negative) }
        if let u = i.unitRun, u <= 0 { return (nil, .negative) }
        let two = i.kind.twoFlights
        let recommended = recommend(rise: rise, input: i, fixedRun: i.unitRun == nil ? i.availableRun : nil)
        let n = i.risers ?? recommended
        guard n >= (two ? 3 : 2) else { return (nil, .risers) }
        let h = rise / Double(n)
        if let t = i.treadThickness, t >= h { return (nil, .treadThickness) }
        let treads = n - (two ? 2 : 1)
        var u: Double
        if let unit = i.unitRun {
            u = unit
        } else {
            // Fit: the space holds every tread (and a straight landing's depth).
            let space = i.availableRun! - (i.kind == .landing ? i.landingDepth : 0)
            guard space > 0 else { return (nil, .noRoom) }
            u = space / Double(max(treads, 1))
        }
        var flights: [StairFlight]
        if two {
            let r1 = min(n - 1, max(1, n / 2 + i.shift))
            flights = [StairFlight(risers: r1, riser: h, unitRun: u, base: 0),
                       StairFlight(risers: n - r1, riser: h, unitRun: u, base: Double(r1) * h)]
        } else {
            flights = [StairFlight(risers: n, riser: h, unitRun: u, base: 0)]
        }
        let t = i.treadThickness ?? 0
        let stringers = flights.enumerated().map { (idx, f) -> Stringer in
            let last = idx == flights.count - 1
            // Where the stringer bears at the bottom (absolute height): the lower floor (or its subfloor), or the landing.
            let bearing = idx == 0 ? (i.bearsOnSubfloor ? -i.lowerFinish : 0) : f.base
            let first = f.riser - t + (idx == 0 && i.bearsOnSubfloor ? i.lowerFinish : 0)
            // The finished surface it reaches at the top, less that floor's finish (the landing is finished like a tread).
            let roughTop = f.base + f.rise - (last ? i.upperFinish : t)
            var top: Double?, seat: Double?
            var cut: String
            switch last ? i.top : .floorIsTread {
            case .floorIsTread:
                top = roughTop - bearing
                cut = "Plumb cut against the header, top level with the upper subfloor."
            case .rim:
                if let sf = i.subfloor {
                    top = roughTop - sf - bearing
                    cut = "Plumb cut against the rim, top flush with the top of the rim."
                } else {
                    cut = "Enter the subfloor thickness for the top cut."
                }
            case .supported:
                if let d = i.seatDrop, let l = i.seatLength {
                    top = roughTop - d - bearing
                    seat = l
                    cut = "Level seat cut on the support."
                } else {
                    cut = "Enter the support drop and seat length for the top cut."
                }
            }
            return Stringer(flight: f, treadThickness: t, boardDepth: i.boardDepth, firstRough: first,
                            topHeight: top, topCut: cut, seatLength: seat)
        }
        var r = StairResult(input: i, finishedRise: rise, riser: h, unitRun: u, risers: n, recommended: recommended,
                            flights: flights, stringers: stringers)
        if h > i.maxRiser + 1e-9 { r.warnings.append(.riserOverMax) }
        if u < i.minRun - 1e-9 { r.warnings.append(.runUnderMin) }
        if two, (i.landingWidth ?? i.width) < i.width - 1e-9 || i.landingDepth < i.width - 1e-9 { r.warnings.append(.landing) }
        if let hr = r.headroom, hr < i.minHeadroom - 1e-9 { r.warnings.append(.headroom) }
        if let th = stringers.first?.throat, th < i.minThroat - 1e-9 { r.warnings.append(.throat) }
        if !r.warnings.isEmpty, recommended != n { r.suggestion = recommended }
        return (r, nil)
    }

    /// Outside stringers flush with the stair edges: centre-to-centre between them, intervals rounded up, plus one.
    static func stringerCount(width w: Double, maxSpacing s: Double, thickness t: Double) -> StringerCount? {
        guard w > t, s > 0, t >= 0 else { return nil }
        let span = w - t
        let intervals = max(1, Int((span / s - 1e-9).rounded(.up)))
        return StringerCount(count: intervals + 1, spacing: span / Double(intervals))
    }
}
