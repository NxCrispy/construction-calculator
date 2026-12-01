import Foundation

// MARK: - Fabrication (flat-pattern estimates)

/// Standard sheet metal formulas. θ is the bend from flat in degrees, R the inside radius, K the K-factor, T the thickness.
enum TrimFabrication {
    static func bendAllowance(angle theta: Double, radius r: Double, kFactor k: Double, thickness t: Double) -> Double {
        .pi * theta / 180 * (r + k * t)
    }

    static func outsideSetback(angle theta: Double, radius r: Double, thickness t: Double) -> Double {
        (r + t) * tan(theta * .pi / 360)
    }

    static func bendDeduction(angle theta: Double, radius r: Double, kFactor k: Double, thickness t: Double) -> Double {
        2 * outsideSetback(angle: theta, radius: r, thickness: t) - bendAllowance(angle: theta, radius: r, kFactor: k, thickness: t)
    }

    /// Flat width from outside (virtual sharp) flange lengths.
    static func developedWidth(outsideFlanges: [Double], bends: [Double], radius r: Double, kFactor k: Double, thickness t: Double) -> Double {
        outsideFlanges.reduce(0, +) - bends.map { bendDeduction(angle: $0, radius: r, kFactor: k, thickness: t) }.reduce(0, +)
    }

    /// Flat width from straight tangent lengths.
    static func developedWidth(tangents: [Double], bends: [Double], radius r: Double, kFactor k: Double, thickness t: Double) -> Double {
        tangents.reduce(0, +) + bends.map { bendAllowance(angle: $0, radius: r, kFactor: k, thickness: t) }.reduce(0, +)
    }

    struct Estimate {
        /// Nil when the data needed isn't there (see `missing`).
        var width: Double?
        /// English messages for what's missing.
        var missing: [String]
    }

    /// Estimated flat width of a trim. Never presented as verified: it's only as good as the shop data entered.
    static func estimate(_ item: TrimItem) -> Estimate {
        var missing: [String] = []
        let t = item.material.thickness
        let r = item.fabrication.insideRadius
        let k = item.fabrication.kFactor
        if t == nil { missing.append("Material thickness") }
        if r == nil { missing.append("Inside bend radius") }
        if k == nil { missing.append("K-factor") }
        let folded: Set<HemType> = [.closed, .open, .teardrop, .doubleFold]
        let hems = [item.profile.startHem, item.profile.endHem].compactMap { $0 }
        if hems.contains(where: { folded.contains($0.type) }) && item.fabrication.hemAllowance == nil {
            missing.append("Hem allowance from your shop")
        }
        guard missing.isEmpty, let t, let r, let k, !item.profile.segments.isEmpty else { return Estimate(width: nil, missing: missing) }
        let g = TrimGeometry(item.profile, thickness: t, radius: r)
        var tangents = item.profile.segments.indices.map { g.length(of: $0, as: .tangent) }
        var bends = item.profile.segments.compactMap { $0.bend?.fromFlat }.filter { $0 > 1e-9 }
        var extra = 0.0
        for (end, hem) in [(TrimEnd.start, item.profile.startHem), (TrimEnd.end, item.profile.endHem)] {
            guard let hem else { continue }
            if folded.contains(hem.type) {
                let layers = hem.type == .doubleFold ? 2.0 : 1.0
                extra += layers * (hem.length + (item.fabrication.hemAllowance ?? 0))
            } else {
                // An angled fold is an ordinary bend: setback off both sides, allowance added.
                let theta = 180 - hem.included
                let setback = outsideSetback(angle: theta, radius: r, thickness: t)
                let index = end == .start ? 0 : tangents.count - 1
                tangents[index] -= setback
                tangents.append(hem.length - setback)
                bends.append(theta)
            }
        }
        let width = developedWidth(tangents: tangents, bends: bends, radius: r, kFactor: k, thickness: t) + extra
        return Estimate(width: width, missing: [])
    }
}

// MARK: - Order quantities

struct TrimOrderSummary: Equatable {
    var pieces = 0
    /// Total length ordered, inches.
    var ordered = 0.0
    var joints = 0
    var overlapTotal = 0.0
    /// Installed coverage after overlaps, inches.
    var coverage = 0.0
    var wasteExtra = 0.0
    var orderedWithWaste = 0.0
    /// Coverage method: what was needed, and how much over that the stock gives.
    var required: Double?
    var excess: Double?
    /// Coverage method: stock pieces per run.
    var stockPieces: [Int] = []
}

