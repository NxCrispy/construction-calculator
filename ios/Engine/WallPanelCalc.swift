import Foundation

// Accent walls: picture frame moulding, shared-trim grids, board and batten, vertical slats.
// Inches throughout, x from the left edge, y up from the bottom of the paneling area. Nothing is rounded here:
// the drawing, cut list, installation marks and material estimate all read these exact numbers.

enum PanelIssue: String, Equatable {
    case missing = "Enter the wall width and paneling height."
    case notPositive = "Sizes must be more than 0."
    case marginsTooBig = "The edge spacing uses up the whole wall."
    case gapsTooBig = "The gaps use up the whole wall."
    case trimTooWide = "The trim leaves no room for the panels."
    case mouldingTooWide = "The moulding is wider than half the frame."
    case slatsDontFit = "The slats don't fit in this width."
    case proportions = "Check the panel proportions."
    case railsTooTall = "The rails leave no room for the battens."
}

struct PanelPart: Equatable {
    enum Kind: String { case frame, rail, stile, batten, slat }
    var kind: Kind
    var x: Double, y: Double, w: Double, h: Double
    /// Cut-list letter it belongs to (A, B, C…).
    var letter: String = ""
    var row = 0, column = 0
}

struct PanelOpening: Equatable {
    var x: Double, y: Double, w: Double, h: Double
    /// Picture frames: inside the moulding, when its width is known.
    var inner: (w: Double, h: Double)?
    var row = 0, column = 0
    static func == (a: PanelOpening, b: PanelOpening) -> Bool {
        a.x == b.x && a.y == b.y && a.w == b.w && a.h == b.h && a.inner?.w == b.inner?.w && a.inner?.h == b.inner?.h
    }
}

struct PanelCut: Equatable {
    var letter: String
    var name: String
    var length: Double
    var count: Int
    /// "45° miter, long point to long point" or "Square cut".
    var joint: String
}

struct PanelLayout: Equatable {
    var width: Double
    var height: Double
    var parts: [PanelPart] = []
    var openings: [PanelOpening] = []
    var cuts: [PanelCut] = []
    var issues: [PanelIssue] = []
    /// Board and batten / slats: the actual clear space and centre-to-centre spacing.
    var clearSpacing: Double?
    var centres: Double?
    var isValid: Bool { issues.isEmpty }
    var linear: Double { cuts.reduce(0) { $0 + $1.length * Double($1.count) } }
    var pieces: Int { cuts.reduce(0) { $0 + $1.count } }

    static func fail(_ w: Double, _ h: Double, _ i: PanelIssue) -> PanelLayout { PanelLayout(width: w, height: h, issues: [i]) }
}

struct PanelMargins: Equatable {
    var left: Double, right: Double, top: Double, bottom: Double
    static func all(_ m: Double) -> PanelMargins { PanelMargins(left: m, right: m, top: m, bottom: m) }
}

enum PanelCalc {
    static let miter = "45° miter, long point to long point"
    static let square = "Square cut"

    /// Splits `total` by proportions.
    static func split(_ total: Double, _ ratios: [Double]) -> [Double] {
        let sum = ratios.reduce(0, +)
        return ratios.map { total * $0 / sum }
    }

    private static func ok(_ v: Double...) -> Bool { v.allSatisfy { $0 > 0 && $0.isFinite } }
    private static func letter(_ i: Int) -> String { String(UnicodeScalar(65 + min(i, 25))!) }

    /// Groups equal lengths (to a millionth of an inch) and letters them A, B, C… longest first.
    static func group(_ pieces: [(name: String, length: Double, joint: String)]) -> [PanelCut] {
        var out: [PanelCut] = []
        for p in pieces {
            if let i = out.firstIndex(where: { $0.name == p.name && abs($0.length - p.length) < 1e-6 && $0.joint == p.joint }) {
                out[i].count += 1
            } else {
                out.append(PanelCut(letter: "", name: p.name, length: p.length, count: 1, joint: p.joint))
            }
        }
        out.sort { $0.length > $1.length }
        for i in out.indices { out[i].letter = letter(i) }
        return out
    }

