import Foundation

// Phase 4: traced roofs solved into 3-D, and reading drawings. Expected values worked out by hand.
func runRoofTraceTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-3) -> Bool { a.map { abs($0 - b) < tol } ?? false }

    // A 40' × 24' gable traced in inches (y down like a picture): outline, a ridge across the middle, 6/12 both sides.
    var t = TracedRoof()
    let p = [(0.0, 0.0), (480, 0), (480, 144), (480, 288), (0, 288), (0, 144)].map { TracePoint(x: $0.0, y: $0.1) }
    t.points = p
    func L(_ a: Int, _ b: Int, _ k: RoofEdgeKind) -> TraceLine { TraceLine(a: p[a].id, b: p[b].id, kind: k) }
    t.lines = [L(0, 1, .eave), L(1, 2, .rake), L(2, 3, .rake), L(3, 4, .eave), L(4, 5, .rake), L(5, 0, .rake), L(5, 2, .ridge)]
    let faces = t.faces()
    check(faces.faces.count == 2 && faces.open.isEmpty, "trace: outline and ridge close two planes")
    var r = t.solve()
    check(r.problems.contains(.noPitch("A")) && r.model == nil, "trace: a plane without a pitch is reported")
    for f in faces.faces { t.planes.append(TracePlane(key: TracedRoof.key(f), pitch: 6)) }
    r = t.solve()
    check(r.problems.isEmpty, "trace: complete gable has no problems")
    if let m = r.model {
        check(n(m.totalArea / 144, 1073.312629), "trace: traced gable 1,073.31 ft², same as the template")
        check(n(m.total(.ridge), 480) && n(m.ridgeHeight, 72), "trace: ridge 40' at 6' high")
        check(n(m.total(.rake), 4 * 144 * 1.25.squareRoot()), "trace: rakes along the slope")
    }
    // Pitches that don't meet at the ridge: 6/12 and 12/12 over the same 12' runs.
    var bad = t
    bad.planes[1].pitch = 12
    check(bad.solve().problems.contains(.heightsDisagree(2)), "trace: planes that don't meet are flagged")
    // A line that doesn't close anything.
    var open = t
    let extra = TracePoint(x: 600, y: 0)
    open.points.append(extra)
    open.lines.append(TraceLine(a: p[1].id, b: extra.id, kind: .eave))
    check(open.solve().problems.contains(.openLines(1)), "trace: dangling line flagged")
    // Crossing lines.
    var cross = t
    cross.lines.append(L(0, 3, .hip))
    check(cross.crossings > 0, "trace: crossing lines found")
    // Exact length, splitting, calibration.
    var e = t
    e.setLength(e.lines[0].id, to: 500)
    check(n(e.length(e.lines[0]), 500), "trace: typed length moves the far point")
    check(n(TracedRoof.scale(from: (0, 0), to: (300, 400), inches: 480), 0.96), "trace: two-point scale")
    var sc = t
    sc.scale = 0.5
    check(n(sc.solve().model?.footprint, 240 * 144), "trace: scale applies to the plan")

    // A regular hip traced: 4 planes meeting at a 16' ridge, all eaves.
    var h = TracedRoof()
    let hp = [(0.0, 0.0), (480, 0), (480, 288), (0, 288), (144, 144), (336, 144)].map { TracePoint(x: $0.0, y: $0.1) }
    h.points = hp
    func H(_ a: Int, _ b: Int, _ k: RoofEdgeKind) -> TraceLine { TraceLine(a: hp[a].id, b: hp[b].id, kind: k) }
    h.lines = [H(0, 1, .eave), H(1, 2, .eave), H(2, 3, .eave), H(3, 0, .eave), H(0, 4, .hip), H(3, 4, .hip), H(1, 5, .hip), H(2, 5, .hip), H(4, 5, .ridge)]
    for f in h.faces().faces { h.planes.append(TracePlane(key: TracedRoof.key(f), pitch: 6)) }
    let hr = h.solve()
    check(hr.problems.isEmpty && hr.model?.planes.count == 4, "trace: hip traced into 4 planes")
    check(n(hr.model.map { $0.totalArea / 144 }, 1073.312629) && n(hr.model.map { $0.total(.hip) / 12 }, 72), "trace: hip area and 4 × 18' hips")

    // Reading drawings.
    check(BlueprintText.parse("40'-0\"") == [.length(480)], "drawing text: 40'-0\"")
    check(BlueprintText.parse("12' 6 1/2\"") == [.length(150.5)], "drawing text: 12' 6 1/2\"")
    check(BlueprintText.parse("18\"") == [.length(18)], "drawing text: 18\"")
    check(BlueprintText.parse("12 pi 6 po") == [.length(150)], "drawing text: 12 pi 6 po")
    check(BlueprintText.parse("3048 mm") == [.length(120)], "drawing text: 3048 mm")
    check(BlueprintText.parse("PENTE 6/12") == [.pitch(6)], "drawing text: pente 6/12")
    check(BlueprintText.parse("4 1/2:12 pitch") == [.pitch(4.5)], "drawing text: 4 1/2:12")
    check(BlueprintText.parse("SCALE: 1/4\" = 1'-0\"") == [.scale(48)], "drawing text: 1/4\" = 1'-0\" scale, no stray length")
    check(BlueprintText.parse("ÉCHELLE 1:50") == [.scale(50)], "drawing text: échelle 1:50")
    check(BlueprintText.parse("N.T.S.").contains(.notToScale) && BlueprintText.parse("pas à l'échelle").contains(.notToScale), "drawing text: not to scale")
    check(BlueprintText.parse("T01") == [.truss("T01")], "drawing text: truss mark")
    check(n(BlueprintText.disagreement(scale: 0.96, measured: 100, known: 100), 0.04), "drawing text: second reference 4 % off")
}

// Straightening a slanted photo: a 40' × 24' rectangle seen at an angle comes back square with the right scale.
func runPerspectiveTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-6) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    // A known projective view of the rectangle (0,0)-(480,288) inches at 2 px/in.
    let view = Homography(m: [1.1, 0.2, 100, 0.05, 0.9, 80, 0.0004, 0.0002, 1])
    let real: [(Double, Double)] = [(0, 0), (960, 0), (960, 576), (0, 576)]
    let taps = [real[2], real[0], real[3], real[1]].map { view.apply($0)! }      // tapped in any order
    guard let r = PerspectiveFix.make(taps, realWidth: 480, realHeight: 288) else { check(false, "perspective: straightens"); return }
    check(n(r.rect.h / r.rect.w, 0.6), "perspective: real proportions")
    check(n(r.scale, 480 / r.rect.w), "perspective: scale from the real width")
    // The middle of the rectangle lands in the middle.
    let mid = r.transform.apply(view.apply((480, 288))!)!
    check(n(mid.0, r.rect.w / 2, 1e-4) && n(mid.1, r.rect.h / 2, 1e-4), "perspective: centre maps to centre")
    // A point a quarter along the top edge stays a quarter along.
    let q = r.transform.apply(view.apply((240, 0))!)!
    check(n(q.0, r.rect.w / 4, 1e-4) && n(q.1, 0, 1e-4), "perspective: straight lines stay straight, evenly")
    check(PerspectiveFix.order([(0, 0), (10, 0), (5, 0), (0, 10)]) == nil, "perspective: three in a line refused")
}
