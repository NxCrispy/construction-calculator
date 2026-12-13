import Foundation

// Openings in a framed wall: windows, doors, patio doors, pass-throughs and plain rough openings.
//
// Elevations (z) are from the subfloor, the underside of the bottom plate. x runs from the left end of the wall.
// Inches; nothing is rounded here. Every piece is a WallMember: the drawing, the cut list, the plate marks and the
// material order all read the same list.
//
// Framing rules that never change:
// • Jacks run from the bottom plate to the underside of the structural header, both sides.
// • A head flat sits between the jacks (its length is the rough opening width), never on top of them.
// • Studs, cripples and infill follow one wall-wide layout grid: an opening interrupts studs, not the layout.
// • A sloped sill always drains to the exterior: the interior edge is high. No setting reverses that.

enum OpeningKind: String, Codable, CaseIterable, Identifiable {
    case window, door, patio, passThrough, custom
    var id: String { rawValue }
    /// Tag prefix: W01, D01, P01, O01.
    var prefix: String {
        switch self {
        case .window: return "W"
        case .door, .patio: return "D"
        case .passThrough: return "P"
        case .custom: return "O"
        }
    }
    var isDoor: Bool { self == .door || self == .patio }
    var hasSill: Bool { !isDoor }
}

enum OpeningHeightMode: String, Codable, CaseIterable { case maximum, head, sill, center, fromTop }
enum ElevationReference: String, Codable, CaseIterable { case subfloor, finishedFloor, plateTop }
enum HeaderPlacement: String, Codable, CaseIterable { case againstPlates, followsOpening, custom }
enum HorizontalReference: String, Codable, CaseIterable { case leftEdge, center, rightEdge }
/// Default: the tops of the lower cripples are bevelled. Or square cripples with a tapered shim under the sill.
enum SillMethod: String, Codable, CaseIterable { case beveledCripples, taperedShim }
/// How the sill's thickness is counted when it's tilted: a constant vertical thickness (the usual shop
/// convention), or the exact geometry of a rigid board turned through the slope angle (t ÷ cos θ).
enum SillGeometry: String, Codable, CaseIterable { case verticalThickness, rigidBoard }

struct WallOpening: Codable, Equatable, Identifiable {
    var id = UUID()
    var tag = "W01"
    var kind = OpeningKind.window

    // Size. Unit + clearance, or an exact rough opening (no clearance added, ever).
    var exactRO = false
    var unitWidth: Double = 0
    var unitHeight: Double = 0
    /// Total extra, both sides together (not per side).
    var clearanceWidth: Double = 1.25
    var clearanceHeight: Double = 1.25
    var roWidthEntered: Double = 0
    var roHeightEntered: Double = 0

    // Where it is along the wall, to the rough opening (not the framing).
    var position: Double = 0
    /// Not placed yet (an imported schedule row): sized, but not framed into the wall.
    var positionUnknown = false
    var positionReference = HorizontalReference.leftEdge
    var fromRight = false

    // Height.
    var heightMode = OpeningHeightMode.maximum
    var elevation: Double = 0
    var elevationReference = ElevationReference.subfloor
    var floorBuildUp: Double = 0
    /// The sill elevation was given at the low (exterior) edge of a sloped sill.
    var sillLowEdge = false

    // Header.
    var headerPlacement = HeaderPlacement.againstPlates
    var headerElevation: Double = 0
    var headerDepth: Double = 7.25
    var headerPlies = 2
    var headerPlyThickness: Double = 1.5
    var headerName = "2×8"
    var headFlat = true
    var headFlatThickness: Double = 1.5
    var topFlat = false
    var topFlatThickness: Double = 1.5
    var jacksLeft = 1, jacksRight = 1
    var kingsLeft = 1, kingsRight = 1

    // Sill (windows, pass-throughs, plain openings).
    var sills = 1
    var sillThickness: Double = 1.5
    /// Total drop across the sill, interior to exterior. 0 = flat. Never negative.
    var sillDrop: Double = 0
    var sillMethod = SillMethod.beveledCripples
    var sillGeometry = SillGeometry.verticalThickness
    /// Horizontal run across the finished sill surface; nil = the wall depth.
    var sillRun: Double?

    // Doors.
    var removePlate = true
    var floorAllowance: Double = 0

    var roWidth: Double { exactRO ? roWidthEntered : unitWidth + clearanceWidth }
    var roHeight: Double { exactRO ? roHeightEntered : unitHeight + clearanceHeight }
    var sloped: Bool { kind.hasSill && sillDrop > 0 }