    private static func letterFor(_ cuts: [PanelCut], _ name: String, _ length: Double) -> String {
        cuts.first { $0.name == name && abs($0.length - length) < 1e-6 }?.letter ?? ""
    }

    // MARK: Picture frame moulding

    /// `rows` top to bottom. `rowColumns`: a different set of column proportions for each row (advanced).
    static func pictureFrames(width W: Double?, height H: Double?, columns: [Double], rows: [Double], hGap: Double, vGap: Double,
                              margins m: PanelMargins, moulding: Double? = nil, rowColumns: [[Double]]? = nil) -> PanelLayout {
        guard let W, let H else { return .fail(W ?? 0, H ?? 0, .missing) }
        guard ok(W, H), hGap >= 0, vGap >= 0, m.left >= 0, m.right >= 0, m.top >= 0, m.bottom >= 0 else { return .fail(W, H, .notPositive) }
        guard !rows.isEmpty, rows.allSatisfy({ $0 > 0 }), !columns.isEmpty, columns.allSatisfy({ $0 > 0 }) else { return .fail(W, H, .proportions) }
        let perRow = rowColumns ?? Array(repeating: columns, count: rows.count)
        guard perRow.count == rows.count, perRow.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0 > 0 } }) else { return .fail(W, H, .proportions) }
        guard W - m.left - m.right > 0, H - m.top - m.bottom > 0 else { return .fail(W, H, .marginsTooBig) }
        let freeH = H - m.top - m.bottom - Double(rows.count - 1) * vGap
        guard freeH > 0 else { return .fail(W, H, .gapsTooBig) }
        let heights = split(freeH, rows)
        var layout = PanelLayout(width: W, height: H)
        var top = H - m.top
        var raw: [(name: String, length: Double, joint: String)] = []
        for (r, h) in heights.enumerated() {
            let cols = perRow[r]
            let freeW = W - m.left - m.right - Double(cols.count - 1) * hGap
            guard freeW > 0 else { return .fail(W, H, .gapsTooBig) }
            let widths = split(freeW, cols)
            var x = m.left
            for (c, w) in widths.enumerated() {
                var inner: (w: Double, h: Double)?
                if let mw = moulding, mw > 0 {
                    guard 2 * mw < min(w, h) else { return .fail(W, H, .mouldingTooWide) }
                    inner = (w - 2 * mw, h - 2 * mw)
                }
                layout.openings.append(PanelOpening(x: x, y: top - h, w: w, h: h, inner: inner, row: r, column: c))
                layout.parts.append(PanelPart(kind: .frame, x: x, y: top - h, w: w, h: h, row: r, column: c))
                raw += [("Top and bottom", w, miter), ("Top and bottom", w, miter), ("Side", h, miter), ("Side", h, miter)]
                x += w + hGap
            }
            top -= h + vGap
        }
        layout.cuts = group(raw)
        return layout
    }

    // MARK: Shared trim grid

    struct Edges: Equatable {
        var top = true, bottom = true, left = true, right = true
    }

    enum Continuous: String, CaseIterable { case rails, stiles }

    static func grid(width W: Double?, height H: Double?, columns: [Double], rows: [Double], stile s: Double, rail r: Double,
                     edges e: Edges = Edges(), continuous: Continuous = .rails) -> PanelLayout {
        guard let W, let H else { return .fail(W ?? 0, H ?? 0, .missing) }
        guard ok(W, H, s, r) else { return .fail(W, H, .notPositive) }
        guard !rows.isEmpty, !columns.isEmpty, rows.allSatisfy({ $0 > 0 }), columns.allSatisfy({ $0 > 0 }) else { return .fail(W, H, .proportions) }
        // Trim positions: shared ones once.
        let stiles = columns.count - 1 + (e.left ? 1 : 0) + (e.right ? 1 : 0)
        let rails = rows.count - 1 + (e.top ? 1 : 0) + (e.bottom ? 1 : 0)
        let freeW = W - Double(stiles) * s, freeH = H - Double(rails) * r
        guard freeW > 0, freeH > 0 else { return .fail(W, H, .trimTooWide) }
        let widths = split(freeW, columns), heights = split(freeH, rows)
        var layout = PanelLayout(width: W, height: H)
        // x of each stile's left edge, y of each rail's bottom edge (from the bottom).
        var stileX: [Double] = []
        var x = 0.0
        if e.left { stileX.append(0); x = s }
        var colX: [Double] = []
        for (i, w) in widths.enumerated() {
            colX.append(x)
            x += w
            if i < widths.count - 1 || e.right { stileX.append(x); x += s }
        }
        var railY: [Double] = []
        var y = H
        if e.top { y -= r; railY.append(y) }
        var rowY: [Double] = []   // bottom of each row's openings
        for (i, h) in heights.enumerated() {
            y -= h
            rowY.append(y)
            if i < heights.count - 1 || e.bottom { y -= r; railY.append(y) }
        }
        for (ri, h) in heights.enumerated() {
            for (ci, w) in widths.enumerated() {
                layout.openings.append(PanelOpening(x: colX[ci], y: rowY[ri], w: w, h: h, row: ri, column: ci))
            }
        }
        var raw: [(name: String, length: Double, joint: String)] = []
        var parts: [PanelPart] = []
        switch continuous {
        case .rails:
            for ry in railY {
                raw.append(("Rail", W, square))
                parts.append(PanelPart(kind: .rail, x: 0, y: ry, w: W, h: r))
            }
            for (ri, h) in heights.enumerated() {
                for sx in stileX {
                    raw.append(("Stile", h, square))
                    parts.append(PanelPart(kind: .stile, x: sx, y: rowY[ri], w: s, h: h, row: ri))
                }
            }
        case .stiles:
            for sx in stileX {
                raw.append(("Stile", H, square))
                parts.append(PanelPart(kind: .stile, x: sx, y: 0, w: s, h: H))
            }
            for (ci, w) in widths.enumerated() {
                for ry in railY {
                    raw.append(("Rail", w, square))
                    parts.append(PanelPart(kind: .rail, x: colX[ci], y: ry, w: w, h: r, column: ci))
                }
            }
        }
        layout.cuts = group(raw)
        layout.parts = parts.map { p in
            var q = p
            q.letter = letterFor(layout.cuts, p.kind == .rail ? "Rail" : "Stile", p.kind == .rail ? p.w : p.h)
            return q
        }
        return layout
    }

    // MARK: Board and batten

    enum BattenMode: Equatable { case spaces(Int), spacing(Double) }

    /// Vertical battens between optional top and bottom rails. With side battens there's a batten at each end.
    static func boardAndBatten(width W: Double?, height H: Double?, batten b: Double, mode: BattenMode,
                               topRail: Double? = nil, bottomRail: Double? = nil, sideBattens: Bool = true) -> PanelLayout {
        guard let W, let H else { return .fail(W ?? 0, H ?? 0, .missing) }
        guard ok(W, H, b) else { return .fail(W, H, .notPositive) }
        let tr = max(0, topRail ?? 0), br = max(0, bottomRail ?? 0)
        let battenH = H - tr - br
        guard battenH > 0 else { return .fail(W, H, .railsTooTall) }
        func clear(_ n: Int) -> Double { sideBattens ? (W - Double(n + 1) * b) / Double(n) : (W - Double(n - 1) * b) / Double(n) }
        var n: Int
        switch mode {
        case .spaces(let k): n = k
        case .spacing(let target):
            guard target > 0 else { return .fail(W, H, .notPositive) }
            let ideal = sideBattens ? (W - b) / (target + b) : (W + b) / (target + b)
            let candidates = [Int(ideal.rounded(.down)), Int(ideal.rounded(.up))].map { max(1, $0) }
            n = candidates.filter { clear($0) > 0 }.min { abs(clear($0) - target) < abs(clear($1) - target) } ?? 1
        }
        guard n >= 1 else { return .fail(W, H, .proportions) }
        let g = clear(n)
        guard g > 0 else { return .fail(W, H, .gapsTooBig) }
        var layout = PanelLayout(width: W, height: H)
        layout.clearSpacing = g
        layout.centres = g + b
        var raw: [(name: String, length: Double, joint: String)] = []
        let count = sideBattens ? n + 1 : n - 1
        let x0 = sideBattens ? 0 : g
        for i in 0..<count {
            let x = x0 + Double(i) * (g + b)
            layout.parts.append(PanelPart(kind: .batten, x: x, y: br, w: b, h: battenH, column: i))
            raw.append(("Batten", battenH, square))
        }
        for i in 0..<n {
            let left = sideBattens ? b + Double(i) * (g + b) : Double(i) * (g + b)
            layout.openings.append(PanelOpening(x: left, y: br, w: g, h: battenH, column: i))
        }
        if tr > 0 { layout.parts.append(PanelPart(kind: .rail, x: 0, y: H - tr, w: W, h: tr)); raw.append(("Top rail", W, square)) }
        if br > 0 { layout.parts.append(PanelPart(kind: .rail, x: 0, y: 0, w: W, h: br)); raw.append(("Bottom rail", W, square)) }
        layout.cuts = group(raw)
        layout.parts = layout.parts.map { p in
            var q = p
            q.letter = p.kind == .batten ? letterFor(layout.cuts, "Batten", battenH)
                : letterFor(layout.cuts, p.y > 0 ? "Top rail" : "Bottom rail", W)
            return q
        }
        return layout
    }

    // MARK: Vertical slats

    enum SlatEdge: String, CaseIterable { case equal, half, flush }
    enum SlatMode: Equatable { case gap(Double), count(Int) }

    static func slatGap(width W: Double, slat w: Double, count n: Int, edge: SlatEdge) -> Double? {
        guard n >= 1 else { return nil }
        let free = W - Double(n) * w
        switch edge {
        case .equal: return free / Double(n + 1)
        case .half: return free / Double(n)
        case .flush: return n >= 2 ? free / Double(n - 1) : nil
        }
    }

    static func slats(width W: Double?, height H: Double?, slat w: Double, mode: SlatMode, edge: SlatEdge) -> PanelLayout {
        guard let W, let H else { return .fail(W ?? 0, H ?? 0, .missing) }
        guard ok(W, H, w) else { return .fail(W, H, .notPositive) }
        var n: Int
        switch mode {
        case .count(let k): n = k
        case .gap(let target):
            guard target >= 0 else { return .fail(W, H, .notPositive) }
            let ideal: Double
            switch edge {
            case .equal: ideal = (W - target) / (w + target)
            case .half: ideal = W / (w + target)
            case .flush: ideal = (W + target) / (w + target)
            }
            let low = edge == .flush ? 2 : 1
            let candidates = [Int(ideal.rounded(.down)), Int(ideal.rounded(.up))].map { max(low, $0) }
            n = candidates.filter { (slatGap(width: W, slat: w, count: $0, edge: edge) ?? -1) >= 0 }
                .min { abs(slatGap(width: W, slat: w, count: $0, edge: edge)! - target) < abs(slatGap(width: W, slat: w, count: $1, edge: edge)! - target) }
                ?? 0
        }
        guard let g = slatGap(width: W, slat: w, count: n, edge: edge), g >= 0 else { return .fail(W, H, .slatsDontFit) }
        var layout = PanelLayout(width: W, height: H)
        layout.clearSpacing = g
        layout.centres = g + w
        let first: Double = edge == .equal ? g : (edge == .half ? g / 2 : 0)
        var raw: [(name: String, length: Double, joint: String)] = []
        for i in 0..<n {
            layout.parts.append(PanelPart(kind: .slat, x: first + Double(i) * (w + g), y: 0, w: w, h: H, column: i))
            raw.append(("Slat", H, square))
        }
        layout.cuts = group(raw)
        for i in layout.parts.indices { layout.parts[i].letter = "A" }
        return layout
    }

    // MARK: Materials

    struct StockPlan: Equatable {
        var boards: [[Double]]
        var tooLong: [Double]
        var count: Int { boards.count }
    }

    /// Packs cut lengths into stock boards with the fewest boards possible, leaving a saw kerf between cuts.
    /// Quick packing first (longest first, into the fullest board it fits); if that might not be the minimum, a search
    /// tries for fewer boards. With the same count, the leftovers end up in as few boards as possible (bigger offcuts).
    /// Pieces longer than the stock are listed instead of being silently joined.
    static func stock(cuts: [PanelCut], stockLength L: Double, kerf: Double = 0.125, wastePercent: Double = 0) -> StockPlan? {
        guard L > 0, kerf >= 0 else { return nil }
        var pieces = cuts.flatMap { Array(repeating: $0.length, count: $0.count) }.sorted(by: >)
        let tooLong = pieces.filter { $0 > L + 1e-9 }
        pieces.removeAll { $0 > L + 1e-9 }
        // Each cut uses its length plus a kerf; a board holds L plus one kerf (the last cut needs none past the end).
        let cap = L + kerf
        var boards: [[Double]] = []
        var left: [Double] = []
        for p in pieces {
            let need = p + kerf
            // Best fit: the board with the least room that still takes it, so big leftovers stay usable.
            if let i = left.indices.filter({ left[$0] >= need - 1e-9 }).min(by: { left[$0] < left[$1] }) {
                boards[i].append(p)
                left[i] -= need
            } else {
                boards.append([p])
                left.append(cap - need)
            }
        }
        let total = pieces.reduce(0) { $0 + $1 + kerf }
        let lowest = Int((total / cap - 1e-9).rounded(.up))
        if boards.count > lowest, pieces.count <= 60, let better = fewestBoards(pieces, kerf: kerf, cap: cap, below: boards.count, atLeast: lowest) {
            boards = better
        }
        // Waste allowance: extra boards for the extra footage, rounded up.
        if wastePercent > 0, !boards.isEmpty {
            let extra = Int((Double(boards.count) * wastePercent / 100 - 1e-9).rounded(.up))
            boards += Array(repeating: [], count: max(0, extra))
        }
        return StockPlan(boards: boards, tooLong: tooLong)
    }

    /// Depth-first search for a packing with fewer boards than `below` (pieces sorted longest first). Gives up after a
    /// fixed amount of work, so a big job keeps the quick answer.
    private static func fewestBoards(_ pieces: [Double], kerf: Double, cap: Double, below: Int, atLeast: Int) -> [[Double]]? {
        var best: [[Double]]?
        var limit = below - 1
        var budget = 400_000
        while limit >= atLeast {
            var bins: [[Double]] = []
            var room: [Double] = []
            var found = false
            func place(_ k: Int) {
                if found || budget <= 0 { return }
                budget -= 1
                if k == pieces.count { found = true; return }
                let need = pieces[k] + kerf
                var tried = Set<Int>()
                for i in room.indices where room[i] >= need - 1e-9 {
                    // Boards with the same room left are interchangeable: try one of them.
                    let key = Int((room[i] * 1000).rounded())
                    if tried.contains(key) { continue }
                    tried.insert(key)
                    room[i] -= need; bins[i].append(pieces[k])
                    place(k + 1)
                    if found { return }
                    room[i] += need; bins[i].removeLast()
                }
                if bins.count < limit {
                    bins.append([pieces[k]]); room.append(cap - need)
                    place(k + 1)
                    if found { return }
                    bins.removeLast(); room.removeLast()
                }
            }
            place(0)
            guard found else { break }
            best = bins
            limit -= 1
        }
        return best
    }
}
