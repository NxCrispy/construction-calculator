import Foundation

// Even spacing checks (the spec's tests A–E plus edge cases).
func runSpacingTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-6) -> Bool { a.map { abs($0 - b) < tol } ?? false }

    // A — standard railing
    let a = EvenSpacing.layout(span: 60, width: 1.5, method: .maxGap(4)).0
    check(a?.count == 11 && a?.gaps == 12 && n(a?.gap, 3.625) && n(a?.centres, 5.125), "spacing A: 11 pieces, 3 5/8 gap, 5 1/8 OC")
    check(n(a?.firstCentre, 4.375) && n(a?.lastCentre, 55.625), "spacing A: centres 4 3/8 … 55 5/8")

    // B — stair railing
    let rail = StairRail.make(.runRise, run: 48, rise: 36, sloped: nil, angle: nil)!
    let b = EvenSpacing.layout(span: rail.run, width: 1.5, method: .maxGap(4)).0
    check(n(rail.sloped, 60) && n(rail.angle, 36.8699, 1e-4), "spacing B: 60 along, 36.87°")
    check(b?.count == 8 && n(b?.gap, 4) && n(b?.centres, 5.5), "spacing B: 8 pieces, 4 gap, 5 1/2 OC level (exact fit, no extra piece)")
    check(n(b.map { rail.along($0.centres) }, 6.875) && n(b?.firstCentre, 4.75) && n(b.flatMap { $0.firstCentre }.map(rail.along), 5.9375),
          "spacing B: along the rail 6 7/8 OC, first centre 5 15/16")
    let steep = StairRail.make(.runAngle, run: 48, rise: nil, sloped: nil, angle: 50)!
    check(EvenSpacing.layout(span: steep.run, width: 1.5, method: .maxGap(4)).0?.count == 8, "spacing B: slope doesn't change the count")
    check(n(StairRail.make(.slopedRise, run: nil, rise: 36, sloped: 60, angle: nil)?.run, 48), "spacing B: sloped length and rise")
    check(n(StairRail.make(.slopedAngle, run: nil, rise: nil, sloped: 60, angle: rail.angle)?.run, 48), "spacing B: sloped length and angle")
    check(StairRail.make(.slopedRise, run: nil, rise: 70, sloped: 60, angle: nil) == nil, "spacing B: rise longer than the slope refused")

    // C — fixed quantity with a check
    let c = EvenSpacing.layout(span: 60, width: 1.5, method: .quantity(10, check: 4)).0
    check(c?.gaps == 11 && n(c?.gap, 4.0909, 1e-4) && n(c?.centres, 5.5909, 1e-4) && c?.withinMax == false, "spacing C: 10 pieces, 4.0909 gap, over the 4\" check")

    // D — metric
    let d = EvenSpacing.layout(span: 1200 / 25.4, width: 40 / 25.4, method: .maxGap(100 / 25.4)).0
    check(d?.count == 8 && d?.gaps == 9 && n(d.map { $0.gap * 25.4 }, 97.778, 1e-3) && n(d.map { $0.centres * 25.4 }, 137.778, 1e-3), "spacing D: metric 8 pieces")

    // E — flush ends
    let e = EvenSpacing.layout(span: 60, width: 3, method: .quantity(5, check: nil), flush: true).0
    check(e?.gaps == 4 && n(e?.gap, 11.25) && n(e?.centres, 14.25) && n(e?.edge(0), 0) && n(e?.farEdge(4), 60), "spacing E: flush ends")
    check(EvenSpacing.layout(span: 60, width: 3, method: .maxGap(4), flush: true).0.map { $0.gap <= 4 && $0.count >= 2 } == true, "spacing E: flush with a max gap")

    // Edges
    check(EvenSpacing.layout(span: 3, width: 1.5, method: .maxGap(4)).0?.count == 0, "spacing: zero pieces when the span is under the max")
    check(EvenSpacing.layout(span: 9, width: 1, method: .maxGap(4)).0?.count == 1, "spacing: exact boundary gives 1 piece (9 = 4 + 1 + 4)")
    check(EvenSpacing.layout(span: 10, width: 3, method: .quantity(4, check: nil)).1 == .tooMany, "spacing: too many pieces")
    check(EvenSpacing.layout(span: 0, width: 1.5, method: .maxGap(4)).1 == .missingSpan, "spacing: zero span")
    check(EvenSpacing.layout(span: 60, width: 1.5, method: .maxGap(0)).1 == .maxGap, "spacing: zero max gap")
    let long = EvenSpacing.layout(span: 1200, width: 1.5, method: .maxGap(4)).0!
    check(n(long.farEdge(long.count - 1) + long.gap, 1200, 1e-9), "spacing: long railing closes exactly")
    let r = EvenSpacing.rounded(a!, step: 1.0 / 16)
    check(r.marks.count == 11 && r.largestGap <= 3.625 + 1.0 / 16 + 1e-9, "spacing: rounded marks stay within a sixteenth")
    // One-tap fix: 10 pieces in 60 in with 1 1/2 in pieces leaves gaps over 4 in; the max-gap count is the fix.
    let over = EvenSpacing.layout(span: 60, width: 1.5, method: .quantity(10, check: 4)).0!
    let fix = EvenSpacing.layout(span: 60, width: 1.5, method: .maxGap(4)).0!
    check(over.withinMax == false && fix.withinMax && fix.count > over.count, "spacing: suggested count fixes the max gap")
    let one = EvenSpacing.layout(span: 60, width: 1.5, method: .quantity(fix.count - 1, check: 4)).0!
    check(!one.withinMax, "spacing: suggested count is the fewest that works")
    // 100 mm and 4 in are different limits.
    check(abs(100 / 25.4 - 4) > 0.06, "spacing: 100 mm is not 4 in")
    // Screenshot job: 96 in run, 60 in rise, 1 1/2 in pieces, 4 in max gap.
    let job = EvenSpacing.layout(span: 96, width: 1.5, method: .maxGap(4), flush: true).0!
    check(job.count == 19 && n(job.gap, 3.75, 1e-9) && n(job.centres, 5.25, 1e-9), "spacing: flush job is 19 at 3 3/4 gap, 5 1/4 o.c.")
    check(n(job.centre(0), 0.75, 1e-9) && n(job.centre(1), 6, 1e-9) && n(job.centre(2), 11.25, 1e-9)
          && n(job.centre(3), 16.5, 1e-9) && n(job.centre(18), 95.25, 1e-9), "spacing: flush job centre marks")
    check(EvenSpacing.layout(span: 96, width: 1.5, method: .maxGap(4), flush: false).0?.count == 17, "spacing: equal gaps job is 17")
    // Along the rail is each horizontal mark scaled, never a running total.
    let jr = StairRail(run: 96, rise: 60)
    check(n(jr.along(job.centre(18)), 95.25 * jr.sloped / 96, 1e-9), "spacing: along-rail mark from the same zero")
}

