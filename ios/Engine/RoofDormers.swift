import Foundation

// Dormers on a gable or single-slope roof: a gable dormer (two small planes, valleys into the main roof) or a
// shed dormer (one flatter plane running back into the main roof). The part of the main roof they sit on is cut
// out so it isn't counted twice. Dormer overhangs aren't modelled: the dormer roof ends at its walls.

enum DormerKind: String, Codable, CaseIterable { case gable, shed }

struct RoofDormer: Codable, Equatable, Identifiable {
    var id = UUID()
    var kind: DormerKind = .gable
    /// The main plane it sits on (A or B on a gable roof).
    var plane = "A"
    /// Outside width of the dormer, and where its left side is, from end 1 (x = 0).
    var width: Double = 0
    var fromEnd: Double = 0
    /// Level distance from the main wall line to the dormer's front wall.
    var setBack: Double = 0
    /// Top of the dormer's wall plates, above the main roof's plate on that side.
    var wallHeight: Double = 0
    var pitch: Double = 0
}

struct RoofCutout: Equatable {
    let plane: String
    let polygon: [RoofPoint]
}

enum DormerIssue: Hashable {
    case belowRoof(Int)        // the dormer's plate is under the main roof at its front wall
    case tooTall(Int)          // it would come out above the main ridge
    case outside(Int)          // past the ends of the roof
    case shedTooSteep(Int)     // a shed dormer has to be flatter than the main roof
}

extension DormerIssue {
    var index: Int {
        switch self { case .belowRoof(let n), .tooTall(let n), .outside(let n), .shedTooSteep(let n): return n }
    }
}

/// What a dormer adds and takes away, in the main roof's terms.
struct DormerGeometry: Equatable {
    /// Level distance from the main wall to where the dormer eaves meet the roof (gable) or to where it joins the roof (shed).
    let backAt: Double
    /// Gable dormers: where its ridge meets the main roof.
    let ridgeAt: Double?
    let ridgeHeight: Double
    let points: [RoofPoint]
    let planes: [RoofPlane]
    let edges: [RoofEdge]
    let cutout: RoofCutout
    /// Along the sides where the dormer walls meet the main roof (step flashing), and the front apron.
    let stepFlashing: Double
    let apron: Double
}

extension RoofModel {
    /// The main plane's run and how a level distance from its wall maps to plan y and height.
    private func mainPlane(_ id: String) -> (run: Double, slope: Double, y: (Double) -> Double, z0: Double)? {
        switch inputs.template {
        case .shed:
            guard id == "A" else { return nil }
            return (width, planes[0].pitch / 12, { $0 }, 0)
        case .gable, .asymGable:
            if id == "A" { return (ridgeOffset, planes[0].pitch / 12, { $0 }, 0) }
            if id == "B" {
                let d = inputs.template == .asymGable ? inputs.plateDifference : 0
                let W = width
                return (W - ridgeOffset, planes[1].pitch / 12, { W - $0 }, d)
            }
            return nil
        default: return nil
        }
    }

