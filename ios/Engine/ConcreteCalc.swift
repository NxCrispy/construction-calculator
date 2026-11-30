import Foundation

// Concrete quantities. Lengths are inches, volumes cubic inches (exact conversions below); nothing is rounded here.
// Every result keeps its gross volume, deductions and the parts that make it up, so it can be explained and checked.

enum ConcreteUnits {
    static let cubicInchToCubicMetre = 0.0254 * 0.0254 * 0.0254          // 1.6387064e-5 exactly
    static let cubicFoot = 1728.0                                       // in³
    static let cubicYard = 46656.0                                      // in³
    static let cubicMetre = 1 / cubicInchToCubicMetre                   // in³
    static func m3(_ in3: Double) -> Double { in3 * cubicInchToCubicMetre }
    static func yd3(_ in3: Double) -> Double { in3 / cubicYard }
    static func ft3(_ in3: Double) -> Double { in3 / cubicFoot }
    static func litres(_ in3: Double) -> Double { m3(in3) * 1000 }
    static func fromM3(_ m3: Double) -> Double { m3 * cubicMetre }
    static func fromYd3(_ yd3: Double) -> Double { yd3 * cubicYard }
}

enum ConcreteIssue: String, Equatable {
    case missing = "Enter the measurements."
    case notPositive = "Measurements must be more than 0."
    case quantity = "The quantity must be a whole number of 1 or more."
    case cutoutTooBig = "The missing corner must be smaller than the slab."
    case openingOutside = "An opening goes past the edge."
    case openingTooBig = "Openings can't be bigger than the concrete."
    case perimeterTooSmall = "The footing is wider than the inside of the layout allows."
    case depthBelowSlab = "The footing depth must be more than the slab thickness."
    case stairs = "Check the stair measurements."
    case fill = "The concrete thickness is too thick for these steps."
    case postTooDeep = "The post goes deeper than the concrete."
    case postTooWide = "The post is wider than the hole."
    case gravel = "The gravel is deeper than the hole."
    case yield = "Enter a bag yield more than 0."
    case increment = "Enter an order increment more than 0."
    case waste = "Waste can't be negative."
}

struct ConcretePart: Equatable {
    var name: String
    /// Cubic inches. Negative for a deduction.
    var volume: Double
}

struct ConcreteResult: Equatable {
    var parts: [ConcretePart] = []
    var issues: [ConcreteIssue] = []
    var notes: [String] = []
    var gross: Double { parts.filter { $0.volume > 0 }.reduce(0) { $0 + $1.volume } }
    var deductions: Double { -parts.filter { $0.volume < 0 }.reduce(0) { $0 + $1.volume } }
    var net: Double { max(0, gross - deductions) }
    var isValid: Bool { issues.isEmpty && !parts.isEmpty && net.isFinite }

    static func fail(_ i: ConcreteIssue) -> ConcreteResult { ConcreteResult(parts: [], issues: [i]) }
    static func one(_ name: String, _ v: Double) -> ConcreteResult { ConcreteResult(parts: [ConcretePart(name: name, volume: v)]) }
}

/// An axis-aligned rectangle in plan (or on a wall face) with a depth.
struct DepthRect: Equatable {
    var x0: Double, y0: Double, x1: Double, y1: Double
    var depth: Double
    init(x: Double, y: Double, w: Double, h: Double, depth: Double) {
        x0 = min(x, x + w); x1 = max(x, x + w); y0 = min(y, y + h); y1 = max(y, y + h); self.depth = depth
    }
    var area: Double { (x1 - x0) * (y1 - y0) }
    func clipped(to r: DepthRect) -> DepthRect? {
        let a = max(x0, r.x0), b = min(x1, r.x1), c = max(y0, r.y0), d = min(y1, r.y1)
        guard b > a, d > c else { return nil }
        return DepthRect(x: a, y: c, w: b - a, h: d - c, depth: depth)
    }
}

enum ConcreteCalc {
    private static func ok(_ v: Double?...) -> Bool { v.allSatisfy { ($0 ?? -1) > 0 && ($0 ?? 0).isFinite } }
    private static func validQty(_ q: Int) -> Bool { q >= 1 }

