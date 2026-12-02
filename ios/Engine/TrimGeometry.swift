import Foundation

// Trim Designer geometry engine: the single source of truth for the editor, thumbnails, validation and PDF.
// It turns stored lengths and angles into points. Nothing here is rounded.

enum TrimAnchor: String, CaseIterable, Identifiable {
    /// The longer side stays put and the shorter side moves (folding a small flap moves the flap, not the trim).
    case auto
    case start, end
    var id: String { rawValue }
}

struct TrimGeometry {
    let profile: TrimProfile
    let thickness: Double
    let radius: Double
    /// Centreline corner points (virtual sharps) of the main sections: one more than the sections.
    /// At a fold back (180°) the point sits in the middle of the round end.
    let points: [Vec2]
    /// Fold backs, by section index: where the section before it ends and where this one starts (two parallel layers).
    let folds: [Int: (Vec2, Vec2)]
    /// Direction of each section, in degrees.
    let directions: [Double]
    /// Centreline length of each section (virtual sharp to virtual sharp).
    let centerLengths: [Double]
    /// Hem paths, each starting at the profile end it belongs to. Empty when there's no hem.
    let startHem: [Vec2]
    let endHem: [Vec2]

    /// `visualGap` (inches) widens a closed fold for drawing only, so the two layers can be told apart.
    init(_ profile: TrimProfile, thickness: Double?, radius: Double? = nil, visualGap: Double = 0, foldGap: Double? = nil) {
        self.profile = profile
        let t = max(0, thickness ?? 0)
        let r = max(0, radius ?? 0)
        self.thickness = t
        self.radius = r
        let segs = profile.segments
        var lengths: [Double] = []
        for i in segs.indices {
            lengths.append(Self.centerline(segs[i].length, reference: profile.reference,
                                           startBend: segs[i].bend?.fromFlat ?? 0,
                                           endBend: i + 1 < segs.count ? (segs[i + 1].bend?.fromFlat ?? 0) : 0,
                                           thickness: t, radius: r))
        }
        var dir = profile.heading
        var p = profile.start
        var pts = [p]
        var dirs: [Double] = []
        var foldEnds: [Int: (Vec2, Vec2)] = [:]
        for (i, seg) in segs.enumerated() {
            if i > 0, let b = seg.bend {
                if b.fromFlat >= 179.5 {
                    // Fold back: the next layer lies beside this one, parallel (metal thickness apart, or wider
                    // for drawing), joined by a round end.
                    let n = Vec2.unit(degrees: dir).leftNormal * b.turn.sign
                    let s = max(t, foldGap ?? visualGap * 1.4, 0.01)
                    foldEnds[i] = (p, p + n * s)
                    pts[pts.count - 1] = p + n * (s / 2)
                    p = p + n * s
                }
                dir += b.fromFlat * b.turn.sign
            }
            dirs.append(dir)
            p = p + Vec2.unit(degrees: dir) * lengths[i]
            pts.append(p)
        }
        points = pts
        folds = foldEnds
        directions = dirs
        centerLengths = lengths
        if let hem = profile.startHem, let first = dirs.first {
            let u = -Vec2.unit(degrees: first)
            startHem = Self.hemPath(hem, at: pts[0], outward: u, faceA: -(u.leftNormal), thickness: t, visualGap: visualGap)
        } else {
            startHem = []
        }
        if let hem = profile.endHem, let last = dirs.last {
            let u = Vec2.unit(degrees: last)
            endHem = Self.hemPath(hem, at: pts[pts.count - 1], outward: u, faceA: u.leftNormal, thickness: t, visualGap: visualGap)
        } else {
            endHem = []
        }
    }

    // MARK: Measurement references

    /// What to add to a length measured to `reference` to get the centreline length, for one bend end.
    static func adjustment(_ reference: MeasurementReference, bendFromFlat theta: Double, thickness t: Double, radius r: Double) -> Double {
        guard theta > 1e-9 else { return 0 }
        // A fold back (180°) is measured to the tip of the fold, so it counts like a square corner, not an endless setback.
        let half = theta >= 179.5 ? 1 : tan(theta * .pi / 360)
        switch reference {
        case .outside: return -(t / 2) * half
        case .inside: return (t / 2) * half
        case .centerline: return 0
        case .tangent: return (r + t / 2) * half
        }
    }

