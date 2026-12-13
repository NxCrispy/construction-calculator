import Foundation

// A main rectangle roof with wings: each part is a rectangle with a sloped plane on each side (or a gable end),
// the roof is the highest part at every point (where they meet: valleys). Every visible piece of every plane
// is found exactly, so areas, the 3D drawing and the plywood layout all come from the same planes.
// Plan coordinates in inches: x along the main length, y from the front wall toward the back. z up from the plates.

struct RoofPartSpec: Equatable {
    /// Wall lines.
    var x0, y0, x1, y1: Double
    /// Slope per 12 on each side [front (y0), back (y1), left (x0), right (x1)]; nil = a gable end there.
    var slopes: [Double?]
    /// Overhang past each wall, same order.
    var over: [Double]
}

struct RoofCompositeFace: Equatable {
    let part: Int
    let side: Int
    /// z = a·x + b·y + c
    let a, b, c: Double
    /// Visible outline in plan, counter-clockwise.
    let polygon: [P2]
    var pitch: Double { (a * a + b * b).squareRoot() * 12 }
    func z(_ p: P2) -> Double { a * p.x + b * p.y + c }
    var projected: Double { RoofComposite.area(polygon) }
    var sloped: Double { projected * (1 + a * a + b * b).squareRoot() }
}

struct P2: Equatable, Hashable { var x, y: Double }

enum RoofComposite {
    typealias Half = (a: Double, b: Double, c: Double)   // keep a·x + b·y + c ≤ 0

    static func plane(_ s: RoofPartSpec, _ side: Int) -> Half? {
        guard let p = s.slopes[side], p > 0 else { return nil }
        let k = p / 12
        switch side {
        case 0: return (0, k, -s.y0 * k)
        case 1: return (0, -k, s.y1 * k)
        case 2: return (k, 0, -s.x0 * k)
        default: return (-k, 0, s.x1 * k)
        }
    }

    static func footprint(_ s: RoofPartSpec) -> [P2] {
        let a = s.x0 - s.over[2], b = s.x1 + s.over[3], c = s.y0 - s.over[0], d = s.y1 + s.over[1]
        return [P2(x: a, y: c), P2(x: b, y: c), P2(x: b, y: d), P2(x: a, y: d)]
    }

    static func rectHalves(_ s: RoofPartSpec) -> [Half] {
        let f = footprint(s)
        return [(-1, 0, f[0].x), (1, 0, -f[1].x), (0, -1, f[0].y), (0, 1, -f[2].y)]
    }

    static func clip(_ poly: [P2], _ h: Half) -> [P2] {
        guard !poly.isEmpty else { return [] }
        var out: [P2] = []
        let f = { (p: P2) in h.a * p.x + h.b * p.y + h.c }
        for i in poly.indices {
            let p = poly[i], q = poly[(i + 1) % poly.count]
            let fp = f(p), fq = f(q)
            if fp <= 0 { out.append(p) }
            if (fp < 0 && fq > 0) || (fp > 0 && fq < 0) {
                let t = fp / (fp - fq)
                out.append(P2(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t))
            }
        }
        return out
    }

    static func area(_ p: [P2]) -> Double {
        guard p.count >= 3 else { return 0 }
        var s = 0.0
        for i in p.indices { let a = p[i], b = p[(i + 1) % p.count]; s += a.x * b.y - b.x * a.y }
        return s / 2
    }

    /// Every visible plane piece, merged per plane.
    static func faces(_ parts: [RoofPartSpec]) -> [RoofCompositeFace] {
        var faces: [RoofCompositeFace] = []
        for (ia, A) in parts.enumerated() {
            for k in 0..<4 {
                guard let pk = plane(A, k) else { continue }
                // Where this plane is the part's roof: inside the footprint, below the part's other planes.
                var region = footprint(A)
                for j in 0..<4 where j != k {
                    guard let pj = plane(A, j) else { continue }
                    region = clip(region, (pk.a - pj.a, pk.b - pj.b, pk.c - pj.c))
                }
                guard abs(area(region)) > 1e-6 else { continue }
                // Less where another part is higher (earlier parts win ties).
                var pieces = [region]
                for (ib, B) in parts.enumerated() where ib != ia {
                    let t = ib < ia ? -1e-7 : 1e-7
                    var halves = rectHalves(B)
                    for j in 0..<4 {
                        guard let pj = plane(B, j) else { continue }
                        halves.append((pk.a - pj.a, pk.b - pj.b, pk.c - pj.c + t))
                    }
                    pieces = pieces.flatMap { subtract($0, halves) }
                }
                for poly in merge(pieces) where abs(area(poly)) > 1e-3 {
                    faces.append(RoofCompositeFace(part: ia, side: k, a: pk.a, b: pk.b, c: pk.c, polygon: poly))
                }
            }
        }
        return faces
    }