    /// Exact ∫ of the deepest depth over the union of rectangles (overlaps counted once, deepest wins).
    static func depthIntegral(_ rects: [DepthRect]) -> Double {
        let rs = rects.filter { $0.area > 0 && $0.depth > 0 }
        guard !rs.isEmpty else { return 0 }
        let xs = Array(Set(rs.flatMap { [$0.x0, $0.x1] })).sorted()
        let ys = Array(Set(rs.flatMap { [$0.y0, $0.y1] })).sorted()
        var total = 0.0
        for i in 0..<(xs.count - 1) {
            let mx = (xs[i] + xs[i + 1]) / 2
            for j in 0..<(ys.count - 1) {
                let my = (ys[j] + ys[j + 1]) / 2
                var deepest = 0.0
                for r in rs where mx > r.x0 && mx < r.x1 && my > r.y0 && my < r.y1 { deepest = max(deepest, r.depth) }
                if deepest > 0 { total += (xs[i + 1] - xs[i]) * (ys[j + 1] - ys[j]) * deepest }
            }
        }
        return total
    }

    static func unionArea(_ rects: [DepthRect]) -> Double {
        depthIntegral(rects.map { var r = $0; r.depth = 1; return r })
    }

    // MARK: Slabs

    static func rectangularSlab(length: Double?, width: Double?, thickness: Double?, quantity: Int = 1) -> ConcreteResult {
        guard let l = length, let w = width, let t = thickness else { return .fail(.missing) }
        guard ok(l, w, t) else { return .fail(.notPositive) }
        guard validQty(quantity) else { return .fail(.quantity) }
        return .one(tr("Slab", .device), l * w * t * Double(quantity))
    }

    static func circularSlab(diameter: Double?, thickness: Double?, quantity: Int = 1) -> ConcreteResult {
        guard let d = diameter, let t = thickness else { return .fail(.missing) }
        guard ok(d, t) else { return .fail(.notPositive) }
        guard validQty(quantity) else { return .fail(.quantity) }
        return .one(tr("Round slab", .device), .pi * d * d / 4 * t * Double(quantity))
    }

    /// Base × perpendicular height ÷ 2 (not the sloped edge).
    static func triangularSlab(base: Double?, height: Double?, thickness: Double?, quantity: Int = 1) -> ConcreteResult {
        guard let b = base, let h = height, let t = thickness else { return .fail(.missing) }
        guard ok(b, h, t) else { return .fail(.notPositive) }
        guard validQty(quantity) else { return .fail(.quantity) }
        return .one(tr("Triangular slab", .device), b * h / 2 * t * Double(quantity))
    }

    static func lShapedSlab(length: Double?, width: Double?, cutLength: Double?, cutWidth: Double?, thickness: Double?) -> ConcreteResult {
        guard let l = length, let w = width, let cl = cutLength, let cw = cutWidth, let t = thickness else { return .fail(.missing) }
        guard ok(l, w, cl, cw, t) else { return .fail(.notPositive) }
        guard cl < l, cw < w else { return .fail(.cutoutTooBig) }
        return .one(tr("L-shaped slab", .device), (l * w - cl * cw) * t)
    }

    /// Thickness changing evenly from one end to the other (the slab's own slope doesn't matter, only its thickness).
    static func variableSlab(length: Double?, width: Double?, thickness1: Double?, thickness2: Double?) -> ConcreteResult {
        guard let l = length, let w = width, let a = thickness1, let b = thickness2 else { return .fail(.missing) }
        guard ok(l, w, a, b) else { return .fail(.notPositive) }
        return .one(tr("Slab", .device), l * w * (a + b) / 2)
    }

    /// Openings and recesses in a rectangular slab: each is a rectangle in plan with its depth (nil = full depth).
    /// Overlapping openings come off once, at the deepest depth.
    static func slabWithOpenings(length l: Double, width w: Double, thickness t: Double, openings: [DepthRect]) -> ConcreteResult {
        var r = rectangularSlab(length: l, width: w, thickness: t)
        guard r.isValid else { return r }
        let slab = DepthRect(x: 0, y: 0, w: l, h: w, depth: t)
        var cut: [DepthRect] = []
        for o in openings {
            guard o.area > 0, o.depth > 0 else { return .fail(.notPositive) }
            guard o.clipped(to: slab).map({ abs($0.area - o.area) < 1e-9 }) == true else { return .fail(.openingOutside) }
            var c = o
            c.depth = min(o.depth, t)
            cut.append(c)
        }
        let d = depthIntegral(cut)
        if d > 0 { r.parts.append(ConcretePart(name: tr("Openings and recesses", .device), volume: -d)) }
        return r
    }