    init(tag: String = "W01", kind: OpeningKind = .window) {
        self.tag = tag
        self.kind = kind
        if kind.isDoor { headerPlacement = .followsOpening; heightMode = .sill }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WallOpening()
        func v<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? fallback }
        id = v(.id, d.id); tag = v(.tag, d.tag); kind = v(.kind, d.kind)
        exactRO = v(.exactRO, d.exactRO); unitWidth = v(.unitWidth, 0); unitHeight = v(.unitHeight, 0)
        clearanceWidth = v(.clearanceWidth, d.clearanceWidth); clearanceHeight = v(.clearanceHeight, d.clearanceHeight)
        roWidthEntered = v(.roWidthEntered, 0); roHeightEntered = v(.roHeightEntered, 0)
        position = v(.position, 0); positionReference = v(.positionReference, d.positionReference); fromRight = v(.fromRight, false)
        heightMode = v(.heightMode, d.heightMode); elevation = v(.elevation, 0)
        elevationReference = v(.elevationReference, d.elevationReference); floorBuildUp = v(.floorBuildUp, 0)
        sillLowEdge = v(.sillLowEdge, false)
        headerPlacement = v(.headerPlacement, d.headerPlacement); headerElevation = v(.headerElevation, 0)
        headerDepth = v(.headerDepth, d.headerDepth); headerPlies = v(.headerPlies, d.headerPlies)
        headerPlyThickness = v(.headerPlyThickness, d.headerPlyThickness); headerName = v(.headerName, d.headerName)
        headFlat = v(.headFlat, d.headFlat); headFlatThickness = v(.headFlatThickness, d.headFlatThickness)
        topFlat = v(.topFlat, false); topFlatThickness = v(.topFlatThickness, d.topFlatThickness)
        jacksLeft = v(.jacksLeft, 1); jacksRight = v(.jacksRight, 1); kingsLeft = v(.kingsLeft, 1); kingsRight = v(.kingsRight, 1)
        sills = v(.sills, 1); sillThickness = v(.sillThickness, d.sillThickness); sillDrop = max(0, v(.sillDrop, 0))
        sillMethod = v(.sillMethod, d.sillMethod); sillGeometry = v(.sillGeometry, d.sillGeometry)
        sillRun = try? c.decodeIfPresent(Double.self, forKey: .sillRun)
        removePlate = v(.removePlate, true); floorAllowance = v(.floorAllowance, 0)
    }

    /// The next free tag for a kind: W01, W02…
    static func nextTag(_ kind: OpeningKind, in list: [WallOpening]) -> String {
        let used = Set(list.map(\.tag))
        var n = 1
        while used.contains(kind.prefix + String(format: "%02d", n)) { n += 1 }
        return kind.prefix + String(format: "%02d", n)
    }
}

enum MemberRole: String, CaseIterable, Codable {
    case endStud, stud, king, jack, header, topFlat, headFlat, infill, upperCripple, sill, lowerCripple, support, shim, bottomPlate, topPlate
    var isVertical: Bool { [.endStud, .stud, .king, .jack, .infill, .upperCripple, .lowerCripple, .support].contains(self) }
    /// Letter on the plate marks.
    var markSymbol: String {
        switch self {
        case .endStud, .stud: return "X"
        case .king: return "K"
        case .jack: return "J"
        case .lowerCripple, .upperCripple, .infill: return "C"
        case .support: return "S"
        default: return ""
        }
    }
}

enum BevelNote: Equatable {
    case none
    /// Rake wall tops: long point on the left or right edge.
    case rakeLongLeft, rakeLongRight
    /// Sloped sill: long point on the interior face, short on the exterior.
    case interiorLong
    /// Tilted to the slope of a sill (the sill board itself).
    case sloped
}

struct WallMember: Equatable, Identifiable {
    var id: String
    var role: MemberRole
    /// The opening it belongs to (W01…), nil for wall members.
    var opening: String?
    /// Left edge along the wall, and its size along the wall (stud thickness, or the length of a flat piece).
    var x: Double
    var width: Double
    var bottom: Double
    /// Top at its left and right edges (the same for anything level).
    var topLeft: Double
    var topRight: Double
    /// Cut length (long point) and short point.
    var length: Double
    var short: Double
    /// Degrees from square (0 = square cut).
    var bevel: Double = 0
    var bevelNote = BevelNote.none
    /// Its size as a label, "1 1/2 × 5 1/2" style numbers: thickness then depth.
    var thickness: Double
    var depth: Double
    /// Pieces stacked as one (header plies).
    var pieces = 1
    /// Material category for ordering.
    var stock: String
    var top: Double { max(topLeft, topRight) }
    var centre: Double { x + width / 2 }
}

enum OpeningIssue: Hashable {
    case sizeMissing
    /// Sized but not placed along the wall yet.
    case positionMissing
    case outsideWall
    case againstEndStud
    case overlaps(String)
    /// The opening's head (plus its head flat) is above the underside of a fixed header.
    case tooTallForHeader
    /// The header (plus a top flat) doesn't fit under the top plates.
    case headerAboveTop
    /// The sill (or the door's bottom) is below the top of the bottom plate.
    case sillBelowPlate
    /// A layout mark lands beside a king: nothing on the grid there to carry the sheathing.
    case collision(Double)
    /// A gap under the top plates too small for a cripple: shim or fill.
    case gapAboveHeader(Double)
    /// A gap between the head flat and a raised header too small for infill.
    case smallInfill(Double)
    case slopedOnInteriorWall
    /// Quick opening without the layout reference: cripple positions and counts can't be known.
    case gridUnknown
}

