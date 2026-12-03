import Foundation

// Roof Builder: one roof model shared by every roof screen.
// The roof is built from the building and its pitches as real 3-D planes: points (x along the building length,
// y across the width, z up from the top of the side-1 wall plate), planes with stable ids (A, B, C…) and
// edges (ridge, hip, eave, rake). Plan, section and 3-D drawings, areas and lengths all come from these same points.
// Lengths in inches, areas in square inches. Nothing is rounded here.

enum RoofTemplate: String, Codable, CaseIterable, Identifiable {
    case gable, shed, asymGable, hip, pyramid
    /// Drawn by hand or traced on a blueprint.
    case custom
    /// A gable with a wing (T, or L when flush with an end), and with wings both sides.
    case wing, crossGable
    case gambrel, mansard, butterfly
    var id: String { rawValue }
    /// The shapes built from dimensions.
    static var shapes: [RoofTemplate] { [.gable, .shed, .asymGable, .hip, .pyramid, .wing, .crossGable, .gambrel, .mansard, .butterfly] }
    /// Shapes with framing worked out (the others give geometry and materials).
    var framed: Bool { [.gable, .shed, .asymGable, .hip, .pyramid].contains(self) }
}

/// What you enter for a roof. Each template only uses the inputs it needs.
struct RoofInputs: Codable, Equatable {
    var template: RoofTemplate = .gable
    var length: Double?
    var width: Double?
    /// Rise per 12 of run. Side 1 (gable, shed, hips) or both sides when the template has one pitch.
    var pitch: Double?
    /// Asymmetrical gable: the other side's pitch.
    var pitch2: Double?
    /// Asymmetrical gable: how much higher the side-2 wall plate is (negative if lower).
    var plateDifference: Double = 0
    /// Level overhangs. Eaves: side 1 (y = 0) and side 2. Gable / rake ends: end 1 (x = 0) and end 2.
    /// Hip and pyramid roofs use eave 1 on every side.
    var eave1: Double = 0
    var eave2: Double = 0
    var gable1: Double = 0
    var gable2: Double = 0
    /// Single slope: the pitch comes from the front (low) and back (high) wall heights over the depth.
    var pitchFromWalls = false
    var frontHeight: Double?
    var backHeight: Double?
    /// Skylights, chimneys…: rectangles on the sloped surface of a plane.
    var openings: [RoofOpening] = []
    /// Where the roof meets a wall (for wall flashing), measured along it.
    var wallFlashing: Double = 0
    /// Custom roofs: the traced points, lines and planes.
    var traced: TracedRoof?
    /// Dormers on a gable or single-slope roof.
    var dormers: [RoofDormer] = []
    /// Wing roofs: the wing's width, how far it sticks out, and where it starts along the main roof (nil: centred).
    var wingWidth: Double?
    var wingLength: Double?
    var wingOffset: Double?
    /// Gambrel and mansard: level run of the steep lower slopes, from the walls.
    var breakRun: Double?

    /// The pitch used: typed, or from the two wall heights (rise per 12 of the outside-to-outside depth).
    var effectivePitch: Double? {
        guard template == .shed, pitchFromWalls else { return pitch }
        guard let f = frontHeight, let b = backHeight, let w = width, w > 0 else { return nil }
        return 12 * (b - f) / w
    }
}

enum RoofEdgeKind: String, Codable, CaseIterable {
    case ridge, hip, valley, eave, rake, high
    /// Where the slope changes (gambrel, mansard).
    case breakLine
}

