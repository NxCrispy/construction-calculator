import Foundation

// Window and door schedules read from a plan (PDF text or text read off a photo). Written numbers only: nothing is
// measured off the drawing, nothing is guessed. Each row keeps the literal text it came from, and whether the size
// is a rough opening, the actual unit, a nominal size, or not stated (then the user says which before it's used).

enum ScheduleSizeKind: String, Codable, CaseIterable { case roughOpening, unit, nominal, unknown }

struct ScheduleRow: Identifiable, Equatable {
    var id = UUID()
    var tag: String
    var width: Double?
    var height: Double?
    var kind: ScheduleSizeKind
    var quantity = 1
    /// The text it was read from, and its page (from 1).
    var source: String
    var page: Int
    /// The same tag with a different size elsewhere.
    var conflict: String?
    /// Plain numbers big enough to be millimetres: read as mm, flagged.
    var assumedMetric = false
}

enum WindowSchedule {
    static let roWords = ["ROUGH\\s+OPENING", "\\bR\\s?\\.\\s?O\\b", "\\bR/O\\b", "\\bRO\\b", "OUVERTURE\\s+BRUTE", "\\bO\\.B\\."]
    static let unitWords = ["UNIT\\s+SIZE", "\\bACTUAL\\b", "FRAME\\s+SIZE", "\\bUNIT\\b", "DIMENSIONS?\\s+DU\\s+CADRE", "\\bCADRE\\b", "UNITÉ"]

    private static func has(_ s: String, _ patterns: [String]) -> Bool {
        patterns.contains { s.range(of: $0, options: .regularExpression) != nil }
    }

    /// "W1", "W-01", "w 01" → "W01"; doors D, pass-throughs P.
    static func tags(_ s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "\\b([WDP])\\s?-?\\s?(\\d{1,3})([A-Z]?)\\b") else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard let n = Int(ns.substring(with: m.range(at: 2))) else { return nil }
            return ns.substring(with: m.range(at: 1)) + String(format: "%02d", n) + ns.substring(with: m.range(at: 3))
        }
    }

    /// One length as written: 5'-0", 36 1/2", 36 1/2, 1524 mm. Returns inches and whether it had a unit.
    static func length(_ raw: String) -> (inches: Double, unit: Bool, mm: Bool)? {
        let t = raw.trimmingCharacters(in: .whitespaces).uppercased()
        if t.hasSuffix("MM") {
            guard let v = Double(t.dropLast(2).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) else { return nil }
            return (v / 25.4, true, true)
        }
        if let q = t.firstIndex(of: "'") {
            guard let ft = Double(t[..<q].trimmingCharacters(in: .whitespaces)) else { return nil }
            let rest = t[t.index(after: q)...].replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "-", with: " ")
                .trimmingCharacters(in: .whitespaces)
            let inches = rest.isEmpty ? 0 : (BlueprintText.number(rest) ?? 0)
            return (ft * 12 + inches, true, false)
        }
        let unit = t.hasSuffix("\"")
        guard let v = BlueprintText.number(t.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: ",", with: ".")) else { return nil }
        return (v, unit, false)
    }

    /// Width × height as written on one line.
    static func size(_ line: String) -> (w: Double, h: Double, metric: Bool)? {
        let s = line.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "′", with: "'")
            .replacingOccurrences(of: "”", with: "\"").replacingOccurrences(of: "″", with: "\"").replacingOccurrences(of: "''", with: "\"")
        let len = "(\\d+\\s*'\\s*-?\\s*(?:\\d+(?:\\s+\\d+/\\d+)?)?\\s*\"?|\\d+\\s+\\d+/\\d+\\s*\"?|\\d+/\\d+\\s*\"?|\\d+(?:[.,]\\d+)?\\s*(?:\"|mm|MM)?)"
        guard let re = try? NSRegularExpression(pattern: len + "\\s*[xX×]\\s*" + len) else { return nil }
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)),
              let a = length(ns.substring(with: m.range(at: 1))), let b = length(ns.substring(with: m.range(at: 2))) else { return nil }
        // Bare numbers this big are millimetres (a 1524 in window doesn't exist).
        if !a.unit && !b.unit && a.inches > 250 && b.inches > 250 { return (a.inches / 25.4, b.inches / 25.4, true) }
        return (a.inches, b.inches, a.mm || b.mm)
    }

    /// Nominal window codes like 3050 (3'0" × 5'0"), only when no written size is on the line.
    static func nominal(_ line: String, after tag: String) -> (Double, Double)? {
        guard let re = try? NSRegularExpression(pattern: "\\b([1-9])([0-9])([1-9])([0-9])\\b") else { return nil }
        let ns = line as NSString
        for m in re.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            let d = (1...4).compactMap { Double(ns.substring(with: m.range(at: $0))) }
            guard d.count == 4, d[1] < 12, d[3] < 12 else { continue }
            if ns.substring(with: m.range).contains(tag.dropFirst()) { continue }
            return (d[0] * 12 + d[1], d[2] * 12 + d[3])
        }
        return nil
    }

    static func quantity(_ line: String) -> Int {
        let u = line.uppercased()
        for p in ["(?:QTY|QTÉ|QTE|QUANTITY|QUANTITÉ)\\.?\\s*:?\\s*(\\d+)", "\\((\\d+)\\)", "\\b(\\d+)\\s*(?:PCS|EA|UN)\\b"] {
            if let re = try? NSRegularExpression(pattern: p),
               let m = re.firstMatch(in: u, range: NSRange(location: 0, length: (u as NSString).length)),
               let n = Int((u as NSString).substring(with: m.range(at: 1))), n > 0, n < 100 { return n }
        }
        return 1
    }

    /// Rows found in the text, one per tag. The same tag again with the same size (another sheet, a plan view) is
    /// the same opening: not counted twice. A different size is a conflict to resolve.
    static func parse(_ lines: [(text: String, page: Int)]) -> [ScheduleRow] {
        let all = lines.map { $0.text.uppercased() }.joined(separator: "\n")
        let hint: ScheduleSizeKind = {
            let ro = has(all, roWords), unit = has(all, unitWords)
            return ro && !unit ? .roughOpening : (unit && !ro ? .unit : .unknown)
        }()
        var rows: [ScheduleRow] = []
        for (text, page) in lines {
            let u = text.uppercased()
            guard let tag = tags(u).first else { continue }
            var row = ScheduleRow(tag: tag, kind: .unknown, source: text.trimmingCharacters(in: .whitespaces), page: page)
            if let sz = size(u) {
                row.width = sz.w; row.height = sz.h; row.assumedMetric = sz.metric && !u.contains("MM")
                if has(u, roWords) { row.kind = .roughOpening }
                else if has(u, unitWords) { row.kind = .unit }
                else if u.contains("NOMINAL") { row.kind = .nominal }
                else { row.kind = hint }
            } else if let n = nominal(u, after: tag) {
                row.width = n.0; row.height = n.1; row.kind = .nominal
            } else {
                continue
            }
            row.quantity = quantity(u)
            if let i = rows.firstIndex(where: { $0.tag == row.tag }) {
                let same = abs((rows[i].width ?? 0) - (row.width ?? 0)) < 1e-6 && abs((rows[i].height ?? 0) - (row.height ?? 0)) < 1e-6
                if !same && rows[i].conflict == nil {
                    rows[i].conflict = row.source + " (p. \(row.page))"
                }
                continue
            }
            rows.append(row)
        }
        return rows
    }
}