struct OpeningLayout: Equatable {
    var opening: WallOpening
    var roLeft: Double, roRight: Double
    /// Rough opening bottom at its high (interior) point, and its head.
    var roBottom: Double
    var roHead: Double
    var headerBottom: Double, headerTop: Double
    var headerLength: Double
    /// Outer faces of the kings: everything the opening takes up along the wall.
    var zoneLeft: Double, zoneRight: Double
    /// Sloped sill: drop, its angle from square and the run it's measured over.
    var bevel: Double
    var sillRun: Double
    /// Lengths of the lower cripples (long and short point) even when their count isn't known.
    var lowerCripple: (long: Double, short: Double)?
    var infillHeight: Double
    var issues: [OpeningIssue]
    var tag: String { opening.tag }
    var roWidth: Double { roRight - roLeft }
    var roHeight: Double { roHead - roBottom }
    /// Clear height at the exterior (low) edge of a sloped sill.
    var exteriorHeight: Double { roHeight + (opening.sloped ? opening.sillDrop : 0) }

    static func == (a: OpeningLayout, b: OpeningLayout) -> Bool {
        a.opening == b.opening && a.roLeft == b.roLeft && a.roBottom == b.roBottom && a.roHead == b.roHead
            && a.headerBottom == b.headerBottom && a.issues == b.issues
    }
}

/// Grouped cut list line: same role, size, length and cut.
struct MemberGroup: Identifiable, Equatable {
    var id: String { key }
    var key: String
    var role: MemberRole
    var opening: String?
    var length: Double
    var short: Double
    var bevel: Double
    var bevelNote: BevelNote
    var thickness: Double
    var depth: Double
    var pieces: Int
    var ids: [String]
    var count: Int { ids.count * pieces }
}

struct PlateMark: Equatable {
    var symbol: String
    var near: Double
    var member: WallMember
}

struct WallMaterialLine: Equatable, Identifiable {
    var id: String { stock }
    var stock: String
    var pieces: Int
    var boards: [StockBoard]
    var tooLong: Int
    var linear: Double
}

extension FramingSettings {
    /// Wall-depth lumber: what studs, flats and sills are cut from.
    var studStock: String { WallFraming.sizeName(studWidth, studDepth) }
}

extension WallFraming {
    static func sizeName(_ t: Double, _ d: Double) -> String {
        let known: [(Double, Double, String)] = [(1.5, 2.5, "2×3"), (1.5, 3.5, "2×4"), (1.5, 5.5, "2×6"), (1.5, 7.25, "2×8"),
                                                 (1.5, 9.25, "2×10"), (1.5, 11.25, "2×12")]
        if let k = known.first(where: { abs($0.0 - t) < 1e-6 && abs($0.1 - d) < 1e-6 }) { return k.2 }
        func f(_ v: Double) -> String { String(format: v == v.rounded() ? "%.0f" : "%.3g", v) }
        return f(t) + "×" + f(d)
    }

    // MARK: Heights in the wall

    static func bottomPlateTop(_ s: FramingSettings) -> Double { Double(max(0, s.bottomPlates)) * s.bottomPlateThickness }

    /// Underside of the top plates at x (where studs stop), from the subfloor.
    static func studTop(_ wall: FramedWall, _ x: Double) -> Double {
        let s = wall.settings
        let T = Double(max(0, s.topPlates)) * s.topPlateThickness
        if s.heightReference == .overall { return undersideHeight(wall, at: x, offset: T) }
        return bottomPlateTop(s) + undersideHeight(wall, at: x, offset: 0)
    }

    /// Top of the top plates at x.
    static func wallTop(_ wall: FramedWall, _ x: Double) -> Double {
        let s = wall.settings
        if s.heightReference == .overall { return undersideHeight(wall, at: x, offset: 0) }
        return bottomPlateTop(s) + undersideHeight(wall, at: x, offset: 0) + Double(max(0, s.topPlates)) * s.topPlateThickness
    }

    /// Lowest point of a line across [a, b] (the underside is straight between profile points and plate joints).
    static func lowest(_ wall: FramedWall, _ a: Double, _ b: Double, _ f: (FramedWall, Double) -> Double) -> Double {
        var xs = [a, b]
        xs += wall.points.map(\.x).filter { $0 > a && $0 < b }
        xs += wall.joints.filter { $0 > a && $0 < b }
        return xs.map { f(wall, $0) }.min() ?? f(wall, a)
    }