struct RoofPoint: Equatable, Codable {
    var x, y, z: Double
    static func - (a: RoofPoint, b: RoofPoint) -> RoofPoint { RoofPoint(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    var length: Double { (x * x + y * y + z * z).squareRoot() }
    var planLength: Double { (x * x + y * y).squareRoot() }
}

struct RoofEdge: Equatable, Identifiable {
    let id: String
    let kind: RoofEdgeKind
    let a: Int, b: Int
}

struct RoofPlane: Equatable, Identifiable {
    /// "A", "B"… always in the same order for a template (side 1 first, then going around).
    let id: String
    let pitch: Double
    /// The plane to its outside edge, overhangs included (point indexes, in order around the plane).
    let outline: [Int]
    /// The same plane cut at the wall lines (no overhangs).
    let walls: [RoofPoint]
}

enum RoofIssue2: String, Equatable {
    case missing = "Enter the measurements to see the roof."
    case negative = "Measurements can't be negative."
    case zero = "Length and width must be more than 0."
    case flatGable = "A gable roof needs a pitch on at least one side."
    case noRidge = "These pitches and wall heights don't meet over the building. Check the pitches and the wall plate difference."
    case square = "A pyramid roof is square: one width for every side."
    case hipEndsTooFlat = "The ends are too flat for this length: the hips would cross before the ridge."
    case wingTooHigh = "The wing's ridge comes out higher than the main ridge: make the wing narrower or flatter."
    case wingOutside = "The wing has to sit within the main roof's length."
    case wingOverhangFlush = "Overhangs on a wing flush with an end (an L) aren't worked out: set them to 0, or move the wing in."
    case breakTooWide = "The lower slopes are wider than half the building."
    case traceProblems = "The traced roof isn't finished: see the checks."
    case backLower = "The back wall must be the high one: it's lower than the front wall."
}

struct RoofModel: Equatable {
    let inputs: RoofInputs
    /// Building as used (a hip roof's ridge runs along the longer side).
    let length: Double, width: Double
    let points: [RoofPoint]
    let planes: [RoofPlane]
    let edges: [RoofEdge]
    /// Gable roofs: where the ridge is, measured level from wall 1, and how high above the side-1 plate.
    let ridgeOffset: Double
    let ridgeHeight: Double
    /// Parts of a plane covered by something sitting on it (a dormer): not roofed twice.
    var cutouts: [RoofCutout] = []

    func outline(_ p: RoofPlane) -> [RoofPoint] { p.outline.map { points[$0] } }
    /// A plane's sloped area less what dormers cover on it.
    func netArea(_ p: RoofPlane) -> Double { area(p) - cutouts.filter { $0.plane == p.id }.reduce(0) { $0 + Self.area($1.polygon) } }

    /// True area of a flat polygon in 3-D (works for any shape and slope).
    static func area(_ pts: [RoofPoint]) -> Double {
        guard pts.count >= 3 else { return 0 }
        var nx = 0.0, ny = 0.0, nz = 0.0
        for i in pts.indices {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            nx += (a.y - b.y) * (a.z + b.z)
            ny += (a.z - b.z) * (a.x + b.x)
            nz += (a.x - b.x) * (a.y + b.y)
        }
        return 0.5 * (nx * nx + ny * ny + nz * nz).squareRoot()
    }

    static func planArea(_ pts: [RoofPoint]) -> Double { area(pts.map { RoofPoint(x: $0.x, y: $0.y, z: 0) }) }

    /// Sloped area of a plane, overhangs included.
    func area(_ p: RoofPlane) -> Double { Self.area(outline(p)) }
    /// Sloped area of a plane to the wall lines.
    func wallArea(_ p: RoofPlane) -> Double { Self.area(p.walls) }

    var totalArea: Double { planes.reduce(0) { $0 + area($1) } - cutouts.reduce(0) { $0 + Self.area($1.polygon) } }
    var totalWallArea: Double { planes.reduce(0) { $0 + wallArea($1) } }
    /// Level (plan) area covered by the roof, overhangs included.
    var planArea: Double { planes.reduce(0) { $0 + Self.planArea(outline($1)) } }
    var footprint: Double { length * width }

    func edgeLength(_ e: RoofEdge) -> Double { (points[e.b] - points[e.a]).length }
    func total(_ kind: RoofEdgeKind) -> Double { edges.filter { $0.kind == kind }.reduce(0) { $0 + edgeLength($1) } }
    func count(_ kind: RoofEdgeKind) -> Int { edges.filter { $0.kind == kind && edgeLength($0) > 1e-9 }.count }

    /// Common rafter of plane `id`: level run from the wall line to the ridge (or hip apex) and its rise.
    struct Rafter: Equatable { let run, rise, length, angle: Double }
    func commonRafter(_ id: String) -> Rafter? {
        guard let p = planes.first(where: { $0.id == id }) else { return nil }
        let s = p.pitch / 12
        let run: Double
        switch inputs.template {
        case .gable, .asymGable: run = id == "A" ? ridgeOffset : width - ridgeOffset
        case .shed: run = width
        case .hip, .pyramid: run = ["B", "D"].contains(id) ? (hipEndRun ?? min(length, width) / 2) : min(length, width) / 2
        case .custom, .wing, .crossGable, .gambrel, .mansard, .butterfly: return nil
        }
        let rise = run * s
        return Rafter(run: run, rise: rise, length: (run * run + rise * rise).squareRoot(), angle: atan(s) * 180 / .pi)
    }

    /// Hip rafter from a wall corner to the ridge (equal pitches, square corners): theoretical centreline.
    var hipRafter: Rafter? {
        guard inputs.template == .hip || inputs.template == .pyramid else { return nil }
        let c = min(length, width) / 2
        let rise = ridgeHeight
        let e = hipEndRun ?? c
        let run = (c * c + e * e).squareRoot()
        return Rafter(run: run, rise: rise, length: (run * run + rise * rise).squareRoot(), angle: atan2(rise, run) * 180 / .pi)
    }

    // MARK: Building the roof

    static func make(_ i: RoofInputs) -> (RoofModel?, RoofIssue2?) {
        switch i.template {
        case .wing: return wing(i, both: false)
        case .crossGable: return wing(i, both: true)
        case .gambrel: return gambrel(i)
        case .mansard: return mansard(i)
        case .butterfly: return butterfly(i)
        default: break
        }
        if i.template == .custom {
            guard let t = i.traced else { return (nil, .missing) }
            let r = t.solve()
            let m = r.model, problems = r.problems
            return (problems.isEmpty ? m : nil, problems.isEmpty ? nil : .traceProblems)
        }
        let square = i.template == .pyramid
        guard let L0 = square ? i.width : i.length, let W0 = i.width, let p1 = i.effectivePitch else { return (nil, .missing) }
        if i.template == .shed && i.pitchFromWalls, (i.frontHeight ?? 0) < 0 || (i.backHeight ?? 0) < 0 { return (nil, .negative) }
        if p1 < 0 && i.template == .shed && i.pitchFromWalls { return (nil, .backLower) }
        if i.template == .asymGable && i.pitch2 == nil { return (nil, .missing) }
        let p2 = i.template == .asymGable ? (i.pitch2 ?? 0) : p1
        guard L0 >= 0, W0 >= 0, p1 >= 0, p2 >= 0, i.eave1 >= 0, i.eave2 >= 0, i.gable1 >= 0, i.gable2 >= 0 else { return (nil, .negative) }
        guard L0 > 0, W0 > 0 else { return (nil, .zero) }
        switch i.template {
        case .gable, .asymGable:
            let (m, issue) = gable(i, L0, W0, p1, p2)
            return (m?.addingDormers(), issue)
        case .shed: return (shed(i, L0, W0, p1).addingDormers(), nil)
        case .hip: return hip(i, L0, W0, p1, ends: i.pitch2 ?? p1)
        case .pyramid: return hip(i, L0, W0, p1, ends: p1)
        case .custom, .wing, .crossGable, .gambrel, .mansard, .butterfly: return (nil, .missing)
        }
    }

    private static func gable(_ i: RoofInputs, _ L: Double, _ W: Double, _ p1: Double, _ p2: Double) -> (RoofModel?, RoofIssue2?) {
        let s1 = p1 / 12, s2 = p2 / 12
        let d = i.template == .asymGable ? i.plateDifference : 0
        guard s1 + s2 > 0 else { return (nil, .flatGable) }
        // Both slopes reach the same ridge height: r·s1 = d + (W − r)·s2.
        let r = (d + W * s2) / (s1 + s2)
        guard r > 1e-9, r < W - 1e-9 else { return (nil, .noRidge) }
        let zr = r * s1
        let x0 = -i.gable1, x1 = L + i.gable2
        let yA = -i.eave1, zA = -i.eave1 * s1
        let yB = W + i.eave2, zB = d - i.eave2 * s2
        let pts = [
            RoofPoint(x: x0, y: yA, z: zA), RoofPoint(x: x1, y: yA, z: zA),     // 0, 1: eave side 1
            RoofPoint(x: x1, y: r, z: zr), RoofPoint(x: x0, y: r, z: zr),       // 2, 3: ridge
            RoofPoint(x: x1, y: yB, z: zB), RoofPoint(x: x0, y: yB, z: zB),     // 4, 5: eave side 2
        ]
        let a = RoofPlane(id: "A", pitch: p1, outline: [0, 1, 2, 3],
                          walls: [RoofPoint(x: 0, y: 0, z: 0), RoofPoint(x: L, y: 0, z: 0), RoofPoint(x: L, y: r, z: zr), RoofPoint(x: 0, y: r, z: zr)])
        let b = RoofPlane(id: "B", pitch: p2, outline: [3, 2, 4, 5],
                          walls: [RoofPoint(x: 0, y: r, z: zr), RoofPoint(x: L, y: r, z: zr), RoofPoint(x: L, y: W, z: d), RoofPoint(x: 0, y: W, z: d)])
        let edges = [
            RoofEdge(id: "R1", kind: .ridge, a: 3, b: 2),
            RoofEdge(id: "E1", kind: .eave, a: 0, b: 1), RoofEdge(id: "E2", kind: .eave, a: 5, b: 4),
            RoofEdge(id: "K1", kind: .rake, a: 0, b: 3), RoofEdge(id: "K2", kind: .rake, a: 1, b: 2),
            RoofEdge(id: "K3", kind: .rake, a: 5, b: 3), RoofEdge(id: "K4", kind: .rake, a: 4, b: 2),
        ]
        return (RoofModel(inputs: i, length: L, width: W, points: pts, planes: [a, b], edges: edges, ridgeOffset: r, ridgeHeight: zr), nil)
    }

    private static func shed(_ i: RoofInputs, _ L: Double, _ W: Double, _ p: Double) -> RoofModel {
        let s = p / 12
        let x0 = -i.gable1, x1 = L + i.gable2
        let y0 = -i.eave1, y1 = W + i.eave2
        let pts = [RoofPoint(x: x0, y: y0, z: y0 * s), RoofPoint(x: x1, y: y0, z: y0 * s),
                   RoofPoint(x: x1, y: y1, z: y1 * s), RoofPoint(x: x0, y: y1, z: y1 * s)]
        let a = RoofPlane(id: "A", pitch: p, outline: [0, 1, 2, 3],
                          walls: [RoofPoint(x: 0, y: 0, z: 0), RoofPoint(x: L, y: 0, z: 0), RoofPoint(x: L, y: W, z: W * s), RoofPoint(x: 0, y: W, z: W * s)])
        let edges = [RoofEdge(id: "E1", kind: .eave, a: 0, b: 1), RoofEdge(id: "T1", kind: .high, a: 3, b: 2),
                     RoofEdge(id: "K1", kind: .rake, a: 0, b: 3), RoofEdge(id: "K2", kind: .rake, a: 1, b: 2)]
        return RoofModel(inputs: i, length: L, width: W, points: pts, planes: [a], edges: edges, ridgeOffset: W, ridgeHeight: W * s)
    }

    /// Four sides, the ends at their own pitch if given. One overhang on the sides; on the ends the overhang is
    /// set so the fascia stays level all around (side overhang × side pitch ÷ end pitch), so every hip passes over its corner.
    private static func hip(_ i: RoofInputs, _ L0: Double, _ W0: Double, _ p: Double, ends pe: Double) -> (RoofModel?, RoofIssue2?) {
        let swap = W0 > L0                          // the ridge runs along the longer side
        let L = max(L0, W0), W = min(L0, W0)
        let s = p / 12, se = pe / 12
        guard s > 0, se > 0 else { return (nil, .flatGable) }
        let o = i.eave1, c = W / 2, zr = c * s, ze = -o * s
        let e = zr / se, oe = o * s / se
        guard L - 2 * e > -1e-9 else { return (nil, .hipEndsTooFlat) }
        func pt(_ x: Double, _ y: Double, _ z: Double) -> RoofPoint { swap ? RoofPoint(x: y, y: x, z: z) : RoofPoint(x: x, y: y, z: z) }
        let pts = [
            pt(-oe, -o, ze), pt(L + oe, -o, ze), pt(L + oe, W + o, ze), pt(-oe, W + o, ze),   // 0–3 eave corners
            pt(e, c, zr), pt(L - e, c, zr),                                                  // 4, 5 ridge ends (one point on a pyramid)
        ]
        func walls(_ q: [(Double, Double, Double)]) -> [RoofPoint] { q.map { pt($0.0, $0.1, $0.2) } }
        let pyramid = abs(L - 2 * e) < 1e-9
        let planes = [
            RoofPlane(id: "A", pitch: p, outline: pyramid ? [0, 1, 4] : [0, 1, 5, 4],
                      walls: walls(pyramid ? [(0, 0, 0), (L, 0, 0), (e, c, zr)] : [(0, 0, 0), (L, 0, 0), (L - e, c, zr), (e, c, zr)])),
            RoofPlane(id: "B", pitch: pe, outline: [1, 2, 5], walls: walls([(L, 0, 0), (L, W, 0), (L - e, c, zr)])),
            RoofPlane(id: "C", pitch: p, outline: pyramid ? [2, 3, 4] : [2, 3, 4, 5],
                      walls: walls(pyramid ? [(L, W, 0), (0, W, 0), (e, c, zr)] : [(L, W, 0), (0, W, 0), (e, c, zr), (L - e, c, zr)])),
            RoofPlane(id: "D", pitch: pe, outline: [3, 0, 4], walls: walls([(0, W, 0), (0, 0, 0), (e, c, zr)])),
        ]
        var edges = [
            RoofEdge(id: "H1", kind: .hip, a: 0, b: 4), RoofEdge(id: "H2", kind: .hip, a: 1, b: 5),
            RoofEdge(id: "H3", kind: .hip, a: 2, b: 5), RoofEdge(id: "H4", kind: .hip, a: 3, b: 4),
            RoofEdge(id: "E1", kind: .eave, a: 0, b: 1), RoofEdge(id: "E2", kind: .eave, a: 1, b: 2),
            RoofEdge(id: "E3", kind: .eave, a: 2, b: 3), RoofEdge(id: "E4", kind: .eave, a: 3, b: 0),
        ]
        if !pyramid { edges.insert(RoofEdge(id: "R1", kind: .ridge, a: 4, b: 5), at: 0) }
        var inputs = i
        inputs.eave2 = i.eave1; inputs.gable1 = oe; inputs.gable2 = oe
        return (RoofModel(inputs: inputs, length: swap ? W : L, width: swap ? L : W, points: pts, planes: planes, edges: edges,
                          ridgeOffset: c, ridgeHeight: zr), nil)
    }

    /// Ends' level run on a hip roof (where the hips meet the ridge, from the end walls).
    var hipEndRun: Double? {
        guard inputs.template == .hip || inputs.template == .pyramid, let b = planes.first(where: { $0.id == "B" }), b.pitch > 0 else { return nil }
        return ridgeHeight / (b.pitch / 12)
    }
    var unequalHip: Bool { (inputs.template == .hip) && planes.count == 4 && abs(planes[0].pitch - planes[1].pitch) > 1e-9 }
}

// MARK: - Quick material estimates

/// Settings for the quick estimate. Coverage numbers are the product's: check the package.
struct RoofMaterialSettings: Codable, Equatable {
    var sheetWidth: Double = 48
    var sheetLength: Double = 96
    var sheetWaste: Double = 10            // %
    var bundlesPerSquare: Double = 3
    var shingleWaste: Double = 10          // %
    /// Starter strip: length one bundle covers (0 = not counted). Along the eaves, and the rakes if chosen.
    var starterPerBundle: Double = 0
    var starterOnRakes = false
    /// Hip and ridge cap: length one bundle covers (0 = not counted).
    var capPerBundle: Double = 0
    /// Drip edge: piece length and overlap between pieces (0 piece = not counted).
    var dripLength: Double = 120
    var dripOverlap: Double = 0
    var dripOnRakes = true
}

struct RoofMaterials: Equatable {
    let area: Double              // sq in, sloped
    let squares: Double           // 100 ft² each
    let sheetsMinimum: Int        // area ÷ sheet, rounded up
    let sheets: Int               // with waste
    let fieldBundles: Int
    let starterLength: Double
    let starterBundles: Int?
    let capLength: Double
    let capBundles: Int?
    let dripLength: Double
    let dripPieces: Int?

    static func up(_ x: Double) -> Int { Int((x - 1e-9).rounded(.up)) }

    /// Edge lengths are listed one by one: each drip edge run starts with a new piece.
    static func make(area: Double, eaves: [Double], rakes: [Double], ridges: Double, hips: Double, _ m: RoofMaterialSettings) -> RoofMaterials? {
        guard area > 0, m.sheetWidth > 0, m.sheetLength > 0, m.sheetWaste >= 0, m.shingleWaste >= 0, m.bundlesPerSquare > 0 else { return nil }
        let sheet = m.sheetWidth * m.sheetLength
        let squares = area / 14_400
        let eaveTotal = eaves.reduce(0, +), rakeTotal = rakes.reduce(0, +)
        let starter = eaveTotal + (m.starterOnRakes ? rakeTotal : 0)
        let cap = ridges + hips
        let dripEdges = eaves + (m.dripOnRakes ? rakes : [])
        let cover = m.dripLength - m.dripOverlap
        // n pieces with overlaps cover n·L − (n − 1)·overlap.
        let pieces: Int? = m.dripLength > 0 && cover > 0
            ? dripEdges.filter { $0 > 1e-9 }.reduce(0) { $0 + max(1, up(($1 - m.dripOverlap) / cover)) } : nil
        return RoofMaterials(
            area: area, squares: squares,
            sheetsMinimum: up(area / sheet),
            sheets: up(area * (1 + m.sheetWaste / 100) / sheet),
            fieldBundles: up(squares * (1 + m.shingleWaste / 100) * m.bundlesPerSquare),
            starterLength: starter, starterBundles: m.starterPerBundle > 0 ? up(starter / m.starterPerBundle) : nil,
            capLength: cap, capBundles: m.capPerBundle > 0 ? up(cap / m.capPerBundle) : nil,
            dripLength: dripEdges.reduce(0, +), dripPieces: pieces)
    }

    static func make(_ roof: RoofModel, _ m: RoofMaterialSettings) -> RoofMaterials? {
        func lengths(_ k: RoofEdgeKind) -> [Double] { roof.edges.filter { $0.kind == k }.map { roof.edgeLength($0) } }
        return make(area: roof.totalArea, eaves: lengths(.eave), rakes: lengths(.rake), ridges: roof.total(.ridge), hips: roof.total(.hip), m)
    }
}

// MARK: - Saved roof projects

struct RoofProject: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var created = Date()
    var modified = Date()
    var inputs = RoofInputs()
    /// Different overhang on each eave / each gable end.
    var splitEaves = false
    var splitGables = false
    /// How it's framed (lumber, ridge, birdsmouth, spacing, stock).
    var framing = FramingDetail()
    /// Drawings imported for this roof (originals kept).
    var blueprints: [RoofBlueprint] = []
    /// Truss layout and the approved schedule.
    var trusses = TrussPlan()

    init(name: String, inputs: RoofInputs = RoofInputs()) {
        self.name = name
        self.inputs = inputs
    }
}

// Saved projects keep opening after later updates add fields: anything missing takes its default.
extension RoofInputs {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = RoofInputs()
        template = (try? c.decodeIfPresent(RoofTemplate.self, forKey: .template)) ?? d.template
        length = try c.decodeIfPresent(Double.self, forKey: .length)
        width = try c.decodeIfPresent(Double.self, forKey: .width)
        pitch = try c.decodeIfPresent(Double.self, forKey: .pitch)
        pitch2 = try c.decodeIfPresent(Double.self, forKey: .pitch2)
        plateDifference = try c.decodeIfPresent(Double.self, forKey: .plateDifference) ?? 0
        eave1 = try c.decodeIfPresent(Double.self, forKey: .eave1) ?? 0
        eave2 = try c.decodeIfPresent(Double.self, forKey: .eave2) ?? 0
        gable1 = try c.decodeIfPresent(Double.self, forKey: .gable1) ?? 0
        gable2 = try c.decodeIfPresent(Double.self, forKey: .gable2) ?? 0
        pitchFromWalls = try c.decodeIfPresent(Bool.self, forKey: .pitchFromWalls) ?? false
        frontHeight = try c.decodeIfPresent(Double.self, forKey: .frontHeight)
        backHeight = try c.decodeIfPresent(Double.self, forKey: .backHeight)
        openings = (try? c.decodeIfPresent([RoofOpening].self, forKey: .openings)) ?? []
        wallFlashing = (try? c.decodeIfPresent(Double.self, forKey: .wallFlashing)) ?? 0
        traced = try? c.decodeIfPresent(TracedRoof.self, forKey: .traced)
        wingWidth = try? c.decodeIfPresent(Double.self, forKey: .wingWidth)
        wingLength = try? c.decodeIfPresent(Double.self, forKey: .wingLength)
        wingOffset = try? c.decodeIfPresent(Double.self, forKey: .wingOffset)
        breakRun = try? c.decodeIfPresent(Double.self, forKey: .breakRun)
        dormers = (try? c.decodeIfPresent([RoofDormer].self, forKey: .dormers)) ?? []
    }
}

