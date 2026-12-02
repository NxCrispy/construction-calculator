import Foundation

// Phase 5 shapes. Expected values by hand: with one pitch everywhere, sloped area = plan area × multiplier;
// a regular valley over a 96" run at 6/12 is 96 × 1.5 = 144" long.
func runRoofShapeTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-2) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    let M6 = 1.25.squareRoot()

    // T: 40' × 24' main, a 16' wide wing sticking out 12', centred, all 6/12.
    var w = RoofInputs(); w.template = .wing; w.length = 480; w.width = 288; w.pitch = 6; w.wingWidth = 192; w.wingLength = 144
    let (tm, ti) = RoofModel.make(w)
    check(ti == nil && tm != nil, "shapes: T roof builds")
    if let m = tm {
        check(n(m.totalArea, (480 * 288 + 192 * 144) * M6), "shapes: T area = plan × 1.118")
        check(m.count(.valley) == 2 && n(m.total(.valley), 2 * 144), "shapes: two 12' valleys")
        check(m.planes.count == 4, "shapes: T has 4 planes")
    }
    // L: wing flush with end 1.
    w.wingOffset = 0
    check(n(RoofModel.make(w).0?.totalArea, (480 * 288 + 192 * 144) * M6), "shapes: L roof area")
    // Cross gable: wings both sides.
    var c = w; c.template = .crossGable; c.wingOffset = nil
    check(n(RoofModel.make(c).0?.totalArea, (480 * 288 + 2 * 192 * 144) * M6) && RoofModel.make(c).0?.count(.valley) == 4, "shapes: cross gable, 4 valleys")
    // A wing as wide as the main roof meets the main ridge.
    var same = w; same.wingWidth = 288; same.wingOffset = nil
    check(RoofModel.make(same).1 == nil, "shapes: wing ridge level with the main ridge")
    var high = w; high.wingWidth = 400; high.wingOffset = nil
    check(RoofModel.make(high).1 == .wingTooHigh, "shapes: wing higher than the main ridge refused")
    // Steeper wing over a narrower width: unequal pitches still meet (solver checks heights).
    var steep = w; steep.wingWidth = 96; steep.pitch2 = 12; steep.wingOffset = nil
    check(RoofModel.make(steep).1 == nil, "shapes: wing at its own pitch")

    // Gambrel 40' × 24': lower 24/12 over 6' each side, upper 6/12.
    var g = RoofInputs(); g.template = .gambrel; g.length = 480; g.width = 288; g.pitch = 24; g.pitch2 = 6; g.breakRun = 72
    if let m = RoofModel.make(g).0 {
        check(n(m.totalArea, 2 * 480 * (72 * 5.0.squareRoot() + 72 * M6)), "shapes: gambrel area")
        check(n(m.ridgeHeight, 72 * 2 + 72 * 0.5) && m.count(.breakLine) == 2, "shapes: gambrel 15' high, 2 slope breaks")
    } else { check(false, "shapes: gambrel builds") }

    // Mansard 40' × 24': lower 24/12 over 4' all around, upper hip at 6/12.
    var ma = RoofInputs(); ma.template = .mansard; ma.length = 480; ma.width = 288; ma.pitch = 24; ma.pitch2 = 6; ma.breakRun = 48
    if let m = RoofModel.make(ma).0 {
        check(n(m.totalArea, (480 * 288 - 384 * 192) * 5.0.squareRoot() + 384 * 192 * M6), "shapes: mansard area")
        check(m.planes.count == 8, "shapes: mansard 8 planes")
    } else { check(false, "shapes: mansard builds") }
    ma.pitch2 = 0
    check(n(RoofModel.make(ma).0?.totalArea, (480 * 288 - 384 * 192) * 5.0.squareRoot() + 384 * 192), "shapes: mansard with a flat top")

    // Butterfly: same area as a gable, a 40' valley in the middle.
    var b = RoofInputs(); b.template = .butterfly; b.length = 480; b.width = 288; b.pitch = 6
    if let m = RoofModel.make(b).0 {
        check(n(m.totalArea / 144, 1073.312629, 1e-4) && n(m.total(.valley), 480), "shapes: butterfly area and valley")
        let f = RoofPlaneFrame(m, "A")
        check(f != nil && n(f.map { RoofGeometry2D.bounds($0.polygon).v1 }, 144 * M6), "shapes: butterfly plane unfolds from the valley")
    }

    // Hip with steeper ends: sides 6/12, ends 12/12 on 40' × 24'. Ridge 40' − 2 × 6' = 28'.
    var h = RoofInputs(); h.template = .hip; h.length = 480; h.width = 288; h.pitch = 6; h.pitch2 = 12
    if let m = RoofModel.make(h).0 {
        check(n(m.total(.ridge), 336), "shapes: unequal hip ridge 28'")
        check(n(m.totalArea, 2 * (480 + 336) / 2 * 144 * M6 + 2 * 288 * 72 / 2 * 2.0.squareRoot()), "shapes: unequal hip area")
        check(n(m.hipRafter?.run, (144.0 * 144 + 72 * 72).squareRoot()), "shapes: unequal hip run")
        check(RoofFraming.make(m, FramingDetail()).members.isEmpty, "shapes: unequal hip framing not guessed")
    }
    h.pitch2 = 2
    check(RoofModel.make(h).1 == .hipEndsTooFlat, "shapes: ends too flat for the length")
    // Overhang with unequal pitches keeps the fascia level: end overhang = 12 × 6 / 12 = 6".
    h.pitch2 = 12; h.eave1 = 12
    check(n(RoofModel.make(h).0?.inputs.gable1, 6), "shapes: end overhang for a level fascia")

    // Valley flashing in the takeoff: two 12' valleys, 10' pieces with 6" laps → 2 each.
    let t = RoofTakeoff.make(RoofModel.make(w).0!, RoofTakeoffSettings())
    check(t.lines.first { $0.id == "valley" }?.quantity == 4, "shapes: valley flashing 4 pieces")
}

func runRoofTrussExportTests() {
    // 16' at 24" o.c., a truss flush at each end: T01–T09 (reference image 16).
    let plan = TrussPlan()
    let xs = plan.positions(length: 192)
    check(xs.count == 9 && abs(xs[0] - 0.75) < 1e-9 && abs(xs[8] - 191.25) < 1e-9, "trusses: 9 on a 16' building at 24\"")
    check(TrussPlan.mark(8) == "T09", "trusses: marks T01–T09")
    check(RoofCSV.trusses(xs).split(separator: "\n").count == 10, "export: truss CSV rows")
    check(RoofCSV.escape("a,b") == "\"a,b\"" && RoofCSV.escape("12\" x") == "\"12\"\" x\"", "export: CSV escaping")
    var g = RoofInputs(); g.length = 480; g.width = 288; g.pitch = 6
    let m = RoofModel.make(g).0!
    let list = RoofCutList.make(RoofFraming.make(m, FramingDetail()), FramingDetail())
    check(RoofCSV.cutList(list).split(separator: "\n").count == list.groups.count + 1, "export: cut list CSV, one row per group")
    let back = try? JSONDecoder().decode(TrussPlan.self, from: JSONEncoder().encode(plan))
    check(back == plan, "trusses: plan saves")
}
