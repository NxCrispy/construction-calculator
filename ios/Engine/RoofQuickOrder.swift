import Foundation

// Quick roof material order: plywood/OSB sheets and shingle bundles from the roof's size, a known area, or a count
// of sheets or bundles. No framing needed. Areas in square inches inside; ft² / m² / squares are display only.
//
// Sloped area of planar faces at one pitch = projected (plan) area × √(1 + (P/12)²). That holds for a gable or a hip
// on the same footprint: the shape doesn't change the area, only the pitch does.

enum QuickAreaKind: String, Codable, CaseIterable { case sloped, projected }
enum QuickCountKind: String, Codable, CaseIterable { case sheets, bundles }

struct QuickOrderSettings: Equatable {
    /// Sheet size (4 × 8 ft by default) and its coverage, which can be less than its size (tongue and groove).
    var sheetWidth: Double = 48
    var sheetLength: Double = 96
    var sheetCoverage: Double?
    /// Installed coverage of one shingle bundle: 32 ft² generic. Bundles per square is 14 400 / this.
    var bundleCoverage: Double = 32 * 144
    var reserveSheets = 0
    var reserveBundles = 0

    var sheetArea: Double { sheetCoverage ?? sheetWidth * sheetLength }
    var bundlesPerSquare: Double { 14_400 / bundleCoverage }
}

struct QuickOrder: Equatable {
    /// Plan area covered (when known) and the sloped surface.
    var projected: Double?
    var sloped: Double
    var waste: Double
    /// Least sheets / bundles that cover the surface, and what to order with waste and reserve.
    var minimumSheets: Int
    var sheets: Int
    var minimumBundles: Int
    var bundles: Int

    static func up(_ x: Double) -> Int { Int((x - 1e-9).rounded(.up)) }

    static func make(sloped: Double, projected: Double? = nil, waste: Double, _ s: QuickOrderSettings) -> QuickOrder? {
        guard sloped > 0, waste >= 0, s.sheetArea > 0, s.bundleCoverage > 0 else { return nil }
        let withWaste = sloped * (1 + waste / 100)
        return QuickOrder(projected: projected, sloped: sloped, waste: waste,
                          minimumSheets: up(sloped / s.sheetArea), sheets: up(withWaste / s.sheetArea) + max(0, s.reserveSheets),
                          minimumBundles: up(sloped / s.bundleCoverage), bundles: up(withWaste / s.bundleCoverage) + max(0, s.reserveBundles))
    }

    static func multiplier(_ pitch: Double) -> Double { (1 + pitch * pitch / 144).squareRoot() }

    /// A rectangle footprint with level overhangs: eaves on both long sides, gables (or hip ends) on both short ones.
    /// A rectangle, plus an optional wing (L or T: same area either way). The wing's width runs along the main
    /// length; its projection is how far it sticks out past the main wall. Its two long sides are eaves.
    static func footprint(width: Double, length: Double, pitch: Double, eave: Double, gable: Double,
                          wingWidth: Double = 0, wingProjection: Double = 0, wingPitch: Double? = nil) -> (projected: Double, sloped: Double)? {
        guard width > 0, length > 0, pitch >= 0, eave >= 0, gable >= 0, wingWidth >= 0, wingProjection >= 0 else { return nil }
        let main = (width + 2 * eave) * (length + 2 * gable)
        guard wingWidth > 0, wingProjection > 0 else { return (main, main * multiplier(pitch)) }
        guard wingWidth <= length, (wingPitch ?? pitch) >= 0 else { return nil }
        let wing = (wingWidth + 2 * eave) * wingProjection
        return (main + wing, main * multiplier(pitch) + wing * multiplier(wingPitch ?? pitch))
    }

    /// A known area: sloped as is (never multiplied again), or a plan area times the pitch.
    static func area(_ a: Double, kind: QuickAreaKind, pitch: Double?) -> (projected: Double?, sloped: Double)? {
        guard a > 0 else { return nil }
        switch kind {
        case .sloped: return (nil, a)
        case .projected:
            guard let p = pitch, p >= 0 else { return nil }
            return (a, a * multiplier(p))
        }
    }

    /// Straight conversion: a count of sheets or bundles is that much area; no waste added unless asked.
    static func area(count n: Int, of kind: QuickCountKind, _ s: QuickOrderSettings) -> Double? {
        guard n > 0 else { return nil }
        return Double(n) * (kind == .sheets ? s.sheetArea : s.bundleCoverage)
    }
}

// MARK: - Roof size from a plan's written dimensions

/// One piece of text on a page, where it is and how it sits (vertical text is a vertical dimension).
struct PlanText: Equatable {
    var text: String
    var page: Int
    var x: Double, y: Double, w: Double, h: Double
    var vertical = false
}