enum TrimOrderMath {
    static func summarize(_ q: TrimQuantity) -> TrimOrderSummary {
        var s = TrimOrderSummary()
        let overlap = max(0, q.overlap)
        switch q.method {
        case .linear:
            s.ordered = max(0, q.linearTotal ?? 0)
            s.coverage = s.ordered
        case .pieces:
            for run in q.runs {
                let groups = run.groups.filter { $0.count > 0 && $0.length > 0 }
                let n = groups.reduce(0) { $0 + $1.count }
                let length = groups.reduce(0.0) { $0 + Double($1.count) * $1.length }
                let joints = max(0, n - 1)
                s.pieces += n
                s.ordered += length
                s.joints += joints
                s.overlapTotal += Double(joints) * overlap
                s.coverage += length - Double(joints) * overlap
            }
        case .coverage:
            guard let stock = q.stockLength, stock > overlap else { break }
            var required = 0.0
            for run in q.runs {
                guard let need = run.required, need > 0 else { s.stockPieces.append(0); continue }
                let n = need <= stock ? 1 : Int(ceil((need - overlap) / (stock - overlap) - 1e-9))
                s.stockPieces.append(n)
                s.pieces += n
                s.ordered += Double(n) * stock
                s.joints += n - 1
                s.overlapTotal += Double(n - 1) * overlap
                s.coverage += Double(n) * stock - Double(n - 1) * overlap
                required += need
            }
            s.required = required
            s.excess = s.coverage - required
        }
        s.wasteExtra = s.ordered * max(0, q.wastePercent) / 100
        s.orderedWithWaste = s.ordered + s.wasteExtra
        return s
    }
}

// MARK: - Validation

enum TrimSeverity: String { case review, error }

enum TrimIssueTarget: Equatable {
    case profile, segment(Int), bend(Int), hem(TrimEnd), finish, material, quantity, fabrication
}

struct TrimIssue: Equatable {
    var severity: TrimSeverity
    var target: TrimIssueTarget
    /// English message (translated for display with `tr`). `{0}` is replaced by `argument`.
    var message: String
    var argument = ""

    func text(_ language: TrimLanguage) -> String { tr(message, language, argument) }
}

enum TrimStatus: String {
    /// Finished profile and order details are complete.
    case ready
    /// Some details need confirming.
    case review
    /// The drawing has errors to fix.
    case invalid
}

