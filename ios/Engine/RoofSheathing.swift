import Foundation

// Roof surface layouts in true sloped coordinates: each plane is unfolded flat (u along the eave, v up the slope),
// so panels, sheets and metal panels are laid out on the real surface, not on the plan.

typealias UV = (u: Double, v: Double)

enum RoofGeometry2D {
    /// Shoelace area of a flat polygon.
    static func area(_ p: [UV]) -> Double {
        guard p.count >= 3 else { return 0 }
        var a = 0.0
        for i in p.indices { let q = p[(i + 1) % p.count]; a += p[i].u * q.v - q.u * p[i].v }
        return abs(a) / 2
    }

    /// A point inside (or on) a simple polygon, by crossings.
    static func inside(_ p: UV, _ poly: [UV]) -> Bool {
        guard poly.count >= 3 else { return false }
        // On an edge counts as inside.
        for i in poly.indices {
            let a = poly[i], b = poly[(i + 1) % poly.count]
            let cross = (b.u - a.u) * (p.v - a.v) - (b.v - a.v) * (p.u - a.u)
            if abs(cross) < 1e-6, p.u >= min(a.u, b.u) - 1e-6, p.u <= max(a.u, b.u) + 1e-6, p.v >= min(a.v, b.v) - 1e-6, p.v <= max(a.v, b.v) + 1e-6 { return true }
        }
        var c = false
        var j = poly.count - 1
        for i in poly.indices {
            let a = poly[i], b = poly[j]
            if (a.v > p.v) != (b.v > p.v), p.u < (b.u - a.u) * (p.v - a.v) / (b.v - a.v) + a.u { c.toggle() }
            j = i
        }
        return c
    }

    /// A convex or simple polygon clipped to a rectangle (Sutherland–Hodgman).
    static func clip(_ poly: [UV], u0: Double, u1: Double, v0: Double, v1: Double) -> [UV] {
        func cut(_ pts: [UV], _ inside: (UV) -> Bool, _ hit: (UV, UV) -> UV) -> [UV] {
            guard !pts.isEmpty else { return [] }
            var out: [UV] = []
            for i in pts.indices {
                let a = pts[i], b = pts[(i + 1) % pts.count]
                let ia = inside(a), ib = inside(b)
                if ia { out.append(a) }
                if ia != ib { out.append(hit(a, b)) }
            }
            return out
        }
        func atU(_ u: Double) -> (UV, UV) -> UV { { a, b in let t = (u - a.u) / (b.u - a.u); return (u, a.v + t * (b.v - a.v)) } }
        func atV(_ v: Double) -> (UV, UV) -> UV { { a, b in let t = (v - a.v) / (b.v - a.v); return (a.u + t * (b.u - a.u), v) } }
        var p = cut(poly, { $0.u >= u0 - 1e-9 }, atU(u0))
        p = cut(p, { $0.u <= u1 + 1e-9 }, atU(u1))
        p = cut(p, { $0.v >= v0 - 1e-9 }, atV(v0))
        p = cut(p, { $0.v <= v1 + 1e-9 }, atV(v1))
        // Drop repeated points.
        var clean: [UV] = []
        for q in p where clean.last.map({ abs($0.u - q.u) > 1e-7 || abs($0.v - q.v) > 1e-7 }) ?? true { clean.append(q) }
        if clean.count > 1, let f = clean.first, let l = clean.last, abs(f.u - l.u) < 1e-7, abs(f.v - l.v) < 1e-7 { clean.removeLast() }
        return clean
    }

    static func bounds(_ p: [UV]) -> (u0: Double, u1: Double, v0: Double, v1: Double) {
        (p.map(\.u).min() ?? 0, p.map(\.u).max() ?? 0, p.map(\.v).min() ?? 0, p.map(\.v).max() ?? 0)
    }
}

/// A roof plane unfolded flat: u along its eave (left to right looking up the slope), v up the slope, 0 at the eave.
struct RoofPlaneFrame {
    let id: String
    let origin: RoofPoint
    let eu: RoofPoint
    let ev: RoofPoint
    let polygon: [UV]

