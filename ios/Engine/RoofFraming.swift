import Foundation

// Roof framing, geometry only: rafter cuts with real lumber sizes (common, hip, valley, jack, fly), birdsmouth,
// tails, ridge deductions, cheek cuts, hip backing / drop, member positions on a roof project and a cut list.
// Nothing here checks structure: sizes, spans, notches and connections come from the approved detail.
// Lengths in inches, angles in degrees. Nothing is rounded here.

struct Lumber: Codable, Equatable, Hashable {
    var thickness: Double
    var depth: Double

    /// Dressed sizes (also sold as 38 × 89 mm…).
    static let presets: [(name: String, metric: String, size: Lumber)] = [
        ("2 × 4", "38 × 89", Lumber(thickness: 1.5, depth: 3.5)),
        ("2 × 6", "38 × 140", Lumber(thickness: 1.5, depth: 5.5)),
        ("2 × 8", "38 × 184", Lumber(thickness: 1.5, depth: 7.25)),
        ("2 × 10", "38 × 235", Lumber(thickness: 1.5, depth: 9.25)),
        ("2 × 12", "38 × 286", Lumber(thickness: 1.5, depth: 11.25)),
    ]
    func name(metric: Bool) -> String? {
        Self.presets.first { abs($0.size.thickness - thickness) < 1e-6 && abs($0.size.depth - depth) < 1e-6 }.map { metric ? $0.metric : $0.name }
    }
}

enum RoofMember: String, Codable, CaseIterable {
    case common, hip, valley, jack, fly
}

/// Which side of the board the long point is on, standing at the eave looking up the slope.
enum CutHand: String, Codable { case left, right }

/// How a hip's top meets the two roof planes.
enum HipTop: String, Codable, CaseIterable { case drop, backing }

/// What the top of a hip or valley frames against.
enum HipAtRidge: String, Codable, CaseIterable {
    case ridgeEnd       // butts the end of the ridge board: ½ the ridge's 45° thickness off, level
    case theoretical    // to the theoretical point, no deduction
}

/// The framing detail you build to. Typed values are optional; the defaults are shown greyed.
struct FramingDetail: Codable, Equatable {
    var rafter = Lumber(thickness: 1.5, depth: 7.25)
    var hip = Lumber(thickness: 1.5, depth: 9.25)
    var ridgeBoard = true
    var ridgeThickness: Double?
    var birdsmouth = true
    /// Level bearing of the seat cut on the plate.
    var seat: Double?
    /// The approved limit on the notch (heel) depth, measured plumb. nil = none given.
    var maxNotch: Double?
    var hipTop: HipTop = .drop
    var hipAtRidge: HipAtRidge = .ridgeEnd
    var spacing: Double?
    /// Centre of the first rafter on spacing, from end 1 (gable) or from the corner (hip). nil = one spacing.
    var firstCentre: Double?
    var fromEnd2 = false
    /// Stock lengths you can buy, kerf and end trim for the cut list.
    var stockLengths: [Double] = [96, 120, 144, 168, 192, 216, 240]
    var kerf: Double?
    var endTrim: Double?

    var ridgeT: Double { ridgeBoard ? (ridgeThickness ?? 1.5) : 0 }
    var seatLength: Double { seat ?? 3.5 }
    var spacingValue: Double { spacing ?? 16 }
    var kerfValue: Double { kerf ?? 0.125 }
    var endTrimValue: Double { endTrim ?? 0 }
}

extension FramingDetail {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = FramingDetail()
        rafter = (try? c.decodeIfPresent(Lumber.self, forKey: .rafter)) ?? d.rafter
        hip = (try? c.decodeIfPresent(Lumber.self, forKey: .hip)) ?? d.hip
        ridgeBoard = (try? c.decodeIfPresent(Bool.self, forKey: .ridgeBoard)) ?? d.ridgeBoard
        ridgeThickness = try? c.decodeIfPresent(Double.self, forKey: .ridgeThickness)
        birdsmouth = (try? c.decodeIfPresent(Bool.self, forKey: .birdsmouth)) ?? d.birdsmouth
        seat = try? c.decodeIfPresent(Double.self, forKey: .seat)
        maxNotch = try? c.decodeIfPresent(Double.self, forKey: .maxNotch)
        hipTop = (try? c.decodeIfPresent(HipTop.self, forKey: .hipTop)) ?? d.hipTop
        hipAtRidge = (try? c.decodeIfPresent(HipAtRidge.self, forKey: .hipAtRidge)) ?? d.hipAtRidge
        spacing = try? c.decodeIfPresent(Double.self, forKey: .spacing)
        firstCentre = try? c.decodeIfPresent(Double.self, forKey: .firstCentre)
        fromEnd2 = (try? c.decodeIfPresent(Bool.self, forKey: .fromEnd2)) ?? d.fromEnd2
        stockLengths = (try? c.decodeIfPresent([Double].self, forKey: .stockLengths)) ?? d.stockLengths
        kerf = try? c.decodeIfPresent(Double.self, forKey: .kerf)
        endTrim = try? c.decodeIfPresent(Double.self, forKey: .endTrim)
    }
}