    static func elevation(_ e: Double, _ ref: ElevationReference, _ o: WallOpening, _ s: FramingSettings) -> Double {
        switch ref {
        case .subfloor: return e
        case .finishedFloor: return e + o.floorBuildUp
        case .plateTop: return e + bottomPlateTop(s)
        }
    }

    /// Layout grid centres across the wall, from the left end (one grid for the whole wall).
    static func gridCentres(length L: Double, _ s: FramingSettings) -> [Double] {
        var out: [Double] = []
        var k = 1
        while k < 100_000 {
            let c = s.firstOffset + Double(k) * s.spacing
            if c - s.studWidth / 2 > L { break }
            out.append(s.layoutFromRight ? L - c : c)
            k += 1
        }
        return out.sorted()
    }

    // MARK: One opening

    static func layout(_ o: WallOpening, in wall: FramedWall) -> OpeningLayout {
        let s = wall.settings
        let L = wall.length
        let W = s.studWidth
        let B = bottomPlateTop(s)
        var issues: [OpeningIssue] = []
        let w = o.roWidth, h = o.roHeight
        // Horizontal: the referenced point, then the rough opening's left edge.
        let point = o.fromRight ? L - o.position : o.position
        let roLeft: Double = {
            switch o.positionReference {
            case .leftEdge: return o.fromRight ? point - w : point
            case .center: return point - w / 2
            case .rightEdge: return o.fromRight ? point : point - w
            }
        }()
        let roRight = roLeft + w
        let jl = Double(max(0, o.jacksLeft)) * W, jr = Double(max(0, o.jacksRight)) * W
        let kl = Double(max(0, o.kingsLeft)) * W, kr = Double(max(0, o.kingsRight)) * W
        let headerLeft = roLeft - jl, headerRight = roRight + jr
        let zoneLeft = headerLeft - kl, zoneRight = headerRight + kr
        guard w > 0, h > 0 else {
            return OpeningLayout(opening: o, roLeft: roLeft, roRight: roRight, roBottom: 0, roHead: 0, headerBottom: 0, headerTop: 0,
                                 headerLength: 0, zoneLeft: zoneLeft, zoneRight: zoneRight, bevel: 0, sillRun: s.studDepth,
                                 lowerCripple: nil, infillHeight: 0, issues: [.sizeMissing])
        }
        let flat = o.headFlat ? o.headFlatThickness : 0
        let topF = o.topFlat ? o.topFlatThickness : 0
        let under = lowest(wall, headerLeft, headerRight, studTop)
        let D = o.headerDepth
        let drop = o.sloped ? o.sillDrop : 0
        let run = o.sillRun ?? s.studDepth
        let theta = drop > 0 && run > 0 ? atan(drop / run) : 0

        // Head of the rough opening.
        var head: Double
        var placement = o.headerPlacement
        if o.kind.isDoor {
            let floor = (o.removePlate ? 0 : B) + o.floorAllowance
            head = floor + h
        } else {
            switch o.heightMode {
            case .maximum:
                placement = .againstPlates
                head = under - topF - D - flat
            case .head:
                head = elevation(o.elevation, o.elevationReference, o, s)
            case .sill:
                let given = elevation(o.elevation, o.elevationReference, o, s)
                head = given + (o.sillLowEdge ? drop : 0) + h
            case .center:
                head = elevation(o.elevation, o.elevationReference, o, s) + h / 2
            case .fromTop:
                head = lowest(wall, roLeft, roRight, wallTop) - o.elevation
            }
        }
        let bottom = head - h

        // Header.
        var headerBottom: Double
        switch placement {
        case .againstPlates:
            // A level header can't sit against a sloped top: on a slope it goes right above the opening,
            // with cripples up to the plates.
            let over = [headerLeft, headerRight].map { studTop(wall, $0) }
            let sloped = (over.max() ?? 0) - (over.min() ?? 0) > 0.125
            headerBottom = sloped && o.heightMode != .maximum ? head + flat : under - topF - D
        case .followsOpening: headerBottom = head + flat
        case .custom: headerBottom = elevation(o.headerElevation, o.elevationReference, o, s)
        }
        let headerTop = headerBottom + D
        if o.positionUnknown { issues.append(.positionMissing) }
        if headerTop + topF > under + 1e-6 { issues.append(.headerAboveTop) }
        if head + flat > headerBottom + 1e-6 { issues.append(.tooTallForHeader) }
        let infill = headerBottom - (head + flat)
        if infill > 1e-6 && infill < 1.5 - 1e-9 { issues.append(.smallInfill(infill)) }

        // Sill and the lower cripples under it.
        var lower: (Double, Double)?
        if o.kind.hasSill {
            let stack = Double(max(0, o.sills)) * o.sillThickness
            let vertical = o.sillGeometry == .rigidBoard && theta > 0 ? stack / cos(theta) : stack
            let supportHigh = bottom - vertical
            let footprint = s.studDepth
            switch o.sillMethod {
            case .beveledCripples:
                let long = supportHigh - B
                lower = (long, long - footprint * tan(theta))
            case .taperedShim:
                let square = supportHigh - footprint * tan(theta) - B
                lower = (square, square)
            }
            if supportHigh < B - 1e-6 || (lower?.1 ?? 0) < -1e-6 { issues.append(.sillBelowPlate) }
            if o.sloped && !s.exteriorWall { issues.append(.slopedOnInteriorWall) }
        } else if bottom < -1e-6 {
            issues.append(.sillBelowPlate)
        }
        if o.positionUnknown {
            // Not placed: nothing to say about the wall ends yet.
        } else if zoneLeft < -1e-6 || zoneRight > L + 1e-6 { issues.append(.outsideWall) }
        else {
            let ends = Double(s.doubleEndStuds ? 2 : 1) * W
            if zoneLeft < ends - 1e-6 || zoneRight > L - ends + 1e-6 { issues.append(.againstEndStud) }
        }
        return OpeningLayout(opening: o, roLeft: roLeft, roRight: roRight, roBottom: bottom, roHead: head,
                             headerBottom: headerBottom, headerTop: headerTop, headerLength: headerRight - headerLeft,
                             zoneLeft: zoneLeft, zoneRight: zoneRight, bevel: theta * 180 / .pi, sillRun: run,
                             lowerCripple: lower, infillHeight: max(0, infill), issues: issues)
    }

