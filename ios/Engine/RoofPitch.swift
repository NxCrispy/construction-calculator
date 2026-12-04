import Foundation

// Roof pitch: rise, run, pitch (per 12), angle, common rafter, overhang tail, ridge deduction, cut angles.
// Lengths in inches. Pitch is the rise per 12 of run. Nothing is rounded here.

enum RoofMode: String, CaseIterable, Identifiable {
    case riseRun, pitchRun, angleRun, pitchRise
    /// Slope only: pitch, angle or percent from one of them.
    case convert
    var id: String { rawValue }
}

enum RoofIssue: String, Equatable {
    case missing = "Enter the two measurements."
    case negative = "Measurements can't be negative."
    case zeroRun = "A run of 0 can't give a pitch."
    case zeroPitchRise = "With a pitch of 0, the rise can't set the run."
    case angle = "The angle must be from 0° to less than 90°."
    case ridge = "The ridge board is too thick for this run."
}

struct RoofPitch: Equatable {
    /// Slope only (pitch, angle and conversions); run, rise and lengths are nil without a building dimension.
    var pitch: Double            // rise per 12
    var run: Double?
    var rise: Double?
    var overhang: Double = 0
    var ridge: Double = 0

    var ratio: Double { pitch / 12 }
    var angle: Double { atan(ratio) * 180 / .pi }
    var percent: Double { 100 * ratio }
    var multiplier: Double { (1 + ratio * ratio).squareRoot() }
    var risePerFoot: Double { pitch }                  // inches per 12 in
    var risePerMetre: Double { 1000 * ratio }          // mm per 1000 mm
    var rafterPerFoot: Double { 12 * multiplier }      // inches of rafter per 12 in of run
    var rafterPerMetre: Double { 1000 * multiplier }   // mm per 1000 mm
    var span: Double? { run.map { 2 * $0 } }
    /// Common rafter to the wall line: √(run² + rise²).
    var rafter: Double? { run.map { $0 * multiplier } }
    var tail: Double { overhang * multiplier }
    var total: Double? { run.map { ($0 + overhang) * multiplier } }
    var ridgeDeduction: Double { ridge / 2 * multiplier }
    /// (run + overhang − ridge / 2) × multiplier.
    var adjusted: Double? { run.map { ($0 + overhang - ridge / 2) * multiplier } }
    /// On the board: plumb cut line to the rafter edge, level cut line to the rafter edge.
    var plumbCut: Double { 90 - angle }
    var levelCut: Double { angle }

    /// The two measurements for the chosen mode. `runIsSpan`: the run value is a full gable span (halved once here).
    static func make(_ mode: RoofMode, rise: Double? = nil, run: Double? = nil, pitch: Double? = nil, angle: Double? = nil,
                     percent: Double? = nil, runIsSpan: Bool = false, overhang: Double = 0, ridge: Double = 0) -> (RoofPitch?, RoofIssue?) {
        let r = run.map { runIsSpan ? $0 / 2 : $0 }
        guard overhang >= 0, ridge >= 0 else { return (nil, .negative) }
        var out: RoofPitch
        switch mode {
        case .riseRun:
            guard let h = rise, let r else { return (nil, .missing) }
            guard h >= 0, r >= 0 else { return (nil, .negative) }
            guard r > 0 else { return (nil, .zeroRun) }
            out = RoofPitch(pitch: 12 * h / r, run: r, rise: h)
        case .pitchRun:
            guard let p = pitch else { return (nil, .missing) }
            guard p >= 0 else { return (nil, .negative) }
            guard let r else { return (RoofPitch(pitch: p, run: nil, rise: nil), nil) }
            guard r >= 0 else { return (nil, .negative) }
            out = RoofPitch(pitch: p, run: r, rise: r * p / 12)
        case .angleRun:
            guard let a = angle else { return (nil, .missing) }
            guard a >= 0, a < 90 else { return (nil, .angle) }
            let p = 12 * tan(a * .pi / 180)
            guard let r else { return (RoofPitch(pitch: p, run: nil, rise: nil), nil) }
            guard r >= 0 else { return (nil, .negative) }
            out = RoofPitch(pitch: p, run: r, rise: r * tan(a * .pi / 180))
        case .convert:
            if let p = pitch { return p >= 0 ? (RoofPitch(pitch: p, run: nil, rise: nil), nil) : (nil, .negative) }
            if let a = angle {
                guard a >= 0, a < 90 else { return (nil, .angle) }
                return (RoofPitch(pitch: 12 * tan(a * .pi / 180), run: nil, rise: nil), nil)
            }
            if let pc = percent { return pc >= 0 ? (RoofPitch(pitch: 12 * pc / 100, run: nil, rise: nil), nil) : (nil, .negative) }
            return (nil, .missing)
        case .pitchRise:
            guard let p = pitch else { return (nil, .missing) }
            guard p >= 0 else { return (nil, .negative) }
            guard let h = rise else { return (RoofPitch(pitch: p, run: nil, rise: nil), nil) }
            guard h >= 0 else { return (nil, .negative) }
            guard p > 0 else { return (nil, .zeroPitchRise) }
            out = RoofPitch(pitch: p, run: 12 * h / p, rise: h)
        }
        out.overhang = overhang
        out.ridge = ridge
        if ridge > 0, let run = out.run, ridge / 2 >= run { return (nil, .ridge) }
        return (out, nil)
    }
}
