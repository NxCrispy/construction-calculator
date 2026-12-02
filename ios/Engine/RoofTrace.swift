import Foundation

// A roof traced by hand, on a blueprint or a blank grid: points, lines, the roof planes they close, and a pitch
// for each plane. The 3-D roof is solved from the planes themselves: every plane rises from its eave at its own
// pitch, and where planes meet, their heights must agree. Nothing is guessed: what's missing is reported.

/// Where a value came from (shown next to it, so nothing unconfirmed passes as fact).
enum ValueSource: String, Codable { case detected, confirmed, manual, calculated }

struct TracePoint: Codable, Equatable, Identifiable {
    var id = UUID()
    /// Drawing units (blueprint pixels, or inches on a blank grid), y down like an image.
    var x: Double
    var y: Double
}

struct TraceLine: Codable, Equatable, Identifiable {
    var id = UUID()
    var a: UUID
    var b: UUID
    /// Eave or rake on the outline; ridge, hip or valley inside. Nil until set.
    var kind: RoofEdgeKind?
}

struct TracePlane: Codable, Equatable {
    /// The plane's corners (point ids, sorted): stays the same while points move.
    var key: String
    var pitch: Double?
    var source: ValueSource = .manual
}

struct TracedRoof: Codable, Equatable {
    var points: [TracePoint] = []
    var lines: [TraceLine] = []
    var planes: [TracePlane] = []
    /// Inches per drawing unit (from calibration). 1 on a blank grid.
    var scale: Double = 1
    /// The blueprint (and page) this was traced on, if any.
    var blueprint: UUID?
    var page: Int = 0
    /// Checked on the review screen: until then, results are marked unconfirmed.
    var confirmed = false
    /// Known distances on the drawing: the first sets the scale, the others check it.
    var references: [TraceReference] = []

    func point(_ id: UUID) -> TracePoint? { points.first { $0.id == id } }

    /// Real plan position in inches (y up).
    func plan(_ p: TracePoint) -> (x: Double, y: Double) { (p.x * scale, -p.y * scale) }
    /// Drawing position with y up: the shape of things, before the scale is known.
    func raw(_ p: TracePoint) -> (x: Double, y: Double) { (p.x, -p.y) }

    func length(_ l: TraceLine) -> Double? {
        guard let a = point(l.a), let b = point(l.b) else { return nil }
        return ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot() * scale
    }

    static func key(_ ids: [UUID]) -> String { ids.map(\.uuidString).sorted().joined(separator: ",") }

    // MARK: Faces

    /// The closed areas the lines make (each a list of point ids, counter-clockwise in plan), and lines that
    /// don't close anything.
    func faces() -> (faces: [[UUID]], open: [UUID]) {
        // Half-edges around each point, sorted by angle.
        var out: [UUID: [(to: UUID, angle: Double)]] = [:]
        for l in lines {
            guard let a = point(l.a), let b = point(l.b), l.a != l.b else { continue }
            let pa = raw(a), pb = raw(b)
            out[l.a, default: []].append((l.b, atan2(pb.y - pa.y, pb.x - pa.x)))
            out[l.b, default: []].append((l.a, atan2(pa.y - pb.y, pa.x - pb.x)))
        }
        for k in out.keys { out[k]!.sort { $0.angle < $1.angle } }
        var used = Set<String>()
        var faces: [[UUID]] = []
        func hk(_ u: UUID, _ v: UUID) -> String { u.uuidString + ">" + v.uuidString }
        for (u, list) in out {
            for e in list where !used.contains(hk(u, e.to)) {
                var cycle: [UUID] = []
                var a = u, b = e.to
                var guardCount = 0
                while !used.contains(hk(a, b)) && guardCount < 10_000 {
                    used.insert(hk(a, b))
                    cycle.append(a)
                    // Next edge: the one just clockwise from the way back, so the face stays on the left.
                    guard let around = out[b], let back = around.firstIndex(where: { $0.to == a }) else { break }
                    let next = around[(back - 1 + around.count) % around.count].to
                    a = b; b = next
                    guardCount += 1
                }
                guard cycle.count >= 3 else { continue }
                let area = signedArea(cycle)
                if area > 1e-9 { faces.append(cycle) }
            }
        }
        // Lines not on any face border: dangling.
        var onFace = Set<String>()
        for f in faces { for i in f.indices { onFace.insert(Self.key([f[i], f[(i + 1) % f.count]])) } }
        let open = lines.filter { !onFace.contains(Self.key([$0.a, $0.b])) }.map(\.id)
        return (faces.filter { Set($0).count == $0.count }, open)
    }

