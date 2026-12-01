import Foundation

// Trim Designer data model. Everything here is plain data (Codable), with no drawing or UI code.
// World space is in inches, x to the right and y up. Stored lengths are never rounded.

/// A point or direction in world space (inches, y up).
struct Vec2: Codable, Equatable {
    var x: Double
    var y: Double

    static let zero = Vec2(x: 0, y: 0)
    static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: Vec2, s: Double) -> Vec2 { Vec2(x: a.x * s, y: a.y * s) }
    static prefix func - (a: Vec2) -> Vec2 { Vec2(x: -a.x, y: -a.y) }

    var length: Double { hypot(x, y) }
    var normalized: Vec2 { let l = length; return l > 0 ? Vec2(x: x / l, y: y / l) : self }
    /// 90° counter-clockwise.
    var leftNormal: Vec2 { Vec2(x: -y, y: x) }
    func dot(_ o: Vec2) -> Double { x * o.x + y * o.y }
    func cross(_ o: Vec2) -> Double { x * o.y - y * o.x }
    func rotated(degrees: Double) -> Vec2 {
        let r = degrees * .pi / 180
        return Vec2(x: x * cos(r) - y * sin(r), y: x * sin(r) + y * cos(r))
    }
    static func unit(degrees: Double) -> Vec2 {
        let r = degrees * .pi / 180
        return Vec2(x: cos(r), y: sin(r))
    }
    /// Direction of this vector in degrees.
    var degrees: Double { atan2(y, x) * 180 / .pi }
}

/// Which way a bend turns when you walk the profile from its start to its end.
enum TrimTurn: String, Codable, CaseIterable {
    case left   // counter-clockwise
    case right  // clockwise
    var flipped: TrimTurn { self == .left ? .right : .left }
    var sign: Double { self == .left ? 1 : -1 }
}

/// The two physical faces of the sheet. Face A is on the left when you walk from the start of the
/// profile to its end; face B is on the right. A face follows the sheet around every bend and hem.
enum TrimFace: String, Codable, CaseIterable {
    case a, b
    var other: TrimFace { self == .a ? .b : .a }
}

struct TrimBend: Codable, Equatable {
    /// Finished included angle between the two sections, in degrees. 180 means no bend (a split point).
    var included: Double
    /// Stored separately from the size of the bend.
    var turn: TrimTurn
    /// Bend from flat, as a brake operator sees it: 180° − included.
    var fromFlat: Double { 180 - included }
}

struct TrimSegment: Codable, Equatable, Identifiable {
    var id = UUID()
    /// Length as entered, in inches, measured the way the profile's `reference` says.
    var length: Double
    /// The bend where this section starts. Nil for the first section.
    var bend: TrimBend?
    /// Manual dimension placement: distance from the profile in points, + on the left of travel. Nil = automatic.
    var dimensionOffset: Double?
    /// Hidden with the eraser: not printed (still part of the flat length).
    var hideLength = false
    var hideAngle = false
    /// Vent holes punched along this section (soffit, ridge, starter trims): printed so the shop knows where.
    var vented = false
    /// Width of the vented band. Nil: the whole section.
    var ventWidth: Double?
    /// Where the band starts, measured from the section's first end. Nil: centred.
    var ventOffset: Double?
    /// How the vent is punched (drawn that way, and named on the order).
    var ventStyle: TrimVentStyle = .hatch
    /// Hole spec for the shop, e.g. 1/4" holes @ 1/2" o.c. (printed with the vent).
    var ventNote = ""
}

/// Vent perforation, as drawn and as named on the order.
enum TrimVentStyle: String, Codable, CaseIterable, Identifiable {
    case hatch, holes, slots, louvers
    var id: String { rawValue }
}

extension TrimSegment {
    /// The vented band as fractions of the section (0...1), or nil when not vented.
    var ventSpan: (Double, Double)? {
        guard vented, length > 0 else { return vented ? (0, 1) : nil }
        guard let w = ventWidth, w > 0, w < length - 1e-9 else { return (0, 1) }
        if let o = ventOffset {
            let start = min(max(o, 0), length - w)
            return (start / length, (start + w) / length)
        }
        let half = w / length / 2
        return (0.5 - half, 0.5 + half)
    }