func quickRoofTests() {
    // Equal slopes: same as the plain footprint.
    let g = QuickRoof(shape: .gable, length: 480, width: 288, front: 6, back: 6, ends: 6, eave: 12, gableOverhang: 12)
    let ref = QuickOrder.footprint(width: 288, length: 480, pitch: 6, eave: 12, gable: 12)!
    check(abs(g.area!.sloped - ref.sloped) < 1e-6 && abs(g.height - 72) < 1e-9, "quick roof: gable matches footprint, 6/12 over 24' is 6'")
    let h = QuickRoof(shape: .hip, length: 480, width: 288, front: 6, back: 6, ends: 6, eave: 12, gableOverhang: 12)
    check(abs(h.area!.sloped - ref.sloped) < 1e-6 && abs(h.area!.projected - ref.projected) < 1e-6, "quick roof: equal-slope hip has the same area")
    check(abs(h.ridgeLength - (480 - 288)) < 1e-9, "quick roof: hip ridge is length minus width")
    // Different slopes: the ridge moves toward the steeper side.
    let a = QuickRoof(shape: .gable, length: 240, width: 240, front: 12, back: 6, ends: 0)
    check(abs(a.ridgeFromFront - 80) < 1e-9 && abs(a.height - 80) < 1e-9, "quick roof: 12/12 and 6/12 meet 80 in from the front")
    check(abs(a.area!.projected - 240 * 240) < 1e-6, "quick roof: plan area is the footprint")
    check(QuickRoof(shape: .hip, length: 100, width: 288, front: 6, back: 6, ends: 3, eave: 0).check == .flatEnds, "quick roof: flat ends flagged")
    check(abs(QuickRoof.slope(height: 72, width: 288)! - 6) < 1e-9, "quick roof: height to slope")
}

