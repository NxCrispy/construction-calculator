import Foundation

// More roof shapes on the shared model: a gable with a wing (T or L), a cross gable, gambrel, mansard and
// butterfly. Wing roofs are solved like a traced roof (each plane rises from its own eave; valleys fall where
// the planes really meet, equal pitches or not). The others are built straight from their sections.

extension RoofModel {
    /// A main gable with a wing on the back side (T, or L when it's flush with an end), or on both sides (cross gable).
    static func wing(_ i: RoofInputs, both: Bool) -> (RoofModel?, RoofIssue2?) {
        guard let L = i.length, let W = i.width, let pm = i.pitch, let ww = i.wingWidth, let P = i.wingLength else { return (nil, .missing) }
        let pw = i.pitch2 ?? pm
        guard L >= 0, W >= 0, ww >= 0, P >= 0, pm >= 0, pw >= 0 else { return (nil, .negative) }
        guard L > 0, W > 0, ww > 0, P > 0 else { return (nil, .zero) }
        guard pm > 0, pw > 0 else { return (nil, .flatGable) }
        let o = i.wingOffset ?? (L - ww) / 2
        guard o >= -1e-9, o + ww <= L + 1e-9 else { return (nil, .wingOutside) }
        let sm = pm / 12, sw = pw / 12
        let hm = W / 2 * sm, hw = ww / 2 * sw
        guard hw <= hm + 1e-9 else { return (nil, .wingTooHigh) }

        // Overhangs: one eave overhang and one gable overhang all around. The wing's eave overhang is set so its
        // fascia is level with the main roof's (eave × main pitch ÷ wing pitch); then every valley lands on its corner.
        let ov = i.eave1, g = i.gable1
        guard ov >= 0, g >= 0 else { return (nil, .negative) }
        let flush = o <= 1e-9 || o + ww >= L - 1e-9
        if flush && (ov > 0 || g > 0) { return (nil, .wingOverhangFlush) }
        let ovw = ov * sm / sw
        var t = TracedRoof()
        var ids: [String: UUID] = [:]
        func pt(_ x: Double, _ y: Double) -> UUID {
            let key = "\(Int((x * 1e4).rounded())),\(Int((y * 1e4).rounded()))"
            if let id = ids[key] { return id }
            let p = TracePoint(x: x, y: -y)
            t.points.append(p)
            ids[key] = p.id
            return p.id
        }
        func line(_ a: UUID, _ b: UUID, _ k: RoofEdgeKind) { if a != b, t.line(a, b) == nil { t.lines.append(TraceLine(a: a, b: b, kind: k)) } }
        let xm = o + ww / 2
        let x0 = -g, x1 = L + g
        // The ridge, split where a wing's ridge meets it at the same height.
        var ridgeXs = [x0, x1]
        if abs(hw - hm) < 1e-9 { ridgeXs.insert(xm, at: 1) }
        for k in 0..<(ridgeXs.count - 1) { line(pt(ridgeXs[k], W / 2), pt(ridgeXs[k + 1], W / 2), .ridge) }
        // Gable ends.
        line(pt(x0, -ov), pt(x0, W / 2), .rake); line(pt(x0, W / 2), pt(x0, W + ov), .rake)
        line(pt(x1, -ov), pt(x1, W / 2), .rake); line(pt(x1, W / 2), pt(x1, W + ov), .rake)
        var wingTops = Set<UUID>()
        for side in both ? [1.0, -1.0] : [1.0] {
            let wall = side > 0 ? W : 0
            let eaveY = wall + side * ov, out = wall + side * (P + g)
            let r = pt(xm, wall - side * hw / sm)
            let c1 = pt(o - ovw, eaveY), c2 = pt(o + ww + ovw, eaveY)
            if o - ovw > x0 + 1e-9 { line(pt(x0, eaveY), c1, .eave) }
            if o + ww + ovw < x1 - 1e-9 { line(c2, pt(x1, eaveY), .eave) }
            let q1 = pt(o - ovw, out), q2 = pt(o + ww + ovw, out), top = pt(xm, out)
            wingTops.insert(top)
            line(c1, q1, .eave); line(q2, c2, .eave)
            line(q1, top, .rake); line(top, q2, .rake)
            line(top, r, .ridge)
            line(c1, r, .valley); line(c2, r, .valley)
        }
        if !both { line(pt(x0, -ov), pt(x1, -ov), .eave) }
        // Pitches: the wing's planes are the ones that reach its gable peak.
        for f in t.faces().faces {
            let inWing = f.contains { wingTops.contains($0) }
            t.planes.append(TracePlane(key: TracedRoof.key(f), pitch: inWing ? pw : pm))
        }
        let r = t.solve()
        guard let m = r.model, r.problems.isEmpty else { return (nil, .traceProblems) }
        // The solver puts the fascia at 0: back to heights above the plate.
        let drop = ov * sm
        let pts = m.points.map { RoofPoint(x: $0.x, y: $0.y, z: $0.z - drop) }
        let planes = m.planes.map { p in RoofPlane(id: p.id, pitch: p.pitch, outline: p.outline, walls: p.outline.map { pts[$0] }) }
        var inputs = i
        inputs.eave2 = ov; inputs.gable2 = g
        return (RoofModel(inputs: inputs, length: L, width: W, points: pts, planes: planes, edges: m.edges, ridgeOffset: W / 2, ridgeHeight: hm), nil)
    }