enum PlanValueStatus: String, Equatable { case extracted, needsReview, missing, conflicting, corrected }

struct PlanValue: Equatable {
    var value: Double?
    var status: PlanValueStatus
    /// Where it came from: the literal text and its place on the page.
    var source: PlanText?
    /// Other values that disagree with this one.
    var others: [PlanText] = []
}

enum PlanPageKind: String, Equatable { case roofPlan, floorPlan, elevation, section, detail, other }

struct RoofPlanReading: Equatable {
    var length: PlanValue
    var width: PlanValue
    var pitch: PlanValue
    var overhang: PlanValue
    /// Other building lengths on the plan pages (biggest first): the parts of an L or T.
    var otherLengths: [PlanValue] = []
    /// Lines of text read, and how many had a length on them: tells "nothing readable" from "no sizes".
    var lineCount = 0
    var lengthLines = 0
    /// No page was titled roof plan or floor plan: sizes were taken from the other pages.
    var guessedPages = false
    /// Pages and what they are.
    var pages: [Int: PlanPageKind]
    var notToScale: Bool
    /// Everything needed for a material order is there and agrees.
    var readyForMaterials: Bool {
        [length, width, pitch].allSatisfy { $0.value != nil && $0.status != .conflicting && $0.status != .missing }
    }
}

enum RoofPlanReader {
    private static let roofTitle = "ROOF\\s+(FRAMING\\s+)?PLAN|PLAN\\s+(DE\\s+(LA\\s+)?)?TOITURE|PLAN\\s+DE\\s+CHARPENTE\\s+DE\\s+TOIT"
    private static let floorTitle = "FLOOR\\s+PLAN|MAIN\\s+FLOOR|GROUND\\s+FLOOR|PLAN\\s+(DU\\s+)?(REZ|SOUS|RDC|1ER|2E)|PLAN\\s+(D['’]?\\s?)?[ÉE]TAGE|REZ-DE-CHAUSS|FOUNDATION\\s+PLAN|PLAN\\s+(DE\\s+)?FONDATION"
    private static let elevationTitle = "ELEVATION|[ÉE]L[ÉE]VATION|FA[ÇC]ADE"
    /// The ground floor: the plan whose outside walls are the building's, before the foundation or an upper floor.
    static let mainFloorTitle = "MAIN\\s+FLOOR|GROUND\\s+FLOOR|FIRST\\s+FLOOR|REZ-DE-CHAUSS|\\bRDC\\b|1ER\\s+[ÉE]TAGE"

    static func pageKind(_ texts: [PlanText]) -> PlanPageKind {
        let all = texts.map { $0.text.uppercased().precomposedStringWithCompatibilityMapping }.joined(separator: " ")
        let roof = all.range(of: roofTitle, options: .regularExpression) != nil
        let floor = all.range(of: floorTitle, options: .regularExpression) != nil
        let elevation = all.range(of: elevationTitle, options: .regularExpression) != nil
        // A cover sheet lists every drawing's name: it's none of them.
        if [roof, floor, elevation].filter({ $0 }).count >= 2 { return .other }
        if roof { return .roofPlan }
        if floor { return .floorPlan }
        if elevation { return .elevation }
        if all.range(of: "\\bSECTION\\b|\\bCOUPE\\b", options: .regularExpression) != nil { return .section }
        if all.range(of: "\\bDETAIL\\b|\\bD[ÉE]TAIL\\b", options: .regularExpression) != nil { return .detail }
        return .other
    }

    /// Lengths written on a line, in inches (feet-inches, inches, metric with a unit).
    static func lengths(_ t: String) -> [Double] {
        BlueprintText.parse(t).compactMap { if case .length(let v) = $0 { return v } else { return nil } }
    }

    static func pitches(_ t: String) -> [Double] {
        BlueprintText.parse(t).compactMap { if case .pitch(let v) = $0 { return v } else { return nil } }
    }