    /// A convex piece less a convex region (given by its halves): convex pieces.
    static func subtract(_ poly: [P2], _ halves: [Half]) -> [[P2]] {
        // Quick out: no overlap.
        var inside = poly
        for h in halves { inside = clip(inside, h) }
        if abs(area(inside)) < 1e-6 { return [poly] }
        var out: [[P2]] = []
        var rest = poly
        for h in halves {
            let outside = clip(rest, (-h.a, -h.b, -h.c))
            // Slivers from the tie-breaking nudge are dropped: they'd break joining the pieces back up.
            if abs(area(outside)) > 1e-2 { out.append(outside) }
            rest = clip(rest, h)
            if rest.count < 3 { break }
        }
        return out
    }

    /// Pieces of one plane joined back into outlines (shared edges removed).
    static func merge(_ pieces: [[P2]]) -> [[P2]] {
        let polys = pieces.map { area($0) < 0 ? Array($0.reversed()) : $0 }.filter { abs(area($0)) > 1e-2 }
        guard polys.count > 1 else { return polys.map(simplify) }
        let key = { (p: P2) in "\(Int((p.x * 1000).rounded())),\(Int((p.y * 1000).rounded()))" }
        let all = polys.flatMap { $0 }
        // Edges, split wherever another piece's corner sits on them.
        var edges: [(P2, P2)] = []
        for poly in polys {
            for i in poly.indices {
                let a = poly[i], b = poly[(i + 1) % poly.count]
                let dx = b.x - a.x, dy = b.y - a.y, len2 = dx * dx + dy * dy
                guard len2 > 1e-10 else { continue }
                var ts: [Double] = []
                for p in all {
                    let t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2
                    guard t > 1e-6, t < 1 - 1e-6 else { continue }
                    let cx = a.x + dx * t - p.x, cy = a.y + dy * t - p.y
                    if cx * cx + cy * cy < 1e-6 { ts.append(t) }
                }
                let cuts = [0] + ts.sorted() + [1]
                for m in 0..<(cuts.count - 1) where cuts[m + 1] - cuts[m] > 1e-9 {
                    edges.append((P2(x: a.x + dx * cuts[m], y: a.y + dy * cuts[m]), P2(x: a.x + dx * cuts[m + 1], y: a.y + dy * cuts[m + 1])))
                }
            }
        }
        // Drop edges shared by two pieces (they run both ways).
        var count: [String: Int] = [:]
        for e in edges { count[key(e.0) + ">" + key(e.1), default: 0] += 1 }
        var boundary: [(P2, P2)] = []
        for e in edges {
            let back = key(e.1) + ">" + key(e.0)
            if (count[back] ?? 0) > 0 { continue }
            boundary.append(e)
        }
        // Chain into loops.
        var next: [String: [(P2, P2)]] = [:]
        for e in boundary { next[key(e.0), default: []].append(e) }
        var used = Set<String>()
        var loops: [[P2]] = []
        for e in boundary {
            let id = key(e.0) + ">" + key(e.1)
            if used.contains(id) { continue }
            var loop: [P2] = [e.0]
            var cur = e
            used.insert(id)
            var guardCount = 0
            while key(cur.1) != key(e.0), guardCount < 10_000 {
                guardCount += 1
                guard let n = next[key(cur.1)]?.first(where: { !used.contains(key($0.0) + ">" + key($0.1)) }) else { break }
                used.insert(key(n.0) + ">" + key(n.1))
                loop.append(n.0)
                cur = n
            }
            if loop.count >= 3 { loops.append(simplify(loop)) }
        }
        // Joined outlines must cover the same area as the pieces (all outer loops); otherwise keep the pieces.
        let total = polys.reduce(0) { $0 + area($1) }, joined = loops.reduce(0) { $0 + area($1) }
        let closed = loops.allSatisfy { area($0) > 0 }
        return !loops.isEmpty && closed && abs(joined - total) <= max(1, total * 1e-4) ? loops : polys.map(simplify)
    }

