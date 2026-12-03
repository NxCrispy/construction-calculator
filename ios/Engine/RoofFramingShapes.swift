import Foundation

// Framing for every roof shape built from dimensions: hips at any end pitch (and the steep band of a mansard),
// gables with wings (commons, valleys, valley jacks), gambrel (lower and upper rafters) and butterfly.

extension RoofFraming {
    /// The rafters of a hip roof over an L × W rectangle (L ≥ W) in local coordinates: x along L, y across.
    /// Planes: `ids[0]` side at y = 0, `ids[1]` end at x = L, `ids[2]` side at y = W, `ids[3]` end at x = 0.
    /// `cap`: a run limit (a mansard's steep band); rafters stop there, the hips at the band's corners.
    static func hipMembers(L: Double, W: Double, sidePitch ps: Double, endPitch pe: Double, overhang o: Double, endOverhang oe: Double,
                           detail d: FramingDetail, cap: Double? = nil, ids: [String], pt: (Double, Double) -> RoofPoint) -> (members: [FramingMember], ridge: Double) {
        let S = d.spacingValue, t = d.rafter.thickness
        let ss = ps / 12, se = pe / 12
        guard ss > 0, se > 0, W > 0, L >= W - 1e-9 else { return ([], 0) }
        let c = W / 2, zr = c * ss, e = zr / se
        let capS = min(cap ?? c, c), capE = min(cap.map { $0 } ?? e, e)
        let phiS = atan(e / c) * 180 / .pi, phiE = 90 - phiS
        // End rafters sit at the same height above the plate as the side rafters: their seat is worked out to match.
        var de = d
        var mismatch = false
        if d.birdsmouth {
            let hapS = d.rafter.depth * (1 + ss * ss).squareRoot() - d.seatLength * ss
            let seatE = (d.rafter.depth * (1 + se * se).squareRoot() - hapS) / se
            if seatE < -1e-9 { mismatch = true; de.seat = 0 } else { de.seat = seatE }
        }
        func flag(_ c: RafterCut) -> RafterCut { var c = c; if mismatch { c.issues.append(.hapMismatch) }; return c }
        var out: [FramingMember] = []
        let first = d.firstCentre ?? S
        let sideCommon = RafterCut.make(.common, run: capS, pitch: ps, overhang: o, detail: d)
        let endCommon = flag(RafterCut.make(.common, run: capE, pitch: pe, overhang: oe, detail: de))
        // Sides, on spacing from the end-1 corner. A jack hits the hip at run x·c/e.
        let xs = (LayoutCalc.plan(length: L, spacing: S, width: t, firstCentre: first, ends: false).0?.pieces.map(\.centre) ?? [])
            .map { d.fromEnd2 ? L - $0 : $0 }.sorted()
        let jackZone = capS * e / c
        for (n, (y0, sign)) in [(-o, 1.0), (W + o, -1.0)].enumerated() {
            let plane = ids[n == 0 ? 0 : 2]
            let toY = { (run: Double) in sign > 0 ? run : W - run }
            for x in xs {
                let near = min(x, L - x)
                if near < jackZone - 1e-9 {
                    let run = near * c / e
                    let hand: CutHand = (x < L / 2) == (sign > 0) ? .right : .left
                    let cut = RafterCut.make(.jack, run: run, pitch: ps, overhang: o, detail: d, hipThickness: d.hip.thickness, hand: hand, planAngle: phiS)
                    out.append(FramingMember(id: "", member: .jack, plane: plane, from: pt(x, y0), to: pt(x, toY(run)), position: near, cut: cut, isKing: false))
                } else {
                    out.append(FramingMember(id: "", member: .common, plane: plane, from: pt(x, y0), to: pt(x, toY(capS)), position: x, cut: sideCommon, isKing: false))
                }
            }
        }
        // Ends: a king common in the middle, then on spacing each way. A jack hits the hip at run y·e/c.
        var ys: [Double] = [c]
        var k = 1
        while c - Double(k) * S > t / 2 - 1e-9 { ys.append(c - Double(k) * S); ys.append(c + Double(k) * S); k += 1 }
        for (n, (x0, sign)) in [(L + oe, -1.0), (-oe, 1.0)].enumerated() {
            let plane = ids[n == 0 ? 1 : 3]
            let xEnd = sign > 0 ? 0.0 : L
            for y in ys.sorted() {
                let near = min(y, W - y)
                let geo = near * e / c
                if abs(y - c) < 1e-9 || geo >= capE - 1e-9 {
                    out.append(FramingMember(id: "", member: .common, plane: plane, from: pt(x0, y), to: pt(xEnd + sign * capE, y),
                                             position: y, cut: endCommon, isKing: abs(y - c) < 1e-9))
                } else {
                    let hand: CutHand = (y < c) == (sign > 0) ? .left : .right
                    let cut = flag(RafterCut.make(.jack, run: geo, pitch: pe, overhang: oe, detail: de, hipThickness: d.hip.thickness, hand: hand, planAngle: phiE))
                    out.append(FramingMember(id: "", member: .jack, plane: plane, from: pt(x0, y), to: pt(xEnd + sign * geo, y), position: y, cut: cut, isKing: false))
                }
            }
        }
        // Hips: corner to the ridge end (or to the band's corner).
        let hc = capS, he = capS * e / c
        var hd = d
        if cap != nil { hd.hipAtRidge = .theoretical }
        let hip = flag(RafterCut.general(.hip, c: hc, e: he, sidePitch: ps, endPitch: pe, overhang: o, endOverhang: oe,
                                         ridgeAngle: atan2(c, e) * 180 / .pi, detail: hd))
        for (n, (x, y, tx, ty)) in [(0.0, 0.0, he, hc), (L, 0, L - he, hc), (L, W, L - he, W - hc), (0, W, he, W - hc)].enumerated() {
            out.append(FramingMember(id: "", member: .hip, plane: ids[n], from: pt(x + (x == 0 ? -oe : oe), y + (y == 0 ? -o : o)), to: pt(tx, ty),
                                     position: 0, cut: hip, isKing: false))
        }
        return (out, cap == nil ? max(0, L - 2 * e) : 0)
    }