    static func centerline(_ length: Double, reference: MeasurementReference, startBend: Double, endBend: Double,
                           thickness: Double, radius: Double) -> Double {
        length + adjustment(reference, bendFromFlat: startBend, thickness: thickness, radius: radius)
            + adjustment(reference, bendFromFlat: endBend, thickness: thickness, radius: radius)
    }

    /// Section `i` measured to any reference (outside, inside, centreline or tangent).
    func length(of i: Int, as reference: MeasurementReference) -> Double {
        let segs = profile.segments
        let a = segs[i].bend?.fromFlat ?? 0
        let b = i + 1 < segs.count ? (segs[i + 1].bend?.fromFlat ?? 0) : 0
        return centerLengths[i] - Self.adjustment(reference, bendFromFlat: a, thickness: thickness, radius: radius)
            - Self.adjustment(reference, bendFromFlat: b, thickness: thickness, radius: radius)
    }

    /// Horizontal and vertical projection of section `i`, using the profile's own reference length.
    func projection(of i: Int) -> (horizontal: Double, vertical: Double) {
        let l = profile.segments[i].length
        let d = Vec2.unit(degrees: directions[i])
        return (abs(d.x * l), abs(d.y * l))
    }

    // MARK: Hems

    static func hemPath(_ hem: TrimHem, at e: Vec2, outward u: Vec2, faceA nA: Vec2, thickness t: Double, visualGap: Double) -> [Vec2] {
        let n = hem.toward == .a ? nA : -nA
        let length = max(0, hem.length)
        func arc(center c: Vec2, radius rad: Double, bulge: Vec2, steps: Int = 8) -> [Vec2] {
            (1...steps).map { k in
                let phi = Double(k) / Double(steps) * .pi
                return c - n * (rad * cos(phi)) + bulge * (rad * sin(phi))
            }
        }
        switch hem.type {
        case .closed, .open:
            let real = t + (hem.type == .open ? max(0, hem.gap) : 0)
            let s = max(real, hem.type == .open ? visualGap * 2 : visualGap)
            return [e] + arc(center: e + n * (s / 2), radius: s / 2, bulge: u) + [e + n * s - u * length]
        case .doubleFold:
            let s = max(t, visualGap)
            let back = e + n * s - u * length
            let turn = arc(center: back + n * (s / 2), radius: s / 2, bulge: -u)
            return [e] + arc(center: e + n * (s / 2), radius: s / 2, bulge: u) + [back] + turn + [e + n * (2 * s)]
        case .teardrop:
            let d = max(hem.gap, 2 * t, visualGap * 3)
            return [e] + arc(center: e + n * (d / 2), radius: d / 2, bulge: u) + [e + n * max(t, visualGap) - u * length]
        case .angledReturn, .partialFold, .custom, .dripKick:
            let sign: Double = n.dot(u.leftNormal) > 0 ? 1 : -1
            let dir = u.rotated(degrees: sign * (180 - min(max(hem.included, 1), 180)))
            return [e, e + dir * length]
        }
    }

    // MARK: Shape

    /// Every drawn point: the main sections plus hems.
    var allPoints: [Vec2] { points + startHem + endHem }

    /// The main sections as point pairs (at a fold, each layer ends at its own side of the round end).
    var sections: [(Vec2, Vec2)] {
        (0..<max(0, points.count - 1)).map { (folds[$0]?.1 ?? points[$0], folds[$0 + 1]?.0 ?? points[$0 + 1]) }
    }

    /// The sheet as one line to draw: the main sections with a round end at each fold back.
    var path: [Vec2] {
        guard !points.isEmpty else { return [] }
        var out = [points[0]]
        for k in 1..<points.count {
            guard let (a, b) = folds[k] else { out.append(points[k]); continue }
            let c = (a + b) * 0.5, r = (b - a).length / 2, n = (b - a).normalized
            let bulge = Vec2.unit(degrees: directions[k - 1])
            out.append(a)
            for step in 1..<8 {
                let phi = Double(step) / 8 * .pi
                out.append(c - n * (r * cos(phi)) + bulge * (r * sin(phi)))
            }
            out.append(b)
        }
        return out
    }