enum CutIssue: String, Equatable {
    case notchTooDeep = "The seat is too long for this rafter: the notch would cut through it."
    case overLimit = "The notch is deeper than the approved limit you entered."
    case tooShort = "The deductions are longer than the rafter's run."
    case noRun = "Enter a run longer than 0."
}

/// One rafter, worked out from its run, slope, size and the framing detail.
struct RafterCut: Equatable {
    let member: RoofMember
    /// Level run to the theoretical intersection (ridge centre, hip centre…), from the wall line.
    let run: Double
    let rise: Double
    /// The member's own slope (a hip is flatter than the commons).
    let slope: Double
    let lumber: Lumber
    /// Deduction at the top, level along the member, and along the slope.
    let deductionLevel: Double
    let overhang: Double                 // level, along the member
    let hap: Double                      // height above plate, plumb, at the wall line
    let seat: Double?                    // level; nil without a birdsmouth
    let heel: Double?                    // plumb
    /// Cheek (side) cut at the top, measured on the top edge from square. nil for a plain plumb cut.
    let cheek: Double?
    /// Two cheeks meeting at the centre (hip or valley into a ridge end).
    let doubleCheek: Bool
    let hand: CutHand?
    /// Hips and valleys: backing bevel and drop.
    let backing: Double?
    let drop: Double?
    let issues: [CutIssue]
    /// Shed rafters: a second seat on the high wall, at the same height above plate.
    var highNotch = false

    var angle: Double { atan(slope) * 180 / .pi }
    var multiplier: Double { (1 + slope * slope).squareRoot() }
    var plumbDepth: Double { lumber.depth * multiplier }
    /// Along the measuring line, wall line to the theoretical top.
    var lineLength: Double { run * multiplier }
    var deduction: Double { deductionLevel * multiplier }
    /// Wall line to the top cut, along the measuring line (or along the top edge: same length between plumb lines).
    var shortened: Double { (run - deductionLevel) * multiplier }
    var tail: Double { overhang * multiplier }
    /// The board you need: long point to long point.
    var overall: Double { (run - deductionLevel + longFace + overhang) * multiplier + lumber.depth * slope }
    /// A single cheek at 45° in plan: the long face reaches half the thickness further (level) than the centreline.
    var longFace: Double { cheek != nil && !doubleCheek ? lumber.thickness / 2 : 0 }
    /// Inside heel of the high-wall seat (shed rafters): twice the low one, the seat runs downhill.
    var highHeel: Double? { highNotch ? seat.map { 2 * $0 * slope } : nil }
    /// Perpendicular wood left over the notch.
    var remaining: Double? { seat == nil ? nil : hap / multiplier }
    /// Top of the rafter at the theoretical top, above the plate.
    var heightAtTop: Double { hap + rise }
    /// Plumb cut drawn from square across the face; level (seat) cut from square.
    var plumbFromSquare: Double { angle }
    var levelFromSquare: Double { 90 - angle }

    /// The finished board seen from its face, lying flat: (along, up) points, 0 at the tail's long point, 0 up at the
    /// bottom edge. The cut-away notch is part of the outline.
    var outline: [(Double, Double)] {
        let s = slope, P = plumbDepth, h = hap
        let xr = run - deductionLevel + longFace, xt = -overhang
        var pts: [(Double, Double)] = [(xt, h + xt * s), (xr, h + xr * s), (xr, h - P + xr * s)]
        if highNotch, let seat, seat > 0 {
            let w = run, b = { (x: Double) in h - P + x * s }
            pts += [(w, b(w)), (w, w * s), (w - seat, w * s), (w - seat, b(w - seat))]
        }
        if let seat, seat > 0 {
            pts += [(seat, 0), (0, 0), (0, h - P)]
        }
        pts.append((xt, h - P + xt * s))
        let c = 1 / multiplier, sn = s / multiplier
        let rotated = pts.map { (x: $0.0 * c + $0.1 * sn, y: -$0.0 * sn + $0.1 * c) }
        let minA = rotated.map(\.x).min() ?? 0
        let bottom = (h - P) * c
        return rotated.map { ($0.x - minA, $0.y - bottom) }
    }

