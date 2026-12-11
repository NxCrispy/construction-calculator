import Foundation

// The Roof Builder brief's reference tests (section 10).
func runRoofBriefTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-6) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    // 12 ft run, 6/12: rise 6 ft, 26.565051°, common 13.416408 ft.
    let p = RoofPitch.make(.pitchRun, run: 144, pitch: 6).0
    // Convert only: 6/12 ↔ 26.565051° ↔ 50 %.
    check(n(RoofPitch.make(.convert, angle: 26.565051).0?.pitch, 6, 1e-5) && n(RoofPitch.make(.convert, percent: 50).0?.pitch, 6)
          && n(RoofPitch.make(.convert, pitch: 6).0?.percent, 50), "brief: pitch, angle and percent convert")
    check(n(p?.rise, 72) && n(p?.angle, 26.565051) && n(p.flatMap { $0.rafter }.map { $0 / 12 }, 13.416408), "brief: 12 ft run at 6/12")
    // 18 in level tail: 20.124612 in along the slope, 15.093459 ft in all.
    let t = RoofPitch.make(.pitchRun, run: 144, pitch: 6, overhang: 18).0
    check(n(t?.tail, 20.124612) && n(t.flatMap { $0.total }.map { $0 / 12 }, 15.093459), "brief: 18 in tail")
    // Equal 6/12 hip, common run 12 ft, square corner: hip run 16.970563 ft, rise 6 ft, 18 ft long, 19.471221°.
    var h = RoofInputs(); h.template = .hip; h.length = 480; h.width = 288; h.pitch = 6
    if let m = RoofModel.make(h).0, let hip = m.edges.first(where: { $0.kind == .hip }) {
        let a = m.points[hip.a], b = m.points[hip.b]
        let run = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
        check(n(run / 12, 16.970563) && n(abs(b.z - a.z) / 12, 6) && n(m.edgeLength(hip) / 12, 18)
              && n(atan(abs(b.z - a.z) / run) * 180 / .pi, 19.471221), "brief: regular hip run, rise, length, angle")
        // Jacks 16 in apart on a 45° hip: 17.888544 in shorter each, worked out one by one.
        let f = RoofFraming.make(m, FramingDetail())
        let plane = f.members.filter { $0.member == .jack }.first?.plane
        let runs = f.members.filter { $0.member == .jack && $0.plane == plane }.compactMap { $0.cut?.run }.sorted()
        let mult = QuickOrder.multiplier(6)
        check(runs.count > 2 && zip(runs, runs.dropFirst()).contains { n(($1 - $0) * mult, 17.888544) }, "brief: jack interval 17.888544 in")
    } else { check(false, "brief: hip roof builds") }

    // Quick material order.
    let s = QuickOrderSettings()
    let ft2 = 144.0
    if let a = QuickOrder.footprint(width: 288, length: 480, pitch: 6, eave: 0, gable: 0),
       let o = QuickOrder.make(sloped: a.sloped, projected: a.projected, waste: 10, s) {
        check(n(a.projected / ft2, 960) && n(a.sloped / ft2, 1073.312629), "brief: 24 × 40 at 6/12 → 1,073.312629 ft²")
        check(o.minimumSheets == 34 && o.sheets == 37 && o.bundles == 37, "brief: 34 sheets minimum, 37 at 10%, 37 bundles")
        var three = s; three.bundleCoverage = 14_400 / 3
        check(QuickOrder.make(sloped: a.sloped, waste: 10, three)?.bundles == 36, "brief: 36 bundles at 3 per square")
    }
    if let a = QuickOrder.footprint(width: 360, length: 480, pitch: 6, eave: 12, gable: 12),
       let o = QuickOrder.make(sloped: a.sloped, projected: a.projected, waste: 10, s) {
        check(n(a.projected / ft2, 32 * 42) && n(a.sloped / ft2, 1502.637681), "brief: 30 × 40, 12 in overhang → 1,502.637681 ft²")
        check(o.minimumSheets == 47 && o.sheets == 52 && o.bundles == 52, "brief: 47 sheets minimum, 52 at 10%, 52 bundles")
        var three = s; three.bundleCoverage = 14_400 / 3
        var four = s; four.bundleCoverage = 14_400 / 4
        check(QuickOrder.make(sloped: a.sloped, waste: 10, three)?.bundles == 50 && QuickOrder.make(sloped: a.sloped, waste: 10, four)?.bundles == 67,
              "brief: 50 bundles at 3 per square, 67 at 4")
    }
    if let area = QuickOrder.area(count: 50, of: .sheets, s) {
        var third = s; third.bundleCoverage = (100.0 / 3) * 144
        check(QuickOrder.make(sloped: area, waste: 0, s)?.bundles == 50 && QuickOrder.make(sloped: area, waste: 0, third)?.bundles == 48,
              "brief: 50 sheets → 50 bundles, 48 at 33 1/3 ft²")
    }
    check(QuickOrder.area(1073.312629 * ft2, kind: .sloped, pitch: 6)?.sloped == 1073.312629 * ft2, "brief: a sloped area isn't multiplied again")
    check(n(QuickOrder.area(960 * ft2, kind: .projected, pitch: 6)?.sloped, 1073.312629 * ft2, 1e-3), "brief: a plan area gets the pitch")
    check(QuickOrder.area(960 * ft2, kind: .projected, pitch: nil) == nil, "brief: a plan area needs the pitch")
    check(QuickOrder.footprint(width: 0, length: 480, pitch: 6, eave: 0, gable: 0) == nil, "brief: no area without a width")
    check(QuickOrder.footprint(width: 288, length: 480, pitch: 0, eave: 0, gable: 0)?.sloped == 288 * 480, "brief: pitch 0 is flat")

    // Reading a roof plan: written dimensions only.
    let plan: [PlanText] = [
        PlanText(text: "A-104  ROOF PLAN", page: 4, x: 0, y: 0, w: 200, h: 20),
        PlanText(text: "40'-0\"", page: 4, x: 300, y: 100, w: 60, h: 14),
        PlanText(text: "30'-0\"", page: 4, x: 100, y: 300, w: 14, h: 60, vertical: true),
        PlanText(text: "6/12", page: 4, x: 300, y: 250, w: 30, h: 14),
        PlanText(text: "6/12", page: 4, x: 300, y: 400, w: 30, h: 14),
        PlanText(text: "12\" O.H. TYP.", page: 4, x: 500, y: 500, w: 80, h: 14),
        PlanText(text: "2X6 @ 16\" O.C.", page: 4, x: 50, y: 600, w: 80, h: 14),
        PlanText(text: "MAIN FLOOR PLAN", page: 2, x: 0, y: 0, w: 200, h: 20),
        PlanText(text: "38'-0\"", page: 2, x: 300, y: 100, w: 60, h: 14),
    ]
    let r = RoofPlanReader.read(plan)
    check(r.pages[4] == .roofPlan && r.pages[2] == .floorPlan, "plan: roof plan and floor plan pages")
    check(n(r.length.value, 480) && n(r.width.value, 360) && n(r.pitch.value, 6) && n(r.overhang.value, 12) && r.readyForMaterials,
          "plan: 40'-0\" × 30'-0\", 6/12, 12\" overhang from the roof plan")
    check(r.length.source?.text == "40'-0\"" && r.length.status == .extracted, "plan: keeps the source text")
    if let a = QuickOrder.footprint(width: r.width.value!, length: r.length.value!, pitch: r.pitch.value!, eave: r.overhang.value!, gable: r.overhang.value!) {
        check(n(a.sloped / ft2, 1502.637681), "plan: same answer as typing it in")
    }
    var twoPlans = plan
    twoPlans.append(PlanText(text: "ROOF PLAN B", page: 5, x: 0, y: 0, w: 10, h: 10))
    twoPlans.append(PlanText(text: "42'-0\"", page: 5, x: 300, y: 100, w: 60, h: 14))
    check(RoofPlanReader.read(twoPlans).length.status == .conflicting, "plan: different overall lengths are a conflict, not averaged")
    let noPitch = RoofPlanReader.read(plan.filter { $0.text != "6/12" })
    check(noPitch.pitch.status == .missing && !noPitch.readyForMaterials, "plan: missing pitch asked for, not guessed")
    let flat = RoofPlanReader.read(plan.map { var t = $0; t.vertical = false; return t })
    check(n(flat.length.value, 480) && n(flat.width.value, 360) && flat.width.status == .needsReview, "plan: no rotated text → review")
    // An L or T: 40 × 24 main, a 16 ft wide wing 12 ft out, 6/12, 12 in overhang all around.
    // Plan 165 888 in², perimeter 1824 in: 165 888 + 1824 × 12 + 4 × 144 = 188 352 in² (offset of a rectilinear outline).
    if let a = QuickOrder.footprint(width: 288, length: 480, pitch: 6, eave: 12, gable: 12, wingWidth: 192, wingProjection: 144) {
        check(n(a.projected, 188_352) && n(a.sloped, 188_352 * 1.25.squareRoot()), "brief: L or T footprint with overhang")
    } else { check(false, "brief: L or T footprint") }
    check(QuickOrder.footprint(width: 288, length: 480, pitch: 6, eave: 0, gable: 0, wingWidth: 500, wingProjection: 144) == nil,
          "brief: a wing wider than the main length is refused")
    if let a = QuickOrder.footprint(width: 288, length: 480, pitch: 6, eave: 0, gable: 0, wingWidth: 192, wingProjection: 144, wingPitch: 12) {
        check(n(a.sloped, 138_240 * 1.25.squareRoot() + 27_648 * 2.squareRoot()), "brief: a steeper wing")
    }
    // A screenshot of the plan alone: no title, so the sizes are taken from it but need a look.
    let bare = RoofPlanReader.read([PlanText(text: "40'-0\"", page: 1, x: 300, y: 80, w: 60, h: 14),
                                    PlanText(text: "30’-0”", page: 1, x: 40, y: 300, w: 14, h: 60, vertical: true),
                                    PlanText(text: "6/12", page: 1, x: 300, y: 300, w: 30, h: 14)])
    check(n(bare.length.value, 480) && n(bare.width.value, 360) && bare.length.status == .needsReview && bare.guessedPages
          && n(bare.pitch.value, 6) && bare.lengthLines == 2, "plan: untitled screenshot still read, marked for a look")
    check(RoofPlanReader.lengths("40-0\"") == [480] && RoofPlanReader.lengths("12-6 1/2\"") == [150.5]
          && RoofPlanReader.lengths("2-2x10") == [] && RoofPlanReader.lengths("24‘-0“") == [288], "plan: feet marks lost or odd still read")
    // A French set like a real one: a cover listing every sheet, elevations, a foundation, ground and upper floor,
    // and a roof plan with pitches only ("PLAN TOITURE", "PLAN ETAGE": no DE / D').
    let set: [PlanText] = [
        PlanText(text: "A5 PLAN SOUS-SOL A6 PLAN REZ-DE-CHAUSSÉE A7 PLAN ÉTAGE A8 PLAN TOITURE A1 ÉLÉVATION AVANT", page: 1, x: 0, y: 0, w: 400, h: 14),
        PlanText(text: "TITRE: ELEVATION AVANT", page: 2, x: 0, y: 0, w: 100, h: 14),
        PlanText(text: "10'-9\"", page: 2, x: 0, y: 40, w: 60, h: 14),
        PlanText(text: "TITRE: PLAN FONDATION", page: 6, x: 0, y: 0, w: 100, h: 14),
        PlanText(text: "43'-8\"", page: 6, x: 0, y: 40, w: 60, h: 14),
        PlanText(text: "TITRE: PLAN REZ-DE-CHAUSSEE", page: 7, x: 0, y: 0, w: 100, h: 14),
        PlanText(text: "42'-0\"", page: 7, x: 0, y: 40, w: 60, h: 14),
        PlanText(text: "38'-0\"", page: 7, x: 0, y: 60, w: 60, h: 14),
        PlanText(text: "NIVEAU + 100'-0\"", page: 7, x: 0, y: 100, w: 90, h: 14),
        PlanText(text: "EL. 98'-8\"", page: 7, x: 0, y: 120, w: 90, h: 14),
        PlanText(text: "35'-10\"", page: 7, x: 0, y: 80, w: 14, h: 60, vertical: true),
        PlanText(text: "TITRE: PLAN ETAGE", page: 8, x: 0, y: 0, w: 100, h: 14),
        PlanText(text: "36'-0\"", page: 8, x: 0, y: 40, w: 60, h: 14),
        PlanText(text: "4/12", page: 9, x: 0, y: 40, w: 30, h: 14), PlanText(text: "4/12", page: 9, x: 0, y: 80, w: 30, h: 14),
        PlanText(text: "TITRE: PLAN TOITURE", page: 9, x: 0, y: 0, w: 100, h: 14),
        PlanText(text: "TOUS DES DÉBORDS DE TOIT ONT 16\" DE LA FINI", page: 10, x: 0, y: 0, w: 300, h: 14),
    ]
    let fr = RoofPlanReader.read(set)
    check(fr.pages[1] == .other && fr.pages[9] == .roofPlan && fr.pages[8] == .floorPlan && fr.pages[6] == .floorPlan,
          "plan: cover sheet isn't a plan; PLAN TOITURE / PLAN ETAGE / PLAN FONDATION recognised")
    check(n(fr.length.value, 504) && n(fr.width.value, 430) && fr.length.status == .extracted && n(fr.pitch.value, 4)
          && n(fr.overhang.value, 16), "plan: roof plan with pitches only → ground floor sizes, roof pitch, overhang note")
    check(RoofPlanReader.lengths("４２'-０\"") == [504], "plan: full-width digits read")
    // No titles read at all: the site plan's 134 ft lot line loses to the plans that share 35'-10".
    let untitled: [PlanText] = [
        PlanText(text: "134'-6 1/4\"", page: 11, x: 0, y: 0, w: 80, h: 14), PlanText(text: "59'-0 3/4\"", page: 11, x: 0, y: 40, w: 14, h: 80, vertical: true),
        PlanText(text: "43'-8\"", page: 6, x: 0, y: 0, w: 60, h: 14), PlanText(text: "35'-10\"", page: 6, x: 0, y: 40, w: 14, h: 60, vertical: true),
        PlanText(text: "42'-0\"", page: 7, x: 0, y: 0, w: 60, h: 14), PlanText(text: "35'-10\"", page: 7, x: 0, y: 40, w: 14, h: 60, vertical: true),
        PlanText(text: "38'-0\"", page: 8, x: 0, y: 0, w: 60, h: 14), PlanText(text: "35'-10\"", page: 8, x: 0, y: 40, w: 14, h: 60, vertical: true),
    ]
    let u = RoofPlanReader.read(untitled)
    check(n(u.width.value, 430) && u.length.value.map { $0 < 600 } == true && u.length.status == .conflicting,
          "plan: untitled set ignores the site plan, lets you pick the length")
    let ell = RoofPlanReader.read(plan + [PlanText(text: "16'-0\"", page: 4, x: 200, y: 700, w: 60, h: 14),
                                           PlanText(text: "12'-0\"", page: 4, x: 600, y: 300, w: 14, h: 60, vertical: true),
                                           PlanText(text: "16'-0\"", page: 4, x: 260, y: 720, w: 60, h: 14)])
    check(ell.otherLengths.compactMap(\.value) == [192, 144] && n(ell.length.value, 480) && n(ell.width.value, 360),
          "plan: wing lengths offered once each, overall kept")
    check(RoofPlanReader.read([PlanText(text: "ROOF PLAN  NOT TO SCALE", page: 1, x: 0, y: 0, w: 1, h: 1)]).notToScale, "plan: NTS noticed")
}
