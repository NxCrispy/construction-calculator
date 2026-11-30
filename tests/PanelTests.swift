import Foundation

// Wall panel engine checks (the spec's tests A and B plus edge cases).
func runPanelTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-6) -> Bool { a.map { abs($0 - b) < tol } ?? false }

    // A — unequal picture frames 1:3:1
    let a = PanelCalc.pictureFrames(width: 144, height: 96, columns: [1, 3, 1], rows: [1], hGap: 3, vGap: 3, margins: .all(12))
    let w = a.openings.map(\.w)
    check(a.isValid && w.count == 3 && n(w[0], 22.8) && n(w[1], 68.4) && n(w[2], 22.8), "panels A: 22.8, 68.4, 22.8")
    check(n(a.openings[0].h, 72) && a.openings.count == 3 && a.pieces == 12, "panels A: 72 high, 3 frames, 12 pieces")
    check(n(a.linear / 12, 55), "panels A: 55 linear feet")
    check(a.cuts.allSatisfy { $0.joint == PanelCalc.miter }, "panels A: miters, long point")
    check(n(a.openings[1].x, 12 + 22.8 + 3) && n(a.openings[2].x + a.openings[2].w, 132), "panels A: positions close at the right margin")
    let am = PanelCalc.pictureFrames(width: 144, height: 96, columns: [1, 3, 1], rows: [1], hGap: 3, vGap: 3, margins: .all(12), moulding: 2)
    check(n(am.openings[0].w, 22.8) && n(am.openings[0].inner?.w, 18.8) && n(am.openings[0].inner?.h, 68), "panels A: moulding doesn't shrink the outside")
    check(PanelCalc.pictureFrames(width: 144, height: 96, columns: [1], rows: [1], hGap: 3, vGap: 3, margins: .all(12), moulding: 40).issues
          == [.mouldingTooWide], "panels: moulding too wide")
    check(PanelCalc.pictureFrames(width: 144, height: 96, columns: [1], rows: [1], hGap: 3, vGap: 3, margins: .all(80)).issues
          == [.marginsTooBig], "panels: margins too big")
    let uneven = PanelCalc.pictureFrames(width: 144, height: 96, columns: [1], rows: [3, 1], hGap: 3, vGap: 4,
                                        margins: PanelMargins(left: 6, right: 10, top: 8, bottom: 12), rowColumns: [[1, 1], [1, 1, 1]])
    check(uneven.isValid && uneven.openings.count == 5 && n(uneven.openings[0].h, 54) && n(uneven.openings[2].h, 18)
          && n(uneven.openings[2].y, 12) && n(uneven.openings[0].y + uneven.openings[0].h, 88), "panels: unequal margins, 2 over 3, rows 3:1")

    // B — shared trim grid, continuous rails
    let b = PanelCalc.grid(width: 144, height: 96, columns: [1, 1, 1], rows: [1, 1], stile: 3, rail: 3)
    check(b.isValid && b.openings.count == 6 && n(b.openings[0].w, 44) && n(b.openings[0].h, 43.5), "panels B: 6 openings 44 × 43 1/2")
    let rails = b.cuts.first { $0.name == "Rail" }, stiles = b.cuts.first { $0.name == "Stile" }
    check(rails?.count == 3 && n(rails?.length, 144) && stiles?.count == 8 && n(stiles?.length, 43.5), "panels B: 3 rails at 144, 8 stiles at 43 1/2")
    check(n(b.linear / 12, 65), "panels B: 65 linear feet")
    let bs = PanelCalc.grid(width: 144, height: 96, columns: [1, 1, 1], rows: [1, 1], stile: 3, rail: 3, continuous: .stiles)
    let bsR = bs.cuts.first { $0.name == "Rail" }, bsS = bs.cuts.first { $0.name == "Stile" }
    check(bsS?.count == 4 && n(bsS?.length, 96) && bsR?.count == 9 && n(bsR?.length, 44) && n(bs.openings[0].w, 44), "panels B: stiles continuous")
    let noBottom = PanelCalc.grid(width: 144, height: 96, columns: [1, 1, 1], rows: [1, 1], stile: 3, rail: 3,
                                  edges: PanelCalc.Edges(top: true, bottom: false, left: true, right: true))
    check(n(noBottom.openings[0].h, 45) && noBottom.cuts.first { $0.name == "Rail" }?.count == 2, "panels B: baseboard replaces the bottom rail")
    let mixed = PanelCalc.grid(width: 144, height: 96, columns: [1, 1, 1], rows: [1, 1], stile: 2.5, rail: 4)
    check(n(mixed.openings[0].w, (144 - 10) / 3) && n(mixed.openings[0].h, 42), "panels: different rail and stile widths")
    check(PanelCalc.grid(width: 10, height: 96, columns: [1, 1, 1], rows: [1], stile: 3, rail: 3).issues == [.trimTooWide], "panels: trim too wide")

    // Board and batten
    let bb = PanelCalc.boardAndBatten(width: 144, height: 96, batten: 3, mode: .spacing(16), topRail: 3.5, bottomRail: 5.5)
    check(bb.isValid && n(bb.clearSpacing, (144 - 3 * 8) / 7) && n(bb.centres, 120.0 / 7 + 3), "board and batten: 7 spaces at 17 1/7 clear")
    check(bb.parts.filter { $0.kind == .batten }.count == 8 && n(bb.parts.first { $0.kind == .batten }?.h, 87), "board and batten: 8 battens 87 long")
    let bbq = PanelCalc.boardAndBatten(width: 144, height: 96, batten: 3, mode: .spaces(6), sideBattens: false)
    check(n(bbq.clearSpacing, 129.0 / 6) && bbq.parts.count == 5, "board and batten: 6 spaces, no side battens")

    // Slats
    let eq = PanelCalc.slats(width: 120, height: 96, slat: 1.5, mode: .gap(0.75), edge: .equal)
    check(eq.isValid && eq.parts.count == 53 && n(eq.clearSpacing, (120 - 53 * 1.5) / 54), "slats: equal gaps, closest count")
    let last = eq.parts.last!
    check(n(120 - (last.x + last.w), eq.clearSpacing!), "slats: last gap equals the others")
    let flush = PanelCalc.slats(width: 120, height: 96, slat: 1.5, mode: .count(10), edge: .flush)
    check(n(flush.parts.first?.x, 0) && n((flush.parts.last?.x ?? 0) + 1.5, 120), "slats: flush with both edges")
    let half = PanelCalc.slats(width: 120, height: 96, slat: 1.5, mode: .count(10), edge: .half)
    check(n(half.parts.first?.x, 5.25) && n(half.clearSpacing, 10.5), "slats: half gaps at the edges")
    check(PanelCalc.slats(width: 10, height: 96, slat: 1.5, mode: .count(10), edge: .equal).issues == [.slatsDontFit], "slats: too many")

    // Stock
    let plan = PanelCalc.stock(cuts: b.cuts, stockLength: 144, kerf: 0.125)!
    check(plan.count == 6 && plan.tooLong.isEmpty, "stock: 3 rails + 8 stiles on 12 ft boards = 6")
    let short = PanelCalc.stock(cuts: b.cuts, stockLength: 96)!
    check(short.tooLong.count == 3, "stock: rails longer than 8 ft are flagged")
    // Longest-first packing needs 4 boards here (5+5, 4+4, 3+3+3, 3); the fewest is 3 (5+5, 4+3+3, 4+3+3).
    let tricky = [5.0, 4, 3].map { PanelCut(letter: "A", name: "Piece", length: $0, count: $0 == 3 ? 4 : 2, joint: "") }
    let best = PanelCalc.stock(cuts: tricky, stockLength: 10, kerf: 0)!
    check(best.count == 3 && best.boards.allSatisfy { $0.reduce(0, +) <= 10 + 1e-9 }, "stock: fewest boards, not just longest first")
    check(best.boards.flatMap { $0 }.count == 8, "stock: every cut placed once")
    // With a kerf, two 48" pieces don't come out of one 96" board.
    check(PanelCalc.stock(cuts: [PanelCut(letter: "A", name: "P", length: 48, count: 2, joint: "")], stockLength: 96)!.count == 2,
          "stock: the saw kerf counts")
    // Positions come from exact numbers (no rounding build-up).
    let many = PanelCalc.pictureFrames(width: 145, height: 96, columns: Array(repeating: 1, count: 7), rows: [1], hGap: 3, vGap: 3, margins: .all(5))
    check(n((many.openings.last?.x ?? 0) + (many.openings.last?.w ?? 0), 140, 1e-9), "panels: seven frames close exactly at the margin")
}
