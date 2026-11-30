import Foundation

func runLayoutTests() {
    func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }
    let (p, _) = LayoutCalc.plan(length: 96, spacing: 16, width: 1.5, sheet: 48)
    let marks = p!.pieces.map { p!.mark($0, at: .near) }
    check(marks == [0, 15.25, 31.25, 47.25, 63.25, 79.25, 94.5], "layout: 16 OC on 8 ft, near-edge marks (same as before)")
    check(p!.pieces.first?.kind == .end && p!.pieces.last?.kind == .end && p!.count == 7, "layout: end pieces at both ends")
    check(p!.missedJoints.isEmpty && p!.pieces.first { near($0.centre, 48) }?.carriesJoint == true, "layout: 4 ft sheet joint lands on a stud centre")
    check(near(p!.smallestSpace!, 95.25 - 80 - 1.5), "layout: last bay is the smallest space")

    // 19.2 OC with 4 ft sheets: the 48 joint misses (19.2 is meant for 8 ft).
    let (t, _) = LayoutCalc.plan(length: 96, spacing: 19.2, width: 1.5, sheet: 48)
    check(t!.missedJoints.count == 1 && near(t!.missedJoints[0], 48), "layout: 19.2 OC misses the 48 in joint")
    check(t!.pieces.map(\.centre).contains { near($0, 76.8) }, "layout: 19.2 centres")

    // Carried over from the last wall: first centre at 7 1/2.
    let (c, _) = LayoutCalc.plan(length: 60, spacing: 16, width: 1.5, firstCentre: 7.5)
    check(c!.pieces.map(\.centre).filter { $0 > 1 && $0 < 59 } == [7.5, 23.5, 39.5, 55.5], "layout: first centre carried over")

    // Double ends, and no ends.
    let (d, _) = LayoutCalc.plan(length: 96, spacing: 16, width: 1.5, doubleEnds: true)
    check(d!.pieces.prefix(2).map(\.centre) == [0.75, 2.25] && d!.pieces.suffix(2).map(\.centre) == [93.75, 95.25], "layout: double end studs")
    let (n, _) = LayoutCalc.plan(length: 96, spacing: 24, width: 1.5, ends: false)
    check(n!.pieces.map(\.centre) == [24, 48, 72], "layout: no end pieces")
    // A field piece that would touch the end piece is left out.
    let (e, _) = LayoutCalc.plan(length: 97, spacing: 16, width: 1.5)
    check(!e!.pieces.contains { near($0.centre, 96) }, "layout: no piece jammed against the end")

    check(LayoutCalc.plan(length: nil, spacing: 16).1 == .missingLength, "layout: needs a length")
    check(LayoutCalc.plan(length: 96, spacing: 1).1 == .spacingTooSmall, "layout: spacing under the piece width")
    check(LayoutCalc.plan(length: 2, spacing: 16).1 == .tooShort, "layout: plate shorter than its end pieces")
    // Metric: 400 mm with 1220 mm sheets lands every third stud.
    let (m, _) = LayoutCalc.plan(length: 2440 / 25.4, spacing: 400 / 25.4, width: 38 / 25.4, sheet: 1220 / 25.4)
    check(m!.missedJoints.count == 1, "layout: 400 mm misses a 1220 mm joint (1200 ≠ 1220)")
}