    // MARK: The wall with its openings

    /// Frames the wall, then the openings: studs in the way come out, kings, jacks, headers, flats, sills and
    /// cripples go in, cripples on the wall's own layout grid.
    static func frame(_ points: [WallPoint], settings s: FramingSettings, openings: [WallOpening]) -> FramedWall {
        var wall = frame(points, settings: s)
        guard wall.isValid else { return wall }
        let L = wall.length, W = s.studWidth, B = bottomPlateTop(s)
        let tol = 1e-6
        var layouts = openings.map { layout($0, in: wall) }
        let placed: (OpeningLayout) -> Bool = { !$0.issues.contains(.sizeMissing) && !$0.issues.contains(.positionMissing) }
        // Openings whose framing overlaps.
        for i in layouts.indices where placed(layouts[i]) {
            for j in layouts.indices where j != i && placed(layouts[j]) {
                if layouts[i].zoneLeft < layouts[j].zoneRight - tol && layouts[j].zoneLeft < layouts[i].zoneRight - tol {
                    layouts[i].issues.append(.overlaps(layouts[j].tag))
                }
            }
        }
        let grid = gridCentres(length: L, s)
        var members: [WallMember] = []
        func vertical(_ id: String, _ role: MemberRole, _ tag: String?, x: Double, bottom: Double, top: (Double, Double),
                      bevel: Double = 0, note: BevelNote = .none, short: Double? = nil) -> WallMember {
            let l = top.0 - bottom, r = top.1 - bottom
            let long = max(l, r)
            var note = note, angle = bevel
            if note == .none, abs(r - l) > 1e-9 {
                note = r > l ? .rakeLongRight : .rakeLongLeft
                angle = atan(abs(r - l) / W) * 180 / .pi
            }
            return WallMember(id: id, role: role, opening: tag, x: x, width: W, bottom: bottom, topLeft: top.0, topRight: top.1,
                              length: long, short: short ?? min(l, r), bevel: angle, bevelNote: note,
                              thickness: W, depth: s.studDepth, stock: s.studStock)
        }
        func flatPiece(_ id: String, _ role: MemberRole, _ tag: String?, x: Double, length: Double, bottom: Double, thickness: Double,
                       depth: Double, stock: String, pieces: Int = 1, note: BevelNote = .none) -> WallMember {
            WallMember(id: id, role: role, opening: tag, x: x, width: length, bottom: bottom, topLeft: bottom + thickness,
                       topRight: bottom + thickness, length: length, short: length, bevelNote: note, thickness: thickness,
                       depth: depth, pieces: pieces, stock: stock)
        }
        let stud: (Double) -> (Double, Double) = { x in (studTop(wall, x), studTop(wall, x + W)) }
        var supports: [Double] = []

        for k in layouts.indices {
            let lo = layouts[k]
            let o = lo.opening
            guard placed(lo) else { continue }
            let tag = o.tag
            // Kings: full height, outside the jacks.
            for i in 0..<max(0, o.kingsLeft) {
                let x = lo.zoneLeft + Double(i) * W
                members.append(vertical("\(tag)-KL\(i + 1)", .king, tag, x: x, bottom: B, top: stud(x)))
            }
            for i in 0..<max(0, o.kingsRight) {
                let x = lo.zoneRight - Double(i + 1) * W
                members.append(vertical("\(tag)-KR\(i + 1)", .king, tag, x: x, bottom: B, top: stud(x)))
            }
            // Jacks: bottom plate to the underside of the header, both sides.
            for i in 0..<max(0, o.jacksLeft) {
                let x = lo.roLeft - Double(i + 1) * W
                members.append(vertical("\(tag)-JL\(i + 1)", .jack, tag, x: x, bottom: B, top: (lo.headerBottom, lo.headerBottom)))
            }
            for i in 0..<max(0, o.jacksRight) {
                let x = lo.roRight + Double(i) * W
                members.append(vertical("\(tag)-JR\(i + 1)", .jack, tag, x: x, bottom: B, top: (lo.headerBottom, lo.headerBottom)))
            }
            // Header over both jack packs; flats.
            let hl = lo.roLeft - Double(max(0, o.jacksLeft)) * W
            members.append(flatPiece("\(tag)-H", .header, tag, x: hl, length: lo.headerLength, bottom: lo.headerBottom,
                                     thickness: o.headerDepth, depth: Double(max(1, o.headerPlies)) * o.headerPlyThickness,
                                     stock: o.headerName.isEmpty ? sizeName(o.headerPlyThickness, o.headerDepth) : o.headerName,
                                     pieces: max(1, o.headerPlies)))
            if o.topFlat {
                members.append(flatPiece("\(tag)-TF", .topFlat, tag, x: hl, length: lo.headerLength, bottom: lo.headerTop,
                                         thickness: o.topFlatThickness, depth: s.studDepth, stock: s.studStock))
            }
            if o.headFlat {
                // Between the jacks only: the rough opening width.
                members.append(flatPiece("\(tag)-HF", .headFlat, tag, x: lo.roLeft, length: lo.roWidth, bottom: lo.roHead,
                                         thickness: o.headFlatThickness, depth: s.studDepth, stock: s.studStock))
            }
            if o.kind.hasSill {
                for i in 0..<max(0, o.sills) {
                    let b = lo.roBottom - Double(i + 1) * o.sillThickness
                    members.append(flatPiece("\(tag)-SL\(i + 1)", .sill, tag, x: lo.roLeft, length: lo.roWidth, bottom: b,
                                             thickness: o.sillThickness, depth: s.studDepth, stock: s.studStock,
                                             note: o.sloped ? .sloped : .none))
                }
            }
            // On the grid: lower cripples and infill between the jacks, upper cripples over the header.
            let inRO = grid.filter { $0 - W / 2 >= lo.roLeft - tol && $0 + W / 2 <= lo.roRight + tol }
            let overHeader = grid.filter { $0 - W / 2 >= hl - tol && $0 + W / 2 <= hl + lo.headerLength + tol }
            if o.kind.hasSill, let lc = lo.lowerCripple, lc.long > tol {
                let bevelled = o.sloped && o.sillMethod == .beveledCripples
                for (i, c) in inRO.enumerated() {
                    var m = vertical("\(tag)-C\(i + 1)", .lowerCripple, tag, x: c - W / 2, bottom: B, top: (B + lc.long, B + lc.long),
                                     bevel: bevelled ? lo.bevel : 0, note: bevelled ? .interiorLong : .none, short: lc.short)
                    m.length = lc.long
                    members.append(m)
                }
                if o.sloped && o.sillMethod == .taperedShim {
                    members.append(flatPiece("\(tag)-SH", .shim, tag, x: lo.roLeft, length: lo.roWidth, bottom: B + lc.long,
                                             thickness: o.sillDrop * s.studDepth / max(lo.sillRun, 1e-9), depth: s.studDepth,
                                             stock: "shim", note: .sloped))
                }
            }
            if lo.infillHeight >= 1.5 - 1e-9 {
                for (i, c) in inRO.enumerated() {
                    let b = lo.roHead + (o.headFlat ? o.headFlatThickness : 0)
                    members.append(vertical("\(tag)-I\(i + 1)", .infill, tag, x: c - W / 2, bottom: b, top: (lo.headerBottom, lo.headerBottom)))
                }
            }
            let above = lo.headerTop + (o.topFlat ? o.topFlatThickness : 0)
            var smallest = Double.infinity
            for (i, c) in overHeader.enumerated() {
                let x = c - W / 2
                let t = stud(x)
                let long = max(t.0, t.1) - above
                if long >= 1.5 - 1e-9 {
                    members.append(vertical("\(tag)-U\(i + 1)", .upperCripple, tag, x: x, bottom: above, top: t))
                } else if long > tol {
                    smallest = min(smallest, long)
                }
            }
            if smallest.isFinite { layouts[k].issues.append(.gapAboveHeader(smallest)) }
            // Grid marks that land beside a king: flagged, never shifted. A support goes in only if asked.
            for c in grid {
                let a = c - W / 2, b = c + W / 2
                let overlapsZone = a < lo.zoneRight - tol && b > lo.zoneLeft + tol
                let covered = c >= lo.zoneLeft - tol && c <= lo.zoneRight + tol
                if overlapsZone && !covered {
                    layouts[k].issues.append(.collision(c))
                    if s.collisionSupports { supports.append(c < lo.zoneLeft ? lo.zoneLeft - W : lo.zoneRight) }
                }
            }
        }

        // Full-height studs: the ones no opening touches.
        let zones = layouts.filter(placed).map { ($0.zoneLeft, $0.zoneRight) }
        let kept = wall.studs.filter { st in
            st.kind == .end || !zones.contains { st.x < $0.1 - tol && st.x + W > $0.0 + tol }
        }
        var studMembers: [WallMember] = []
        for st in kept {
            var m = vertical("", st.kind == .end ? .endStud : .stud, nil, x: st.x, bottom: B, top: (B + st.leftLength, B + st.rightLength))
            if st.cut == .special { m.length = st.long; m.short = st.short }
            studMembers.append(m)
        }
        for (i, x) in supports.enumerated() {
            studMembers.append(vertical("SUP\(i + 1)", .support, nil, x: x, bottom: B, top: stud(x)))
        }
        wall.studs = kept.enumerated().map { n, st in var t = st; t.number = n + 1; return t }
        for (n, i) in studMembers.indices.filter({ studMembers[$0].role != .support }).enumerated() { studMembers[i].id = "S\(n + 1)" }

        // Plates.
        var plates: [WallMember] = []
        for (i, p) in wall.bottomPlates.enumerated() {
            plates.append(flatPiece("BP\(i + 1)", .bottomPlate, nil, x: 0, length: p.long, bottom: Double(i) * s.bottomPlateThickness,
                                    thickness: s.bottomPlateThickness, depth: s.studDepth, stock: s.studStock))
        }
        for (i, p) in wall.topPlates.enumerated() {
            var m = flatPiece("TP\(i + 1)", .topPlate, nil, x: 0, length: p.long, bottom: 0, thickness: s.topPlateThickness,
                              depth: s.studDepth, stock: s.studStock)
            m.short = p.short
            m.bevel = abs(p.angle)
            plates.append(m)
        }
        wall.members = studMembers + members + plates
        wall.openings = layouts
        return wall
    }

