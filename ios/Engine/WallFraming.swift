import Foundation

// Wall framing: one engine for rake, gable, off-centre gable and multi-slope walls.
// Every wall is a horizontal base plus a continuous upper profile of points (x from the left end, height).
// Lengths are inches; angles are degrees. Nothing is rounded here: rounding is for display only.

enum WallKind: String, CaseIterable, Codable, Identifiable {
    case rake, gable, asymmetric, custom
    var id: String { rawValue }
}

struct WallPoint: Equatable, Codable {
    var x: Double
    var h: Double
}

struct FramingSettings: Equatable, Codable {
    enum HeightReference: String, Codable { case overall, clearStud }
    enum MarkReference: String, Codable { case edge, centre }

    /// On-centre spacing of the regular studs.
    var spacing = 16.0
    /// Actual stud thickness seen in the wall (1 1/2 in for a 2×4) and wall depth (3 1/2 in).
    var studWidth = 1.5
    var studDepth = 3.5
    var topPlates = 2
    var bottomPlates = 1
    var topPlateThickness = 1.5
    var bottomPlateThickness = 1.5
    /// Overall: heights are from the underside of the bottom plate to the top of the top plates.
    /// Clear stud: heights are the stud lengths themselves (nothing is taken off).
    var heightReference = HeightReference.overall
    /// Regular studs are laid out from this end; marks are measured from it.
    var layoutFromRight = false
    /// Moves every regular stud centre along by this much (0 = centres at 16, 32, 48…).
    var firstOffset = 0.0
    var markReference = MarkReference.edge
    var doubleEndStuds = false
    /// Exterior wall: sloped (draining) sills are allowed. Interior walls keep sills flat.
    var exteriorWall = true
    /// Where a layout mark lands beside a king, add a stud there to carry the sheathing (never shifts the layout).
    var collisionSupports = false
}

struct WallSection: Equatable {
    var index: Int
    var start: WallPoint
    var end: WallPoint
    var run: Double { end.x - start.x }
    var rise: Double { end.h - start.h }
    /// Rise over run (signed: negative goes down to the right).
    var slope: Double { run > 0 ? rise / run : 0 }
    var angle: Double { atan(slope) * 180 / .pi }
    /// Roof pitch in inches of rise per 12 of run (signed).
    var pitch: Double { slope * 12 }
    /// Length along the upper profile (a reference length, not a plate cut).
    var profileLength: Double { (run * run + rise * rise).squareRoot() }
}

struct FramedStud: Equatable, Identifiable {
    enum Kind: Equatable { case end, regular }
    enum Cut: Equatable { case square, longRight, longLeft, special }
    var id: Int { number }
    var number: Int
    var kind: Kind
    /// Left edge, from the left end of the wall.
    var x: Double
    var centre: Double
    /// Layout mark, from the end the layout starts at, to the edge or centre (see settings).
    var mark: Double
    var leftLength: Double
    var rightLength: Double
    var long: Double
    var short: Double
    /// Angle of the top cut away from square (0 = square cut).
    var angleFromSquare: Double
    var cut: Cut
    /// The upper section the stud sits under (the first one it touches).
    var section: Int
    /// Lengths at slope changes under the stud (peaks or valleys); only for special cuts.
    var breakLengths: [Double] = []
}

struct PlateMember: Equatable {
    /// 0 for the bottom plate; top plates count 1 (lowest of the top plates) and up.
    var layer: Int
    var section: Int?
    var topEdge: Double
    var bottomEdge: Double
    var long: Double { max(topEdge, bottomEdge) }
    var short: Double { min(topEdge, bottomEdge) }
    var angle: Double
    /// True when the joint with the next or previous section couldn't be worked out reliably.
    var verify: Bool
}

enum WallIssue: String, Equatable {
    case lengthMissing = "Enter the wall length."
    case heightsMissing = "Enter the wall heights."
    case badHeight = "Heights must be more than 0."
    case peakOutside = "The peak has to be inside the wall."
    case peakTooLow = "The peak must be at least as high as the ends."
    case badPitch = "Check the pitch or angle."
    case zeroSection = "Every section needs a run."
    case spacingTooSmall = "Stud spacing has to be more than the stud width."
    case tooShort = "The wall is too short for its end studs."
    case platesTooThick = "The plates are thicker than the wall is tall."
    case tooSteep = "A section is steeper than 75°: check it."
    case specialCuts = "Some studs sit across a slope change: special cut."
    case checkPlateJoint = "Check where the top plates meet: the joint couldn't be worked out exactly."
}