    /// Band start and width in inches (whole section when not narrowed).
    var ventBand: (start: Double, width: Double)? {
        guard let s = ventSpan else { return nil }
        return (s.0 * length, (s.1 - s.0) * length)
    }

    /// Sets the band from two distances along the section; the whole section clears the narrowing.
    mutating func setVentBand(start: Double, end: Double) {
        let a = max(0, min(start, end)), b = min(length, max(start, end))
        if a < 1e-6 && b > length - 1e-6 { ventWidth = nil; ventOffset = nil; return }
        ventWidth = b - a
        ventOffset = a
    }
}

extension TrimSegment {
    /// Reads trims saved before the eraser existed.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        length = try c.decode(Double.self, forKey: .length)
        bend = try c.decodeIfPresent(TrimBend.self, forKey: .bend)
        dimensionOffset = try c.decodeIfPresent(Double.self, forKey: .dimensionOffset)
        hideLength = try c.decodeIfPresent(Bool.self, forKey: .hideLength) ?? false
        hideAngle = try c.decodeIfPresent(Bool.self, forKey: .hideAngle) ?? false
        vented = try c.decodeIfPresent(Bool.self, forKey: .vented) ?? false
        ventWidth = try c.decodeIfPresent(Double.self, forKey: .ventWidth)
        ventOffset = try c.decodeIfPresent(Double.self, forKey: .ventOffset)
        ventStyle = try c.decodeIfPresent(TrimVentStyle.self, forKey: .ventStyle) ?? .hatch
        ventNote = try c.decodeIfPresent(String.self, forKey: .ventNote) ?? ""
    }
}

enum HemType: String, Codable, CaseIterable, Identifiable {
    case closed, open, teardrop, angledReturn, partialFold, doubleFold, custom, dripKick
    var id: String { rawValue }
    /// Open and teardrop hems have an opening between the layers.
    var usesGap: Bool { self == .open || self == .teardrop }
    /// These fold to an included angle instead of lying flat.
    var usesAngle: Bool { self == .angledReturn || self == .partialFold || self == .custom || self == .dripKick }
    var defaultIncluded: Double {
        switch self {
        case .angledReturn: return 45
        case .dripKick: return 135
        case .partialFold, .custom: return 90
        default: return 0
        }
    }
}

enum TrimEnd: String, Codable, CaseIterable { case start, end }

/// A folded edge. Its `length` is the overall length of the folded section: the one dimension shown for it.
struct TrimHem: Codable, Equatable {
    var type: HemType
    var length: Double
    /// Opening between the layers (open hem, teardrop). Zero for a closed hem.
    var gap: Double = 0
    /// Included angle between the flange and the folded part (angled return, partial fold, drip kick, custom).
    var included: Double = 90
    /// The face of the sheet the fold turns toward.
    var toward: TrimFace
    var dimensionOffset: Double?
    var hideLength = false
}

extension TrimHem {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(HemType.self, forKey: .type)
        length = try c.decode(Double.self, forKey: .length)
        gap = try c.decodeIfPresent(Double.self, forKey: .gap) ?? 0
        included = try c.decodeIfPresent(Double.self, forKey: .included) ?? 90
        toward = try c.decode(TrimFace.self, forKey: .toward)
        dimensionOffset = try c.decodeIfPresent(Double.self, forKey: .dimensionOffset)
        hideLength = try c.decodeIfPresent(Bool.self, forKey: .hideLength) ?? false
    }
}

/// What a section length is measured to.
enum MeasurementReference: String, Codable, CaseIterable, Identifiable {
    case outside     // finished outside dimensions (to the outside corners) — the jobsite default
    case inside      // finished inside dimensions
    case centerline  // theoretical centreline, virtual sharp
    case tangent     // straight flat part only, between bend radii
    var id: String { rawValue }
}

struct TrimProfile: Codable, Equatable {
    var start: Vec2 = .zero
    /// Direction of the first section, in degrees (0 = right, 90 = up).
    var heading: Double = 0
    var segments: [TrimSegment] = []
    var startHem: TrimHem?
    var endHem: TrimHem?
    var finishedFace: TrimFace?
    var reference: MeasurementReference = .outside
    /// No longer drawn: the flat length (sum of the sections) is what the order needs.
    var showOverall = false
    var showAngles = true
    /// Manual position of the finished-face label, in points from its automatic spot.
    var finishLabelOffset: Vec2?