    // MARK: Building

    /// A common, fly or jack rafter (jacks: `run` is the distance from the corner to the jack, hip centre deduction).
    static func make(_ member: RoofMember, run: Double, pitch: Double, overhang: Double, detail: FramingDetail,
                     hipThickness: Double? = nil, hand: CutHand? = nil) -> RafterCut {
        let s = pitch / 12
        let lumber = detail.rafter
        let M = (1 + s * s).squareRoot()
        let P = lumber.depth * M
        var issues: [CutIssue] = []
        let notched = detail.birdsmouth && member != .fly && s > 0
        let seat = notched ? detail.seatLength : nil
        let hap = notched ? P - detail.seatLength * s : P
        let heel = notched ? detail.seatLength * s : nil
        if notched && hap <= 1e-9 { issues.append(.notchTooDeep) }
        if let heel, let limit = detail.maxNotch, heel > limit + 1e-9 { issues.append(.overLimit) }
        let deduction: Double
        switch member {
        case .jack: deduction = (hipThickness ?? detail.hip.thickness) / 2 * 2.0.squareRoot()
        default: deduction = detail.ridgeT / 2
        }
        if run <= 0 { issues.append(.noRun) } else if deduction >= run { issues.append(.tooShort) }
        let cheek = member == .jack ? atan(cos(atan(s))) * 180 / .pi : nil
        return RafterCut(member: member, run: run, rise: run * s, slope: s, lumber: lumber, deductionLevel: deduction,
                         overhang: overhang, hap: hap, seat: seat, heel: heel, cheek: cheek, doubleCheek: false,
                         hand: member == .jack ? hand : nil, backing: nil, drop: nil, issues: issues)
    }

    /// A regular hip or valley (equal pitches, square corner): `commonRun` is the commons' run, `overhang` theirs.
    static func hipOrValley(_ member: RoofMember, commonRun: Double, pitch: Double, overhang: Double, detail: FramingDetail) -> RafterCut {
        let s = pitch / 12
        let lumber = detail.hip
        let run = commonRun * 2.0.squareRoot()
        let rise = commonRun * s
        let sh = run > 0 ? rise / run : s / 2.0.squareRoot()
        let Mh = (1 + sh * sh).squareRoot()
        let thetaH = atan(sh)
        // Same height above plate as the commons, less the drop when the top isn't backed (hips only).
        let common = make(.common, run: commonRun, pitch: pitch, overhang: overhang, detail: detail)
        let drop = lumber.thickness / 2 * tan(thetaH)
        let hap = member == .hip && detail.hipTop == .drop ? common.hap - drop : common.hap
        let P = lumber.depth * Mh
        var issues: [CutIssue] = []
        var seat: Double?, heel: Double?
        if detail.birdsmouth && s > 0 {
            let sl = (P - hap) / sh
            if sl < 0 { seat = 0; heel = 0 } else { seat = sl; heel = P - hap }
            if hap <= 1e-9 { issues.append(.notchTooDeep) }
            if let heel, let limit = detail.maxNotch, heel > limit + 1e-9 { issues.append(.overLimit) }
        }
        let deduction = detail.hipAtRidge == .ridgeEnd ? detail.ridgeT / 2 * 2.0.squareRoot() : 0
        if run <= 0 { issues.append(.noRun) } else if deduction >= run { issues.append(.tooShort) }
        return RafterCut(member: member, run: run, rise: rise, slope: sh, lumber: lumber, deductionLevel: deduction,
                         overhang: overhang * 2.0.squareRoot(), hap: hap, seat: seat, heel: heel,
                         cheek: atan(cos(thetaH)) * 180 / .pi, doubleCheek: true, hand: nil,
                         backing: atan(sin(thetaH)) * 180 / .pi, drop: drop, issues: issues)
    }
}

// MARK: - Framing a roof project

struct FramingMember: Identifiable, Equatable {
    var id: String                       // C01, H01, J01, F01, R01
    let member: RoofMember
    let plane: String
    /// Plan centreline, eave end first.
    let from: RoofPoint
    let to: RoofPoint
    /// From the corner or end, along the wall.
    let position: Double
    let cut: RafterCut?
    let isKing: Bool
}