    /// Reads the roof size the way a framer would: the overall dimensions on the roof plan (the floor plan if there's
    /// none), the pitch written on it, and an overhang note. Only written numbers; nothing is scaled off the page.
    static func read(_ texts: [PlanText]) -> RoofPlanReading {
        let byPage = Dictionary(grouping: texts, by: \.page)
        var kinds: [Int: PlanPageKind] = [:]
        for (p, t) in byPage { kinds[p] = pageKind(t) }
        let roofPages = kinds.filter { $0.value == .roofPlan }.map(\.key).sorted()
        let floorPages = kinds.filter { $0.value == .floorPlan }.map(\.key).sorted()
        // The ground floor first; the foundation and upper floors only when there's no ground floor plan.
        let mainFloor = floorPages.filter { p in
            (byPage[p] ?? []).contains { $0.text.uppercased().range(of: mainFloorTitle, options: .regularExpression) != nil }
        }
        let floors = mainFloor.isEmpty ? floorPages : mainFloor
        func hasLengths(_ pages: [Int]) -> Bool {
            texts.contains { pages.contains($0.page) && lengths($0.text).contains { $0 >= 48 } }
        }
        // A roof plan often shows only pitches: then the overall sizes come from the floor plan.
        var sizePages = hasLengths(roofPages) ? roofPages : floors
        // No title found (a screenshot, a sheet named otherwise): any page that isn't an elevation, section or detail,
        // then any page. Values found that way need a look.
        let guessed = sizePages.isEmpty
        if guessed {
            sizePages = kinds.filter { $0.value == .other || $0.value == .roofPlan || $0.value == .floorPlan }.map(\.key).sorted()
            if sizePages.isEmpty { sizePages = Array(byPage.keys).sorted() }
        }
        let nts = texts.contains { $0.text.uppercased().range(of: "NOT TO SCALE|N\\.T\\.S|\\bNTS\\b|NE PAS MESURER|PAS [ÀA] L['’]?[ÉE]CHELLE", options: .regularExpression) != nil }

        // Overall dimensions: the longest written length each way on the plan page(s). Labels with lumber sizes
        // (2×6), spacing (16" O.C.) or levels (NIVEAU + 100'-0", EL. 98'-8") aren't lengths of the building.
        func isBuildingDimension(_ t: PlanText) -> Bool {
            let u = t.text.uppercased()
            return u.range(of: "O\\.?\\s?C\\.?|C/C|C\\.C\\.|\\b\\d\\s?[X×]\\s?\\d{1,2}\\b|O\\.?H\\.?|OVERHANG|D[ÉE]BORD|PORTE-?[ÀA]-?FAUX|TYP"
                           + "|\\bNIV|\\bLEVEL\\b|\\bELEV\\.|\\bEL\\.|\\+\\s?\\d|\\bT\\.?O\\.?[SPW]\\b", options: .regularExpression) == nil
        }
        var horizontal: [(Double, PlanText)] = [], vertical: [(Double, PlanText)] = []
        for t in texts where sizePages.contains(t.page) && isBuildingDimension(t) {
            for v in lengths(t.text) where v >= 48 {
                if t.vertical { vertical.append((v, t)) } else { horizontal.append((v, t)) }
            }
        }
        // No titles read: the building's plans are the pages that share an overall size (a site plan or a detail
        // has its own). Keep only those pages when two or more agree.
        if guessed {
            var pagesFor: [Double: Set<Int>] = [:]
            for list in [horizontal, vertical] {
                for (page, items) in Dictionary(grouping: list, by: \.1.page) {
                    if let top = items.map(\.0).max() { pagesFor[(top * 8).rounded() / 8, default: []].insert(page) }
                }
            }
            if let shared = pagesFor.filter({ $0.value.count >= 2 }).max(by: { $0.value.count < $1.value.count })?.value {
                horizontal = horizontal.filter { shared.contains($0.1.page) }
                vertical = vertical.filter { shared.contains($0.1.page) }
            }
        }
        func longest(_ list: [(Double, PlanText)]) -> PlanValue {
            guard let top = list.max(by: { $0.0 < $1.0 }) else { return PlanValue(value: nil, status: .missing) }
            // The same overall written on several plan pages must agree; a different longest one is a conflict.
            let tops = Dictionary(grouping: list, by: \.1.page).compactMap { $0.value.max(by: { $0.0 < $1.0 }) }
            let others = tops.filter { abs($0.0 - top.0) > 1e-6 }.map(\.1)
            return PlanValue(value: top.0, status: others.isEmpty ? .extracted : .conflicting, source: top.1, others: others)
        }
        var length = longest(horizontal), width = longest(vertical)
        // Plans without rotated text: the two longest different overall lengths.
        if vertical.isEmpty, horizontal.count >= 2 {
            let sorted = horizontal.sorted { $0.0 > $1.0 }
            if let second = sorted.first(where: { $0.0 < sorted[0].0 - 1e-6 }) {
                length = PlanValue(value: sorted[0].0, status: .needsReview, source: sorted[0].1)
                width = PlanValue(value: second.0, status: .needsReview, source: second.1)
            }
        }
        if let l = length.value, let w = width.value, w > l { let t = length; length = width; width = t }
        if guessed {
            if length.status == .extracted { length.status = .needsReview }
            if width.status == .extracted { width.status = .needsReview }
        }

        // Pitch: written on the roof plan first, then elevations and sections.
        func pitchValue(_ pages: [Int]) -> PlanValue? {
            let found = texts.filter { pages.contains($0.page) }.flatMap { t in pitches(t.text).map { ($0, t) } }
            guard let first = found.first else { return nil }
            let different = found.filter { abs($0.0 - first.0) > 1e-6 }.map(\.1)
            return PlanValue(value: first.0, status: different.isEmpty ? .extracted : .conflicting, source: first.1, others: different)
        }
        let otherPages = kinds.filter { $0.value == .elevation || $0.value == .section }.map(\.key).sorted()
        let pitch = pitchValue(roofPages) ?? pitchValue(otherPages) ?? pitchValue(Array(byPage.keys)) ?? PlanValue(value: nil, status: .missing)

        // Overhang: a length on a line that says overhang (O.H., débord, porte-à-faux).
        var overhang = PlanValue(value: nil, status: .missing)
        let ohTexts = texts.filter { $0.text.uppercased().range(of: "O\\.?H\\.?|OVERHANG|D[ÉE]BORD|PORTE-?[ÀA]-?FAUX", options: .regularExpression) != nil }
        let ohValues = ohTexts.flatMap { t in lengths(t.text).filter { $0 > 0 && $0 < 48 }.map { ($0, t) } }
        if let first = ohValues.first {
            let different = ohValues.filter { abs($0.0 - first.0) > 1e-6 }.map(\.1)
            overhang = PlanValue(value: first.0, status: different.isEmpty ? .extracted : .conflicting, source: first.1, others: different)
        }
        // Shorter building lengths, once each: candidates for a wing's width and projection.
        var extra: [PlanValue] = []
        let taken = [length.value, width.value].compactMap { $0 }
        for (v, t) in (horizontal + vertical).sorted(by: { $0.0 > $1.0 })
        where !taken.contains(where: { abs($0 - v) < 0.06 }) && !extra.contains(where: { abs(($0.value ?? 0) - v) < 0.06 }) {
            extra.append(PlanValue(value: v, status: .needsReview, source: t))
            if extra.count == 6 { break }
        }
        var reading = RoofPlanReading(length: length, width: width, pitch: pitch, overhang: overhang, otherLengths: extra, pages: kinds, notToScale: nts)
        reading.lineCount = texts.count
        reading.lengthLines = texts.filter { !lengths($0.text).isEmpty }.count
        reading.guessedPages = guessed
        return reading
    }
}

