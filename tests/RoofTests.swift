import Foundation

// Roof pitch checks (the spec's test table plus edge cases).
func runRoofTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-3) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    let mm = 1 / 25.4

    let (a, _) = RoofPitch.make(.pitchRun, run: 144, pitch: 6)
    check(n(a?.rise, 72) && n(a?.angle, 26.565) && n(a?.rafter, 160.9969), "roof: 12' run 6/12 → 6' rise, 26.565°, 13' 5\"")
    let (b, _) = RoofPitch.make(.pitchRun, run: 288, pitch: 6, runIsSpan: true)
    check(n(b?.run, 144) && n(b?.rise, 72) && n(b?.span, 288), "roof: 24' span → 12' run, 6' rise")
    let (c, _) = RoofPitch.make(.pitchRun, run: 144, pitch: 12)
    check(n(c?.rise, 144) && n(c?.angle, 45) && n(c?.rafter, 203.6468), "roof: 12/12 → 45°, 16' 11 5/8\"")
    let (d, _) = RoofPitch.make(.pitchRun, run: 3000 * mm, pitch: 4)
    check(n(d.flatMap { $0.rise }.map { $0 * 25.4 }, 1000) && n(d.flatMap { $0.rafter }.map { $0 * 25.4 }, 3162.278), "roof: 3000 mm run 4/12 → 1000 mm, 3162.278 mm")
    let (e, _) = RoofPitch.make(.riseRun, rise: 336, run: 480)
    check(n(e?.pitch, 8.4) && n(e?.angle, 34.992) && n(e?.rafter, 585.915), "roof: 480 run 336 rise → 8.4/12, 34.992°, 585.915")
    let (f, _) = RoofPitch.make(.pitchRun, run: 144, pitch: 6, overhang: 18)
    check(n(f?.tail, 20.1246) && n(f?.total, 181.1212) && n(f?.rafter, 160.9969), "roof: 18\" overhang → 20 1/8\" tail, 15' 1 1/8\" total")
    let (g, gi) = RoofPitch.make(.pitchRun, run: 144, pitch: 0)
    check(gi == nil && n(g?.rise, 0) && n(g?.angle, 0) && n(g?.rafter, 144), "roof: 0/12 is flat, 12' long")
    let (h, _) = RoofPitch.make(.angleRun, run: 144, angle: 26.565051177)
    check(n(h?.pitch, 6) && n(h?.rise, 72), "roof: angle and run")
    let (i, _) = RoofPitch.make(.pitchRise, rise: 72, pitch: 6)
    check(n(i?.run, 144), "roof: pitch and rise → run")
    check(n(a?.plumbCut, 63.435) && n(a?.levelCut, 26.565), "roof: cut angles 63.435° and 26.565°")
    let (r, _) = RoofPitch.make(.pitchRun, run: 144, pitch: 6, overhang: 18, ridge: 1.5)
    check(n(r?.adjusted, (144 + 18 - 0.75) * 1.118034) && n(r?.ridgeDeduction, 0.75 * 1.118034), "roof: ridge board deduction")
    check(n(RoofPitch.make(.pitchRun, run: 144, pitch: 8.5).0?.rise, 102), "roof: fractional pitch 8 1/2")
    check(RoofPitch.make(.riseRun, rise: 10, run: 0).1 == .zeroRun, "roof: zero run")
    check(RoofPitch.make(.pitchRise, rise: 0, pitch: 0).1 == .zeroPitchRise, "roof: zero pitch and rise")
    check(RoofPitch.make(.angleRun, run: 100, angle: 90).1 == .angle, "roof: 90° refused")
    check(RoofPitch.make(.pitchRun, run: 10, pitch: 6, ridge: 30).1 == .ridge, "roof: ridge too thick")
    let (slope, si) = RoofPitch.make(.pitchRun, pitch: 6)
    check(si == nil && slope?.rafter == nil && n(slope?.percent, 50) && n(slope?.risePerMetre, 500), "roof: pitch only converts, no lengths")
    check(n(RoofPitch.make(.pitchRun, run: 144, pitch: 24).0?.angle, 63.435), "roof: steeper than 12/12")
}