struct RoofFraming: Equatable {
    var members: [FramingMember]
    /// Theoretical ridge length (no connection allowances).
    let ridge: Double
    let note: String?

    func count(_ m: RoofMember) -> Int { members.filter { $0.member == m }.count }

    static func make(_ model: RoofModel, _ d: FramingDetail) -> RoofFraming {
        let i = model.inputs
        let S = d.spacingValue, t = d.rafter.thickness
        var out: [FramingMember] = []
        let first = d.firstCentre ?? S
        switch i.template {
        case .custom, .wing, .crossGable, .gambrel, .mansard, .butterfly:
            return RoofFraming(members: [], ridge: 0, note: "Framing for this roof shape isn't worked out yet: geometry and materials only.")
        case .hip where model.unequalHip:
            return RoofFraming(members: [], ridge: model.total(.ridge), note: "Framing for hips with a different end pitch isn't worked out yet: geometry and materials only.")
        case .gable, .asymGable, .shed:
            let L = model.length, W = model.width
            let plan = LayoutCalc.plan(length: L, spacing: S, width: t, firstCentre: first, ends: true).0
            let xs = (plan?.pieces.map(\.centre) ?? []).map { d.fromEnd2 ? L - $0 : $0 }.sorted()
            let shed = i.template == .shed
            let sides: [(plane: String, run: Double, pitch: Double, over: Double, y0: Double, y1: Double)] = shed
                ? [("A", W, model.planes[0].pitch, i.eave1, -i.eave1, W + i.eave2)]
                : [("A", model.ridgeOffset, model.planes[0].pitch, i.eave1, -i.eave1, model.ridgeOffset),
                   ("B", W - model.ridgeOffset, model.planes[1].pitch, i.eave2, W + i.eave2, model.ridgeOffset)]
            for side in sides {
                let cut = shed ? RafterCut.shed(run: W, pitch: side.pitch, low: i.eave1, high: i.eave2, detail: d)
                               : RafterCut.make(.common, run: side.run, pitch: side.pitch, overhang: side.over, detail: d)
                for x in xs {
                    out.append(FramingMember(id: "", member: .common, plane: side.plane,
                                             from: RoofPoint(x: x, y: side.y0, z: 0), to: RoofPoint(x: x, y: side.y1, z: 0),
                                             position: x, cut: cut, isKing: false))
                }
                // Fly rafters at the end of each gable overhang.
                if i.gable1 > t / 2 || i.gable2 > t / 2 {
                    let fly = shed ? RafterCut.shed(run: W, pitch: side.pitch, low: i.eave1, high: i.eave2, detail: d, fly: true)
                                   : RafterCut.make(.fly, run: side.run, pitch: side.pitch, overhang: side.over, detail: d)
                    for (x, on) in [(-i.gable1 + t / 2, i.gable1 > t / 2), (L + i.gable2 - t / 2, i.gable2 > t / 2)] where on {
                        out.append(FramingMember(id: "", member: .fly, plane: side.plane,
                                                 from: RoofPoint(x: x, y: side.y0, z: 0), to: RoofPoint(x: x, y: side.y1, z: 0),
                                                 position: x, cut: fly, isKing: false))
                    }
                }
            }
            let ridgeLen = shed ? 0 : L + i.gable1 + i.gable2
            return RoofFraming(members: number(out), ridge: ridgeLen,
                               note: i.gable1 > 0 || i.gable2 > 0 ? "Lookouts and blocking for the gable overhangs follow your detail: not drawn here." : nil)
        case .hip, .pyramid:
            let swap = model.width > model.length
            let L = max(model.length, model.width), W = min(model.length, model.width)
            let c = W / 2, o = i.eave1, p = model.planes[0].pitch
            func pt(_ x: Double, _ y: Double) -> RoofPoint { swap ? RoofPoint(x: y, y: x, z: 0) : RoofPoint(x: x, y: y, z: 0) }
            let common = RafterCut.make(.common, run: c, pitch: p, overhang: o, detail: d)
            func jack(_ run: Double, _ hand: CutHand) -> RafterCut {
                RafterCut.make(.jack, run: run, pitch: p, overhang: o, detail: d, hipThickness: d.hip.thickness, hand: hand)
            }
            // Sides (planes A at y = 0 and C at y = W), on spacing from the end-1 corner.
            let sidePlan = LayoutCalc.plan(length: L, spacing: S, width: t, firstCentre: first, ends: false).0
            let xs = (sidePlan?.pieces.map(\.centre) ?? []).map { d.fromEnd2 ? L - $0 : $0 }.sorted()
            for (plane, y0, sign) in [("A", -o, 1.0), ("C", W + o, -1.0)] {
                for x in xs {
                    let toY = { (run: Double) in sign > 0 ? run : W - run }
                    if x < c - 1e-9 {
                        out.append(FramingMember(id: "", member: .jack, plane: plane, from: pt(x, y0), to: pt(x, toY(x)), position: x,
                                                 cut: jack(x, sign > 0 ? .right : .left), isKing: false))
                    } else if x > L - c + 1e-9 {
                        out.append(FramingMember(id: "", member: .jack, plane: plane, from: pt(x, y0), to: pt(x, toY(L - x)), position: L - x,
                                                 cut: jack(L - x, sign > 0 ? .left : .right), isKing: false))
                    } else {
                        out.append(FramingMember(id: "", member: .common, plane: plane, from: pt(x, y0), to: pt(x, c), position: x,
                                                 cut: common, isKing: false))
                    }
                }
            }
            // Ends (planes B at x = L and D at x = 0): a king common in the middle, jacks on spacing each way.
            var ys: [Double] = []
            var k = 1
            while c - Double(k) * S > t / 2 - 1e-9 { ys.append(c - Double(k) * S); ys.append(c + Double(k) * S); k += 1 }
            for (plane, x0, sign) in [("B", L + o, -1.0), ("D", -o, 1.0)] {
                let xEnd = sign > 0 ? 0.0 : L
                out.append(FramingMember(id: "", member: .common, plane: plane, from: pt(x0, c), to: pt(xEnd + sign * c, c),
                                         position: c, cut: common, isKing: true))
                for y in ys.sorted() {
                    let run = min(y, W - y)
                    // Looking up the slope from end D (x = 0) the +y side is on the left.
                    let away: CutHand = (y < c) == (sign > 0) ? .left : .right
                    out.append(FramingMember(id: "", member: .jack, plane: plane, from: pt(x0, y), to: pt(xEnd + sign * run, y),
                                             position: y, cut: jack(run, away), isKing: false))
                }
            }
            let hipCut = RafterCut.hipOrValley(.hip, commonRun: c, pitch: p, overhang: o, detail: d)
            let corners = [(0.0, 0.0, c, c), (L, 0, L - c, c), (L, W, L - c, c), (0, W, c, c)]
            for (n, (x, y, tx, ty)) in corners.enumerated() {
                let dx = x == 0 ? -o : o, dy = y == 0 ? -o : o
                out.append(FramingMember(id: "", member: .hip, plane: ["A", "B", "C", "D"][n], from: pt(x + dx, y + dy), to: pt(tx, ty),
                                         position: 0, cut: hipCut, isKing: false))
            }
            return RoofFraming(members: number(out), ridge: L - W, note: nil)
        }
    }