    /// Offsets a polyline sideways by `d` (positive = left of travel), with mitred corners.
    static func offset(_ pts: [Vec2], by d: Double, miterLimit: Double = 6) -> [Vec2] {
        guard pts.count >= 2 else { return pts }
        var out: [Vec2] = []
        for i in pts.indices {
            let prev = i > 0 ? (pts[i] - pts[i - 1]).normalized : nil
            let next = i + 1 < pts.count ? (pts[i + 1] - pts[i]).normalized : nil
            switch (prev, next) {
            case let (p?, nx?):
                let n1 = p.leftNormal, n2 = nx.leftNormal
                let sum = n1 + n2
                if sum.length < 1e-9 {
                    out.append(pts[i] + n1 * d)
                } else {
                    let m = sum.normalized
                    let cosHalf = max(m.dot(n1), 1 / miterLimit)
                    out.append(pts[i] + m * (d / cosHalf))
                }
            case let (p?, nil): out.append(pts[i] + p.leftNormal * d)
            case let (nil, nx?): out.append(pts[i] + nx.leftNormal * d)
            default: out.append(pts[i])
            }
        }
        return out
    }

    /// Bounding box of the drawn centreline (for fitting the view).
    var bounds: (min: Vec2, max: Vec2) { Self.bounds(of: allPoints) }

    static func bounds(of pts: [Vec2]) -> (min: Vec2, max: Vec2) {
        guard let first = pts.first else { return (.zero, .zero) }
        var lo = first, hi = first
        for p in pts {
            lo = Vec2(x: min(lo.x, p.x), y: min(lo.y, p.y))
            hi = Vec2(x: max(hi.x, p.x), y: max(hi.y, p.y))
        }
        return (lo, hi)
    }

    /// Outside-to-outside overall size of the finished part (both faces of the sheet, sharp corners).
    var overall: (min: Vec2, max: Vec2) {
        var pts = Self.offset(points, by: thickness / 2) + Self.offset(points, by: -thickness / 2)
        let half = thickness / 2
        for p in startHem + endHem {
            pts += [p + Vec2(x: half, y: half), p - Vec2(x: half, y: half)]
        }
        return Self.bounds(of: pts)
    }
}

extension Vec2 {
    /// Distance from this point to the segment a–b.
    func distance(toSegment a: Vec2, _ b: Vec2) -> Double {
        let ab = b - a
        let l2 = ab.dot(ab)
        guard l2 > 0 else { return (self - a).length }
        let t = min(1, max(0, (self - a).dot(ab) / l2))
        return (self - (a + ab * t)).length
    }
}

// MARK: - Editing

extension TrimProfile {
    /// Total flat material: every section and folded edge added up, as entered (hidden measurements included).
    var flatLength: Double {
        segments.reduce(0) { $0 + $1.length } + [startHem, endHem].compactMap { $0?.length }.reduce(0, +)
    }

    func geometry(_ spec: MaterialSpec, _ fab: FabricationProfile, visualGap: Double = 0) -> TrimGeometry {
        TrimGeometry(self, thickness: spec.thickness, radius: fab.insideRadius, visualGap: visualGap)
    }

    private func geo(_ t: Double, _ r: Double) -> TrimGeometry { TrimGeometry(self, thickness: t, radius: r) }

    /// Changes a section's length. `anchor` says which end of that section stays put.
    /// Which end stays put for a change at section `i` (`bend`: the corner at its start). `.auto` keeps the side
    /// with more material still, so the short side is the one that moves.
    func resolve(_ anchor: TrimAnchor, section i: Int, bend: Bool) -> TrimAnchor {
        guard anchor == .auto, segments.indices.contains(i) else { return anchor == .auto ? .start : anchor }
        let before = segments[..<i].reduce(0) { $0 + $1.length } + (startHem?.length ?? 0)
        let after = segments[(bend ? i : i + 1)...].reduce(0) { $0 + $1.length } + (endHem?.length ?? 0)
        return before >= after ? .start : .end
    }

    mutating func setLength(_ i: Int, to value: Double, anchor requested: TrimAnchor = .start, thickness t: Double = 0, radius r: Double = 0) {
        guard segments.indices.contains(i) else { return }
        let anchor = resolve(requested, section: i, bend: false)
        let keep = geo(t, r).points[i + 1]
        segments[i].length = value
        if anchor == .end { start = start + (keep - geo(t, r).points[i + 1]) }
    }

    /// Changes the bend at the start of section `i` (i ≥ 1). With `.end`, section i and everything after it stay put.
    mutating func setBend(_ i: Int, _ bend: TrimBend, anchor requested: TrimAnchor = .start, thickness t: Double = 0, radius r: Double = 0) {
        guard i >= 1, segments.indices.contains(i) else { return }
        let anchor = resolve(requested, section: i, bend: true)
        let before = geo(t, r)
        segments[i].bend = bend
        guard anchor == .end else { return }
        let after = geo(t, r)
        heading += before.directions[i] - after.directions[i]
        // Line up the far end: section i and everything after it are one rigid piece (a fold back moves the
        // corner point to the middle of the fold, so the corner itself isn't the right point to match).
        if let keep = before.points.last, let now = geo(t, r).points.last { start = start + (keep - now) }
    }