    static func hipFrame(_ model: RoofModel, _ d: FramingDetail) -> RoofFraming {
        let i = model.inputs
        let swap = model.width > model.length
        let L = max(model.length, model.width), W = min(model.length, model.width)
        let ps = model.planes[0].pitch, pe = model.planes.first { $0.id == "B" }?.pitch ?? ps
        let r = hipMembers(L: L, W: W, sidePitch: ps, endPitch: pe, overhang: i.eave1, endOverhang: i.gable1, detail: d, ids: ["A", "B", "C", "D"]) { x, y in
            swap ? RoofPoint(x: y, y: x, z: 0) : RoofPoint(x: x, y: y, z: 0)
        }
        return RoofFraming(members: number(r.members), ridge: r.ridge,
                           note: abs(ps - pe) > 1e-9 ? "End rafters get their own seat so every rafter sits at the same height above the plate." : nil)
    }

    static func mansardFrame(_ model: RoofModel, _ d: FramingDetail) -> RoofFraming {
        let i = model.inputs
        guard let r = i.breakRun else { return RoofFraming(members: [], ridge: 0, note: nil) }
        let swap = model.width > model.length
        let L = max(model.length, model.width), W = min(model.length, model.width)
        let p1 = model.planes[0].pitch
        let p2 = model.planes.first { $0.id == "E" }?.pitch ?? 0
        func pt(_ x: Double, _ y: Double) -> RoofPoint { swap ? RoofPoint(x: y, y: x, z: 0) : RoofPoint(x: x, y: y, z: 0) }
        let lower = hipMembers(L: L, W: W, sidePitch: p1, endPitch: p1, overhang: i.eave1, endOverhang: i.eave1, detail: d, cap: r,
                               ids: ["A", "B", "C", "D"], pt: pt)
        var members = lower.members
        var ridge = 0.0
        var note = "The steep rafters stop at the curb where the slope changes; the curb and its support follow your detail."
        if p2 > 0 {
            let upper = hipMembers(L: L - 2 * r, W: W - 2 * r, sidePitch: p2, endPitch: p2, overhang: 0, endOverhang: 0, detail: d,
                                   ids: ["E", "F", "G", "H"]) { x, y in pt(x + r, y + r) }
            members += upper.members.map { m in
                FramingMember(id: "", member: m.member == .common || m.member == .jack ? (m.member == .jack ? .jack : .upper) : m.member,
                              plane: m.plane, from: m.from, to: m.to, position: m.position, cut: m.cut, isKing: m.isKing)
            }
            ridge = upper.ridge
        } else {
            note += " Flat top: joists and slope to drain by design, not listed here."
        }
        return RoofFraming(members: number(members), ridge: ridge, note: note)
    }

