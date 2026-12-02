import Foundation

// Roof framing checks. Expected values come from the spec's reference cases, framing-square identities
// (seat × slope = heel, depth − seat × sin = wood left) or are worked out by hand, not from the code under test.
func runRoofFramingTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-3) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    let M6 = 1.25.squareRoot()                     // 6/12 rafter multiplier 1.118034
    var d = FramingDetail()

    // Birdsmouth, 2 × 6 at 6/12, 3 1/2" seat: heel 1 3/4", plumb depth 6.149", wood left 5.5 − 3.5 × sin θ.
    d.rafter = Lumber(thickness: 1.5, depth: 5.5)
    let b = RafterCut.make(.common, run: 144, pitch: 6, overhang: 0, detail: d)
    check(n(b.heel, 1.75) && n(b.plumbDepth, 6.14919) && n(b.hap, 6.14919 - 1.75), "framing: birdsmouth heel and HAP")
    check(n(b.remaining, 5.5 - 3.5 / 5.0.squareRoot()), "framing: wood left over the notch")
    check(n(b.plumbFromSquare, 26.565051) && n(b.levelFromSquare, 63.434949), "framing: plumb and level cuts from square")

    // Common, 12' run, 6/12, 18" overhang, 1 1/2" ridge, 2 × 8.
    d.rafter = Lumber(thickness: 1.5, depth: 7.25)
    let c = RafterCut.make(.common, run: 144, pitch: 6, overhang: 18, detail: d)
    check(n((c.lineLength + c.tail) / 12, 15.093459, 1e-5), "framing: rafter + tail 15.093459' (spec)")
    check(n(c.tail, 20.124612, 1e-5), "framing: sloped tail 20.124612\" (spec)")
    check(n(c.shortened, 143.25 * M6) && n(c.deduction, 0.75 * M6), "framing: ridge deduction half the ridge, along the slope")
    check(n(c.overall, 161.25 * M6 + 7.25 * 0.5), "framing: board long point to long point")
    check(c.issues.isEmpty, "framing: common has no issues")
    let flat = c.outline
    check(n(flat.map(\.0).max(), c.overall, 1e-6) && n(flat.map(\.0).min(), 0, 1e-9), "framing: drawn board as long as the cut length")

    // Regular hip, 6/12, 12' common run (spec): 16.970563' run, 18' long, 19.471221°.
    let h = RafterCut.hipOrValley(.hip, commonRun: 144, pitch: 6, overhang: 0, detail: d)
    check(n(h.run / 12, 16.970563, 1e-6) && n(h.lineLength / 12, 18, 1e-9) && n(h.angle, 19.471221, 1e-6), "framing: regular hip (spec)")
    check(n(h.shortened, 216 - 1.125), "framing: hip short ½ the ridge's 45° thickness")
    check(n(h.backing, atan(1.0 / 3) * 180 / .pi) && n(h.drop, 0.75 * 0.5 / 2.0.squareRoot()), "framing: hip backing 18.43°, drop 0.265\"")
    check(n(h.cheek, atan(2 * 2.0.squareRoot() / 3) * 180 / .pi) && h.doubleCheek, "framing: hip double cheek 43.31°")
    check(n(h.hap, c.hap - h.drop!), "framing: dropped hip sits lower by the drop")
    var backed = d; backed.hipTop = .backing
    check(n(RafterCut.hipOrValley(.hip, commonRun: 144, pitch: 6, overhang: 0, detail: backed).hap, c.hap), "framing: backed hip at common HAP")

    // Hip jacks 16" o.c.: each 16 × 1.118034 = 17.8885" longer than the one before, worked out on its own.
    let j1 = RafterCut.make(.jack, run: 16, pitch: 6, overhang: 0, detail: d, hand: .right)
    let j2 = RafterCut.make(.jack, run: 32, pitch: 6, overhang: 0, detail: d, hand: .right)
    check(n(j1.lineLength, 17.88854) && n(j2.lineLength - j1.lineLength, 17.88854), "framing: jack steps 17.8885\"")
    check(n(j1.shortened, (16 - 0.75 * 2.0.squareRoot()) * M6), "framing: jack short ½ the hip's 45° thickness")
    check(n(j1.cheek, atan(2 / 5.0.squareRoot()) * 180 / .pi), "framing: jack cheek 41.81°")

    // Shed: second seat on the high wall with the same HAP, its inside heel twice the low one.
    let sh = RafterCut.shed(run: 120, pitch: 4, low: 12, high: 12, detail: d)
    check(n(sh.highHeel, 2 * 3.5 / 3) && sh.highNotch, "framing: shed high-wall seat")
    check(n(sh.shortened, 132 * (1 + 1.0 / 9).squareRoot()), "framing: shed runs past the high wall")

    // Notch limits.
    var deep = d; deep.rafter = Lumber(thickness: 1.5, depth: 3.5); deep.seat = 5.5
    check(RafterCut.make(.common, run: 100, pitch: 12, overhang: 0, detail: deep).issues.contains(.notchTooDeep), "framing: impossible notch")
    var limit = d; limit.maxNotch = 1.5
    check(RafterCut.make(.common, run: 100, pitch: 6, overhang: 0, detail: limit).issues.contains(.overLimit), "framing: notch over the approved limit")

    // Gable 40' × 24', 16" o.c.: 29 on spacing + 2 at the ends, each side.
    var g = RoofInputs(); g.length = 480; g.width = 288; g.pitch = 6
    let gf = RoofFraming.make(RoofModel.make(g).0!, d)
    check(gf.count(.common) == 62 && gf.count(.fly) == 0 && n(gf.ridge, 480), "framing: gable 62 commons, 40' ridge")
    g.gable1 = 12; g.gable2 = 12
    check(RoofFraming.make(RoofModel.make(g).0!, d).count(.fly) == 4, "framing: fly rafters on gable overhangs")

    // Hip 40' × 24', 16" o.c. from the corners.
    var hi = RoofInputs(); hi.template = .hip; hi.length = 480; hi.width = 288; hi.pitch = 6
    let hf = RoofFraming.make(RoofModel.make(hi).0!, d)
    check(hf.count(.hip) == 4 && hf.count(.jack) == 64 && hf.count(.common) == 28 && n(hf.ridge, 192), "framing: hip 4 hips, 64 jacks, 28 commons, 16' ridge")
    check(hf.members.first { $0.id == "J01" }.map { n($0.cut?.run, 128) } == true, "framing: J01 is the longest jack")
    let list = RoofCutList.make(hf, d)
    let jackGroups = list.groups.filter { $0.member == .jack }
    check(jackGroups.count == 16 && jackGroups.allSatisfy { $0.count == 4 }, "framing: jacks grouped by length and hand, 4 each")
    check(jackGroups.filter { $0.hand == .left }.count == 8, "framing: left and right jacks apart")
    check(list.groups.map(\.count).reduce(0, +) == hf.members.count, "framing: every piece in the cut list once")

    // Stock packing.
    let (boards, long) = RoofCutList.pack([(100, "a"), (100, "b"), (50, "c"), (250, "d")], stocks: [96, 120, 144, 168, 192, 216, 240], kerf: 0.125)
    check(boards.map(\.stock) == [216, 96] && long == ["d"], "framing: stock packing, nothing spliced")

    // Saved detail survives a round trip.
    let back = try? JSONDecoder().decode(FramingDetail.self, from: JSONEncoder().encode(d))
    check(back == d, "framing: detail saves")
}