    func hem(_ end: TrimEnd) -> TrimHem? { end == .start ? startHem : endHem }
    mutating func setHem(_ end: TrimEnd, _ hem: TrimHem?) {
        if end == .start { startHem = hem } else { endHem = hem }
    }
}

// MARK: - Material and finish

enum TrimMaterial: String, Codable, CaseIterable, Identifiable {
    case aluminum, galvanized, paintedSteel, stainless, copper, custom
    var id: String { rawValue }
}

enum TrimColour: String, Codable, CaseIterable, Identifiable {
    case black, white, grey, brown, natural, custom
    var id: String { rawValue }
}

enum TrimGloss: String, Codable, CaseIterable, Identifiable {
    case unspecified, matte, satin, gloss
    var id: String { rawValue }
}

enum CoatingSides: String, Codable, CaseIterable, Identifiable {
    case unspecified, single, double
    var id: String { rawValue }
}

struct MaterialSpec: Codable, Equatable {
    var material: TrimMaterial = .aluminum
    var customMaterial = ""
    /// Actual thickness in inches. Nil until it's entered — never assumed from a gauge.
    var thickness: Double?
    /// Gauge as the supplier lists it (free text: gauges differ between materials).
    var gauge = ""
    var grade = ""
    var colour: TrimColour = .black
    var customColour = ""
    var colourCode = ""
    var gloss: TrimGloss = .unspecified
    var texture = ""
    /// Nil = not specified.
    var protectiveFilm: Bool?
    var coating: CoatingSides = .unspecified
    var notes = ""
}

/// Shop data for flat-pattern estimates. Everything is optional: unknown values stay unknown.
struct FabricationProfile: Codable, Equatable {
    var insideRadius: Double?
    var kFactor: Double?
    /// Calibrated allowance per closed hem, from the shop.
    var hemAllowance: Double?
    var maxStockWidth: Double?
    var minFlange: Double?
    var maxPieceLength: Double?
}

// MARK: - Quantities

enum OrderMethod: String, Codable, CaseIterable, Identifiable {
    case linear    // total linear footage, cut by the supplier
    case pieces    // pieces × lengths (one or more runs, mixed lengths)
    case coverage  // installed length needed, worked out into stock pieces
    var id: String { rawValue }
}

struct PieceGroup: Codable, Equatable, Identifiable {
    var id = UUID()
    var count: Int
    /// Inches.
    var length: Double
}

/// One continuous installation run: overlaps are only taken off between pieces of the same run.
struct TrimRun: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var groups: [PieceGroup] = []
    /// Coverage method: installed length this run needs, in inches.
    var required: Double?
}

struct TrimQuantity: Codable, Equatable {
    var method: OrderMethod = .pieces
    var linearTotal: Double?
    var runs: [TrimRun] = [TrimRun()]
    /// Overlap at each joint, in inches.
    var overlap: Double = 0
    var wastePercent: Double = 0
    /// Coverage method: stock piece length, in inches (10' sheets by default).
    var stockLength: Double? = 120

    /// Trim is bent in 10' pieces from 10' sheets: the order is a number of 10' pieces.
    static let pieceLength = 120.0

    /// How many 10' pieces this order comes to (other ways of ordering are rounded up to whole pieces).
    var tenFootPieces: Int {
        let total = TrimOrderMath.summarize(self).orderedWithWaste
        return Int((total / Self.pieceLength - 1e-9).rounded(.up))
    }

    mutating func setTenFootPieces(_ count: Int) {
        method = .pieces
        runs = [TrimRun(groups: [PieceGroup(count: max(0, count), length: Self.pieceLength)])]
        wastePercent = 0
        overlap = 0
    }
}

// MARK: - Orders

struct TrimItem: Codable, Equatable, Identifiable {
    var id = UUID()
    var description = ""
    var template: TrimTemplate?
    var profile = TrimProfile()
    var material = MaterialSpec()
    var fabrication = FabricationProfile()
    var quantity = TrimQuantity()
    var location = ""
    var notes = ""
    var revision = 0
    var includeInExport = true
    var ordered = false
    /// Fingerprint at the last export, to know when it changed (revision tracking).
    var exportedFingerprint: String?
}