    /// Two slopes a side: steep lower slopes over `breakRun` (level, from each wall), flatter upper slopes to the ridge.
    static func gambrel(_ i: RoofInputs) -> (RoofModel?, RoofIssue2?) {
        guard let L = i.length, let W = i.width, let p1 = i.pitch, let p2 = i.pitch2, let r = i.breakRun else { return (nil, .missing) }
        guard L > 0, W > 0, r > 0 else { return (nil, .zero) }
        guard r < W / 2 - 1e-9 else { return (nil, .breakTooWide) }
        guard p1 >= 0, p2 >= 0, i.eave1 >= 0, i.eave2 >= 0, i.gable1 >= 0, i.gable2 >= 0 else { return (nil, .negative) }
        let s1 = p1 / 12, s2 = p2 / 12
        let z1 = r * s1, zr = z1 + (W / 2 - r) * s2
        let x0 = -i.gable1, x1 = L + i.gable2
        let pts = [
            RoofPoint(x: x0, y: -i.eave1, z: -i.eave1 * s1), RoofPoint(x: x1, y: -i.eave1, z: -i.eave1 * s1),          // 0, 1 eave 1
            RoofPoint(x: x0, y: r, z: z1), RoofPoint(x: x1, y: r, z: z1),                                              // 2, 3 break 1
            RoofPoint(x: x0, y: W / 2, z: zr), RoofPoint(x: x1, y: W / 2, z: zr),                                      // 4, 5 ridge
            RoofPoint(x: x0, y: W - r, z: z1), RoofPoint(x: x1, y: W - r, z: z1),                                      // 6, 7 break 2
            RoofPoint(x: x0, y: W + i.eave2, z: -i.eave2 * s1), RoofPoint(x: x1, y: W + i.eave2, z: -i.eave2 * s1),    // 8, 9 eave 2
        ]
        func wall(_ y: Double, _ z: Double) -> [RoofPoint] { [RoofPoint(x: 0, y: y, z: z), RoofPoint(x: L, y: y, z: z)] }
        let planes = [
            RoofPlane(id: "A", pitch: p1, outline: [0, 1, 3, 2], walls: wall(0, 0) + wall(r, z1).reversed()),
            RoofPlane(id: "B", pitch: p2, outline: [2, 3, 5, 4], walls: wall(r, z1) + wall(W / 2, zr).reversed()),
            RoofPlane(id: "C", pitch: p2, outline: [4, 5, 7, 6], walls: wall(W / 2, zr) + wall(W - r, z1).reversed()),
            RoofPlane(id: "D", pitch: p1, outline: [6, 7, 9, 8], walls: wall(W - r, z1) + wall(W, 0).reversed()),
        ]
        let edges = [
            RoofEdge(id: "R1", kind: .ridge, a: 4, b: 5),
            RoofEdge(id: "B1", kind: .breakLine, a: 2, b: 3), RoofEdge(id: "B2", kind: .breakLine, a: 6, b: 7),
            RoofEdge(id: "E1", kind: .eave, a: 0, b: 1), RoofEdge(id: "E2", kind: .eave, a: 8, b: 9),
            RoofEdge(id: "K1", kind: .rake, a: 0, b: 2), RoofEdge(id: "K2", kind: .rake, a: 2, b: 4), RoofEdge(id: "K3", kind: .rake, a: 4, b: 6), RoofEdge(id: "K4", kind: .rake, a: 6, b: 8),
            RoofEdge(id: "K5", kind: .rake, a: 1, b: 3), RoofEdge(id: "K6", kind: .rake, a: 3, b: 5), RoofEdge(id: "K7", kind: .rake, a: 5, b: 7), RoofEdge(id: "K8", kind: .rake, a: 7, b: 9),
        ]
        return (RoofModel(inputs: i, length: L, width: W, points: pts, planes: planes, edges: edges, ridgeOffset: W / 2, ridgeHeight: zr), nil)
    }