    /// C01…, J01… (longest first), H01…, F01…
    private static func number(_ members: [FramingMember]) -> [FramingMember] {
        var out: [FramingMember] = []
        for (kind, prefix) in [(RoofMember.common, "C"), (.hip, "H"), (.valley, "V"), (.jack, "J"), (.fly, "F")] {
            var group = members.filter { $0.member == kind }
            if kind == .jack { group.sort { ($0.cut?.overall ?? 0) > ($1.cut?.overall ?? 0) } }
            for (n, var m) in group.enumerated() {
                m.id = prefix + String(format: "%02d", n + 1)
                out.append(m)
            }
        }
        return out
    }
}

extension RafterCut {
    /// A shed rafter: bears on both walls (a birdsmouth on each), overhangs past both. Fly rafters have no notches.
    static func shed(run: Double, pitch: Double, low: Double, high: Double, detail: FramingDetail, fly: Bool = false) -> RafterCut {
        let c = make(fly ? .fly : .common, run: run, pitch: pitch, overhang: low, detail: detail)
        // The top end runs past the high wall by `high` (level): a negative deduction.
        var issues = c.issues.filter { $0 != .tooShort }
        if let seat = c.seat, c.plumbDepth - 2 * seat * c.slope <= 1e-9, !issues.contains(.notchTooDeep) { issues.append(.notchTooDeep) }
        if let seat = c.seat, let limit = detail.maxNotch, 2 * seat * c.slope > limit + 1e-9, !issues.contains(.overLimit) { issues.append(.overLimit) }
        return RafterCut(member: c.member, run: run, rise: c.rise, slope: c.slope, lumber: c.lumber, deductionLevel: -high,
                         overhang: low, hap: c.hap, seat: c.seat, heel: c.heel, cheek: nil, doubleCheek: false, hand: nil,
                         backing: nil, drop: nil, issues: issues, highNotch: c.seat != nil)
    }
}