struct FramedWall {
    var points: [WallPoint]
    var sections: [WallSection]
    var settings: FramingSettings
    var studs: [FramedStud]
    var topPlates: [PlateMember]
    var bottomPlates: [PlateMember]
    var issues: [WallIssue]
    /// Where the underside of the top plates changes slope (mitred plate joints).
    var joints: [Double]
    /// Every piece, openings included (filled when framed with openings).
    var members: [WallMember] = []
    var openings: [OpeningLayout] = []

    var length: Double { (points.last?.x ?? 0) - (points.first?.x ?? 0) }
    var endStuds: Int { studs.filter { $0.kind == .end }.count }
    var regularStuds: Int { studs.count - endStuds }
    /// Gross wall area: each section as a trapezoid.
    var area: Double { sections.reduce(0) { $0 + $1.run * ($1.start.h + $1.end.h) / 2 } }
    /// Sum of finished stud lengths (long points): not a count of stock boards.
    var studLinear: Double { studs.reduce(0) { $0 + $1.long } }
    var plateLinear: Double { (bottomPlates + topPlates).reduce(0) { $0 + $1.long } }
    var specialStuds: [FramedStud] { studs.filter { $0.cut == .special } }
    var isValid: Bool { !studs.isEmpty }
}

enum WallFraming {
    // MARK: Building the profile

    /// One slope. Heights are low and high; the high side is on the left or right.
    static func rake(length: Double, low: Double, high: Double, highOnLeft: Bool) -> [WallPoint] {
        highOnLeft ? [WallPoint(x: 0, h: high), WallPoint(x: length, h: low)]
                   : [WallPoint(x: 0, h: low), WallPoint(x: length, h: high)]
    }

    /// The other height of a rake wall from a pitch (rise per 12) and the known low or high height.
    static func rakeHeights(length: Double, known: Double, knownIsLow: Bool, pitch: Double) -> (low: Double, high: Double) {
        let rise = length * pitch / 12
        return knownIsLow ? (known, known + rise) : (known - rise, known)
    }

    static func pitch(fromAngle degrees: Double) -> Double { tan(degrees * .pi / 180) * 12 }

    /// Two equal slopes meeting at a centred peak.
    static func gable(length: Double, endHeight: Double, peakHeight: Double) -> [WallPoint] {
        [WallPoint(x: 0, h: endHeight), WallPoint(x: length / 2, h: peakHeight), WallPoint(x: length, h: endHeight)]
    }

    static func gable(length: Double, endHeight: Double, pitch: Double) -> [WallPoint] {
        gable(length: length, endHeight: endHeight, peakHeight: endHeight + length / 2 * pitch / 12)
    }

    /// Off-centre peak; the peak position is measured from the left end.
    static func asymmetric(length: Double, left: Double, right: Double, peakHeight: Double, peakAt: Double) -> [WallPoint] {
        [WallPoint(x: 0, h: left), WallPoint(x: peakAt, h: peakHeight), WallPoint(x: length, h: right)]
    }

    /// Mirror any wall end for end.
    static func mirrored(_ points: [WallPoint]) -> [WallPoint] {
        guard let l = points.last?.x else { return points }
        return points.reversed().map { WallPoint(x: l - $0.x, h: $0.h) }
    }

    /// A starting height, then each section's horizontal run and ending height.
    static func custom(start: Double, sections: [(run: Double, end: Double)]) -> [WallPoint] {
        var pts = [WallPoint(x: 0, h: start)]
        for s in sections { pts.append(WallPoint(x: pts[pts.count - 1].x + s.run, h: s.end)) }
        return pts
    }

    // MARK: Framing