    /// Steep lower slopes on all four sides (`breakRun` level from each wall), then a hip roof or a flat top.
    static func mansard(_ i: RoofInputs) -> (RoofModel?, RoofIssue2?) {
        guard let L0 = i.length, let W0 = i.width, let p1 = i.pitch, let r = i.breakRun else { return (nil, .missing) }
        let p2 = i.pitch2 ?? 0
        guard L0 > 0, W0 > 0, r > 0 else { return (nil, .zero) }
        guard p1 >= 0, p2 >= 0, i.eave1 >= 0 else { return (nil, .negative) }
        let swap = W0 > L0
        let L = max(L0, W0), W = min(L0, W0)
        guard r < W / 2 - 1e-9 else { return (nil, .breakTooWide) }
        let s1 = p1 / 12, s2 = p2 / 12, o = i.eave1, ze = -o * s1, z1 = r * s1
        let c = (W - 2 * r) / 2, zr = z1 + c * s2
        func pt(_ x: Double, _ y: Double, _ z: Double) -> RoofPoint { swap ? RoofPoint(x: y, y: x, z: z) : RoofPoint(x: x, y: y, z: z) }
        var pts = [pt(-o, -o, ze), pt(L + o, -o, ze), pt(L + o, W + o, ze), pt(-o, W + o, ze),      // 0–3 eave corners
                   pt(r, r, z1), pt(L - r, r, z1), pt(L - r, W - r, z1), pt(r, W - r, z1)]          // 4–7 break corners
        func wallsOf(_ q: [(Double, Double, Double)]) -> [RoofPoint] { q.map { pt($0.0, $0.1, $0.2) } }
        var planes = [
            RoofPlane(id: "A", pitch: p1, outline: [0, 1, 5, 4], walls: wallsOf([(0, 0, 0), (L, 0, 0), (L - r, r, z1), (r, r, z1)])),
            RoofPlane(id: "B", pitch: p1, outline: [1, 2, 6, 5], walls: wallsOf([(L, 0, 0), (L, W, 0), (L - r, W - r, z1), (L - r, r, z1)])),
            RoofPlane(id: "C", pitch: p1, outline: [2, 3, 7, 6], walls: wallsOf([(L, W, 0), (0, W, 0), (r, W - r, z1), (L - r, W - r, z1)])),
            RoofPlane(id: "D", pitch: p1, outline: [3, 0, 4, 7], walls: wallsOf([(0, W, 0), (0, 0, 0), (r, r, z1), (r, W - r, z1)])),
        ]
        var edges = [
            RoofEdge(id: "E1", kind: .eave, a: 0, b: 1), RoofEdge(id: "E2", kind: .eave, a: 1, b: 2),
            RoofEdge(id: "E3", kind: .eave, a: 2, b: 3), RoofEdge(id: "E4", kind: .eave, a: 3, b: 0),
            RoofEdge(id: "H1", kind: .hip, a: 0, b: 4), RoofEdge(id: "H2", kind: .hip, a: 1, b: 5),
            RoofEdge(id: "H3", kind: .hip, a: 2, b: 6), RoofEdge(id: "H4", kind: .hip, a: 3, b: 7),
            RoofEdge(id: "B1", kind: .breakLine, a: 4, b: 5), RoofEdge(id: "B2", kind: .breakLine, a: 5, b: 6),
            RoofEdge(id: "B3", kind: .breakLine, a: 6, b: 7), RoofEdge(id: "B4", kind: .breakLine, a: 7, b: 4),
        ]
        if s2 <= 0 {
            planes.append(RoofPlane(id: "E", pitch: 0, outline: [4, 5, 6, 7], walls: [4, 5, 6, 7].map { pts[$0] }))
        } else {
            pts += [pt(r + c, W / 2, zr), pt(L - r - c, W / 2, zr)]                               // 8, 9 ridge ends
            let flatRidge = abs((L - 2 * r) - (W - 2 * r)) < 1e-9
            planes += [
                RoofPlane(id: "E", pitch: p2, outline: flatRidge ? [4, 5, 8] : [4, 5, 9, 8], walls: (flatRidge ? [4, 5, 8] : [4, 5, 9, 8]).map { pts[$0] }),
                RoofPlane(id: "F", pitch: p2, outline: [5, 6, 9], walls: [5, 6, 9].map { pts[$0] }),
                RoofPlane(id: "G", pitch: p2, outline: flatRidge ? [6, 7, 8] : [6, 7, 8, 9], walls: (flatRidge ? [6, 7, 8] : [6, 7, 8, 9]).map { pts[$0] }),
                RoofPlane(id: "H", pitch: p2, outline: [7, 4, 8], walls: [7, 4, 8].map { pts[$0] }),
            ]
            edges += [RoofEdge(id: "H5", kind: .hip, a: 4, b: 8), RoofEdge(id: "H6", kind: .hip, a: 7, b: 8),
                      RoofEdge(id: "H7", kind: .hip, a: 5, b: 9), RoofEdge(id: "H8", kind: .hip, a: 6, b: 9)]
            if !flatRidge { edges.append(RoofEdge(id: "R1", kind: .ridge, a: 8, b: 9)) }
        }
        var inputs = i
        inputs.eave2 = o; inputs.gable1 = o; inputs.gable2 = o
        return (RoofModel(inputs: inputs, length: L0, width: W0, points: pts, planes: planes, edges: edges, ridgeOffset: W / 2, ridgeHeight: zr), nil)
    }