    func signedArea(_ ids: [UUID]) -> Double {
        let p = ids.compactMap { point($0) }.map { raw($0) }
        guard p.count >= 3 else { return 0 }
        var a = 0.0
        for i in p.indices { let q = p[(i + 1) % p.count]; a += p[i].x * q.y - q.x * p[i].y }
        return a / 2
    }

    func line(_ a: UUID, _ b: UUID) -> TraceLine? { lines.first { ($0.a == a && $0.b == b) || ($0.a == b && $0.b == a) } }

    func pitch(of face: [UUID]) -> TracePlane? { planes.first { $0.key == Self.key(face) } }

    // MARK: Checks

    enum Problem: Equatable {
        case notClosed                 // no closed plane at all
        case openLines(Int)            // lines that don't close a plane
        case crossing                  // two lines cross without a shared point
        case noPitch(String)           // plane without a pitch
        case noEave(String)            // plane with no eave edge to rise from
        case eavesNotInLine(String)    // a plane's eaves aren't on one straight line
        case edgeType(Int)             // outline edges without eave / rake
        case heightsDisagree(Int)      // points where the planes meeting there give different heights
        case noScale                   // not calibrated
    }

    /// Lines that cross somewhere other than at a shared point.
    var crossings: Int {
        var n = 0
        let segs = lines.compactMap { l -> (UUID, UUID, (Double, Double), (Double, Double))? in
            guard let a = point(l.a), let b = point(l.b) else { return nil }
            return (l.a, l.b, (a.x, a.y), (b.x, b.y))
        }
        for i in segs.indices {
            for j in segs.indices where j > i {
                let s = segs[i], t = segs[j]
                if [s.0, s.1].contains(t.0) || [s.0, s.1].contains(t.1) { continue }
                func orient(_ p: (Double, Double), _ q: (Double, Double), _ r: (Double, Double)) -> Double {
                    (q.0 - p.0) * (r.1 - p.1) - (q.1 - p.1) * (r.0 - p.0)
                }
                let d1 = orient(s.2, s.3, t.2), d2 = orient(s.2, s.3, t.3), d3 = orient(t.2, t.3, s.2), d4 = orient(t.2, t.3, s.3)
                if d1 * d2 < 0 && d3 * d4 < 0 { n += 1 }
            }
        }
        return n
    }

    // MARK: The 3-D roof

    /// Plane names A, B, C… in a stable order (lowest, then leftmost centre first).
    func named(_ faces: [[UUID]]) -> [(name: String, face: [UUID])] {
        let sorted = faces.sorted { f, g in
            let cf = centre(f), cg = centre(g)
            return abs(cf.y - cg.y) > 1e-6 ? cf.y < cg.y : cf.x < cg.x
        }
        return sorted.enumerated().map { (Self.planeName($0.offset), $0.element) }
    }

    static func planeName(_ n: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return n < letters.count ? String(letters[n]) : "P\(n + 1)"
    }

    /// Centre in drawing units, y up.
    func centre(_ f: [UUID]) -> (x: Double, y: Double) {
        let p = f.compactMap { point($0) }.map { raw($0) }
        return (p.map(\.x).reduce(0, +) / Double(max(p.count, 1)), p.map(\.y).reduce(0, +) / Double(max(p.count, 1)))
    }