    // MARK: Footings

    enum Reference: String, CaseIterable, Codable { case outside, inside, centreline }

    /// Outside length and width of a rectangular ring (footing or wall) of width `b`, from any reference.
    static func ringOutside(_ ref: Reference, length: Double, width: Double, ring b: Double) -> (Double, Double) {
        switch ref {
        case .outside: return (length, width)
        case .inside: return (length + 2 * b, width + 2 * b)
        case .centreline: return (length + b, width + b)
        }
    }

    /// Plan area of a rectangular ring, corners counted once: Lo × Wo − (Lo − 2b)(Wo − 2b).
    static func ringArea(outsideLength lo: Double, outsideWidth wo: Double, ring b: Double) -> Double? {
        guard lo - 2 * b > 0, wo - 2 * b > 0 else { return nil }
        return lo * wo - (lo - 2 * b) * (wo - 2 * b)
    }

    static func stripFooting(length: Double?, width: Double?, depth: Double?, quantity: Int = 1) -> ConcreteResult {
        guard let l = length, let w = width, let d = depth else { return .fail(.missing) }
        guard ok(l, w, d) else { return .fail(.notPositive) }
        guard validQty(quantity) else { return .fail(.quantity) }
        return .one(tr("Strip footing", .device), l * w * d * Double(quantity))
    }

    /// `wallOffset`: when measuring the outside of the foundation wall, how far the footing sticks out past it.
    static func perimeterFooting(_ ref: Reference, length: Double?, width: Double?, footingWidth: Double?, depth: Double?,
                                 wallOffset: Double? = nil) -> ConcreteResult {
        guard var l = length, var w = width, let b = footingWidth, let d = depth else { return .fail(.missing) }
        guard ok(l, w, b, d) else { return .fail(.notPositive) }
        if let o = wallOffset, o > 0 { l += 2 * o; w += 2 * o }
        let (lo, wo) = ringOutside(wallOffset != nil ? .outside : ref, length: l, width: w, ring: b)
        guard let a = ringArea(outsideLength: lo, outsideWidth: wo, ring: b) else { return .fail(.perimeterTooSmall) }
        return .one(tr("Perimeter footing", .device), a * d)
    }

    enum PadShape: Equatable { case rectangle(Double, Double), circle(Double) }

    static func padFooting(_ shape: PadShape, depth: Double?, quantity: Int = 1) -> ConcreteResult {
        guard let d = depth else { return .fail(.missing) }
        let area: Double
        switch shape {
        case let .rectangle(a, b): guard ok(a, b, d) else { return .fail(.notPositive) }; area = a * b
        case let .circle(dia): guard ok(dia, d) else { return .fail(.notPositive) }; area = .pi * dia * dia / 4
        }
        guard validQty(quantity) else { return .fail(.quantity) }
        return .one(tr("Pad footing", .device), area * d * Double(quantity))
    }

    /// A pad that tapers evenly from a bottom rectangle to a top rectangle (exact prismoid formula).
    static func taperedPad(bottom: (Double, Double), top: (Double, Double), height h: Double, quantity: Int = 1) -> ConcreteResult {
        guard ok(bottom.0, bottom.1, top.0, top.1, h) else { return .fail(.notPositive) }
        let a1 = bottom.0 * bottom.1, a2 = top.0 * top.1
        let am = (bottom.0 + top.0) / 2 * (bottom.1 + top.1) / 2
        return .one(tr("Tapered pad", .device), h / 6 * (a1 + a2 + 4 * am) * Double(quantity))
    }

    /// Steps of footing, each its own length × width × depth, end to end (elevation changes alone add nothing).
    static func steppedFooting(_ steps: [(length: Double, width: Double, depth: Double)]) -> ConcreteResult {
        guard !steps.isEmpty else { return .fail(.missing) }
        var r = ConcreteResult()
        for (i, s) in steps.enumerated() {
            guard ok(s.length, s.width, s.depth) else { return .fail(.notPositive) }
            r.parts.append(ConcretePart(name: tr("Step {0}", .device, String(i + 1)), volume: s.length * s.width * s.depth))
        }
        return r
    }