    /// Two planes sloping down to a valley in the middle; the outer edges are the high sides.
    static func butterfly(_ i: RoofInputs) -> (RoofModel?, RoofIssue2?) {
        guard let L = i.length, let W = i.width, let p = i.pitch else { return (nil, .missing) }
        guard L > 0, W > 0 else { return (nil, .zero) }
        guard p > 0 else { return (nil, .flatGable) }
        guard i.eave1 >= 0, i.eave2 >= 0, i.gable1 >= 0, i.gable2 >= 0 else { return (nil, .negative) }
        let s = p / 12, h = W / 2 * s
        let x0 = -i.gable1, x1 = L + i.gable2
        let pts = [
            RoofPoint(x: x0, y: -i.eave1, z: h + i.eave1 * s), RoofPoint(x: x1, y: -i.eave1, z: h + i.eave1 * s),   // 0, 1 high side 1
            RoofPoint(x: x0, y: W / 2, z: 0), RoofPoint(x: x1, y: W / 2, z: 0),                                       // 2, 3 valley
            RoofPoint(x: x0, y: W + i.eave2, z: h + i.eave2 * s), RoofPoint(x: x1, y: W + i.eave2, z: h + i.eave2 * s), // 4, 5 high side 2
        ]
        let planes = [
            RoofPlane(id: "A", pitch: p, outline: [0, 1, 3, 2], walls: [RoofPoint(x: 0, y: 0, z: h), RoofPoint(x: L, y: 0, z: h), RoofPoint(x: L, y: W / 2, z: 0), RoofPoint(x: 0, y: W / 2, z: 0)]),
            RoofPlane(id: "B", pitch: p, outline: [2, 3, 5, 4], walls: [RoofPoint(x: 0, y: W / 2, z: 0), RoofPoint(x: L, y: W / 2, z: 0), RoofPoint(x: L, y: W, z: h), RoofPoint(x: 0, y: W, z: h)]),
        ]
        let edges = [
            RoofEdge(id: "V1", kind: .valley, a: 2, b: 3),
            RoofEdge(id: "T1", kind: .high, a: 0, b: 1), RoofEdge(id: "T2", kind: .high, a: 4, b: 5),
            RoofEdge(id: "K1", kind: .rake, a: 0, b: 2), RoofEdge(id: "K2", kind: .rake, a: 1, b: 3),
            RoofEdge(id: "K3", kind: .rake, a: 2, b: 4), RoofEdge(id: "K4", kind: .rake, a: 3, b: 5),
        ]
        return (RoofModel(inputs: i, length: L, width: W, points: pts, planes: planes, edges: edges, ridgeOffset: W / 2, ridgeHeight: h), nil)
    }
}