enum TrimValidation {
    static func check(_ item: TrimItem) -> [TrimIssue] {
        var issues: [TrimIssue] = []
        let p = item.profile
        func add(_ s: TrimSeverity, _ t: TrimIssueTarget, _ m: String, _ a: String = "") {
            issues.append(TrimIssue(severity: s, target: t, message: m, argument: a))
        }
        if p.segments.isEmpty {
            // Not started yet: unfinished, not invalid geometry.
            add(.review, .profile, "Draw at least one section")
        }
        if let t = item.material.thickness {
            if !(t > 0) || !t.isFinite { add(.error, .material, "Material thickness must be more than zero") }
            else if t > 0.25 { add(.review, .material, "Material thickness is unusually thick for trim — check it") }
        } else {
            add(.review, .material, "Material thickness isn't set")
        }
        if let r = item.fabrication.insideRadius, r < 0 { add(.error, .fabrication, "Inside bend radius can't be negative") }
        if let k = item.fabrication.kFactor, !(k >= 0 && k <= 1) { add(.error, .fabrication, "K-factor must be between 0 and 1") }

        let geometry = TrimGeometry(p, thickness: item.material.thickness, radius: item.fabrication.insideRadius)
        for (i, seg) in p.segments.enumerated() {
            let label = "\(i + 1)"
            if !seg.length.isFinite || seg.length <= 0 {
                add(.error, .segment(i), "Section {0} needs a length more than zero", label)
            } else if geometry.centerLengths[i] <= 0 {
                add(.error, .segment(i), "Section {0} is too short for its bends at this thickness", label)
            } else if let minFlange = item.fabrication.minFlange, seg.length < minFlange {
                add(.review, .segment(i), "Section {0} is shorter than your shop's minimum flange", label)
            }
            if let b = seg.bend, !(b.included >= 0 && b.included <= 180) || !b.included.isFinite {
                add(.error, .bend(i), "The angle at the start of section {0} must be between 0° and 180°", label)
            }
        }
        for end in TrimEnd.allCases {
            guard let hem = p.hem(end) else { continue }
            let flange = end == .start ? p.segments.first?.length : p.segments.last?.length
            if !(hem.length > 0) { add(.error, .hem(end), "The folded edge needs a length more than zero") }
            else if let flange, hem.length >= flange { add(.review, .hem(end), "The folded edge is as long as the section it folds onto") }
            if hem.type.usesGap && !(hem.gap > 0) { add(.review, .hem(end), "Enter the opening for this hem") }
            if hem.type.usesAngle && !(hem.included > 0 && hem.included < 180) {
                add(.error, .hem(end), "The fold angle must be between 0° and 180°")
            }
        }
        if !p.segments.isEmpty, crossings(geometry) {
            add(.error, .profile, "The profile crosses over itself")
        }
        if p.finishedFace == nil {
            add(.review, .finish, "Choose which side is finished")
        }
        if item.material.material == .custom && item.material.customMaterial.trimmingCharacters(in: .whitespaces).isEmpty {
            add(.review, .material, "Name the custom material")
        }
        if item.material.colour == .custom && item.material.customColour.trimmingCharacters(in: .whitespaces).isEmpty {
            add(.review, .material, "Name the custom colour")
        }
        if let maxWidth = item.fabrication.maxStockWidth, let width = TrimFabrication.estimate(item).width, width > maxWidth {
            add(.review, .fabrication, "The flat width is wider than your stock")
        }
        issues += quantityIssues(item.quantity, maxPiece: item.fabrication.maxPieceLength)
        return issues
    }

    static func quantityIssues(_ q: TrimQuantity, maxPiece: Double? = nil) -> [TrimIssue] {
        var issues: [TrimIssue] = []
        func add(_ s: TrimSeverity, _ m: String) { issues.append(TrimIssue(severity: s, target: .quantity, message: m)) }
        if q.overlap < 0 { add(.error, "Overlap can't be negative") }
        if q.wastePercent < 0 { add(.error, "Waste can't be negative") }
        switch q.method {
        case .linear:
            if !((q.linearTotal ?? 0) > 0) { add(.review, "Enter how much to order") }
        case .pieces:
            let groups = q.runs.flatMap(\.groups)
            if !groups.contains(where: { $0.count > 0 && $0.length > 0 }) { add(.review, "Enter how much to order") }
            if groups.contains(where: { $0.count < 0 || $0.length < 0 }) { add(.error, "Piece counts and lengths can't be negative") }
            if groups.contains(where: { $0.length > 0 && q.overlap >= $0.length }) {
                add(.error, "The overlap must be shorter than the pieces")
            }
            if let maxPiece, groups.contains(where: { $0.length > maxPiece }) {
                add(.review, "Some pieces are longer than your shop's maximum")
            }
        case .coverage:
            if !((q.stockLength ?? 0) > 0) { add(.review, "Enter the stock piece length") }
            else if q.overlap >= q.stockLength! { add(.error, "The overlap must be shorter than the pieces") }
            if !q.runs.contains(where: { ($0.required ?? 0) > 0 }) { add(.review, "Enter how much to order") }
        }
        return issues
    }

    static func status(_ issues: [TrimIssue]) -> TrimStatus {
        if issues.contains(where: { $0.severity == .error }) { return .invalid }
        return issues.isEmpty ? .ready : .review
    }

    /// True when parts of the sheet cross or lie on top of each other. The fold of a hem lying against
    /// its own flange is intended and not counted.
    static func crossings(_ g: TrimGeometry) -> Bool {
        let main = g.sections
        for i in main.indices {
            for j in main.indices where j > i + 1 {
                if intersect(main[i].0, main[i].1, main[j].0, main[j].1) { return true }
            }
        }
        func pairs(_ path: [Vec2]) -> [(Vec2, Vec2)] {
            path.count < 2 ? [] : (0..<(path.count - 1)).map { (path[$0], path[$0 + 1]) }
        }
        let startHem = pairs(g.startHem), endHem = pairs(g.endHem)
        for (k, s) in startHem.enumerated() {
            for (i, m) in main.enumerated() where i > 0 && !(k == 0 && i == 0) {
                if intersect(s.0, s.1, m.0, m.1) { return true }
            }
        }
        for (k, s) in endHem.enumerated() {
            for (i, m) in main.enumerated() where i < main.count - 1 && !(k == 0 && i == main.count - 1) {
                if intersect(s.0, s.1, m.0, m.1) { return true }
            }
            for t in startHem where intersect(s.0, s.1, t.0, t.1) { return true }
        }
        return false
    }