    // MARK: Walls

    static func straightWall(length: Double?, height: Double?, thickness: Double?, quantity: Int = 1) -> ConcreteResult {
        guard let l = length, let h = height, let t = thickness else { return .fail(.missing) }
        guard ok(l, h, t) else { return .fail(.notPositive) }
        guard validQty(quantity) else { return .fail(.quantity) }
        return .one(tr("Wall", .device), l * h * t * Double(quantity))
    }

    static func rectangularFoundation(_ ref: Reference, length: Double?, width: Double?, height: Double?, thickness: Double?) -> ConcreteResult {
        guard let l = length, let w = width, let h = height, let t = thickness else { return .fail(.missing) }
        guard ok(l, w, h, t) else { return .fail(.notPositive) }
        let (lo, wo) = ringOutside(ref, length: l, width: w, ring: t)
        guard let a = ringArea(outsideLength: lo, outsideWidth: wo, ring: t) else { return .fail(.perimeterTooSmall) }
        return .one(tr("Foundation walls", .device), a * h)
    }

    /// Walls joined end to end with square corners (an open run: L, U, zigzag). Corners are counted once:
    /// lengths on the outside lose one thickness per corner, inside gain one, centreline is exact as is.
    static func connectedWalls(_ lengths: [Double], reference ref: Reference, height: Double?, thickness: Double?) -> ConcreteResult {
        guard let h = height, let t = thickness, !lengths.isEmpty else { return .fail(.missing) }
        guard ok(h, t), lengths.allSatisfy({ $0 > 0 }) else { return .fail(.notPositive) }
        let corners = Double(lengths.count - 1)
        let sum = lengths.reduce(0, +)
        let centre: Double
        switch ref {
        case .outside: centre = sum - corners * t
        case .inside: centre = sum + corners * t
        case .centreline: centre = sum
        }
        // Every piece must still be longer than the corner it shares.
        for (i, l) in lengths.enumerated() {
            let ends = Double((i > 0 ? 1 : 0) + (i < lengths.count - 1 ? 1 : 0))
            let c = ref == .outside ? l - ends * t / 2 : (ref == .inside ? l + ends * t / 2 : l)
            guard c > t / 2 else { return .fail(.perimeterTooSmall) }
        }
        return .one(tr("Walls", .device), centre * t * h)
    }

    /// Thickness changing evenly from bottom to top, constant height.
    static func taperedWall(length: Double?, height: Double?, topThickness: Double?, bottomThickness: Double?) -> ConcreteResult {
        guard let l = length, let h = height, let a = topThickness, let b = bottomThickness else { return .fail(.missing) }
        guard ok(l, h, a, b) else { return .fail(.notPositive) }
        return .one(tr("Tapered wall", .device), l * h * (a + b) / 2)
    }

    /// Openings on the wall face (x along the wall, y up from the bottom); depth nil or ≥ thickness = through.
    static func wallWithOpenings(length l: Double, height h: Double, thickness t: Double, openings: [DepthRect]) -> ConcreteResult {
        var r = straightWall(length: l, height: h, thickness: t)
        guard r.isValid else { return r }
        let face = DepthRect(x: 0, y: 0, w: l, h: h, depth: t)
        var cut: [DepthRect] = []
        for o in openings {
            guard o.area > 0, o.depth > 0 else { return .fail(.notPositive) }
            guard o.clipped(to: face).map({ abs($0.area - o.area) < 1e-9 }) == true else { return .fail(.openingOutside) }
            var c = o
            c.depth = min(o.depth, t)
            cut.append(c)
        }
        let d = depthIntegral(cut)
        guard d < l * h * t - 1e-9 else { return .fail(.openingTooBig) }
        if d > 0 { r.parts.append(ConcretePart(name: tr("Openings", .device), volume: -d)) }
        return r
    }

    // MARK: Stairs

    enum StairTop: String, CaseIterable, Codable { case tread, landing, floor }

    /// Concrete treads in a flight: the top walking surface is a concrete tread, a landing, or an existing floor.
    static func treads(risers: Int, top: StairTop) -> Int { top == .tread ? risers : risers - 1 }

