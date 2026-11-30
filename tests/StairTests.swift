import Foundation

// Stairs & stringers checks (the spec's tests 1–5 and the examples sheet).
func runStairTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-3) -> Bool { a.map { abs($0 - b) < tol } ?? false }

    // 1 — 105 in rise, 15 risers, 10 in run
    var i = StairInput(rise: 105, unitRun: 10, risers: 15)
    let r1 = StairCalc.solve(i).0!
    let f1 = r1.flights[0]
    check(n(r1.riser, 7) && f1.treads == 14 && n(f1.run, 140) && n(r1.angle, 34.992), "stairs 1: 7 in riser, 14 treads, 140 run, 34.99°")
    check(n(f1.pitchLine, 170.892) && n(r1.envelope, 175) && abs(f1.pitchLine - (r1.envelope ?? 0)) > 1, "stairs 1: pitch line 170.89 ≠ envelope 175")

    // Examples sheet 1 — 49 in rise, 7 risers
    let e1 = StairCalc.solve(StairInput(rise: 49, unitRun: 10, risers: 7)).0!
    check(e1.flights[0].treads == 6 && n(e1.flights[0].run, 60) && n(e1.flights[0].pitchLine, 73.239) && n(e1.envelope, 77.466), "stairs: 49 in example")

    // 2 — the old screenshot geometry: 48 × 48, 7 risers
    let r2 = StairCalc.solve(StairInput(rise: 48, availableRun: 48, risers: 7)).0!
    check(r2.flights[0].treads == 6 && n(r2.riser, 48.0 / 7, 1e-9) && n(r2.unitRun, 8) && n(r2.angle, 40.601) && n(r2.envelope, 67.882),
          "stairs 2: 6 treads, 48/7 riser, 8 in run, 40.6°, envelope 67.88")

    // 3 — tread thickness: first rough riser
    i = StairInput(rise: 49, unitRun: 10, risers: 7, treadThickness: 1)
    let r3 = StairCalc.solve(i).0!
    check(n(r3.stringers[0].firstRough, 6) && n(r3.riser, 7), "stairs 3: 7 in finished, 1 in tread → 6 in rough first riser")
    i.bearsOnSubfloor = true; i.lowerFinish = 0.5
    check(n(StairCalc.solve(i).0!.stringers[0].firstRough, 6.5), "stairs 3: on the subfloor under a 1/2 in finish → 6 1/2")

    // 4 — landing 7/8
    i = StairInput(kind: .landing, rise: 105, unitRun: 10, risers: 15, landingDepth: 36)
    let r4 = StairCalc.solve(i).0!
    check(r4.flights[0].risers == 7 && r4.flights[1].risers == 8 && n(r4.landingElevation, 49) && n(r4.flights[1].rise, 56), "stairs 4: 7/8 split, landing at 49")
    check(r4.flights[0].treads == 6 && r4.flights[1].treads == 7 && n(r4.flights[0].run, 60) && n(r4.flights[1].run, 70) && n(r4.footprint.x, 166),
          "stairs 4: 6 + 7 treads, 60 + 36 + 70 = 166")
    i.shift = 1
    let moved = StairCalc.solve(i).0!
    check(moved.flights[0].risers == 8 && moved.flights[1].risers == 7 && moved.risers == 15 && n(moved.riser, 7), "stairs 4: moving a riser keeps 15 and 7 in")

    // 5 — rough floors
    check(n(StairCalc.finishedRise(rough: 108, lower: 0.5, upper: 0.75), 108.25), "stairs 5: 108 rough → 108 1/4 finished")
    let r5 = StairCalc.solve(StairInput(roughRise: 108, lowerFinish: 0.5, upperFinish: 0.75, unitRun: 10)).0!
    check(n(r5.finishedRise, 108.25) && r5.risers == 14, "stairs 5: riser count from the finished rise")

    // Stringers: 36 wide, 1 1/2 thick, 18 max → 3 at 17 1/4
    let sc = StairCalc.stringerCount(width: 36, maxSpacing: 18, thickness: 1.5)
    check(sc?.count == 3 && n(sc?.spacing, 17.25), "stairs: 3 stringers at 17 1/4 OC")

    // Recommendation and limits
    let auto = StairCalc.solve(StairInput(rise: 108, unitRun: 10)).0!
    check(auto.risers == 14 && auto.riser <= 7.75, "stairs: 108 in → 14 risers under 7 3/4")
    let over = StairCalc.solve(StairInput(rise: 108, unitRun: 10, risers: 12)).0!
    check(over.warnings.contains(.riserOverMax) && over.suggestion == 14, "stairs: manual 12 warns and suggests 14")
    check(StairCalc.solve(StairInput(rise: 49, unitRun: 10, risers: 7, treadThickness: 8)).1 == .treadThickness, "stairs: tread thicker than the riser")
    check(StairCalc.solve(StairInput(rise: 0, unitRun: 10)).1 == .rise, "stairs: zero rise")

    // Throat and stock
    i = StairInput(rise: 105, unitRun: 10, risers: 15, treadThickness: 1, boardDepth: 11.25)
    let s = StairCalc.solve(i).0!.stringers[0]
    check(n(s.throat, 11.25 - 70 / hypot(7, 10)), "stairs: throat = depth − notch")
    check((s.stock ?? 0) > s.flight.pitchLine && (s.stock ?? 0) < s.flight.pitchLine + 30, "stairs: stock length from the cut piece")
    i.top = .rim
    check(StairCalc.solve(i).0!.stringers[0].topHeight == nil && StairCalc.solve(i).0!.stringers[0].stock == nil, "stairs: rim cut needs the subfloor first")
    i.subfloor = 0.75
    let rim = StairCalc.solve(i).0!.stringers[0], tread = StairCalc.solve(StairInput(rise: 105, unitRun: 10, risers: 15, treadThickness: 1, boardDepth: 11.25)).0!.stringers[0]
    check(n((tread.topHeight ?? 0) - (rim.topHeight ?? 0), 0.75), "stairs: rim top 3/4 below the floor-as-tread top")

    // Steps from full precision
    let st = StairCalc.solve(StairInput(rise: 100, unitRun: 9.3, risers: 13)).0!.steps(0)
    check(n(st.last?.finished, 100, 1e-9) && n(st[6].x, 6 * 9.3, 1e-9), "stairs: step layout closes exactly at the top")

    // L and U footprints
    let l = StairCalc.solve(StairInput(kind: .lShaped, rise: 105, unitRun: 10, risers: 15, landingDepth: 36, width: 36)).0!
    check(n(l.footprint.x, 36 + 70) && n(l.footprint.y, 60 + 36), "stairs: L footprint")
    let u = StairCalc.solve(StairInput(kind: .uShaped, rise: 105, unitRun: 10, risers: 15, shift: -2, landingDepth: 40, width: 36, gap: 4)).0!
    check(n(u.footprint.x, 76) && n(u.footprint.y, max(u.flights[0].run, u.flights[1].run) + 40), "stairs: U footprint uses the longer flight")

    // Headroom
    var hi = StairInput(rise: 105, unitRun: 10, risers: 15)
    hi.structure = 12; hi.opening = 100; hi.minHeadroom = 80
    let hr = StairCalc.solve(hi).0!
    check(n(hr.headroom, (105 - 12) - (7 + 0.7 * 40)) && hr.warnings.contains(.headroom) == ((hr.headroom ?? 0) < 80), "stairs: headroom at the opening edge")

    // Headroom on a landing stair: checked over the top flight.
    var lh = StairInput(kind: .landing, rise: 105, unitRun: 10, risers: 15, landingDepth: 36)
    lh.structure = 12; lh.opening = 40; lh.minHeadroom = 80
    let lr = StairCalc.solve(lh).0!
    let top = lr.flights[1]
    check(n(lr.headroom, (105 - 12) - (top.base + 7 + 0.7 * (top.run - 40))), "stairs: landing headroom on the top flight")
    check(n(lr.openingNeeded, top.run - ((105 - 12 - 80) - top.base - 7) / 0.7), "stairs: landing opening needed")
}