    /// Solves the roof. Each plane: height = pitch × level distance from its eave line, eaves at the plate (0).
    func solve(tolerance: Double = 0.5) -> (model: RoofModel?, problems: [Problem], heights: [UUID: Double], disagreeing: Set<UUID>) {
        var problems: [Problem] = []
        if scale <= 0 { problems.append(.noScale) }
        let (faces, open) = faces()
        if faces.isEmpty { problems.append(.notClosed) }
        if !open.isEmpty { problems.append(.openLines(open.count)) }
        if crossings > 0 { problems.append(.crossing) }
        let named = named(faces)
        // Outline edges: on exactly one face.
        var edgeFaces: [String: Int] = [:]
        for f in faces { for i in f.indices { edgeFaces[Self.key([f[i], f[(i + 1) % f.count]]), default: 0] += 1 } }
        let untyped = lines.filter { $0.kind == nil && edgeFaces[Self.key([$0.a, $0.b])] == 1 }.count
        if untyped > 0 { problems.append(.edgeType(untyped)) }

        var heights: [UUID: [Double]] = [:]
        var planeData: [(name: String, face: [UUID], pitch: Double)] = []
        for (name, face) in named {
            guard let pitch = pitch(of: face)?.pitch else { problems.append(.noPitch(name)); continue }
            // Its eaves: outline edges marked eave.
            var eaves: [((Double, Double), (Double, Double))] = []
            for i in face.indices {
                let a = face[i], b = face[(i + 1) % face.count]
                if line(a, b)?.kind == .eave, let pa = point(a), let pb = point(b) { eaves.append((plan(pa), plan(pb))) }
            }
            guard let first = eaves.first else { problems.append(.noEave(name)); continue }
            let dx = first.1.0 - first.0.0, dy = first.1.1 - first.0.1
            let len = (dx * dx + dy * dy).squareRoot()
            guard len > 1e-9 else { problems.append(.noEave(name)); continue }
            // Unit normal into the plane (toward its centre).
            var nx = -dy / len, ny = dx / len
            let cr = centre(face)
            let c = (x: cr.x * scale, y: cr.y * scale)
            if (c.x - first.0.0) * nx + (c.y - first.0.1) * ny < 0 { nx = -nx; ny = -ny }
            let inLine = eaves.allSatisfy { e in
                abs((e.0.0 - first.0.0) * nx + (e.0.1 - first.0.1) * ny) < 0.25 && abs((e.1.0 - first.0.0) * nx + (e.1.1 - first.0.1) * ny) < 0.25
            }
            if !inLine { problems.append(.eavesNotInLine(name)) }
            for id in face {
                guard let p = point(id) else { continue }
                let q = plan(p)
                let d = (q.x - first.0.0) * nx + (q.y - first.0.1) * ny
                heights[id, default: []].append(d * pitch / 12)
            }
            planeData.append((name, face, pitch))
        }
        // Where planes meet, their heights must agree.
        let off = Set(heights.filter { ($0.value.max() ?? 0) - ($0.value.min() ?? 0) > tolerance }.keys)
        if !off.isEmpty { problems.append(.heightsDisagree(off.count)) }
        let z = heights.mapValues { $0.reduce(0, +) / Double($0.count) }

        guard scale > 0, !planeData.isEmpty, planeData.count == named.count else { return (nil, problems, z, off) }
        // Build the shared roof model.
        let ids = Array(Set(planeData.flatMap(\.face)))
        let index = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        let pts = ids.map { id -> RoofPoint in let q = plan(point(id)!); return RoofPoint(x: q.x, y: q.y, z: z[id] ?? 0) }
        let planes = planeData.map { p -> RoofPlane in
            let outline = p.face.map { index[$0]! }
            return RoofPlane(id: p.name, pitch: p.pitch, outline: outline, walls: outline.map { pts[$0] })
        }
        var edges: [RoofEdge] = []
        var seen = Set<String>()
        var counters: [RoofEdgeKind: Int] = [:]
        for p in planeData {
            for i in p.face.indices {
                let a = p.face[i], b = p.face[(i + 1) % p.face.count]
                let k = Self.key([a, b])
                guard !seen.contains(k) else { continue }
                seen.insert(k)
                let kind = line(a, b)?.kind ?? (edgeFaces[k] == 1 ? .eave : .ridge)
                counters[kind, default: 0] += 1
                let prefix: String
                switch kind { case .ridge: prefix = "R"; case .hip: prefix = "H"; case .valley: prefix = "V"; case .eave: prefix = "E"; case .rake: prefix = "K"; case .high: prefix = "T"; case .breakLine: prefix = "B" }
                edges.append(RoofEdge(id: prefix + "\(counters[kind]!)", kind: kind, a: index[a]!, b: index[b]!))
            }
        }
        let xs = pts.map(\.x), ys = pts.map(\.y)
        var inputs = RoofInputs()
        inputs.template = .custom
        inputs.traced = self
        let model = RoofModel(inputs: inputs, length: (xs.max() ?? 0) - (xs.min() ?? 0), width: (ys.max() ?? 0) - (ys.min() ?? 0),
                              points: pts, planes: planes, edges: edges, ridgeOffset: 0, ridgeHeight: pts.map(\.z).max() ?? 0)
        return (model, problems, z, off)
    }