    func dormerGeometry(_ dm: RoofDormer, number n: Int) -> (DormerGeometry?, DormerIssue?) {
        guard let mp = mainPlane(dm.plane), dm.width > 0, dm.pitch > 0, mp.slope > 0 else { return (nil, nil) }
        let sm = mp.slope, sd = dm.pitch / 12
        let f = dm.setBack, hd = dm.wallHeight, wd = dm.width
        let xl = dm.fromEnd, xr = dm.fromEnd + wd, xm = xl + wd / 2
        guard xl >= -1e-9, xr <= length + 1e-9 else { return (nil, .outside(n)) }
        guard hd > f * sm + 1e-9 else { return (nil, .belowRoof(n)) }
        func P(_ x: Double, _ u: Double, _ z: Double) -> RoofPoint { RoofPoint(x: x, y: mp.y(u), z: mp.z0 + z) }
        func main(_ x: Double, _ u: Double) -> RoofPoint { P(x, u, u * sm) }
        let id = "DM\(n + 1)"
        switch dm.kind {
        case .gable:
            let ue = hd / sm
            let zr = hd + wd / 2 * sd
            let uR = zr / sm
            guard uR <= mp.run + 1e-9 else { return (nil, .tooTall(n)) }
            let pts = [P(xl, f, hd), P(xl, ue, hd), P(xm, uR, zr), P(xm, f, zr), P(xr, f, hd), P(xr, ue, hd)]
            let planes = [RoofPlane(id: id + "L", pitch: dm.pitch, outline: [0, 1, 2, 3], walls: [pts[0], pts[1], pts[2], pts[3]]),
                          RoofPlane(id: id + "R", pitch: dm.pitch, outline: [3, 2, 5, 4], walls: [pts[3], pts[2], pts[5], pts[4]])]
            let edges = [RoofEdge(id: id + "E1", kind: .eave, a: 0, b: 1), RoofEdge(id: id + "E2", kind: .eave, a: 4, b: 5),
                         RoofEdge(id: id + "K1", kind: .rake, a: 0, b: 3), RoofEdge(id: id + "K2", kind: .rake, a: 3, b: 4),
                         RoofEdge(id: id + "R1", kind: .ridge, a: 3, b: 2),
                         RoofEdge(id: id + "V1", kind: .valley, a: 1, b: 2), RoofEdge(id: id + "V2", kind: .valley, a: 5, b: 2)]
            let cut = RoofCutout(plane: dm.plane, polygon: [main(xl, f), main(xr, f), main(xr, ue), main(xm, uR), main(xl, ue)])
            let M = (1 + sm * sm).squareRoot()
            return (DormerGeometry(backAt: ue, ridgeAt: uR, ridgeHeight: zr, points: pts, planes: planes, edges: edges, cutout: cut,
                                   stepFlashing: 2 * (ue - f) * M, apron: wd), nil)
        case .shed:
            guard sd < sm - 1e-9 else { return (nil, .shedTooSteep(n)) }
            let um = (hd - f * sd) / (sm - sd)
            guard um <= mp.run + 1e-9 else { return (nil, .tooTall(n)) }
            let zm = um * sm
            let pts = [P(xl, f, hd), P(xr, f, hd), P(xr, um, zm), P(xl, um, zm)]
            let planes = [RoofPlane(id: id, pitch: dm.pitch, outline: [0, 1, 2, 3], walls: pts)]
            let edges = [RoofEdge(id: id + "E", kind: .eave, a: 0, b: 1), RoofEdge(id: id + "K1", kind: .rake, a: 1, b: 2),
                         RoofEdge(id: id + "K2", kind: .rake, a: 0, b: 3), RoofEdge(id: id + "T", kind: .high, a: 3, b: 2)]
            let cut = RoofCutout(plane: dm.plane, polygon: [main(xl, f), main(xr, f), main(xr, um), main(xl, um)])
            let M = (1 + sm * sm).squareRoot()
            return (DormerGeometry(backAt: um, ridgeAt: nil, ridgeHeight: zm, points: pts, planes: planes, edges: edges, cutout: cut,
                                   stepFlashing: 2 * (um - f) * M, apron: wd), nil)
        }
    }

    /// Dormer problems, one per dormer that can't be built as entered.
    var dormerIssues: [DormerIssue] {
        inputs.dormers.enumerated().compactMap { n, d in dormerGeometry(d, number: n).1 }
    }

    /// This roof with its dormers' planes and edges added and the main roof cut out under them.
    func addingDormers() -> RoofModel {
        guard !inputs.dormers.isEmpty else { return self }
        var pts = points, planes = self.planes, edges = self.edges, cutouts = self.cutouts
        for (n, d) in inputs.dormers.enumerated() {
            guard let g = dormerGeometry(d, number: n).0 else { continue }
            let base = pts.count
            pts += g.points
            planes += g.planes.map { RoofPlane(id: $0.id, pitch: $0.pitch, outline: $0.outline.map { $0 + base }, walls: $0.walls) }
            edges += g.edges.map { RoofEdge(id: $0.id, kind: $0.kind, a: $0.a + base, b: $0.b + base) }
            cutouts.append(g.cutout)
        }
        var m = RoofModel(inputs: inputs, length: length, width: width, points: pts, planes: planes, edges: edges,
                          ridgeOffset: ridgeOffset, ridgeHeight: ridgeHeight)
        m.cutouts = cutouts
        return m
    }