    /// Solid steps on a level base: W × T × R × n(n + 1) / 2, plus an optional slab under the whole flight
    /// and an optional top landing (solid to the base, or a slab of its own thickness).
    static func solidStairs(treads n: Int, tread t: Double?, riser r: Double?, width w: Double?, base: Double = 0,
                            landing: (length: Double, thickness: Double?)? = nil) -> ConcreteResult {
        guard let t, let r, let w else { return .fail(.missing) }
        guard n >= 1, ok(t, r, w), base >= 0 else { return .fail(.stairs) }
        var res = ConcreteResult.one(tr("Steps", .device), w * t * r * Double(n * (n + 1)) / 2)
        let run = Double(n) * t
        if let land = landing {
            guard land.length > 0 else { return .fail(.stairs) }
            // Solid landing: full height of the flight (n risers, or one more when the landing is the top step).
            let solidHeight = Double(n + 1) * r
            let v = land.length * w * (land.thickness ?? solidHeight)
            res.parts.append(ConcretePart(name: tr("Landing", .device), volume: v))
        }
        if base > 0 {
            res.parts.append(ConcretePart(name: tr("Base under the steps", .device), volume: (run + (landing?.length ?? 0)) * w * base))
        }
        return res
    }

    /// Steps over compacted fill: the stepped outline minus the fill under a line `thickness` below the inside corners
    /// of the steps (measured square to the slope), with the same thickness under the top tread.
    static func stairsOverFill(treads n: Int, tread t: Double?, riser r: Double?, width w: Double?, thickness c: Double?) -> ConcreteResult {
        guard let t, let r, let w, let c else { return .fail(.missing) }
        guard n >= 2, ok(t, r, w, c) else { return .fail(.stairs) }
        let outer = t * r * Double(n * (n + 1)) / 2
        let m = r / t
        let drop = c * (1 + m * m).squareRoot()            // vertical drop of a line c below, square to the slope
        let top = Double(n) * r - c                          // fill stops c below the top tread
        let run = Double(n) * t
        // Fill region: under y = m·x − drop, under y = top, above y = 0, left of the back face x = run.
        let x0 = drop / m                                    // where the sloped line meets the base
        let xTop = (top + drop) / m                          // where it reaches the top level
        guard top > 0, x0 < run, xTop > x0 else { return .fail(.fill) }
        var fill: Double
        if xTop <= run {
            fill = top * (xTop - x0) / 2 + top * (run - xTop)
        } else {
            let yEnd = m * run - drop
            fill = yEnd * (run - x0) / 2
        }
        fill = max(0, fill)
        var res = ConcreteResult.one(tr("Steps (outline)", .device), outer * w)
        res.parts.append(ConcretePart(name: tr("Compacted fill", .device), volume: -fill * w))
        res.notes.append(tr("Concrete thickness measured square to the slope.", .device))
        return res
    }

    /// Suspended flight: a sloping waist slab plus the triangular steps sitting on it.
    /// `modules` is the number of rise-and-going steps modelled; `slopedLength` the waist's reference length along the slope.
    static func suspendedStairs(modules n: Int, tread t: Double?, riser r: Double?, width w: Double?, waist c: Double?,
                                slopedLength s: Double? = nil) -> ConcreteResult {
        guard let t, let r, let w, let c else { return .fail(.missing) }
        guard n >= 1, ok(t, r, w, c) else { return .fail(.stairs) }
        let length = s ?? (Double(n) * Double(n) * (t * t + r * r)).squareRoot()
        guard length > 0 else { return .fail(.stairs) }
        var res = ConcreteResult.one(tr("Waist slab", .device), length * c * w)
        res.parts.append(ConcretePart(name: tr("Steps", .device), volume: Double(n) * r * t * w / 2))
        res.notes.append(tr("Waist thickness measured square to the slope; ends cut plumb.", .device))
        return res
    }

    // MARK: Monolithic slab with thickened edges and interior strips

    enum Edge: String, CaseIterable, Codable { case north, east, south, west }

    struct Strip: Equatable {
        /// Plan rectangle (from the slab's south-west corner) and total depth from the top of the slab.
        var rect: DepthRect
    }