    /// Adds a section after the last one.
    mutating func append(length: Double, bend: TrimBend) {
        segments.append(TrimSegment(length: length, bend: segments.isEmpty ? nil : bend))
    }

    /// Adds a section before the first one, keeping the existing sections where they are.
    mutating func prepend(length: Double, bend: TrimBend, thickness t: Double = 0, radius r: Double = 0) {
        guard !segments.isEmpty else { append(length: length, bend: bend); return }
        let keep = start
        segments[0].bend = bend
        segments.insert(TrimSegment(length: length, bend: nil), at: 0)
        heading -= bend.fromFlat * bend.turn.sign
        start = start + (keep - geo(t, r).points[1])
    }

    /// Inserts a section after section `i`.
    mutating func insert(after i: Int, length: Double, bend: TrimBend) {
        guard segments.indices.contains(i) else { append(length: length, bend: bend); return }
        segments.insert(TrimSegment(length: length, bend: bend), at: i + 1)
    }

    /// Straightens the corner at the start of section `i` (0°) and joins it with the section before into one line.
    mutating func merge(at i: Int) {
        guard i >= 1, segments.indices.contains(i) else { return }
        segments[i - 1].length += segments[i].length
        segments[i - 1].dimensionOffset = nil
        segments.remove(at: i)
    }

    /// Splits a section into two straight halves (the split point can then be bent).
    mutating func split(_ i: Int) {
        guard segments.indices.contains(i) else { return }
        let half = segments[i].length / 2
        segments[i].length = half
        segments[i].dimensionOffset = nil
        segments.insert(TrimSegment(length: half, bend: TrimBend(included: 180, turn: .left)), at: i + 1)
    }

    /// Removes a section. The sections after it keep their direction and close the gap.
    mutating func delete(_ i: Int, thickness t: Double = 0, radius r: Double = 0) {
        guard segments.indices.contains(i) else { return }
        let g = geo(t, r)
        if segments.count == 1 {
            segments = []
            startHem = nil
            endHem = nil
            return
        }
        if i == 0 {
            heading = g.directions[1]
            start = g.points[1]
            segments.remove(at: 0)
            segments[0].bend = nil
        } else if i == segments.count - 1 {
            segments.remove(at: i)
        } else {
            var turn = g.directions[i + 1] - g.directions[i - 1]
            while turn > 180 { turn -= 360 }
            while turn <= -180 { turn += 360 }
            segments.remove(at: i)
            segments[i].bend = abs(turn) < 1e-9
                ? TrimBend(included: 180, turn: .left)
                : TrimBend(included: max(1, 180 - abs(turn)), turn: turn > 0 ? .left : .right)
        }
    }

    /// Walks the profile the other way. The shape and the finished side don't change.
    mutating func reverse(thickness t: Double = 0, radius r: Double = 0) {
        guard !segments.isEmpty else { return }
        let g = geo(t, r)
        let old = segments
        let n = old.count
        var out: [TrimSegment] = []
        for k in 0..<n {
            var s = old[n - 1 - k]
            s.bend = k == 0 ? nil : old[n - k].bend.map { TrimBend(included: $0.included, turn: $0.turn.flipped) }
            s.dimensionOffset = s.dimensionOffset.map { -$0 }
            out.append(s)
        }
        segments = out
        start = g.points[n]
        heading = g.directions[n - 1] + 180
        let oldStart = startHem, oldEnd = endHem
        startHem = oldEnd.map { flippedFace($0) }
        endHem = oldStart.map { flippedFace($0) }
        finishedFace = finishedFace?.other
    }

    /// Mirror image (flipped left to right). The finish stays on the same physical surface of the shape.
    mutating func mirror(thickness t: Double = 0, radius r: Double = 0) {
        let b = geo(t, r).bounds
        let cx = (b.min.x + b.max.x) / 2
        start = Vec2(x: 2 * cx - start.x, y: start.y)
        heading = 180 - heading
        for i in segments.indices {
            if let bend = segments[i].bend { segments[i].bend = TrimBend(included: bend.included, turn: bend.turn.flipped) }
            segments[i].dimensionOffset = segments[i].dimensionOffset.map { -$0 }
        }
        startHem = startHem.map { var h = flippedFace($0); h.dimensionOffset = h.dimensionOffset.map { -$0 }; return h }
        endHem = endHem.map { var h = flippedFace($0); h.dimensionOffset = h.dimensionOffset.map { -$0 }; return h }
        finishedFace = finishedFace?.other
        finishLabelOffset = finishLabelOffset.map { Vec2(x: -$0.x, y: $0.y) }
    }