    /// Main roof commons, valley jacks between the valleys, wing commons and wing valley jacks, valleys, fly rafters.
    static func wingFrame(_ model: RoofModel, _ d: FramingDetail) -> RoofFraming {
        let i = model.inputs
        guard let L = i.length, let W = i.width, let pm = i.pitch, let ww = i.wingWidth, let P = i.wingLength else { return RoofFraming(members: [], ridge: 0, note: nil) }
        let pw = i.pitch2 ?? pm
        let o = i.wingOffset ?? (L - ww) / 2
        let both = i.template == .crossGable
        let sm = pm / 12, sw = pw / 12
        let hw = ww / 2 * sw
        let ov = i.eave1, g = i.gable1, ovw = ov * sm / sw
        let xm = o + ww / 2
        let S = d.spacingValue, t = d.rafter.thickness
        let back = W - hw / sm                 // where the wing ridge meets the main roof, from the main wall
        let depth = W - back                   // = hw / sm, measured from the wall into the main roof
        let phiMain = atan((ww / 2) / depth) * 180 / .pi   // plan angle between a main rafter and the valley
        let phiWing = 90 - phiMain
        // Which model plane is which: the wing's planes hold its gable end; main planes by side.
        func planeID(near q: (Double, Double)) -> String {
            model.planes.min { a, b in
                func dist(_ p: RoofPlane) -> Double {
                    let pts = model.outline(p)
                    let cx = pts.map(\.x).reduce(0, +) / Double(pts.count), cy = pts.map(\.y).reduce(0, +) / Double(pts.count)
                    return hypot(cx - q.0, cy - q.1)
                }
                return dist(a) < dist(b)
            }?.id ?? "A"
        }
        var out: [FramingMember] = []
        let main = RafterCut.make(.common, run: W / 2, pitch: pm, overhang: ov, detail: d)
        let mainXs = (LayoutCalc.plan(length: L, spacing: S, width: t, firstCentre: d.firstCentre ?? S, ends: true).0?.pieces.map(\.centre) ?? [])
            .map { d.fromEnd2 ? L - $0 : $0 }.sorted()
        // A main rafter between the valleys runs from the valley up to the main ridge.
        func valleyRun(_ x: Double) -> Double? {
            guard x > o + 1e-9, x < o + ww - 1e-9 else { return nil }
            let k = 1 - abs(x - xm) / (ww / 2)            // 0 at the inside corner, 1 under the wing ridge
            let fromWall = k * depth
            return W / 2 - fromWall
        }
        for side in [1.0, -1.0] {
            let hasWing = side > 0 || both
            let wallY = side > 0 ? W : 0
            let plane = planeID(near: (L / 4, side > 0 ? W * 0.75 : W * 0.25))
            for x in mainXs {
                let y0 = wallY + side * ov
                if hasWing, let run = valleyRun(x) {
                    guard run > 1e-6 else { continue }      // the wing ridge meets the main ridge here
                    let fromWall = W / 2 - run
                    let hand: CutHand = (x < xm) == (side > 0) ? .right : .left
                    let cut = RafterCut.valleyJack(run: run, pitch: pm, detail: d, valleyThickness: d.hip.thickness, planAngle: phiMain, hand: hand)
                    out.append(FramingMember(id: "", member: .valleyJack, plane: plane, from: RoofPoint(x: x, y: wallY - side * fromWall, z: 0),
                                             to: RoofPoint(x: x, y: W / 2, z: 0), position: x, cut: cut, isKing: false))
                } else {
                    out.append(FramingMember(id: "", member: .common, plane: plane, from: RoofPoint(x: x, y: y0, z: 0), to: RoofPoint(x: x, y: W / 2, z: 0),
                                             position: x, cut: main, isKing: false))
                }
            }
            if g > t / 2 {
                let fly = RafterCut.make(.fly, run: W / 2, pitch: pm, overhang: ov, detail: d)
                for x in [-g + t / 2, L + g - t / 2] {
                    out.append(FramingMember(id: "", member: .fly, plane: plane, from: RoofPoint(x: x, y: wallY + side * ov, z: 0), to: RoofPoint(x: x, y: W / 2, z: 0),
                                             position: x, cut: fly, isKing: false))
                }
            }
            guard hasWing else { continue }
            // The wing: from its gable end inward, commons past the main wall, valley jacks inside it.
            let wingCommon = RafterCut.make(.common, run: ww / 2, pitch: pw, overhang: ovw, detail: d)
            let length = P + depth
            var ds: [Double] = [t / 2]
            var k = 1
            while Double(k) * S < length - t / 2 - 1e-9 { ds.append(Double(k) * S); k += 1 }
            let outer = wallY + side * P
            for (n, wingSide) in [-1.0, 1.0].enumerated() {
                let plane = planeID(near: (xm + wingSide * ww / 4, wallY + side * P / 2))
                let eaveX = xm + wingSide * (ww / 2 + ovw)
                for dist in ds {
                    let y = outer - side * dist
                    let inside = side > 0 ? y < W - 1e-9 : y > 1e-9
                    if !inside {
                        out.append(FramingMember(id: "", member: .common, plane: plane, from: RoofPoint(x: eaveX, y: y, z: 0), to: RoofPoint(x: xm, y: y, z: 0),
                                                 position: dist, cut: wingCommon, isKing: false))
                    } else {
                        let into = abs(y - wallY)                       // how far into the main roof
                        let run = ww / 2 * (1 - into / depth)           // valley to the wing ridge
                        guard run > 1e-6 else { continue }
                        let hand: CutHand = ((wingSide < 0) == (side > 0)) ? .left : .right
                        let cut = RafterCut.valleyJack(run: run, pitch: pw, detail: d, valleyThickness: d.hip.thickness, planAngle: phiWing, hand: hand)
                        out.append(FramingMember(id: "", member: .valleyJack, plane: plane, from: RoofPoint(x: xm + wingSide * run, y: y, z: 0),
                                                 to: RoofPoint(x: xm, y: y, z: 0), position: dist, cut: cut, isKing: false))
                    }
                }
                if g > t / 2 {
                    let fly = RafterCut.make(.fly, run: ww / 2, pitch: pw, overhang: ovw, detail: d)
                    let y = outer + side * (g - t / 2)
                    out.append(FramingMember(id: "", member: .fly, plane: plane, from: RoofPoint(x: eaveX, y: y, z: 0), to: RoofPoint(x: xm, y: y, z: 0),
                                             position: -g, cut: fly, isKing: false))
                }
                // The valley on this side of the wing: inside corner up to where the wing ridge meets the main roof.
                let valley = RafterCut.general(.valley, c: depth, e: ww / 2, sidePitch: pm, endPitch: pw, overhang: ov, endOverhang: ovw,
                                               ridgeAngle: phiMain, detail: d)
                out.append(FramingMember(id: "", member: .valley, plane: plane,
                                         from: RoofPoint(x: xm + wingSide * (ww / 2 + ovw), y: wallY + side * ov, z: 0),
                                         to: RoofPoint(x: xm, y: wallY - side * depth, z: 0), position: Double(n), cut: valley, isKing: false))
            }
        }
        let wingRidge = (P + depth + g) * (both ? 2 : 1)
        return RoofFraming(members: number(out), ridge: L + 2 * g + wingRidge,
                           note: "Valley rafters and the wing ridge's support where it meets the main roof follow your detail. Rafter tails right at an inside corner are cut on site.")
    }