    static func intersect(_ p1: Vec2, _ p2: Vec2, _ q1: Vec2, _ q2: Vec2) -> Bool {
        let eps = 1e-7
        let r = p2 - p1, s = q2 - q1
        let d1 = s.cross(p1 - q1), d2 = s.cross(p2 - q1)
        let d3 = r.cross(q1 - p1), d4 = r.cross(q2 - p1)
        if ((d1 > eps && d2 < -eps) || (d1 < -eps && d2 > eps)) && ((d3 > eps && d4 < -eps) || (d3 < -eps && d4 > eps)) {
            return true
        }
        func on(_ a: Vec2, _ b: Vec2, _ c: Vec2) -> Bool {
            c.x >= min(a.x, b.x) - eps && c.x <= max(a.x, b.x) + eps && c.y >= min(a.y, b.y) - eps && c.y <= max(a.y, b.y) + eps
        }
        if abs(d1) <= eps && on(q1, q2, p1) { return true }
        if abs(d2) <= eps && on(q1, q2, p2) { return true }
        if abs(d3) <= eps && on(p1, p2, q1) { return true }
        if abs(d4) <= eps && on(p1, p2, q2) { return true }
        return false
    }
}

// MARK: - Typing and showing measurements

enum TrimMeasure {
    private static let units: [String: Double] = [
        "'": 12, "ft": 12, "pi": 12, "foot": 12, "feet": 12, "pieds": 12, "pied": 12,
        "\"": 1, "in": 1, "po": 1, "inch": 1, "inches": 1, "pouce": 1, "pouces": 1,
        "mm": 1 / 25.4, "cm": 10 / 25.4, "m": 1000 / 25.4,
    ]

    /// Reads things like 2", 1 1/4", 3/8", 3' 6 1/2", 45 mm, 0.032", 1,2 m. Returns inches.
    /// A number with no unit is inches (or mm when `metricDefault`).
    static func parse(_ text: String, metricDefault: Bool = false) -> Double? {
        var s = text.lowercased()
        for (from, to) in [("″", "\""), ("”", "\""), ("“", "\""), ("''", "\""), ("′", "'"), ("’", "'"), ("‘", "'")] {
            s = s.replacingOccurrences(of: from, with: to)
        }
        if !s.contains(".") { s = s.replacingOccurrences(of: ",", with: ".") }
        s = s.replacingOccurrences(of: "'-", with: "' ")
        var spaced = ""
        var previous: Character?
        for c in s {
            if c == "'" || c == "\"" {
                spaced += " \(c) "
            } else {
                if let p = previous, (p.isNumber && c.isLetter) || (p.isLetter && c.isNumber) { spaced += " " }
                spaced.append(c)
            }
            previous = c
        }
        var total = 0.0
        var pending: Double?
        var any = false
        for token in spaced.split(whereSeparator: { $0 == " " }).map(String.init) {
            if let unit = units[token] {
                guard let value = pending else { return nil }
                total += value * unit
                pending = nil
                any = true
            } else if let number = try? Evaluator.parseNumber(token) {
                if let p = pending {
                    guard token.contains("/") else { return nil }
                    pending = p + number
                } else {
                    pending = number
                }
            } else {
                return nil
            }
        }
        if let p = pending {
            total += p * (metricDefault ? 1 / 25.4 : 1)
            any = true
        }
        return any ? total : nil
    }
}

/// How trim measurements are written, in English or Canadian French.
struct TrimFormat {
    var metric = false
    /// Fraction rounding (2…64), or 0 for decimal inches.
    var precision = 16
    var decimals = 3
    var marks = true
    var language: TrimLanguage = .en

    private func q(_ v: Double) -> Quantity { Quantity(value: v, dimension: 1) }