    /// Without points on a straight line.
    static func simplify(_ p: [P2]) -> [P2] {
        var pts = p
        var changed = true
        while changed && pts.count > 3 {
            changed = false
            for i in pts.indices {
                let a = pts[(i + pts.count - 1) % pts.count], b = pts[i], c = pts[(i + 1) % pts.count]
                let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
                let d = abs(b.x - a.x) + abs(b.y - a.y)
                if abs(cross) < 1e-6 || d < 1e-6 { pts.remove(at: i); changed = true; break }
            }
        }
        return pts
    }

    /// As a roof model (for the plywood layout and the 3D views): one plane per face, edges left out.
    static func model(_ faces: [RoofCompositeFace], length: Double, width: Double, height: Double) -> RoofModel? {
        guard !faces.isEmpty else { return nil }
        var points: [RoofPoint] = []
        var planes: [RoofPlane] = []
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        for (n, f) in faces.enumerated() {
            let start = points.count
            points += f.polygon.map { RoofPoint(x: $0.x, y: $0.y, z: f.z($0)) }
            let id = n < letters.count ? String(letters[n]) : "P\(n + 1)"
            planes.append(RoofPlane(id: id, pitch: f.pitch, outline: Array(start..<points.count),
                                    walls: f.polygon.map { RoofPoint(x: $0.x, y: $0.y, z: f.z($0)) }))
        }
        var i = RoofInputs()
        i.template = .custom
        return RoofModel(inputs: i, length: length, width: width, points: points, planes: planes, edges: [],
                         ridgeOffset: 0, ridgeHeight: height)
    }
}

/// A wing on the main roof: its own width along the main wall, how far it sticks out, where it starts.
struct QuickWing: Codable, Equatable, Identifiable {
    enum Side: String, Codable, CaseIterable { case front, back, left, right }
    var id = UUID()
    var side: Side = .front
    var hip = false
}

extension QuickRoof {
    /// The main roof and its wings as parts. Sizes per wing: (along the wall, sticks out, from the start, slope or nil).
    func parts(_ wings: [(wing: QuickWing, along: Double, out: Double, from: Double, slope: Double?)]) -> [RoofPartSpec] {
        let L = length, W = width
        let hipMain = shape == .hip
        var out = [RoofPartSpec(x0: 0, y0: 0, x1: L, y1: W,
                                slopes: [front, back, hipMain ? ends : nil, hipMain ? ends : nil],
                                over: [eave, eave, gableOverhang, gableOverhang])]
        for w in wings {
            let s = w.slope ?? front
            let endSlope: Double? = w.wing.hip ? s : nil
            let endOver = w.wing.hip ? eave : gableOverhang
            // Each wing runs through to the far wall of the main part, where it ends in a hip at the main's slope;
            // inside the main roof it's hidden, so only what shows past the main roof counts.
            switch w.wing.side {
            case .front:
                out.append(RoofPartSpec(x0: w.from, y0: -w.out, x1: w.from + w.along, y1: W,
                                        slopes: [endSlope, back, s, s], over: [endOver, 0, eave, eave]))
            case .back:
                out.append(RoofPartSpec(x0: w.from, y0: 0, x1: w.from + w.along, y1: W + w.out,
                                        slopes: [front, endSlope, s, s], over: [0, endOver, eave, eave]))
            case .left:
                out.append(RoofPartSpec(x0: -w.out, y0: w.from, x1: L, y1: w.from + w.along,
                                        slopes: [s, s, endSlope, hipMain ? ends : s], over: [eave, eave, endOver, 0]))
            case .right:
                out.append(RoofPartSpec(x0: 0, y0: w.from, x1: L + w.out, y1: w.from + w.along,
                                        slopes: [s, s, hipMain ? ends : s, endSlope], over: [eave, eave, 0, endOver]))
            }
        }
        return out
    }
}