    // MARK: Quick opening

    /// One opening on its own, without a wall length. With the distance from the layout start to the rough
    /// opening's left edge, cripples land on the real grid; without it, their lengths are known but not their count.
    static func quickOpening(_ o: WallOpening, wallHeight H: Double, settings s: FramingSettings, layoutReference: Double?) -> FramedWall {
        var q = o
        let W = s.studWidth
        let packs = Double(o.jacksLeft + o.kingsLeft) * W
        let start = layoutReference ?? (s.spacing + packs + W)
        q.position = start
        q.positionUnknown = false
        q.positionReference = .leftEdge
        q.fromRight = false
        let L = start + q.roWidth + Double(o.jacksRight + o.kingsRight) * W + s.spacing + 2 * W
        var settings = s
        settings.layoutFromRight = false
        let wall = frame([WallPoint(x: 0, h: H), WallPoint(x: L, h: H)], settings: settings, openings: [q])
        var out = wall
        out.members = wall.members.filter { $0.opening == q.tag }
        out.studs = []
        if var lo = out.openings.first {
            lo.issues.removeAll {
                if case .collision = $0 { return true }
                return $0 == .againstEndStud || $0 == .outsideWall
            }
            if layoutReference == nil {
                out.members.removeAll { [.lowerCripple, .upperCripple, .infill].contains($0.role) }
                lo.issues.append(.gridUnknown)
            }
            out.openings = [lo]
        }
        return out
    }