extension RoofProject {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        modified = try c.decodeIfPresent(Date.self, forKey: .modified) ?? Date()
        inputs = try c.decodeIfPresent(RoofInputs.self, forKey: .inputs) ?? RoofInputs()
        splitEaves = try c.decodeIfPresent(Bool.self, forKey: .splitEaves) ?? false
        splitGables = try c.decodeIfPresent(Bool.self, forKey: .splitGables) ?? false
        framing = (try? c.decodeIfPresent(FramingDetail.self, forKey: .framing)) ?? FramingDetail()
        blueprints = (try? c.decodeIfPresent([RoofBlueprint].self, forKey: .blueprints)) ?? []
        trusses = (try? c.decodeIfPresent(TrussPlan.self, forKey: .trusses)) ?? TrussPlan()
    }
}

/// A rectangle cut out of a roof plane, measured on the sloped surface: across from the plane's left eave corner
/// (looking up the slope) and up the slope from the eave.
struct RoofOpening: Codable, Equatable, Identifiable {
    var id = UUID()
    var plane = "A"
    var width: Double = 0
    var height: Double = 0
    var fromLeft: Double = 0
    var fromEave: Double = 0
}

extension RoofModel {
    /// Openings that sit on a plane of this roof, with a size.
    var openings: [RoofOpening] {
        inputs.openings.filter { o in o.width > 0 && o.height > 0 && planes.contains { $0.id == o.plane } }
    }
    /// Sloped area of the openings that are inside their plane.
    var openingArea: Double {
        openings.reduce(0) { sum, o in
            guard let f = RoofPlaneFrame(self, o.plane) else { return sum }
            return sum + RoofGeometry2D.area(RoofGeometry2D.clip(f.polygon, u0: o.fromLeft, u1: o.fromLeft + o.width, v0: o.fromEave, v1: o.fromEave + o.height))
        }
    }
    var netArea: Double { totalArea - openingArea }
}