struct OrderRevision: Codable, Equatable {
    var number: Int
    var date: Date
    var note: String
}

struct TrimOrder: Codable, Equatable, Identifiable {
    var id = UUID()
    var projectName = ""
    var jobsite = ""
    var company = ""
    var supplier = ""
    var orderNumber = ""
    /// The shop's own order number for the bending job (top-left box on the order form).
    var shopOrderNumber = ""
    var contact = ""
    var notes = ""
    var date = Date()
    var modified = Date()
    var items: [TrimItem] = []
    var revision = 0
    var revisions: [OrderRevision] = []
    var ordered = false
    var exportedFingerprint: String?
    // Order form fields.
    var phone = ""
    var preparedBy = ""
    var projectManager = ""
    var deliveryDate: Date?
}

extension TrimOrder {
    /// Reads orders saved by any earlier version: fields that didn't exist yet get their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? id
        projectName = try c.decodeIfPresent(String.self, forKey: .projectName) ?? ""
        jobsite = try c.decodeIfPresent(String.self, forKey: .jobsite) ?? ""
        company = try c.decodeIfPresent(String.self, forKey: .company) ?? ""
        supplier = try c.decodeIfPresent(String.self, forKey: .supplier) ?? ""
        orderNumber = try c.decodeIfPresent(String.self, forKey: .orderNumber) ?? ""
        shopOrderNumber = try c.decodeIfPresent(String.self, forKey: .shopOrderNumber) ?? ""
        contact = try c.decodeIfPresent(String.self, forKey: .contact) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? date
        modified = try c.decodeIfPresent(Date.self, forKey: .modified) ?? modified
        items = try c.decodeIfPresent([TrimItem].self, forKey: .items) ?? []
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
        revisions = try c.decodeIfPresent([OrderRevision].self, forKey: .revisions) ?? []
        ordered = try c.decodeIfPresent(Bool.self, forKey: .ordered) ?? false
        exportedFingerprint = try c.decodeIfPresent(String.self, forKey: .exportedFingerprint)
        phone = try c.decodeIfPresent(String.self, forKey: .phone) ?? ""
        preparedBy = try c.decodeIfPresent(String.self, forKey: .preparedBy) ?? ""
        projectManager = try c.decodeIfPresent(String.self, forKey: .projectManager) ?? ""
        deliveryDate = try c.decodeIfPresent(Date.self, forKey: .deliveryDate)
    }
}

struct SavedProfile: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var item: TrimItem
    var date = Date()
}

struct TrimSettings: Codable, Equatable {
    var gridSnap = false
    var angleSnap = true
    /// Degrees.
    var angleStep: Double = 15
    /// Fraction rounding for display (2…64). 0 = decimal inches.
    var precision = 16
    var decimalPlaces = 3
}

/// Everything the Trim Designer saves. `version` lets future releases migrate old files.
struct TrimLibrary: Codable, Equatable {
    static let currentVersion = 1
    var version = TrimLibrary.currentVersion
    var orders: [TrimOrder] = []
    var saved: [SavedProfile] = []
    var recent: [SavedProfile] = []
    /// Thickness presets in inches, by material (editable).
    var thicknessPresets: [String: [Double]] = [TrimMaterial.aluminum.rawValue: [0.019, 0.024, 0.027, 0.032, 0.040]]
    /// Stock piece lengths in inches (editable — no supplier length is assumed).
    var stockPresets: [Double] = [96, 120, 144]
    var settings = TrimSettings()
    /// Built-in profiles taken off the Standard profiles list (raw values). Optional so older files still open.
    var hiddenTemplates: [String]?
}

extension TrimLibrary {
    /// Built-in profiles still shown, in their usual order (the blank custom one is separate).
    var shownTemplates: [TrimTemplate] {
        let hidden = Set(hiddenTemplates ?? [])
        return TrimTemplate.allCases.filter { $0 != .custom && !hidden.contains($0.rawValue) }
    }
}

extension Encodable {
    /// A stable fingerprint of the content, for "changed since export" checks.
    var trimFingerprint: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(self) else { return "" }
        // FNV-1a, enough to notice a change.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in data { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16)
    }
}