    static func gambrelFrame(_ model: RoofModel, _ d: FramingDetail) -> RoofFraming {
        let i = model.inputs
        guard let r = i.breakRun, let p2 = i.pitch2, let p1 = i.pitch else { return RoofFraming(members: [], ridge: 0, note: nil) }
        let L = model.length, W = model.width, S = d.spacingValue, t = d.rafter.thickness
        let xs = (LayoutCalc.plan(length: L, spacing: S, width: t, firstCentre: d.firstCentre ?? S, ends: true).0?.pieces.map(\.centre) ?? [])
            .map { d.fromEnd2 ? L - $0 : $0 }.sorted()
        var upperDetail = d
        upperDetail.birdsmouth = false
        var out: [FramingMember] = []
        for (n, side) in [1.0, -1.0].enumerated() {
            let wall = side > 0 ? 0.0 : W
            let over = n == 0 ? i.eave1 : i.eave2
            let lower = RafterCut.make(.common, run: r, pitch: p1, overhang: over, detail: d, topDeduction: 0)
            let upper = RafterCut.make(.upper, run: W / 2 - r, pitch: p2, overhang: 0, detail: upperDetail)
            for x in xs {
                out.append(FramingMember(id: "", member: .common, plane: n == 0 ? "A" : "D", from: RoofPoint(x: x, y: wall - side * over, z: 0),
                                         to: RoofPoint(x: x, y: wall + side * r, z: 0), position: x, cut: lower, isKing: false))
                out.append(FramingMember(id: "", member: .upper, plane: n == 0 ? "B" : "C", from: RoofPoint(x: x, y: wall + side * r, z: 0),
                                         to: RoofPoint(x: x, y: W / 2, z: 0), position: x, cut: upper, isKing: false))
            }
        }
        return RoofFraming(members: number(out), ridge: L + i.gable1 + i.gable2,
                           note: "Lower rafters stop at the slope change (theoretical point); the joint there (gusset, purlin or knee wall) follows your detail.")
    }