    /// Slab volume, then only the extra concrete under it: each strip adds (its depth − slab thickness) where it's under the
    /// slab and its full depth where it sticks out past the slab. Overlaps use the deepest strip once.
    static func monolithic(length l: Double?, width w: Double?, thickness t: Double?, edgeWidth b: Double?, edgeDepth d: Double?,
                           edges: Set<Edge> = Set(Edge.allCases), edgeOverrides: [Edge: (width: Double, depth: Double)] = [:],
                           interior: [Strip] = []) -> ConcreteResult {
        guard let l, let w, let t else { return .fail(.missing) }
        guard ok(l, w, t) else { return .fail(.notPositive) }
        var res = ConcreteResult.one(tr("Slab", .device), l * w * t)
        var strips: [DepthRect] = []
        for e in edges {
            let bw = edgeOverrides[e]?.width ?? b ?? 0, dd = edgeOverrides[e]?.depth ?? d ?? 0
            guard bw > 0, dd > 0 else { return .fail(.missing) }
            guard dd > t else { return .fail(.depthBelowSlab) }
            switch e {
            case .south: strips.append(DepthRect(x: 0, y: 0, w: l, h: bw, depth: dd))
            case .north: strips.append(DepthRect(x: 0, y: w - bw, w: l, h: bw, depth: dd))
            case .west: strips.append(DepthRect(x: 0, y: 0, w: bw, h: w, depth: dd))
            case .east: strips.append(DepthRect(x: l - bw, y: 0, w: bw, h: w, depth: dd))
            }
        }
        for s in interior {
            guard s.rect.area > 0 else { return .fail(.notPositive) }
            guard s.rect.depth > t else { return .fail(.depthBelowSlab) }
            strips.append(s.rect)
        }
        let slab = DepthRect(x: 0, y: 0, w: l, h: w, depth: 1)
        let under = strips.compactMap { $0.clipped(to: slab) }.map { r -> DepthRect in var x = r; x.depth -= t; return x }
        let extraUnder = depthIntegral(under)
        let outsideFull = depthIntegral(strips) - depthIntegral(strips.compactMap { $0.clipped(to: slab) })
        if extraUnder > 0 { res.parts.append(ConcretePart(name: tr("Thickened footings", .device), volume: extraUnder)) }
        if outsideFull > 1e-9 { res.parts.append(ConcretePart(name: tr("Footing past the slab", .device), volume: outsideFull)) }
        return res
    }

    // MARK: Piers and columns

    static func cylinder(diameter d: Double?, height h: Double?, quantity: Int = 1) -> ConcreteResult {
        guard let d, let h else { return .fail(.missing) }
        guard ok(d, h) else { return .fail(.notPositive) }
        guard validQty(quantity) else { return .fail(.quantity) }
        return .one(tr("Pier", .device), .pi * d * d / 4 * h * Double(quantity))
    }

    static func column(width a: Double?, depth b: Double?, height h: Double?, quantity: Int = 1) -> ConcreteResult {
        guard let a, let b, let h else { return .fail(.missing) }
        guard ok(a, b, h) else { return .fail(.notPositive) }
        guard validQty(quantity) else { return .fail(.quantity) }
        return .one(tr("Column", .device), a * b * h * Double(quantity))
    }

    /// Circular frustum: π h / 12 × (D1² + D1·D2 + D2²).
    static func frustum(_ d1: Double, _ d2: Double, height h: Double) -> Double {
        .pi * h / 12 * (d1 * d1 + d1 * d2 + d2 * d2)
    }

    /// A round shaft over a flared bell (or a tapered round base), in separate heights.
    static func belledPier(shaft d1: Double?, shaftHeight h1: Double?, bell d2: Double?, bellHeight h2: Double?, quantity: Int = 1) -> ConcreteResult {
        guard let d1, let h1, let d2, let h2 else { return .fail(.missing) }
        guard ok(d1, h1, d2, h2) else { return .fail(.notPositive) }
        guard validQty(quantity) else { return .fail(.quantity) }
        var r = ConcreteResult.one(tr("Shaft", .device), .pi * d1 * d1 / 4 * h1 * Double(quantity))
        r.parts.append(ConcretePart(name: tr("Bell", .device), volume: frustum(d1, d2, height: h2) * Double(quantity)))
        return r
    }