func compositeRoofTests() {
    func near(_ a: Double, _ b: Double, _ t: Double = 1e-3) -> Bool { abs(a - b) < t }
    let main = QuickRoof(shape: .hip, length: 504, width: 288, front: 4, back: 4, ends: 4, eave: 16, gableOverhang: 16)
    let alone = RoofComposite.faces(main.parts([]))
    check(alone.count == 4 && near(alone.reduce(0) { $0 + $1.sloped }, main.area!.sloped), "composite: plain hip matches")
    // A hip wing on the front at the same slope: plan area is the union, everything at 4/12.
    let w = QuickWing(side: .front, hip: true)
    let one: (wing: QuickWing, along: Double, out: Double, from: Double, slope: Double?) = (w, 168, 96, 48, nil)
    let f = RoofComposite.faces(main.parts([one]))
    let proj = f.reduce(0) { $0 + $1.projected }
    let expect: Double = 536 * 320 + 200 * 96
    check(near(proj, expect, 0.5), "composite: front wing adds its footprint (\(proj) vs \(expect))")
    check(near(f.reduce(0) { $0 + $1.sloped }, expect * QuickOrder.multiplier(4), 1), "composite: same slope all over")
    // Two wings, like a house with a wing each side at the front.
    let left: (wing: QuickWing, along: Double, out: Double, from: Double, slope: Double?) = (QuickWing(side: .front, hip: true), 144, 72, 0, nil)
    let rightW: (wing: QuickWing, along: Double, out: Double, from: Double, slope: Double?) = (QuickWing(side: .front, hip: true), 144, 84, 360, nil)
    let two = RoofComposite.faces(main.parts([left, rightW]))
    let mainA: Double = 536 * 320
    let wingsA: Double = 176 * 72 + 176 * 84
    let e2 = mainA + wingsA
    check(near(two.reduce(0) { $0 + $1.projected }, e2, 0.5), "composite: two wings")
    // Gable main, gable wing on the left.
    let g = QuickRoof(shape: .gable, length: 480, width: 288, front: 6, back: 6, ends: 6)
    let gwing: (wing: QuickWing, along: Double, out: Double, from: Double, slope: Double?) = (QuickWing(side: .left, hip: false), 120, 144, 84, nil)
    let gw = RoofComposite.faces(g.parts([gwing]))
    check(near(gw.reduce(0) { $0 + $1.projected }, Double(480 * 288 + 120 * 144), 0.5), "composite: gable wing on a gable")
    check(RoofComposite.model(two, length: 504, width: 288, height: 48) != nil, "composite: becomes a model")
}

func swappedHipTests() {
    // 240 long, 480 wide at 4/12 is the same roof as 480 × 240: the hip turns.
    let a = QuickRoof(shape: .hip, length: 480, width: 240, front: 4, back: 4, ends: 4)
    check(a.check == nil && abs(a.ridgeLength - 240) < 1e-9, "hip: ridge along the long side")
}