    /// Turns the whole drawing. Measurements and the finished side don't change.
    mutating func rotate(by degrees: Double, thickness t: Double = 0, radius r: Double = 0) {
        let b = geo(t, r).bounds
        let c = Vec2(x: (b.min.x + b.max.x) / 2, y: (b.min.y + b.max.y) / 2)
        start = c + (start - c).rotated(degrees: degrees)
        heading += degrees
        finishLabelOffset = nil
    }

    /// Puts the finish on the other face of the sheet.
    mutating func switchFace() {
        finishedFace = finishedFace?.other ?? .a
    }

    private func flippedFace(_ hem: TrimHem) -> TrimHem {
        var h = hem
        h.toward = h.toward.other
        return h
    }
}

// MARK: - Templates

enum TrimTemplate: String, Codable, CaseIterable, Identifiable {
    case lFlashing, zFlashing, uChannel, jChannel, insideCorner, outsideCorner, parapetCap, dripEdge
    case windowHead, windowSill, baseFlashing, hatChannel, fascia, custom
    var id: String { rawValue }

    /// Editable starting geometry (outside dimensions, inches). Templates are just profiles: every value can be changed.
    var profile: TrimProfile {
        let l = TrimTurn.left, r = TrimTurn.right
        func make(_ heading: Double, _ parts: [(Double, Double, TrimTurn)], face: TrimFace?,
                  startHem: TrimHem? = nil, endHem: TrimHem? = nil) -> TrimProfile {
            var p = TrimProfile()
            p.heading = heading
            for (k, part) in parts.enumerated() {
                p.segments.append(TrimSegment(length: part.0, bend: k == 0 ? nil : TrimBend(included: part.1, turn: part.2)))
            }
            p.startHem = startHem
            p.endHem = endHem
            p.finishedFace = face
            return p
        }
        switch self {
        case .lFlashing:
            return make(-90, [(4, 0, l), (3, 90, l)], face: .b)
        case .zFlashing:
            return make(90, [(1.5, 0, l), (2, 90, r), (1.5, 90, l)], face: .b)
        case .uChannel:
            return make(-90, [(2, 0, l), (1.5, 90, l), (2, 90, l)], face: .b)
        case .jChannel:
            return make(-90, [(1.5, 0, l), (0.75, 90, l), (0.5, 90, l)], face: .b)
        case .insideCorner:
            return make(-90, [(1.5, 0, l), (1.5, 90, l)], face: .a)
        case .outsideCorner:
            return make(-90, [(3.5, 0, l), (3.5, 90, l)], face: .b)
        case .parapetCap:
            return make(90, [(3, 0, l), (10, 90, r), (4, 90, r)], face: .a,
                        startHem: TrimHem(type: .closed, length: 0.5, toward: .b),
                        endHem: TrimHem(type: .closed, length: 0.5, toward: .b))
        case .dripEdge:
            return make(0, [(2, 0, l), (1.5, 90, r)], face: .a,
                        endHem: TrimHem(type: .dripKick, length: 0.5, included: 135, toward: .a))
        case .windowHead:
            return make(-90, [(3, 0, l), (1.5, 90, l), (0.5, 90, r)], face: .a)
        case .windowSill:
            return make(-90, [(1.5, 0, l), (3, 95, l), (1, 85, r)], face: .a)
        case .baseFlashing:
            return make(-90, [(4, 0, l), (3, 90, l)], face: .a,
                        endHem: TrimHem(type: .dripKick, length: 0.375, included: 135, toward: .b))
        case .hatChannel:
            return make(0, [(0.75, 0, l), (0.875, 90, l), (1.25, 90, r), (0.875, 90, r), (0.75, 90, l)], face: .a)
        case .fascia:
            return make(180, [(1.5, 0, l), (6, 90, l), (1, 90, l)], face: .b,
                        endHem: TrimHem(type: .closed, length: 0.375, toward: .a))
        case .custom:
            return TrimProfile()
        }
    }
}