    /// Section lengths: inches (3 1/2") or mm.
    func short(_ inches: Double) -> String {
        if metric { return local(MeasureFormat.format(q(inches), as: .millimeters, precision: 16).text) }
        if precision == 0 { return local(MeasureFormat.decimal(inches, places: decimals, suffix: marks ? "\"" : " in").text) }
        return local(MeasureFormat.format(q(inches), as: .inches, precision: precision, marks: marks).text)
    }

    /// Piece lengths: feet and inches (10' 6") or metres.
    func long(_ inches: Double) -> String {
        if metric {
            let mm = inches * 25.4
            return local(mm >= 1000 ? MeasureFormat.decimal(mm / 1000, places: 3, suffix: " m").text
                                    : MeasureFormat.decimal(mm, places: 1, suffix: " mm").text)
        }
        return local(MeasureFormat.format(q(inches), as: .feetInches, precision: max(precision, 16), marks: marks).text)
    }

    /// Material thickness: 0.032" or 0.81 mm.
    func thickness(_ inches: Double) -> String {
        if metric { return local(MeasureFormat.decimal(inches * 25.4, places: 2, suffix: " mm").text) }
        return local(MeasureFormat.decimal(inches, places: 4, suffix: marks ? "\"" : " in").text)
    }

    func angle(_ degrees: Double) -> String {
        local(MeasureFormat.decimal(degrees, places: 2, suffix: "°").text)
    }

    func percent(_ value: Double) -> String {
        local(MeasureFormat.decimal(value, places: 1, suffix: " %").text)
    }

    /// Total length as linear feet (120 lin. ft / 120 pi lin.) or metres.
    func linear(_ inches: Double) -> String {
        if metric { return local(MeasureFormat.decimal(inches * 0.0254, places: 2, suffix: language == .fr ? " m lin." : " lin. m").text) }
        return local(MeasureFormat.decimal(inches / 12, places: 2, suffix: language == .fr ? " pi lin." : " lin. ft").text)
    }

    private func local(_ s: String) -> String {
        guard language == .fr else { return s }
        var out = s.replacingOccurrences(of: " in", with: " po").replacingOccurrences(of: " ft", with: " pi")
        out = out.replacingOccurrences(of: ".", with: ",")
        return out.replacingOccurrences(of: "lin,", with: "lin.")
    }
}

// MARK: - Gauge

/// Sheet gauges. A gauge number means a different thickness for each material, so each has its own chart
/// (nominal thickness in inches). Painted steel is galvanized underneath, so it uses the galvanized chart.
enum TrimGauge {
    static let numbers = [22, 24, 26, 28, 29, 30]

    static func chart(_ m: TrimMaterial) -> [Int: Double]? {
        switch m {
        case .galvanized, .paintedSteel:
            return [22: 0.0336, 24: 0.0276, 26: 0.0217, 28: 0.0187, 29: 0.0172, 30: 0.0157]
        case .aluminum:  // Brown & Sharpe
            return [22: 0.0253, 24: 0.0201, 26: 0.0159, 28: 0.0126, 30: 0.0100]
        case .stainless:
            return [22: 0.0312, 24: 0.0250, 26: 0.0187, 28: 0.0156, 30: 0.0125]
        case .copper, .custom:
            return nil  // copper is sold by weight (oz); custom is unknown
        }
    }

    /// Gauges this material has, in order.
    static func available(_ m: TrimMaterial) -> [Int] {
        guard let c = chart(m) else { return [] }
        return numbers.filter { c[$0] != nil }
    }

    static func thickness(_ gauge: Int, for m: TrimMaterial) -> Double? { chart(m)?[gauge] }

    /// The gauge a thickness matches on this material's chart (within 0.001"), if any.
    static func gauge(for thickness: Double, material m: TrimMaterial) -> Int? {
        guard let c = chart(m) else { return nil }
        return c.filter { abs($0.value - thickness) <= 0.001 }.min { abs($0.value - thickness) < abs($1.value - thickness) }?.key
    }

    static func text(_ gauge: Int) -> String { "\(gauge) ga" }

    /// What to print for gauge: what was entered, or the gauge the thickness matches.
    static func label(_ spec: MaterialSpec) -> String? {
        let typed = spec.gauge.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty { return Int(typed).map(text) ?? typed }
        return spec.thickness.flatMap { gauge(for: $0, material: spec.material) }.map(text)
    }
}