    // MARK: Cut list and materials

    static func groups(_ members: [WallMember]) -> [MemberGroup] {
        var out: [MemberGroup] = []
        for m in members {
            func r(_ v: Double) -> Double { (v * 1_000_000).rounded() / 1_000_000 }
            let key = [m.role.rawValue, m.opening ?? "", m.stock, "\(r(m.length))", "\(r(m.short))", "\(r(m.bevel))", "\(m.pieces)",
                       "\(m.bevelNote)"].joined(separator: "|")
            if let i = out.firstIndex(where: { $0.key == key }) {
                out[i].ids.append(m.id)
            } else {
                out.append(MemberGroup(key: key, role: m.role, opening: m.opening, length: m.length, short: m.short, bevel: m.bevel,
                                       bevelNote: m.bevelNote, thickness: m.thickness, depth: m.depth, pieces: m.pieces, ids: [m.id]))
            }
        }
        let order = MemberRole.allCases
        return out.sorted { a, b in
            if (a.opening ?? "") != (b.opening ?? "") { return (a.opening ?? "") < (b.opening ?? "") }
            let ia = order.firstIndex(of: a.role)!, ib = order.firstIndex(of: b.role)!
            return ia != ib ? ia < ib : a.length > b.length
        }
    }

    /// Stock boards per lumber size. Plates longer than the longest board are made of full boards plus the rest
    /// (plates are joined over studs); nothing else is ever joined to save wood.
    static func materials(_ members: [WallMember], studStocks: [Double], longStocks: [Double], kerf: Double = 0.125) -> [WallMaterialLine] {
        var byStock: [String: [(Double, String)]] = [:]
        var plates: Set<String> = []
        for m in members where m.stock != "shim" {
            let isPlate = m.role == .bottomPlate || m.role == .topPlate
            if isPlate { plates.insert(m.stock + " plate") }
            let key = isPlate ? m.stock + " plate" : (m.role == .header ? m.stock + " header" : m.stock)
            for p in 0..<m.pieces { byStock[key, default: []].append((m.length, m.id + (m.pieces > 1 ? ".\(p + 1)" : ""))) }
        }
        var out: [WallMaterialLine] = []
        for (key, pieces) in byStock {
            let stocks = (key.hasSuffix(" plate") || key.hasSuffix(" header") ? longStocks : studStocks + longStocks)
                .filter { $0 > 0 }.sorted()
            var list = pieces
            if plates.contains(key), let longest = stocks.last {
                list = pieces.flatMap { p -> [(Double, String)] in
                    guard p.0 > longest + 1e-9 else { return [p] }
                    var left = p.0, parts: [(Double, String)] = []
                    while left > longest + 1e-9 { parts.append((longest, p.1)); left -= longest }
                    parts.append((left, p.1))
                    return parts
                }
            }
            let (boards, long) = RoofCutList.pack(list, stocks: Array(Set(stocks)).sorted(), kerf: kerf)
            out.append(WallMaterialLine(stock: key, pieces: list.count, boards: boards, tooLong: long.count,
                                        linear: list.reduce(0) { $0 + $1.0 }))
        }
        return out.sorted { $0.stock < $1.stock }
    }