/// A plain rectangle roof for ordering: gable or hip, one slope all around or a slope per side.
/// Length runs along the ridge, width across it; the front is one long side. Inches, pitches per 12.
/// Height is plate to ridge over the walls. Overhangs extend each plane at its own slope.
struct QuickRoof: Equatable {
    enum Shape: String { case gable, hip }
    var shape: Shape
    var length: Double
    var width: Double
    var front: Double
    var back: Double
    /// Hip ends (ignored on a gable).
    var ends: Double
    var eave: Double = 0
    var gableOverhang: Double = 0
    /// The boxes were typed the other way round (a hip turned so its ridge runs the long way).
    var swapped = false

    enum Issue: String { case sizes = "Enter the length and width.", slope = "Enter a slope.",
                         flatEnds = "The ends are too flat for this length: the hips would cross before the ridge." }

    /// Across the width: how far the ridge sits from the front wall (centred with equal slopes).
    var ridgeFromFront: Double { front + back > 0 ? width * back / (front + back) : width / 2 }
    /// Plate to ridge.
    var height: Double { front * ridgeFromFront / 12 }
    /// Hip ends: level run from the end wall to where the ridge starts.
    var endRun: Double { shape == .hip && ends > 0 ? height * 12 / ends : 0 }
    var ridgeLength: Double { length - 2 * endRun }

    /// One slope from a height (plate to ridge) and the width.
    static func slope(height: Double, width: Double) -> Double? { width > 0 && height >= 0 ? height * 12 / (width / 2) : nil }

    var check: Issue? {
        guard length > 0, width > 0 else { return .sizes }
        guard front > 0, back > 0, shape == .gable || ends > 0 else { return .slope }
        if shape == .hip, ridgeLength < -1e-9 { return .flatEnds }
        return nil
    }

    /// Plan and sloped area including the overhangs.
    var area: (projected: Double, sloped: Double)? {
        guard check == nil else { return nil }
        let m = { (p: Double) in QuickOrder.multiplier(p) }
        let r = ridgeFromFront, L1 = length + 2 * gableOverhang, W1 = width + 2 * eave
        switch shape {
        case .gable:
            let f = L1 * (r + eave), b = L1 * (width - r + eave)
            return (f + b, f * m(front) + b * m(back))
        case .hip:
            let e = endRun, top = (L1 + max(0, ridgeLength)) / 2
            let f = top * (r + eave), b = top * (width - r + eave), ends2 = W1 * (e + gableOverhang)
            return (f + b + ends2, f * m(front) + b * m(back) + ends2 * m(self.ends))
        }
    }
}
