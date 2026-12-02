import Foundation

// Trusses: identification and placement only. Truss design (webs, plates, lumber grades, connections) comes from
// the manufacturer's approved drawings: the app never makes it up from a span and a pitch.

enum TrussKind: String, Codable, CaseIterable, Identifiable {
    case kingPost, queenPost, fink, howe, scissor, attic, mono, gambrel, raisedHeel
    var id: String { rawValue }
}

/// A line from the approved truss schedule, typed in from the manufacturer's drawings.
struct ApprovedTruss: Codable, Equatable, Identifiable {
    var id = UUID()
    var mark = ""
    var kind: TrussKind = .fink
    var quantity = 1
    var span: Double?
    var heel: Double?
    var notes = ""
}

struct TrussPlan: Codable, Equatable {
    var kind: TrussKind = .fink
    var spacing: Double?
    var firstCentre: Double?
    /// Heel height at the bearing (raised heel), as the approved drawing gives it.
    var heel: Double?
    var fromEnd2 = false
    var approved: [ApprovedTruss] = []
    /// Approved drawings kept with the roof.
    var drawings: [RoofBlueprint] = []

    var spacingValue: Double { spacing ?? 24 }

    /// Truss centres along the building, a truss flush at each end. 1 1/2" thick.
    func positions(length L: Double, thickness t: Double = 1.5) -> [Double] {
        let s = spacingValue
        guard L > 0, s > 0 else { return [] }
        let plan = LayoutCalc.plan(length: L, spacing: s, width: t, firstCentre: firstCentre ?? s, ends: true).0
        let xs = (plan?.pieces.map(\.centre) ?? []).map { fromEnd2 ? L - $0 : $0 }.sorted()
        return xs
    }

    static func mark(_ n: Int) -> String { "T" + String(format: "%02d", n + 1) }
}

extension TrussPlan {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decodeIfPresent(TrussKind.self, forKey: .kind)) ?? .fink
        spacing = try? c.decodeIfPresent(Double.self, forKey: .spacing)
        firstCentre = try? c.decodeIfPresent(Double.self, forKey: .firstCentre)
        heel = try? c.decodeIfPresent(Double.self, forKey: .heel)
        fromEnd2 = (try? c.decodeIfPresent(Bool.self, forKey: .fromEnd2)) ?? false
        approved = (try? c.decodeIfPresent([ApprovedTruss].self, forKey: .approved)) ?? []
        drawings = (try? c.decodeIfPresent([RoofBlueprint].self, forKey: .drawings)) ?? []
    }
}

// MARK: - Exports

enum RoofCSV {
    static func escape(_ s: String) -> String {
        s.contains(",") || s.contains("\"") || s.contains("\n") ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
    static func row(_ cells: [String]) -> String { cells.map(escape).joined(separator: ",") }

    /// Cut list: one row per group of identical pieces. Lengths in inches (decimal) so a spreadsheet can use them.
    static func cutList(_ list: RoofCutList) -> String {
        var rows = [row(["IDs", "Member", "Hand", "Lumber (in)", "Quantity", "Cut length (in)", "Heel to top cut (in)", "Seat (in)", "Heel (in)", "Plumb from square (deg)", "Cheek (deg)"])]
        for g in list.groups {
            let c = g.cut
            rows.append(row([g.ids.joined(separator: " "), g.member.rawValue, g.hand?.rawValue ?? "", "\(c.lumber.thickness)x\(c.lumber.depth)", "\(g.count)",
                             fmt(c.overall), fmt(c.shortened + c.longFace * c.multiplier), c.seat.map(fmt) ?? "", c.heel.map(fmt) ?? "",
                             fmt(c.plumbFromSquare), c.cheek.map(fmt) ?? ""]))
        }
        return rows.joined(separator: "\n")
    }

    static func takeoff(_ t: RoofTakeoff, prices: [String: Double]) -> String {
        var rows = [row(["Item", "Quantity", "Unit", "Length (in)", "Area (sq in)", "Price each", "Subtotal"])]
        for l in t.lines {
            let p = prices[l.id]
            rows.append(row([l.title, "\(l.quantity)", l.unit.rawValue, l.length.map(fmt) ?? "", l.area.map(fmt) ?? "",
                             p.map(fmt) ?? "", p.map { fmt($0 * Double(l.quantity)) } ?? ""]))
        }
        return rows.joined(separator: "\n")
    }

    static func trusses(_ positions: [Double]) -> String {
        var rows = [row(["Mark", "Centre from end (in)"])]
        for (n, x) in positions.enumerated() { rows.append(row([TrussPlan.mark(n), fmt(x)])) }
        return rows.joined(separator: "\n")
    }

    static func fmt(_ v: Double) -> String { String(format: "%.4f", v) }
}