    init?(_ model: RoofModel, _ id: String) {
        guard let plane = model.planes.first(where: { $0.id == id }) else { return nil }
        let pts = model.outline(plane)
        guard pts.count >= 3 else { return nil }
        // The eave: the level edge at the lowest height.
        let zMin = pts.map(\.z).min()!
        var eave: (RoofPoint, RoofPoint)?
        for i in pts.indices {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            if abs(a.z - zMin) < 1e-6, abs(b.z - zMin) < 1e-6, (b - a).planLength > 1e-6 { eave = (a, b); break }
        }
        guard let (a0, b0) = eave else { return nil }
        // Normal pointing up, then u to the right looking up the slope.
        let p0 = pts[0], p1 = pts[1], p2 = pts[2]
        let d1 = p1 - p0, d2 = p2 - p0
        var n = RoofPoint(x: d1.y * d2.z - d1.z * d2.y, y: d1.z * d2.x - d1.x * d2.z, z: d1.x * d2.y - d1.y * d2.x)
        if n.z < 0 { n = RoofPoint(x: -n.x, y: -n.y, z: -n.z) }
        let nl = n.length
        n = RoofPoint(x: n.x / nl, y: n.y / nl, z: n.z / nl)
        let e = b0 - a0, el = e.length
        var u = RoofPoint(x: e.x / el, y: e.y / el, z: e.z / el)
        // v = n × u points up the slope when u runs left to right; flip u if v would point down the slope.
        var v = RoofPoint(x: n.y * u.z - n.z * u.y, y: n.z * u.x - n.x * u.z, z: n.x * u.y - n.y * u.x)
        let centre = RoofPoint(x: pts.map(\.x).reduce(0, +) / Double(pts.count), y: pts.map(\.y).reduce(0, +) / Double(pts.count),
                               z: pts.map(\.z).reduce(0, +) / Double(pts.count))
        let toCentre = centre - a0
        if v.x * toCentre.x + v.y * toCentre.y + v.z * toCentre.z < 0 {
            u = RoofPoint(x: -u.x, y: -u.y, z: -u.z)
            v = RoofPoint(x: -v.x, y: -v.y, z: -v.z)
        }
        func dot(_ p: RoofPoint, _ q: RoofPoint) -> Double { p.x * q.x + p.y * q.y + p.z * q.z }
        var raw = pts.map { p -> UV in let d = p - a0; return (dot(d, u), dot(d, v)) }
        let uMin = raw.map(\.u).min()!
        raw = raw.map { ($0.u - uMin, $0.v) }
        self.id = id
        self.eu = u
        self.ev = v
        self.origin = RoofPoint(x: a0.x + u.x * uMin, y: a0.y + u.y * uMin, z: a0.z + u.z * uMin)
        self.polygon = raw
    }

    /// Where a plan point (on the plane) lands along the eave.
    func u(ofPlan p: RoofPoint) -> Double {
        let lu = (eu.x * eu.x + eu.y * eu.y).squareRoot()
        guard lu > 1e-9 else { return 0 }
        return ((p.x - origin.x) * eu.x + (p.y - origin.y) * eu.y) / lu
    }

    /// A point on the plane in this plane's u (along the eave) and v (up the slope).
    func uv(_ p: RoofPoint) -> UV {
        let d = p - origin
        return (d.x * eu.x + d.y * eu.y + d.z * eu.z, d.x * ev.x + d.y * ev.y + d.z * ev.z)
    }

    var width: Double { RoofGeometry2D.bounds(polygon).u1 }
    var height: Double { RoofGeometry2D.bounds(polygon).v1 }
}

// MARK: - Sheathing panels

struct SheathingSettings: Codable, Equatable {
    /// Along the eave (strength axis across the rafters) and up the slope.
    var sheetLength: Double = 96
    var sheetWidth: Double = 48
    var gap: Double = 0.125
    var kerf: Double = 0.125
    /// Joints in the next row move by about half a sheet, kept on a rafter.
    var stagger = true
    /// Pieces narrower than this get flagged (0 = no check).
    var minPiece: Double = 0
}

struct SheathingPiece: Identifiable, Equatable {
    let id: String               // A·P2-3: plane, row from the eave, piece from the left
    let plane: String
    let row: Int
    let column: Int
    let rect: (u0: Double, u1: Double, v0: Double, v1: Double)
    let shape: [UV]
    let full: Bool
    let aroundOpening: Bool
    var area: Double { RoofGeometry2D.area(shape) }
    var width: Double { RoofGeometry2D.bounds(shape).u1 - RoofGeometry2D.bounds(shape).u0 }
    var height: Double { RoofGeometry2D.bounds(shape).v1 - RoofGeometry2D.bounds(shape).v0 }

    static func == (a: SheathingPiece, b: SheathingPiece) -> Bool { a.id == b.id && a.area == b.area }
}

struct SheathingPlane: Equatable {
    let id: String
    let polygon: [UV]
    let rafters: [Double]
    let pieces: [SheathingPiece]
    /// End joints (u) between panels, per row, and which of them miss a rafter.
    let unsupported: [(row: Int, u: Double)]
    let openings: [RoofOpening]