    /// Step flashing and front aprons for all dormers.
    var dormerFlashing: (step: Double, apron: Double) {
        inputs.dormers.enumerated().reduce((0, 0)) { sum, e in
            guard let g = dormerGeometry(e.element, number: e.offset).0 else { return sum }
            return (sum.0 + g.stepFlashing, sum.1 + g.apron)
        }
    }
}

extension RoofFraming {
    /// Cuts the main rafters under each dormer (cripples below, valley jacks or cripples above), adds trimmers each
    /// side and the dormer's own rafters and valleys. Returns the members and the dormer ridges' length.
    static func applyDormers(_ model: RoofModel, _ d: FramingDetail, _ members: [FramingMember]) -> ([FramingMember], Double) {
        var out = members
        var ridges = 0.0
        let t = d.rafter.thickness, S = d.spacingValue
        let header = 2 * t                                   // doubled header
        for (n, dm) in model.inputs.dormers.enumerated() {
            guard let g = model.dormerGeometry(dm, number: n).0 else { continue }
            let planeIndex = dm.plane == "B" ? 1 : 0
            let mainPitch = model.planes[planeIndex].pitch
            let sm = mainPitch / 12
            let run = dm.plane == "B" ? model.width - model.ridgeOffset : model.ridgeOffset
            let W = model.width
            func y(_ u: Double) -> Double { dm.plane == "B" ? W - u : u }
            let xl = dm.fromEnd, xr = dm.fromEnd + dm.width, xm = xl + dm.width / 2
            let over = dm.plane == "B" ? model.inputs.eave2 : model.inputs.eave1
            // Main rafters inside the opening: split.
            let inside = out.filter { $0.plane == dm.plane && $0.member == .common && $0.position > xl + 1e-9 && $0.position < xr - 1e-9 }
            out.removeAll { inside.contains($0) }
            let lower = RafterCut.make(.cripple, run: dm.setBack, pitch: mainPitch, overhang: over, detail: d, topDeduction: header / 2)
            for m in inside {
                let x = m.position
                out.append(FramingMember(id: "", member: .cripple, plane: dm.plane, from: m.from, to: RoofPoint(x: x, y: y(dm.setBack), z: 0),
                                         position: x, cut: lower, isKing: false))
                switch dm.kind {
                case .gable:
                    guard let uR = g.ridgeAt else { continue }
                    let ue = g.backAt
                    let k = 1 - abs(x - xm) / (dm.width / 2)
                    let uv = ue + (uR - ue) * k
                    let up = run - uv
                    guard up > 1e-6 else { continue }
                    let phi = atan((dm.width / 2) / max(uR - ue, 1e-9)) * 180 / .pi
                    let hand: CutHand = (x < xm) == (dm.plane == "A") ? .right : .left
                    let cut = RafterCut.valleyJack(run: up, pitch: mainPitch, detail: d, valleyThickness: d.hip.thickness, planAngle: phi, hand: hand)
                    out.append(FramingMember(id: "", member: .valleyJack, plane: dm.plane, from: RoofPoint(x: x, y: y(uv), z: 0),
                                             to: RoofPoint(x: x, y: y(run), z: 0), position: x, cut: cut, isKing: false))
                case .shed:
                    let um = g.backAt
                    let up = run - um
                    guard up > header / 2 + 1e-6 else { continue }
                    let c = RafterCut.make(.cripple, run: up, pitch: mainPitch, overhang: 0, detail: { var x = d; x.birdsmouth = false; return x }())
                    let cut = RafterCut(member: .cripple, run: up, rise: up * sm, slope: sm, lumber: d.rafter, deductionLevel: d.ridgeT / 2,
                                        overhang: 0, hap: c.hap, seat: nil, heel: nil, cheek: nil, doubleCheek: false, hand: nil,
                                        backing: nil, drop: nil, issues: c.issues, bottomDeduction: header / 2)
                    out.append(FramingMember(id: "", member: .cripple, plane: dm.plane, from: RoofPoint(x: x, y: y(um), z: 0),
                                             to: RoofPoint(x: x, y: y(run), z: 0), position: x, cut: cut, isKing: false))
                }
            }
            // Trimmers each side of the opening.
            if let common = members.first(where: { $0.plane == dm.plane && $0.member == .common })?.cut {
                for x in [xl - t / 2, xr + t / 2] {
                    out.append(FramingMember(id: "", member: .trimmer, plane: dm.plane, from: RoofPoint(x: x, y: y(-over), z: 0),
                                             to: RoofPoint(x: x, y: y(run), z: 0), position: x, cut: common, isKing: false))
                }
            }
            // The dormer's own rafters.
            let id = "DM\(n + 1)"
            switch dm.kind {
            case .gable:
                guard let uR = g.ridgeAt else { continue }
                let ue = g.backAt
                let phiD = atan(max(uR - ue, 1e-9) / (dm.width / 2)) * 180 / .pi
                let common = RafterCut.make(.common, run: dm.width / 2, pitch: dm.pitch, overhang: 0, detail: d)
                var us: [Double] = [dm.setBack + t / 2]
                var k = 1.0
                while dm.setBack + k * S < uR - 1e-9 { us.append(dm.setBack + k * S); k += 1 }
                for u in us {
                    for side in [-1.0, 1.0] {
                        let plane = id + (side < 0 ? "L" : "R")
                        let wall = xm + side * dm.width / 2
                        if u <= ue + 1e-9 {
                            out.append(FramingMember(id: "", member: .common, plane: plane, from: RoofPoint(x: wall, y: y(u), z: 0),
                                                     to: RoofPoint(x: xm, y: y(u), z: 0), position: u, cut: common, isKing: false))
                        } else {
                            let r = dm.width / 2 * (1 - (u - ue) / (uR - ue))
                            guard r > 1e-6 else { continue }
                            let hand: CutHand = side < 0 ? .left : .right
                            let cut = RafterCut.valleyJack(run: r, pitch: dm.pitch, detail: d, valleyThickness: d.hip.thickness, planAngle: phiD, hand: hand)
                            out.append(FramingMember(id: "", member: .valleyJack, plane: plane, from: RoofPoint(x: xm + side * r, y: y(u), z: 0),
                                                     to: RoofPoint(x: xm, y: y(u), z: 0), position: u, cut: cut, isKing: false))
                        }
                    }
                }
                var vd = d
                vd.birdsmouth = false
                let valley = RafterCut.general(.valley, c: uR - ue, e: dm.width / 2, sidePitch: mainPitch, endPitch: dm.pitch, overhang: 0, endOverhang: 0,
                                               ridgeAngle: atan((dm.width / 2) / max(uR - ue, 1e-9)) * 180 / .pi, detail: vd)
                for side in [-1.0, 1.0] {
                    out.append(FramingMember(id: "", member: .valley, plane: id + (side < 0 ? "L" : "R"), from: RoofPoint(x: xm + side * dm.width / 2, y: y(ue), z: 0),
                                             to: RoofPoint(x: xm, y: y(uR), z: 0), position: 0, cut: valley, isKing: false))
                }
                ridges += uR - dm.setBack
            case .shed:
                let um = g.backAt
                let cut = RafterCut.make(.common, run: um - dm.setBack, pitch: dm.pitch, overhang: 0, detail: d, topDeduction: header / 2)
                var xs: [Double] = [xl + t / 2]
                var k = 1.0
                while xl + k * S < xr - t / 2 - 1e-9 { xs.append(xl + k * S); k += 1 }
                xs.append(xr - t / 2)
                for x in xs {
                    out.append(FramingMember(id: "", member: .common, plane: id, from: RoofPoint(x: x, y: y(dm.setBack), z: 0),
                                             to: RoofPoint(x: x, y: y(um), z: 0), position: x, cut: cut, isKing: false))
                }
            }
        }
        return (out, ridges)
    }
}