    // MARK: Editing helpers

    /// Moves point b of a line so the line is `inches` long (a stays).
    mutating func setLength(_ lineID: UUID, to inches: Double) {
        guard scale > 0, let l = lines.first(where: { $0.id == lineID }), let a = point(l.a), let bi = points.firstIndex(where: { $0.id == l.b }) else { return }
        let b = points[bi]
        let dx = b.x - a.x, dy = b.y - a.y
        let len = (dx * dx + dy * dy).squareRoot()
        guard len > 1e-9 else { return }
        let target = inches / scale
        points[bi].x = a.x + dx / len * target
        points[bi].y = a.y + dy / len * target
    }

    /// Splits a line at a new point (when you tap on it).
    mutating func split(_ lineID: UUID, at p: TracePoint) {
        guard let i = lines.firstIndex(where: { $0.id == lineID }) else { return }
        let l = lines[i]
        points.append(p)
        lines[i] = TraceLine(a: l.a, b: p.id, kind: l.kind)
        lines.append(TraceLine(a: p.id, b: l.b, kind: l.kind))
    }

    /// Removes a point and every line to it.
    mutating func remove(point id: UUID) {
        points.removeAll { $0.id == id }
        lines.removeAll { $0.a == id || $0.b == id }
    }

    /// Two-point scale: inches per drawing unit from a known distance.
    static func scale(from a: (Double, Double), to b: (Double, Double), inches: Double) -> Double? {
        let d = ((a.0 - b.0) * (a.0 - b.0) + (a.1 - b.1) * (a.1 - b.1)).squareRoot()
        guard d > 1e-9, inches > 0 else { return nil }
        return inches / d
    }
}

extension TracedRoof {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        points = (try? c.decodeIfPresent([TracePoint].self, forKey: .points)) ?? []
        lines = (try? c.decodeIfPresent([TraceLine].self, forKey: .lines)) ?? []
        planes = (try? c.decodeIfPresent([TracePlane].self, forKey: .planes)) ?? []
        scale = (try? c.decodeIfPresent(Double.self, forKey: .scale)) ?? 1
        blueprint = try? c.decodeIfPresent(UUID.self, forKey: .blueprint)
        page = (try? c.decodeIfPresent(Int.self, forKey: .page)) ?? 0
        confirmed = (try? c.decodeIfPresent(Bool.self, forKey: .confirmed)) ?? false
        references = (try? c.decodeIfPresent([TraceReference].self, forKey: .references)) ?? []
    }
}

/// Two points on the drawing and the real distance between them.
struct TraceReference: Codable, Equatable, Identifiable {
    var id = UUID()
    var ax: Double, ay: Double, bx: Double, by: Double
    var inches: Double
    var source: ValueSource = .manual
    var units: Double { ((ax - bx) * (ax - bx) + (ay - by) * (ay - by)).squareRoot() }
}

extension TracedRoof {
    /// Sets the scale from the first reference.
    mutating func calibrate() {
        if let r = references.first, let s = TracedRoof.scale(from: (r.ax, r.ay), to: (r.bx, r.by), inches: r.inches) { scale = s }
    }
    /// How far each other reference is from the scale (fraction).
    var referenceChecks: [(TraceReference, Double)] {
        references.dropFirst().compactMap { r in BlueprintText.disagreement(scale: scale, measured: r.units, known: r.inches).map { (r, $0) } }
    }
}

/// A drawing attached to a roof project: the original file is kept as imported.
struct RoofBlueprint: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    /// Stored file name in the app's blueprint folder.
    var file: String
    var isPDF: Bool
    var pageCount: Int = 1
    /// Quarter turns applied to the page image (photos taken sideways).
    var rotation: Int = 0
}