    /// Plate marks: every vertical member, measured from the layout end to its near edge (centre and far edge
    /// are this plus half or all of the stud thickness).
    static func marks(_ wall: FramedWall) -> [PlateMark] {
        let L = wall.length, W = wall.settings.studWidth
        var list: [PlateMark] = []
        for m in wall.members where m.role.isVertical {
            let near: Double = wall.settings.layoutFromRight ? L - (m.x + W) : m.x
            list.append(PlateMark(symbol: m.role.markSymbol, near: near, member: m))
        }
        list.sort { a, b in a.near != b.near ? a.near < b.near : a.member.bottom < b.member.bottom }
        var out: [PlateMark] = []
        for e in list {
            // One mark per position: a cripple under and over the same opening share it.
            if let last = out.last, abs(last.near - e.near) < 1e-6, last.symbol == e.symbol { continue }
            out.append(e)
        }
        return out
    }

    /// Pieces that reach the top plate (marked on it too): studs, kings and cripples above openings.
    static let topPlateRoles: Set<MemberRole> = [.endStud, .stud, .king, .upperCripple]

    /// A mark on the top plate: `u` is measured level from the layout end; the result follows the plate's slope
    /// (a rake or gable wall's top plate is longer than its run, so its marks spread out).
    static func alongTop(_ wall: FramedWall, _ u: Double) -> Double {
        let pts = wall.points.sorted { $0.x < $1.x }
        guard pts.count >= 2 else { return u }
        let L = wall.length
        func s(_ x: Double) -> Double {
            var d = 0.0
            for i in 1..<pts.count {
                let a = pts[i - 1], b = pts[i]
                guard x > a.x, b.x > a.x else { continue }
                let x1 = min(x, b.x), dx = x1 - a.x, dh = (b.h - a.h) * dx / (b.x - a.x)
                d += (dx * dx + dh * dh).squareRoot()
                if x <= b.x { break }
            }
            return d
        }
        return wall.settings.layoutFromRight ? s(L) - s(L - u) : s(u)
    }

    /// Sheathing standing up in columns from the layout end; openings aren't taken out (a cut-out rarely saves a sheet).
    static func sheathing(_ wall: FramedWall, sheetWidth: Double = 48, sheetHeight: Double = 96) -> (sheets: Int, gross: Double, net: Double) {
        let L = wall.length
        guard L > 0, sheetWidth > 0, sheetHeight > 0 else { return (0, 0, 0) }
        var sheets = 0
        var x = 0.0
        while x < L - 1e-9 {
            let b = min(L, x + sheetWidth)
            let top = max(wallTop(wall, x), wallTop(wall, b), wall.points.filter { $0.x > x && $0.x < b }.map(\.h).max() ?? 0)
            sheets += Int((top / sheetHeight - 1e-9).rounded(.up))
            x = b
        }
        let ro = wall.openings.reduce(0) { $0 + $1.roWidth * $1.roHeight }
        return (sheets, wall.area, max(0, wall.area - ro))
    }
}
