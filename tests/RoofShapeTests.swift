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
        check(!RoofFraming.make(m, FramingDetail()).members.isEmpty, "shapes: unequal hip is framed")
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

// Framing the newer shapes. Expected values worked out by hand (runs from plan geometry, Pythagoras).
func runRoofShapeFramingTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-3) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    let d = FramingDetail()
    let M6 = 1.25.squareRoot()

    // Hip 40' × 24', sides 6/12, ends 12/12: ridge 28', ends run 6'. Side jacks hit the hip at 2 × their distance.
    var h = RoofInputs(); h.template = .hip; h.length = 480; h.width = 288; h.pitch = 6; h.pitch2 = 12
    let hm = RoofModel.make(h).0!
    let hf = RoofFraming.make(hm, d)
    check(hf.count(.hip) == 4 && hf.count(.jack) == 48 && n(hf.ridge, 336), "framing shapes: unequal hip 4 hips, 48 jacks, 28' ridge")
    let sideJack = hf.members.first { $0.member == .jack && $0.plane == "A" && abs($0.position - 16) < 1e-6 }?.cut
    check(n(sideJack?.run, 32) && n(sideJack?.planAngle, atan(0.5) * 180 / .pi), "framing shapes: side jack run 32\", 26.57° to the hip")
    check(n(sideJack?.longFace, 1.5) && n(sideJack?.deductionLevel, 0.75 / sin(atan(0.5))), "framing shapes: side jack long face and hip deduction")
    let hipCut = hf.members.first { $0.member == .hip }?.cut
    check(n(hipCut?.run, (144.0 * 144 + 72 * 72).squareRoot()) && n(hipCut?.rise, 72), "framing shapes: unequal hip run and rise")
    check(hipCut?.cheek2 != nil && hipCut?.backing2 != nil, "framing shapes: unequal hip has two cheeks and two backings")
    // End rafters get the seat that keeps them at the side rafters' height above the plate.
    let sideCommon = hf.members.first { $0.member == .common && $0.plane == "A" }?.cut
    let endCommon = hf.members.first { $0.member == .common && $0.plane == "B" }?.cut
    check(n(sideCommon?.hap, endCommon?.hap ?? 0) && n(endCommon?.seat, 7.25 * 2.0.squareRoot() - (7.25 * M6 - 1.75)), "framing shapes: end seat matches the side HAP")
    // Equal pitches: same as the regular hip.
    h.pitch2 = nil
    let rf = RoofFraming.make(RoofModel.make(h).0!, d)
    check(rf.count(.jack) == 64 && rf.count(.common) == 28, "framing shapes: regular hip unchanged")

    // T roof: 16' wing, 12' out, centred, all 6/12. Wing ridge meets the main roof 8' in from the back wall.
    var w = RoofInputs(); w.template = .wing; w.length = 480; w.width = 288; w.pitch = 6; w.wingWidth = 192; w.wingLength = 144
    let wf = RoofFraming.make(RoofModel.make(w).0!, d)
    check(wf.count(.valley) == 2 && n(wf.members.first { $0.member == .valley }?.cut?.lineLength, 144), "framing shapes: two 12' valleys")
    check(wf.count(.common) == 71 && wf.count(.valleyJack) == 21, "framing shapes: T 71 commons, 21 valley jacks")
    let mainVJ = wf.members.first { $0.member == .valleyJack && abs($0.position - 160) < 1e-6 }?.cut
    check(n(mainVJ?.run, 128) && mainVJ?.bottomCheek != nil, "framing shapes: main valley jack at 160\" runs 128\"")
    // Wing valley jacks run along x to the wing ridge (x = 240); 16" into the main roof is y = 272.
    let wingVJ = wf.members.first { $0.member == .valleyJack && abs($0.to.x - 240) < 1e-6 && abs($0.to.y - 272) < 1e-6 }?.cut
    check(n(wingVJ?.run, 80), "framing shapes: wing valley jack 16\" into the main roof runs 80\"")
    check(n(wf.ridge, 480 + 144 + 96), "framing shapes: main ridge + wing ridge to where it meets")

    // T roof with 12" overhangs all around: plan area of the outline × 1.118034.
    w.eave1 = 12; w.gable1 = 12
    if let m = RoofModel.make(w).0 {
        check(n(m.totalArea, (504.0 * 312 + 216 * 144) * M6, 1e-2), "framing shapes: T roof area with overhangs")
        check(n(m.total(.valley), 2 * 162, 1e-3), "framing shapes: valleys run out to the overhang corners")
        check(n(m.points.map(\.z).max(), 72, 1e-6), "framing shapes: heights still from the plate")
    } else { check(false, "framing shapes: T roof with overhangs builds") }
    var lw = w; lw.wingOffset = 0
    check(RoofModel.make(lw).1 == .wingOverhangFlush, "framing shapes: L with overhangs refused, not guessed")

    // Gambrel: lower 24/12 over 6', upper 6/12.
    var g = RoofInputs(); g.template = .gambrel; g.length = 480; g.width = 288; g.pitch = 24; g.pitch2 = 6; g.breakRun = 72
    let gf = RoofFraming.make(RoofModel.make(g).0!, d)
    check(gf.count(.common) == 62 && gf.count(.upper) == 62, "framing shapes: gambrel 62 lower, 62 upper")
    check(n(gf.members.first { $0.member == .upper }?.cut?.lineLength, 72 * M6) && n(gf.members.first { $0.member == .common }?.cut?.lineLength, 72 * 5.0.squareRoot()), "framing shapes: gambrel rafter lengths")

    // Butterfly: rafters from the valley up over the outer walls.
    var b = RoofInputs(); b.template = .butterfly; b.length = 480; b.width = 288; b.pitch = 6
    let bf = RoofFraming.make(RoofModel.make(b).0!, d)
    check(bf.count(.common) == 62 && n(bf.members.first?.cut?.run, 144), "framing shapes: butterfly 62 rafters, 12' run")

    // Mansard: 4' band at 24/12 all around, 6/12 hip top.
    var ma = RoofInputs(); ma.template = .mansard; ma.length = 480; ma.width = 288; ma.pitch = 24; ma.pitch2 = 6; ma.breakRun = 48
    let mf = RoofFraming.make(RoofModel.make(ma).0!, d)
    check(mf.count(.hip) == 8 && n(mf.ridge, 192), "framing shapes: mansard 8 hips, 16' top ridge")
    check(n(mf.members.first { $0.member == .hip && $0.plane == "A" }?.cut?.run, 48 * 2.0.squareRoot()), "framing shapes: mansard band hip 4' × √2 run")
}

