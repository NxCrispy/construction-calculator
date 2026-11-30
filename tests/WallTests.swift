import Foundation

// Wall framing engine checks (the spec's tests A–D plus edge cases).
func runWallTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-5) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    var s = FramingSettings()   // 16 in OC, 1 1/2 in studs, single bottom plate, double top plate

    // A — standard rake wall
    let a = WallFraming.frame(WallFraming.rake(length: 168, low: 120, high: 144, highOnLeft: false), settings: s)
    let sec = a.sections[0]
    check(n(sec.rise, 24) && n(sec.angle, 8.130102) && n(sec.pitch, 1.714286) && n(sec.profileLength, 169.705627), "wall A: rise, angle, pitch, profile")
    check(a.studs.count == 12 && a.endStuds == 2 && a.regularStuds == 10, "wall A: 12 studs (2 end + 10 regular)")
    check(a.studs.map(\.mark).prefix(3) == [0, 15.25, 31.25], "wall A: marks 0, 15 1/4, 31 1/4 (stud edges, centres on 16s)")
    let deduction = 1.5 + 3 / cos(sec.angle * .pi / 180)
    check(n(deduction, 4.530458), "wall A: angle-adjusted plate deduction 4.530458")
    check(n(a.studs[0].short, 115.469542) && n(a.studs[0].long, 115.683828), "wall A: low end stud short 115.469542, long 115.683828")
    check(n(a.studs[0].long - a.studs[0].short, 0.214286), "wall A: long − short = 0.214286")
    check(n(a.studs[2].long - a.studs[1].long, 2.285714), "wall A: 2.285714 between regular studs")
    check(a.studs.allSatisfy { $0.cut == .longRight } && n(a.studs[1].angleFromSquare, 8.130102), "wall A: rising right, long point right, 8.13° from square")
    let aL = WallFraming.frame(WallFraming.rake(length: 168, low: 120, high: 144, highOnLeft: true), settings: s)
    check(aL.studs.count == 12 && aL.studs.allSatisfy { $0.cut == .longLeft } && n(aL.studs.last?.short, 115.469542)
          && n(aL.studs.first?.long, 144 - 4.530458), "wall A: reversed, long point left, same lengths mirrored")
    let byPitch = WallFraming.rakeHeights(length: 168, known: 144, knownIsLow: false, pitch: 12 * 24 / 168.0)
    check(n(byPitch.low, 120), "wall A: low height from high height and pitch")
    check(n(WallFraming.pitch(fromAngle: 8.130102), 1.714286), "wall A: pitch from angle")
    check(n(a.area, 168 * 132), "wall A: area = length × average height")

    // B — symmetrical gable
    let b = WallFraming.frame(WallFraming.gable(length: 288, endHeight: 96, peakHeight: 168), settings: s)
    check(b.sections.count == 2 && n(b.sections[0].run, 144) && n(b.sections[1].run, 144) && n(b.points[1].x, 144), "wall B: peak at 144, runs 144 / 144")
    check(n(b.sections[0].angle, 26.565051) && n(abs(b.sections[1].angle), 26.565051) && n(b.sections[0].pitch, 6) && n(b.sections[1].pitch, -6), "wall B: both 26.565°, 6:12")
    check(n(b.sections[0].profileLength, 160.996894) && n(b.sections[1].profileLength, 160.996894), "wall B: both sections 160.996894")
    let peakStud = b.studs.first { $0.x < 144 && $0.x + 1.5 > 144 }
    check(peakStud?.cut == .special && peakStud.map { $0.long > $0.leftLength && $0.long > $0.rightLength } == true, "wall B: the stud under the peak is a special cut")
    check(b.studs.filter { $0.x + 1.5 <= 144 && $0.kind == .regular }.allSatisfy { $0.cut == .longRight }
          && b.studs.filter { $0.x >= 144 }.allSatisfy { $0.cut == .longLeft }, "wall B: cut direction changes at the peak")
    check(n(WallFraming.gable(length: 288, endHeight: 96, pitch: 6)[1].h, 168), "wall B: peak from pitch")

    // C — asymmetrical gable
    let c = WallFraming.frame(WallFraming.asymmetric(length: 288, left: 96, right: 120, peakHeight: 192, peakAt: 192), settings: s)
    check(n(c.sections[0].run, 192) && n(c.sections[1].run, 96) && n(c.sections[0].rise, 96) && n(c.sections[1].rise, -72), "wall C: runs and rises")
    check(n(c.sections[0].pitch, 6) && n(c.sections[1].pitch, -9) && n(c.sections[0].angle, 26.565051) && n(c.sections[1].angle, -36.869898), "wall C: 6:12 and 9:12, independent angles")
    check(n(c.sections[1].profileLength, 120), "wall C: right section 120")
    let regular = c.studs.filter { $0.kind == .regular }.map(\.centre)
    check(zip(regular, regular.dropFirst()).allSatisfy { n($1 - $0, 16) }, "wall C: spacing doesn't restart at the peak")
    let m = WallFraming.mirrored(WallFraming.asymmetric(length: 288, left: 96, right: 120, peakHeight: 192, peakAt: 192))
    check(m.map(\.x) == [0, 96, 288] && m.map(\.h) == [120, 192, 96], "wall C: mirror reverses the peak position")

    // D — custom multi-slope
    let dp = WallFraming.custom(start: 96, sections: [(72, 144), (96, 144), (120, 108)])
    let d = WallFraming.frame(dp, settings: s)
    check(n(d.length, 288) && d.sections.count == 3 && n(d.points[1].x, 72) && n(d.points[2].x, 168), "wall D: 288 long, transitions at 72 and 168")
    check(n(d.sections[0].pitch, 8) && n(d.sections[1].pitch, 0) && n(d.sections[2].pitch, -3.6), "wall D: 8:12, flat, 3.6:12 down")
    check(d.studs.filter { $0.section == 1 && $0.cut != .special }.allSatisfy { $0.cut == .square && $0.angleFromSquare == 0 }, "wall D: flat-section studs are square cut")
    check(d.specialStuds.isEmpty, "wall D: at 16 in OC no stud sits on a slope change")
    var shifted = s
    shifted.firstOffset = 8   // puts a stud centre at 168, right on the second slope change
    let d8 = WallFraming.frame(dp, settings: shifted)
    check(d8.studs.contains { $0.cut == .special && $0.x < 168 && $0.x + 1.5 > 167 } && d8.issues.contains(.specialCuts), "wall D: a stud on a slope change is a special cut")
    check(d.joints.count == 2 && d.joints[0] > 72 && d.joints[0] < 73.5, "wall D: plate joint sits past the profile point (offset lines meet at 72.9)")
    check(n(d.area, 72 * 120 + 96 * 144 + 120 * 126), "wall D: area by trapezoids")

    // Edge cases
    let flat = WallFraming.frame(WallFraming.rake(length: 96, low: 96, high: 96, highOnLeft: false), settings: s)
    check(flat.studs.allSatisfy { $0.cut == .square && n($0.long, 91.5) }, "wall: flat wall, square cuts, 96 − 4 1/2")
    s.doubleEndStuds = true
    let dbl = WallFraming.frame(WallFraming.rake(length: 168, low: 120, high: 144, highOnLeft: false), settings: s)
    check(dbl.endStuds == 4 && !dbl.studs.contains { $0.kind == .regular && $0.x < 3 }, "wall: double end studs, no overlap")
    s.doubleEndStuds = false
    s.layoutFromRight = true
    let fromRight = WallFraming.frame(WallFraming.rake(length: 168, low: 120, high: 144, highOnLeft: false), settings: s)
    check(fromRight.studs.last?.mark == 0 && n(fromRight.studs[fromRight.studs.count - 2].mark, 15.25), "wall: layout from the right")
    s.layoutFromRight = false
    s.heightReference = .clearStud
    let clear = WallFraming.frame(WallFraming.rake(length: 96, low: 92, high: 92, highOnLeft: false), settings: s)
    check(n(clear.studs[0].long, 92), "wall: clear stud heights aren't reduced again")
    s.heightReference = .overall
    s.spacing = 1
    check(WallFraming.frame(WallFraming.rake(length: 168, low: 120, high: 144, highOnLeft: false), settings: s).issues == [.spacingTooSmall], "wall: spacing under the stud width")
    s.spacing = 16
    check(WallFraming.frame(WallFraming.rake(length: 2, low: 120, high: 144, highOnLeft: false), settings: s).issues == [.tooShort], "wall: too short for end studs")
    check(WallFraming.frame(WallFraming.rake(length: 96, low: 3, high: 3, highOnLeft: false), settings: s).issues == [.platesTooThick], "wall: plates thicker than the wall")
    check(!WallFraming.frame(WallFraming.custom(start: 96, sections: [(0, 100)]), settings: s).isValid, "wall: zero-length section rejected")
    let steep = WallFraming.frame(WallFraming.rake(length: 24, low: 96, high: 196, highOnLeft: false), settings: s)
    check(steep.issues.contains(.tooSteep) && steep.studs.allSatisfy { $0.long.isFinite && $0.short > 0 }, "wall: very steep slope flagged, no bad numbers")
    let valley = WallFraming.frame(WallFraming.custom(start: 120, sections: [(96, 96), (96, 120)]), settings: s)
    check(valley.studs.contains { $0.cut == .special } && valley.studs.allSatisfy { $0.short > 0 }, "wall: valley stud is a special cut")
    let bottom = a.bottomPlates.first
    check(a.bottomPlates.count == 1 && n(bottom?.long, 168) && a.topPlates.count == 2 && a.topPlates.allSatisfy { n($0.long, 169.705627) }, "wall A: plates 168 bottom, 2 × 169.705627 top")
    // Equal slopes: the plates meet plumb over the peak, so both edges of each plate are the same length.
    check(b.topPlates.count == 4 && b.topPlates.allSatisfy { n($0.long, 160.996894) && n($0.short, 160.996894) }, "wall B: top plates plumb at the peak")
    // Unequal slopes: the mitre isn't plumb, so a plate's two edges differ.
    check(c.topPlates.contains { abs($0.topEdge - $0.bottomEdge) > 0.01 } && !c.issues.contains(.checkPlateJoint), "wall C: unequal mitre worked out")
    check(n(a.studLinear, a.studs.reduce(0) { $0 + $1.long }) && n(a.plateLinear, 168 + 2 * 169.705627), "wall A: linear footage from the same studs and plates")
    let mm = Quantity(value: 168, dimension: 1)
    check(n(mm.value * 25.4, 4267.2), "wall: metric conversion of the same length")
}