    static func == (a: SheathingPlane, b: SheathingPlane) -> Bool { a.id == b.id && a.pieces == b.pieces }
}

struct SheathingLayout: Equatable {
    let planes: [SheathingPlane]
    let settings: SheathingSettings
    /// Sheets to buy, after cut pieces share sheets where they fit.
    let sheets: Int
    let fullPanels: Int
    let cutPieces: Int
    /// Cut pieces sharing a sheet with another piece.
    let shared: Int
    let narrow: [String]

    var unsupportedCount: Int { planes.reduce(0) { $0 + $1.unsupported.count } }
    var pieces: [SheathingPiece] { planes.flatMap(\.pieces) }

    static func make(_ model: RoofModel, framing: RoofFraming?, rafterThickness: Double, spacing: Double, _ s: SheathingSettings) -> SheathingLayout? {
        guard s.sheetLength > 0, s.sheetWidth > 0, s.gap >= 0, s.kerf >= 0 else { return nil }
        // Joints repeat at the sheet size so they stay on the rafters; each panel is that less the gap.
        let L = s.sheetLength, H = s.sheetWidth
        var planes: [SheathingPlane] = []
        for p in model.planes {
            guard let f = RoofPlaneFrame(model, p.id) else { continue }
            let poly = f.polygon
            let b = RoofGeometry2D.bounds(poly)
            // Dormers sitting on this plane: no sheathing under them.
            let covered = model.cutouts.filter { $0.plane == p.id }.map { $0.polygon.map(f.uv) }
            let rafters = (framing?.members ?? []).filter { $0.plane == p.id && $0.member != .hip && $0.member != .valley }
                .map { f.u(ofPlan: $0.from) }.sorted()
            // First end joint on the last rafter that leaves a full sheet from the left edge (or a full sheet without rafters).
            let base = rafters.last(where: { $0 <= b.u0 + s.sheetLength + 1e-9 && $0 > b.u0 + 1e-9 }) ?? (b.u0 + L)
            let shift = s.stagger ? (spacing > 0 ? (s.sheetLength / 2 / spacing).rounded() * spacing : s.sheetLength / 2) : 0
            var pieces: [SheathingPiece] = []
            var unsupported: [(row: Int, u: Double)] = []
            var row = 0
            var v0 = b.v0
            while v0 < b.v1 - 1e-6 {
                let v1 = min(v0 + H, b.v1)
                let pv0 = v0 > b.v0 + 1e-9 ? v0 + s.gap / 2 : v0, pv1 = v1 < b.v1 - 1e-9 ? v1 - s.gap / 2 : v1
                // Joints for this row, all along the plane.
                let start = base + (row % 2 == 1 ? shift : 0)
                var joints: [Double] = []
                var j = start - (((start - b.u0) / L).rounded(.down) + 1) * L
                while j < b.u1 + L { if j > b.u0 + 1e-6 && j < b.u1 - 1e-6 { joints.append(j) }; j += L }
                let edges = [b.u0] + joints + [b.u1]
                var col = 0
                for k in 0..<(edges.count - 1) {
                    let u0 = k == 0 ? edges[k] : edges[k] + s.gap / 2, u1 = k == edges.count - 2 ? edges[k + 1] : edges[k + 1] - s.gap / 2
                    let shape = RoofGeometry2D.clip(poly, u0: u0, u1: u1, v0: pv0, v1: pv1)
                    guard RoofGeometry2D.area(shape) > 1 else { continue }
                    let underDormer = covered.contains { c in [(u0, pv0), (u1, pv0), (u0, pv1), (u1, pv1)].allSatisfy { RoofGeometry2D.inside($0, c) } }
                    if underDormer { continue }
                    let touchesDormer = covered.contains { c in
                        let cb = RoofGeometry2D.bounds(c)
                        return cb.u0 < u1 - 1e-6 && cb.u1 > u0 + 1e-6 && cb.v0 < pv1 - 1e-6 && cb.v1 > pv0 + 1e-6
                    }
                    col += 1
                    // A whole sheet: a rectangle of the sheet size less at most the gap.
                    let sb = RoofGeometry2D.bounds(shape)
                    let w = sb.u1 - sb.u0, h = sb.v1 - sb.v0
                    let full = abs(RoofGeometry2D.area(shape) - w * h) < 1e-3 && w >= s.sheetLength - s.gap - 1e-6 && h >= s.sheetWidth - s.gap - 1e-6
                        && w <= s.sheetLength + 1e-6 && h <= s.sheetWidth + 1e-6
                    let hole = touchesDormer || model.openings.contains { o in
                        o.plane == p.id && o.fromLeft < u1 && o.fromLeft + o.width > u0 && o.fromEave < v1 && o.fromEave + o.height > v0
                    }
                    pieces.append(SheathingPiece(id: "\(p.id)·P\(row + 1)-\(col)", plane: p.id, row: row + 1, column: col,
                                                 rect: (u0, u1, pv0, pv1), shape: shape, full: full && !hole, aroundOpening: hole))
                }
                // End joints between two pieces of this row must land on a rafter.
                if !rafters.isEmpty {
                    for j in joints {
                        let left = RoofGeometry2D.clip(poly, u0: j - 1, u1: j, v0: v0, v1: v1), right = RoofGeometry2D.clip(poly, u0: j, u1: j + 1, v0: v0, v1: v1)
                        guard RoofGeometry2D.area(left) > 1e-3, RoofGeometry2D.area(right) > 1e-3 else { continue }
                        if !rafters.contains(where: { abs($0 - j) <= rafterThickness / 2 - 1.0 / 16 + 1e-9 }) { unsupported.append((row: row + 1, u: j)) }
                    }
                }
                v0 += H
                row += 1
            }
            planes.append(SheathingPlane(id: p.id, polygon: poly, rafters: rafters, pieces: pieces, unsupported: unsupported,
                                         openings: model.openings.filter { $0.plane == p.id }))
        }
        let all = planes.flatMap(\.pieces)
        let full = all.filter(\.full).count
        let cut = all.filter { !$0.full }
        let (sheetsForCuts, shared) = pack(cut, s)
        let narrow = s.minPiece > 0 ? cut.filter { $0.width < s.minPiece - 1e-9 || $0.height < min(s.minPiece, s.sheetWidth) - 1e-9 }.map(\.id) : []
        return SheathingLayout(planes: planes, settings: s, sheets: full + sheetsForCuts, fullPanels: full, cutPieces: cut.count, shared: shared, narrow: narrow)
    }

