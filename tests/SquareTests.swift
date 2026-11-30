import Foundation

// Diagonal / square checks (the spec's test list plus edge cases).
func runSquareTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-9) -> Bool { a.map { abs($0 - b) < tol } ?? false }

    // Right triangle
    check(n(SquareCalc.rightTriangle(run: 36, rise: 48, diagonal: nil, solve: .diagonal).0, 60), "square: 3, 4 → 5 ft")
    check(n(SquareCalc.rightTriangle(run: 144, rise: 108, diagonal: nil, solve: .diagonal).0, 180), "square: 12, 9 → 15 ft")
    check(n(SquareCalc.rightTriangle(run: nil, rise: 144, diagonal: 180, solve: .run).0, 108), "square: rise 12, diagonal 15 → run 9 ft")
    check(n(SquareCalc.rightTriangle(run: 144, rise: nil, diagonal: 156, solve: .rise).0, 60), "square: run 12, diagonal 13 → rise 5 ft")
    check(n(SquareCalc.rightTriangle(run: 600 / 25.4, rise: 800 / 25.4, diagonal: nil, solve: .diagonal).0.map { $0 * 25.4 }, 1000, 1e-9),
          "square: 600, 800 → 1000 mm")
    check(SquareCalc.rightTriangle(run: 144, rise: nil, diagonal: 144, solve: .rise).1 == .diagonalTooShort, "square: diagonal not longer than a side")
    check(SquareCalc.rightTriangle(run: 0, rise: 12, diagonal: nil, solve: .diagonal).1 == .notPositive, "square: zero refused")
    // Swapping run and rise or switching what's solved keeps exact values.
    let d = SquareCalc.rightTriangle(run: 144, rise: 108, diagonal: nil, solve: .diagonal).0!
    check(n(SquareCalc.rightTriangle(run: nil, rise: 108, diagonal: d, solve: .run).0, 144), "square: switching the solved side round-trips")

    // Corner
    let exact = SquareCalc.corner(sideA: 36, sideB: 48, measured: 60).0!
    check(n(exact.target, 60) && n(exact.error, 0) && n(exact.angle, 90, 1e-9), "corner: 3-4-5 exact")
    let long = SquareCalc.corner(sideA: 36, sideB: 48, measured: 60.5).0!
    check(n(long.error, 0.5) && (long.angle ?? 0) > 90, "corner: 1/2 in too long → close (angle over 90°)")
    let short = SquareCalc.corner(sideA: 36, sideB: 48, measured: 59.75).0!
    check(n(short.error, -0.25) && (short.angle ?? 99) < 90, "corner: 1/4 in too short → open")
    check(SquareCalc.corner(sideA: 36, sideB: 48, measured: 90).1 == .notTriangle, "corner: impossible triangle")
    let only = SquareCalc.corner(sideA: 36, sideB: 48, measured: nil).0!
    check(n(only.target, 60) && only.error == nil, "corner: target only without a measured diagonal")
    check(SquareCalc.within(1.0 / 16, tolerance: 1.0 / 8) && SquareCalc.within(0.125, tolerance: 0.125) && !SquareCalc.within(0.1251, tolerance: 0.125),
          "corner: tolerance boundary")
    check(!SquareCalc.within(0.001, tolerance: 0), "corner: exact tolerance keeps a tiny difference")

    // Layout
    let l = SquareCalc.layout(length: 192, width: 144, d1: 240.25, d2: 239.75).0!
    check(n(l.target, 240) && n(l.difference, 0.5) && l.longer == 1 && n(l.d1Error, 0.25) && n(l.d2Error, -0.25), "layout: 16 × 12, D1 1/4 long, D2 1/4 short")
    let match = SquareCalc.layout(length: nil, width: nil, d1: 200, d2: 200).0!
    check(match.target == nil && n(match.difference, 0) && match.longer == 0, "layout: diagonals match without sides")
    let off = SquareCalc.layout(length: 192, width: 144, d1: 241, d2: 241).0!
    check(n(off.difference, 0) && n(off.d1Error, 1) && n(off.d2Error, 1), "layout: matching diagonals still 1 in off the target")
    let missing = SquareCalc.layout(length: 192, width: 144, d1: 240.25, d2: nil).0!
    check(n(missing.target, 240) && missing.difference == nil && n(missing.d1Error, 0.25), "layout: D2 missing")
}