// MARK: - Cut list

struct CutGroup: Equatable, Identifiable {
    var id: String { ids.first ?? "" }
    let member: RoofMember
    let lumber: Lumber
    let length: Double
    let hand: CutHand?
    let ids: [String]
    let cut: RafterCut
    var count: Int { ids.count }
}

struct StockBoard: Equatable {
    let stock: Double
    var pieces: [Double]
    var used: Double
}

struct RoofCutList: Equatable {
    let groups: [CutGroup]
    /// Boards to buy, per lumber size.
    let boards: [Lumber: [StockBoard]]
    /// Longer than your longest stock: never spliced here.
    let tooLong: [String]

    static func make(_ f: RoofFraming, _ d: FramingDetail) -> RoofCutList {
        var groups: [CutGroup] = []
        for m in f.members {
            guard let c = m.cut else { continue }
            let key = (c.overall * 64).rounded() / 64
            if let i = groups.firstIndex(where: { $0.member == m.member && $0.lumber == c.lumber && abs($0.length - key) < 1e-9 && $0.hand == c.hand && $0.cut.overhang == c.overhang }) {
                groups[i] = CutGroup(member: groups[i].member, lumber: groups[i].lumber, length: groups[i].length, hand: groups[i].hand,
                                     ids: groups[i].ids + [m.id], cut: groups[i].cut)
            } else {
                groups.append(CutGroup(member: m.member, lumber: c.lumber, length: key, hand: c.hand, ids: [m.id], cut: c))
            }
        }
        groups.sort { a, b in
            let order: [RoofMember] = [.hip, .valley, .common, .fly, .jack]
            let ia = order.firstIndex(of: a.member)!, ib = order.firstIndex(of: b.member)!
            return ia != ib ? ia < ib : a.length > b.length
        }
        var boards: [Lumber: [StockBoard]] = [:]
        var tooLong: [String] = []
        let stocks = d.stockLengths.filter { $0 > 0 }.sorted()
        for lumber in Set(groups.map(\.lumber)) {
            var pieces: [(Double, String)] = []
            for g in groups where g.lumber == lumber {
                for id in g.ids { pieces.append((g.cut.overall + d.endTrimValue, id)) }
            }
            let (b, long) = pack(pieces, stocks: stocks, kerf: d.kerfValue)
            boards[lumber] = b
            tooLong += long
        }
        return RoofCutList(groups: groups, boards: boards, tooLong: tooLong.sorted())
    }

    /// Longest pieces first, each into the fullest board it fits; otherwise a new board of the shortest stock that
    /// takes it. Then every board is cut back to the shortest stock that still holds its pieces. A good packing,
    /// not a guaranteed minimum.
    static func pack(_ pieces: [(Double, String)], stocks: [Double], kerf: Double) -> ([StockBoard], [String]) {
        guard let longest = stocks.last else { return ([], pieces.map(\.1)) }
        var boards: [StockBoard] = []
        var tooLong: [String] = []
        for (p, id) in pieces.sorted(by: { $0.0 > $1.0 }) {
            guard p <= longest + 1e-9 else { tooLong.append(id); continue }
            let fits = boards.indices.filter { boards[$0].stock - boards[$0].used - kerf >= p - 1e-9 }
            if let i = fits.min(by: { boards[$0].stock - boards[$0].used < boards[$1].stock - boards[$1].used }) {
                boards[i].pieces.append(p)
                boards[i].used += kerf + p
            } else {
                boards.append(StockBoard(stock: longest, pieces: [p], used: p))
            }
        }
        for i in boards.indices {
            if let s = stocks.first(where: { $0 >= boards[i].used - 1e-9 }) {
                boards[i] = StockBoard(stock: s, pieces: boards[i].pieces, used: boards[i].used)
            }
        }
        return (boards.sorted { $0.stock > $1.stock }, tooLong)
    }
}