    static func butterflyFrame(_ model: RoofModel, _ d: FramingDetail) -> RoofFraming {
        let i = model.inputs
        guard let p = i.pitch else { return RoofFraming(members: [], ridge: 0, note: nil) }
        let L = model.length, W = model.width, S = d.spacingValue, t = d.rafter.thickness
        let xs = (LayoutCalc.plan(length: L, spacing: S, width: t, firstCentre: d.firstCentre ?? S, ends: true).0?.pieces.map(\.centre) ?? [])
            .map { d.fromEnd2 ? L - $0 : $0 }.sorted()
        var out: [FramingMember] = []
        for (n, side) in [1.0, -1.0].enumerated() {
            let over = n == 0 ? i.eave1 : i.eave2
            // Low end on the valley beam, high end over the outer wall: a single-slope rafter.
            let cut = RafterCut.shed(run: W / 2, pitch: p, low: 0, high: over, detail: d)
            for x in xs {
                let outer = side > 0 ? -over : W + over
                out.append(FramingMember(id: "", member: .common, plane: n == 0 ? "A" : "B", from: RoofPoint(x: x, y: W / 2, z: 0),
                                         to: RoofPoint(x: x, y: outer, z: 0), position: x, cut: cut, isKing: false))
            }
        }
        return RoofFraming(members: number(out), ridge: 0,
                           note: "Rafters bear on the valley beam at the low end and on the outer walls. The valley beam and its posts are sized by design.")
    }
}