    static func columnOnPad(column c: Double?, columnHeight hc: Double?, pad f: Double?, padThickness tf: Double?, quantity: Int = 1) -> ConcreteResult {
        guard let c, let hc, let f, let tf else { return .fail(.missing) }
        guard ok(c, hc, f, tf) else { return .fail(.notPositive) }
        var r = ConcreteResult.one(tr("Column", .device), c * c * hc * Double(quantity))
        r.parts.append(ConcretePart(name: tr("Pad", .device), volume: f * f * tf * Double(quantity)))
        return r
    }

    enum Post: Equatable { case round(Double), rectangle(Double, Double) }

    /// A round hole with concrete. `holeDepth` may include gravel at the bottom (taken off once); a post set in it
    /// takes off only its embedded part.
    static func postHole(diameter d: Double?, holeDepth h: Double?, gravel g: Double = 0, post: Post? = nil, embedded e: Double? = nil,
                         quantity: Int = 1) -> ConcreteResult {
        guard let d, let h else { return .fail(.missing) }
        guard ok(d, h), g >= 0 else { return .fail(.notPositive) }
        guard g < h else { return .fail(.gravel) }
        guard validQty(quantity) else { return .fail(.quantity) }
        let concreteDepth = h - g
        var r = ConcreteResult.one(tr("Concrete", .device), .pi * d * d / 4 * concreteDepth * Double(quantity))
        if let post {
            let depth = e ?? concreteDepth
            guard depth > 0 else { return .fail(.notPositive) }
            guard depth <= concreteDepth + 1e-9 else { return .fail(.postTooDeep) }
            let area: Double
            switch post {
            case .round(let p): guard p < d else { return .fail(.postTooWide) }; area = .pi * p * p / 4
            case let .rectangle(a, b): guard (a * a + b * b).squareRoot() < d else { return .fail(.postTooWide) }; area = a * b
            }
            r.parts.append(ConcretePart(name: tr("Post", .device), volume: -area * depth * Double(quantity)))
        }
        return r
    }

    // MARK: Waste, ordering, bags

    struct Totals: Equatable {
        var net: Double
        var wastePercent: Double
        var waste: Double { net * wastePercent / 100 }
        var required: Double { net + waste }
    }

    /// Waste applies once, to the combined net volume.
    static func totals(nets: [Double], wastePercent: Double) -> Totals? {
        guard wastePercent >= 0, nets.allSatisfy({ $0 >= 0 && $0.isFinite }) else { return nil }
        return Totals(net: nets.reduce(0, +), wastePercent: wastePercent)
    }

    /// Rounds up to the supplier's increment (and minimum), without an extra increment from floating-point noise.
    static func supplierOrder(required: Double, increment: Double, minimum: Double = 0) -> Double? {
        guard increment > 0, required >= 0 else { return nil }
        let steps = (required / increment * (1 - 1e-12) - 1e-9).rounded(.up)
        return max(minimum, max(0, steps) * increment)
    }

    /// Truck loads for an order, and what's left for the last load.
    static func loads(order: Double, truck: Double) -> (loads: Int, last: Double)? {
        guard truck > 0, order > 0 else { return nil }
        let n = Int((order / truck - 1e-9).rounded(.up))
        return (n, order - Double(n - 1) * truck)
    }

    struct BagPreset: Identifiable, Equatable {
        var id: String { name }
        var name: String
        /// Litres of placed concrete per bag.
        var yieldLitres: Double
        /// True when this is the manufacturer's published yield; false for a typical figure to check on the bag.
        var published: Bool
    }

    static let bagPresets: [BagPreset] = [
        BagPreset(name: "SAKRETE Concrete Mix 30 kg", yieldLitres: 14, published: true),
        BagPreset(name: "80 lb", yieldLitres: 0.60 * 28.316846592, published: false),
        BagPreset(name: "60 lb", yieldLitres: 0.45 * 28.316846592, published: false),
        BagPreset(name: "40 lb", yieldLitres: 0.30 * 28.316846592, published: false),
    ]

    /// Whole bags, always rounded up.
    static func bags(requiredCubicInches v: Double, yieldLitres y: Double) -> Int? {
        guard y > 0, v >= 0, v.isFinite else { return nil }
        return Int((ConcreteUnits.litres(v) / y - 1e-9).rounded(.up))
    }
}
