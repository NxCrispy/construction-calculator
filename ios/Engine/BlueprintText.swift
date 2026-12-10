import Foundation

// Reading construction drawings: dimension strings, roof pitches, the drawing scale and "not to scale" notes,
// in English and French. Everything found here is only "detected": the user confirms it before it's used.

enum DetectedKind: Equatable {
    /// A length, in inches.
    case length(Double)
    /// A roof pitch, per 12.
    case pitch(Double)
    /// Real inches per inch of paper (1/4" = 1'-0" → 48).
    case scale(Double)
    case notToScale
    /// A truss mark, like T01 or T2A.
    case truss(String)
}

struct DetectedText: Equatable, Identifiable {
    var id = UUID()
    let text: String
    let kind: DetectedKind
    /// Where it is on the page, in page units (y down).
    let x: Double, y: Double, w: Double, h: Double
    var page = 0
    var source: ValueSource = .detected

    static func == (a: DetectedText, b: DetectedText) -> Bool { a.text == b.text && a.kind == b.kind && a.x == b.x && a.y == b.y }
}

enum BlueprintText {
    /// Every value found in one piece of text (a line or a word group from OCR or the PDF's own text).
    static func parse(_ raw: String) -> [DetectedKind] {
        // Marks as fonts and the phone's text reading give them: ’ ‘ ′ ´ ` for feet, ” “ ″ for inches.
        // Full-width digits and odd marks some drawing fonts give back become plain ones.
        var s = raw.precomposedStringWithCompatibilityMapping
        for f in ["’", "‘", "′", "´", "`"] { s = s.replacingOccurrences(of: f, with: "'") }
        for i in ["”", "“", "″"] { s = s.replacingOccurrences(of: i, with: "\"") }
        s = s.replacingOccurrences(of: "''", with: "\"")
        let upper = s.uppercased()
        var out: [DetectedKind] = []
        // Not to scale.
        for pattern in ["NOT TO SCALE", "N\\.T\\.S\\.?", "\\bNTS\\b", "PAS [ÀA] L'?\\s?[ÉE]CHELLE", "SANS [ÉE]CHELLE"] where match(upper, pattern) != nil {
            out.append(.notToScale); break
        }
        // Scale: 1/4" = 1'-0", 3/16" = 1', 1" = 10' / 1:50, 1:100. Taken out before reading lengths.
        var scaleFree = upper
        if let m = match(upper, "(?:SCALE|[ÉE]CHELLE)?\\s*:?\\s*(\\d+/\\d+|\\d+(?:\\.\\d+)?)\\s*\"\\s*=\\s*(\\d+)\\s*'(?:\\s*-?\\s*0\\s*\"?)?") {
            if let paper = number(m[1]), let feet = Double(m[2]), paper > 0 { out.append(.scale(feet * 12 / paper)) }
            scaleFree = upper.replacingOccurrences(of: m[0], with: " ")
        } else if let m = match(upper, "(?:SCALE|[ÉE]CHELLE)\\s*:?\\s*1\\s*:\\s*(\\d+)") ?? match(upper, "^\\s*1\\s*:\\s*(\\d+)\\s*$") {
            if let r = Double(m[1]), r > 0 { out.append(.scale(r)) }
            scaleFree = upper.replacingOccurrences(of: m[0], with: " ")
        }
        // Pitch: 6/12, 6:12, 4 1/2:12, 6 in 12, PENTE 6/12.
        var pitchText = scaleFree
        if let m = match(scaleFree, "(\\d+(?:[.,]\\d+)?(?:\\s+\\d+/\\d+)?)\\s*(?:/|:|\\sIN\\s|\\sSUR\\s)\\s*12\\b") {
            if let p = number(m[1].replacingOccurrences(of: ",", with: ".")) { out.append(.pitch(p)) }
            pitchText = scaleFree.replacingOccurrences(of: m[0], with: " ")
        }
        // Feet and inches: 40'-0", 12' 6 1/2", 24', 12 PI 6 PO.
        var rest = pitchText
        for m in matches(rest, "(\\d+)\\s*(?:'|PI\\b|PIEDS?\\b)\\s*-?\\s*(?:(\\d+(?:\\s+\\d+/\\d+)?|\\d+/\\d+)\\s*(?:\"|PO\\b|POUCES?\\b)?)?") {
            guard let ft = Double(m[1]) else { continue }
            let inches = m.count > 2 && !m[2].isEmpty ? (number(m[2]) ?? 0) : 0
            out.append(.length(ft * 12 + inches))
            rest = rest.replacingOccurrences(of: m[0], with: " ")
        }
        // Feet mark lost when read off a page: 40-0", 12-6 1/2" (a dash and an inch mark, inches under 12).
        for m in matches(rest, "\\b(\\d{1,3})\\s?-\\s?((?:1[01]|\\d)(?:\\s+\\d+/\\d+)?)\\s*\"") {
            guard let ft = Double(m[1]), let inches = number(m[2]) else { continue }
            out.append(.length(ft * 12 + inches))
            rest = rest.replacingOccurrences(of: m[0], with: " ")
        }
        // Inches alone: 18", 7 1/4", 30 PO.
        for m in matches(rest, "(\\d+(?:\\s+\\d+/\\d+)?|\\d+/\\d+|\\d+\\.\\d+)\\s*(?:\"|PO\\b|POUCES?\\b)") {
            if let v = number(m[1]) { out.append(.length(v)); rest = rest.replacingOccurrences(of: m[0], with: " ") }
        }
        // Metric with a unit: 3048 mm, 304.8 cm, 3,05 m.
        for m in matches(rest, "(\\d+(?:[.,]\\d+)?)\\s*(MM|CM|M)\\b") {
            guard let v = Double(m[1].replacingOccurrences(of: ",", with: ".")) else { continue }
            let mm = m[2] == "MM" ? v : (m[2] == "CM" ? v * 10 : v * 1000)
            out.append(.length(mm / 25.4))
        }
        // Truss marks.
        for m in matches(upper, "\\b(T\\d{1,3}[A-Z]?)\\b") { out.append(.truss(m[1])) }
        return out
    }

    /// "6 1/2" → 6.5, "3/4" → 0.75, "12.5" → 12.5.
    static func number(_ s: String) -> Double? {
        let parts = s.trimmingCharacters(in: .whitespaces).split(separator: " ")
        var total = 0.0
        for p in parts {
            if p.contains("/") {
                let f = p.split(separator: "/")
                guard f.count == 2, let a = Double(f[0]), let b = Double(f[1]), b != 0 else { return nil }
                total += a / b
            } else {
                guard let v = Double(p) else { return nil }
                total += v
            }
        }
        return parts.isEmpty ? nil : total
    }

    private static func match(_ s: String, _ pattern: String) -> [String]? { matches(s, pattern).first }

    private static func matches(_ s: String, _ pattern: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
        }
    }

    /// How far a second known distance is from what the calibrated scale says, as a fraction (0.02 = 2 %).
    static func disagreement(scale: Double, measured units: Double, known inches: Double) -> Double? {
        guard inches > 0, scale > 0 else { return nil }
        return abs(units * scale - inches) / inches
    }
}