    static func frame(_ points: [WallPoint], settings s: FramingSettings) -> FramedWall {
        var issues: [WallIssue] = []
        func fail(_ i: WallIssue) -> FramedWall {
            FramedWall(points: points, sections: [], settings: s, studs: [], topPlates: [], bottomPlates: [],
                       issues: issues + [i], joints: [])
        }
        let finite = points.allSatisfy { $0.x.isFinite && $0.h.isFinite }
        guard finite, points.count >= 2, let first = points.first, let last = points.last else { return fail(.heightsMissing) }
        let length = last.x - first.x
        guard length > 0 else { return fail(.lengthMissing) }
        guard points.allSatisfy({ $0.h > 0 }) else { return fail(.badHeight) }
        for k in 1..<points.count where points[k].x - points[k - 1].x <= 1e-9 { return fail(.zeroSection) }
        let W = s.studWidth
        guard W > 0, s.spacing > W else { return fail(.spacingTooSmall) }
        let ends = s.doubleEndStuds ? 2 : 1
        guard length >= Double(2 * ends) * W else { return fail(.tooShort) }

        // Work from the left end at x = 0.
        let pts = points.map { WallPoint(x: $0.x - first.x, h: $0.h) }
        let sections = (1..<pts.count).map { WallSection(index: $0 - 1, start: pts[$0 - 1], end: pts[$0]) }
        if sections.contains(where: { abs($0.angle) > 75 }) { issues.append(.tooSteep) }

        let overall = s.heightReference == .overall
        let T = overall ? Double(max(0, s.topPlates)) * s.topPlateThickness : 0
        let B = overall ? Double(max(0, s.bottomPlates)) * s.bottomPlateThickness : 0

        // A line parallel to a section, `d` below it measured square to the slope (vertical offset d / cos θ).
        func line(_ sec: WallSection, offset d: Double) -> (Double) -> Double {
            let c = 1 / (1 + sec.slope * sec.slope).squareRoot()
            return { x in sec.start.h + sec.slope * (x - sec.start.x) - d / c }
        }
        // Where consecutive offset lines meet (a mitred plate joint). Same slope: at the profile point.
        var shaky = false
        func joints(offset d: Double) -> [Double] {
            var out: [Double] = []
            for k in 0..<(sections.count - 1) {
                let a = sections[k], b = sections[k + 1]
                let la = line(a, offset: d), lb = line(b, offset: d)
                let ds = a.slope - b.slope
                var x = b.start.x
                if abs(ds) > 1e-12 {
                    // la(x) = lb(x)
                    let xi = b.start.x + (lb(b.start.x) - la(b.start.x)) / ds
                    let lo = out.last ?? 0, hi = b.end.x
                    if xi.isFinite, xi > lo + 1e-9, xi < hi - 1e-9, xi > a.start.x - 1e-9 { x = xi } else { shaky = true }
                }
                out.append(x)
            }
            return out
        }
        /// Height of a line `d` below the profile at x, switching sections at the mitred joints.
        func offsetHeight(_ x: Double, _ d: Double, _ js: [Double]) -> Double {
            var k = 0
            while k < js.count && x > js[k] { k += 1 }
            return line(sections[k], offset: d)(x)
        }

        let undersideJoints = joints(offset: T)
        func studLength(_ x: Double) -> Double { offsetHeight(x, T, undersideJoints) - B }

        // Stud positions: flush end studs, then regular studs on centre from the layout end.
        var lefts: [(Double, FramedStud.Kind)] = []
        for k in 0..<ends {
            lefts.append((Double(k) * W, .end))
            lefts.append((length - Double(k + 1) * W, .end))
        }
        let leftBlock = Double(ends) * W, rightBlock = length - Double(ends) * W
        var k = 1
        while k < 100_000 {
            let c = s.firstOffset + Double(k) * s.spacing
            if c - W / 2 > length { break }
            let centreFromLeft = s.layoutFromRight ? length - c : c
            let a = centreFromLeft - W / 2
            // A regular stud that would run into an end stud is left out: the end stud is already there.
            if a >= leftBlock - 1e-9 && a + W <= rightBlock + 1e-9 { lefts.append((a, .regular)) }
            k += 1
        }
        lefts.sort { $0.0 < $1.0 }

        var studs: [FramedStud] = []
        for (n, (a, kind)) in lefts.enumerated() {
            let b = a + W
            let l = studLength(a), r = studLength(b)
            let inside = undersideJoints.filter { $0 > a + 1e-9 && $0 < b - 1e-9 }
            let sec = sections.firstIndex { a < $0.end.x - 1e-9 } ?? sections.count - 1
            let breaks = inside.map(studLength)
            let all = [l, r] + breaks
            let special = !inside.isEmpty
            let cut: FramedStud.Cut = special ? .special : (abs(r - l) < 1e-9 ? .square : (r > l ? .longRight : .longLeft))
            let centre = a + W / 2
            let mark: Double = {
                switch (s.layoutFromRight, s.markReference) {
                case (false, .edge): return a
                case (false, .centre): return centre
                case (true, .edge): return length - b
                case (true, .centre): return length - centre
                }
            }()
            studs.append(FramedStud(number: n + 1, kind: kind, x: a, centre: centre, mark: mark, leftLength: l, rightLength: r,
                                    long: all.max() ?? l, short: all.min() ?? l,
                                    angleFromSquare: special ? 0 : atan(abs(r - l) / W) * 180 / .pi,
                                    cut: cut, section: sec, breakLengths: breaks))
        }
        if !studs.isEmpty && studs.contains(where: { !$0.short.isFinite || $0.short <= 0 }) {
            return fail(.platesTooThick)
        }
        if studs.contains(where: { $0.cut == .special }) { issues.append(.specialCuts) }

        // Top plates: each layer is cut from its top edge to its bottom edge, plumb at the wall ends and mitred
        // where sections meet.
        var tops: [PlateMember] = []
        let t = s.topPlateThickness
        let base = overall ? 0.0 : -T   // clear stud heights: the plates sit above the entered profile
        let layers = max(0, s.topPlates)
        for j in 0..<layers {
            // Layer 1 is the lowest top plate (sits on the studs).
            let dTop = base + Double(layers - 1 - j) * t, dBottom = dTop + t
            let jt = joints(offset: dTop), jb = joints(offset: dBottom)
            for (i, sec) in sections.enumerated() {
                let c = (1 + sec.slope * sec.slope).squareRoot()
                let top = ((i < jt.count ? jt[i] : length) - (i > 0 ? jt[i - 1] : 0)) * c
                let bottom = ((i < jb.count ? jb[i] : length) - (i > 0 ? jb[i - 1] : 0)) * c
                tops.append(PlateMember(layer: j + 1, section: i, topEdge: top, bottomEdge: bottom, angle: sec.angle, verify: shaky))
            }
        }
        if shaky { issues.append(.checkPlateJoint) }
        let bottoms = (0..<max(0, s.bottomPlates)).map { _ in
            PlateMember(layer: 0, section: nil, topEdge: length, bottomEdge: length, angle: 0, verify: false)
        }
        return FramedWall(points: pts, sections: sections, settings: s, studs: studs, topPlates: tops, bottomPlates: bottoms,
                          issues: issues, joints: undersideJoints)
    }