// Dormers. Worked by hand: a gable dormer 6' wide, front wall 4' in from the main wall, plates 3' above the main
// plate, 8/12: its eaves meet the 6/12 roof 6' in, its ridge (5' up) 10' in.
func runRoofDormerTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-2) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    let M6 = 1.25.squareRoot(), M8 = (1 + 4.0 / 9).squareRoot()
    var g = RoofInputs(); g.length = 480; g.width = 288; g.pitch = 6
    let plain = RoofModel.make(g).0!.totalArea
    g.dormers = [RoofDormer(kind: .gable, plane: "A", width: 72, fromEnd: 204, setBack: 48, wallHeight: 36, pitch: 8)]
    guard let m = RoofModel.make(g).0 else { check(false, "dormers: gable dormer builds"); return }
    check(m.planes.count == 4 && m.cutouts.count == 1, "dormers: two dormer planes, one cut-out")
    check(n(m.totalArea, plain - 3456 * M6 + 2 * 1728 * M8), "dormers: main roof cut out, dormer planes added")
    check(m.count(.valley) == 2 && n(m.edges.filter { $0.kind == .valley }.first.map { m.edgeLength($0) }, (60.0 * 60 + 24 * 24).squareRoot()), "dormers: two valleys")
    check(n(m.dormerFlashing.step, 2 * 24 * M6) && n(m.dormerFlashing.apron, 72), "dormers: step flashing and apron")
    let f = RoofFraming.make(m, FramingDetail())
    check(f.count(.cripple) == 5 && f.count(.trimmer) == 2 && f.count(.valley) == 2, "dormers: 5 cripples, 2 trimmers, 2 valleys")
    let vj = f.members.first { $0.member == .valleyJack && $0.plane == "DM1L" && abs($0.position - 80) < 1e-6 }?.cut
    check(n(vj?.run, 30), "dormers: dormer valley jack 8\" past its eaves runs 30\"")
    var plainInputs = g; plainInputs.dormers = []
    let plainSheets = SheathingLayout.make(RoofModel.make(plainInputs).0!, framing: nil, rafterThickness: 1.5, spacing: 16, SheathingSettings())!
    let dormerSheets = SheathingLayout.make(m, framing: nil, rafterThickness: 1.5, spacing: 16, SheathingSettings())!
    check(dormerSheets.pieces.filter { $0.plane == "A" && $0.full }.count < plainSheets.pieces.filter { $0.plane == "A" && $0.full }.count
          && dormerSheets.pieces.contains { $0.aroundOpening }, "dormers: sheets around the dormer are cut")
    let t = RoofTakeoff.make(m, RoofTakeoffSettings())
    check(t.lines.first { $0.id == "step" }?.quantity == 11, "dormers: step flashing pieces at 5\" exposure")
    // Too tall, below the roof, shed.
    var tall = g; tall.dormers[0].pitch = 18
    check(RoofModel.make(tall).0?.dormerIssues == [.tooTall(0)], "dormers: dormer above the main ridge flagged")
    var low = g; low.dormers[0].wallHeight = 12
    check(RoofModel.make(low).0?.dormerIssues == [.belowRoof(0)], "dormers: plate under the roof flagged")
    var shed = g
    shed.dormers = [RoofDormer(kind: .shed, plane: "A", width: 96, fromEnd: 100, setBack: 24, wallHeight: 40, pitch: 2)]
    if let s = RoofModel.make(shed).0 {
        check(n(s.totalArea, plain - 96 * 84 * M6 + 96 * 84 * (1 + 1.0 / 36).squareRoot()), "dormers: shed dormer runs back 9' to meet the roof")
        check(RoofFraming.make(s, FramingDetail()).count(.cripple) > 0, "dormers: shed dormer cripples")
    }
}