    /// Cut pieces into sheets, keeping the strength axis along the sheet. First, row-end pieces cut on a slant pair
    /// up when one, turned end for end, fits the other's offcut. The rest are packed by their bounding rectangles on
    /// shelves. Never claims a minimum.
    struct Ends { let l0, r0, l1, r1, h: Double }

    static func pack(_ cut: [SheathingPiece], _ s: SheathingSettings) -> (Int, Int) {
        var left = cut
        var sheets = 0, shared = 0
        // A piece with straight sides between a level bottom and a level top (a trapezoid or a triangle, like the
        // ends of a hip plane): its left and right edges at the bottom and the top, with the leftmost point at 0.
        func ends(_ p: SheathingPiece) -> Ends? {
            guard p.shape.count == 3 || p.shape.count == 4 else { return nil }
            let b = RoofGeometry2D.bounds(p.shape)
            let h = b.v1 - b.v0
            guard h > 1e-6, h <= s.sheetWidth + 1e-6 else { return nil }
            let bottom = p.shape.filter { abs($0.v - b.v0) < 1e-6 }.map(\.u), top = p.shape.filter { abs($0.v - b.v1) < 1e-6 }.map(\.u)
            guard !bottom.isEmpty, !top.isEmpty, bottom.count + top.count == p.shape.count else { return nil }
            let m = min(bottom.min()!, top.min()!)
            // Rectangles go on the shelves below, where three can share a sheet.
            if abs(bottom.min()! - top.min()!) < 1e-6 && abs(bottom.max()! - top.max()!) < 1e-6 { return nil }
            return Ends(l0: bottom.min()! - m, r0: bottom.max()! - m, l1: top.min()! - m, r1: top.max()! - m, h: h)
        }
        // Two pieces of the same height side by side in one sheet: the second as it is or turned end for end.
        func fit(_ a: Ends, _ b: Ends) -> Bool {
            guard abs(a.h - b.h) < 1e-6 else { return false }
            let L = s.sheetLength
            // b as it is, to the right of a.
            let x1 = max(a.r0 - b.l0, a.r1 - b.l1) + s.kerf
            if max(x1 + b.r0, x1 + b.r1) <= L + 1e-9 { return true }
            // b turned end for end: its top at the bottom, mirrored across.
            let w = max(b.r0, b.r1)
            let t = Ends(l0: w - b.r1, r0: w - b.l1, l1: w - b.r0, r1: w - b.l0, h: b.h)
            let x2 = max(a.r0 - t.l0, a.r1 - t.l1) + s.kerf
            return max(x2 + t.r0, x2 + t.r1) <= L + 1e-9
        }
        // Pair the widest pieces first, each with the widest partner that still fits.
        var i = 0
        left.sort { $0.width > $1.width }
        while i < left.count {
            guard let a = ends(left[i]) else { i += 1; continue }
            let match = left.indices.first { j in
                guard j != i, let b = ends(left[j]) else { return false }
                return fit(a, b) || fit(b, a)
            }
            if let j = match {
                sheets += 1; shared += 2
                left.remove(at: max(i, j)); left.remove(at: min(i, j))
            } else {
                i += 1
            }
        }
        // The rest by bounding rectangles on shelves, tallest first.
        struct Shelf { let h: Double; var used: Double; var count: Int }
        struct Bin { var shelves: [Shelf]; var height: Double }
        var bins: [Bin] = []
        for p in left.sorted(by: { $0.height > $1.height }) {
            let w = p.width, h = p.height
            var placed = false
            outer: for bi in bins.indices {
                for si in bins[bi].shelves.indices where bins[bi].shelves[si].h >= h - 1e-9 && bins[bi].shelves[si].used + s.kerf + w <= s.sheetLength + 1e-9 {
                    bins[bi].shelves[si].used += s.kerf + w
                    bins[bi].shelves[si].count += 1
                    placed = true
                    break outer
                }
                if bins[bi].height + s.kerf + h <= s.sheetWidth + 1e-9 {
                    bins[bi].shelves.append(Shelf(h: h, used: w, count: 1))
                    bins[bi].height += s.kerf + h
                    placed = true
                    break outer
                }
            }
            if !placed { bins.append(Bin(shelves: [Shelf(h: h, used: w, count: 1)], height: h)) }
        }
        for b in bins {
            let n = b.shelves.reduce(0) { $0 + $1.count }
            if n > 1 { shared += n }
        }
        return (sheets + bins.count, shared)
    }
}