    /// Underside of the top plates at x (for drawing), using the same mitred joints as the stud lengths.
    static func undersideHeight(_ wall: FramedWall, at x: Double, offset d: Double) -> Double {
        let secs = wall.sections
        guard !secs.isEmpty else { return 0 }
        func line(_ sec: WallSection) -> (Double) -> Double {
            let c = 1 / (1 + sec.slope * sec.slope).squareRoot()
            return { x in sec.start.h + sec.slope * (x - sec.start.x) - d / c }
        }
        var js: [Double] = []
        for k in 0..<(secs.count - 1) {
            let la = line(secs[k]), lb = line(secs[k + 1])
            let ds = secs[k].slope - secs[k + 1].slope
            var xj = secs[k + 1].start.x
            if abs(ds) > 1e-12 {
                let xi = secs[k + 1].start.x + (lb(secs[k + 1].start.x) - la(secs[k + 1].start.x)) / ds
                if xi.isFinite, xi > (js.last ?? 0) + 1e-9, xi < secs[k + 1].end.x - 1e-9 { xj = xi }
            }
            js.append(xj)
        }
        var k = 0
        while k < js.count && x > js[k] { k += 1 }
        return line(secs[k])(x)
    }

    /// Plain-text cut list for sharing.
    static func cutList(_ w: FramedWall, title: String, language l: TrimLanguage,
                        format: (Double) -> String, angle: (Double) -> String) -> String {
        var lines: [String] = [title]
        let count = tr("{0} studs", l, String(w.studs.count))
        lines.append(tr("Length", l) + ": " + format(w.length) + " · " + count)
        for sec in w.sections {
            let name = tr("Section {0}", l, String(sec.index + 1))
            let pitch = String(format: "%.3f:12", abs(sec.pitch))
            lines.append(name + ": " + tr("run", l) + " " + format(sec.run) + ", " + angle(abs(sec.angle)) + ", " + pitch)
        }
        lines.append("")
        let header: [String] = [tr("Stud", l), tr("Mark", l), tr("Long point", l), tr("Short point", l)]
        lines.append(header.joined(separator: " | "))
        for st in w.studs {
            var cells: [String] = ["#" + String(st.number), format(st.mark), format(st.long), format(st.short)]
            if st.cut == .special {
                cells.append(tr("Special cut", l))
            } else if st.angleFromSquare > 0.01 {
                cells.append(angle(st.angleFromSquare))
            }
            lines.append(cells.joined(separator: " | "))
        }
        lines.append("")
        if let p = w.bottomPlates.first {
            lines.append(tr("Bottom plate", l) + " × " + String(w.bottomPlates.count) + ": " + format(p.long))
        }
        for p in w.topPlates {
            let name = tr("Top plate {0}, section {1}", l, String(p.layer), String((p.section ?? 0) + 1))
            let check = p.verify ? " (" + tr("verify", l) + ")" : ""
            lines.append(name + ": " + format(p.long) + " / " + format(p.short) + check)
        }
        return lines.joined(separator: "\n")
    }
}