// Install order and offcuts.
func runRoofInstallTests() {
    var h = RoofInputs(); h.template = .hip; h.length = 480; h.width = 288; h.pitch = 6
    guard let m = RoofModel.make(h).0 else { check(false, "install: hip roof builds"); return }
    let f = RoofFraming.make(m, FramingDetail())
    let steps = f.installOrder
    check(steps.map(\.members.count).reduce(0, +) == f.members.count, "install: every member in one step")
    let firstTitle = f.members.contains { $0.isKing } ? "Ridge-end and king commons" : "Hips and valleys"
    check(steps.first?.title == firstTitle && steps.contains { $0.title == "Hips and valleys" }, "install: kings first, then hips")
    if let jacks = steps.first(where: { $0.title.hasPrefix("Jacks") })?.members {
        let firstPlane = jacks.prefix { $0.plane == jacks[0].plane }
        check(zip(firstPlane, firstPlane.dropFirst()).allSatisfy { ($0.cut?.overall ?? 0) <= ($1.cut?.overall ?? 0) + 1e-9 }, "install: jacks shortest first")
    }
    let list = RoofCutList.make(f, FramingDetail())
    let boards = list.boards.values.flatMap { $0 }
    let kept = boards.map { $0.leftover(kerf: 0.125) }.filter { $0 >= RoofCutList.keepOffcut }.count
    check(list.offcuts.values.map(\.count).reduce(0, +) == kept, "install: offcuts are the leftovers worth keeping")
    check(list.offcuts.values.allSatisfy { zip($0, $0.dropFirst()).allSatisfy { $0 >= $1 } }, "install: offcuts longest first")
}