// MARK: - Metal panels

struct MetalSettings: Codable, Equatable {
    /// Effective coverage across (after the side lap).
    var coverage: Double = 36
    /// Longest panel you can get or are allowed to use.
    var maxLength: Double = 480
    /// End lap where a run needs two panels.
    var endLap: Double = 6
    /// Extra on each panel's ordered length (overhang into the gutter, trim at the top…).
    var allowance: Double = 0
}

struct MetalPanel: Equatable {
    let plane: String
    let index: Int
    /// Ordered length (longest point of its strip, plus the allowance).
    let length: Double
    /// Panels in the run when longer than the maximum.
    let pieces: [Double]
}

struct MetalLayout: Equatable {
    let panels: [MetalPanel]
    var count: Int { panels.reduce(0) { $0 + $1.pieces.count } }
    var totalLength: Double { panels.reduce(0) { $0 + $1.pieces.reduce(0, +) } }
    /// Same ordered length grouped, longest first.
    var cutList: [(length: Double, count: Int)] {
        var g: [Double: Int] = [:]
        for p in panels { for l in p.pieces { g[(l * 16).rounded(.up) / 16, default: 0] += 1 } }
        return g.sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }

    /// Panels run eave to ridge, laid from the left of each plane across its full width.
    static func make(_ model: RoofModel, _ s: MetalSettings) -> MetalLayout? {
        guard s.coverage > 0, s.maxLength > s.endLap, s.endLap >= 0 else { return nil }
        var out: [MetalPanel] = []
        for p in model.planes {
            guard let f = RoofPlaneFrame(model, p.id) else { continue }
            let b = RoofGeometry2D.bounds(f.polygon)
            let n = Int(((b.u1 - b.u0) / s.coverage - 1e-9).rounded(.up))
            for k in 0..<max(n, 0) {
                let u0 = b.u0 + Double(k) * s.coverage, u1 = min(u0 + s.coverage, b.u1)
                let strip = RoofGeometry2D.clip(f.polygon, u0: u0, u1: u1, v0: b.v0 - 1, v1: b.v1 + 1)
                guard strip.count >= 3 else { continue }
                let sb = RoofGeometry2D.bounds(strip)
                let length = sb.v1 - sb.v0 + s.allowance
                // Runs longer than the maximum: equal panels with end laps.
                var pieces = [length]
                if length > s.maxLength + 1e-9 {
                    let m = Int(((length - s.endLap) / (s.maxLength - s.endLap) - 1e-9).rounded(.up))
                    let each = (length + Double(m - 1) * s.endLap) / Double(m)
                    pieces = Array(repeating: each, count: m)
                }
                out.append(MetalPanel(plane: p.id, index: k + 1, length: length, pieces: pieces))
            }
        }
        return MetalLayout(panels: out)
    }
}
