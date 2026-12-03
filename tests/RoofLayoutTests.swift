import Foundation

// Phase 3 checks: sheathing layout, metal panels and the takeoff. Expected values worked out by hand
// (reference image 11: a 24' × 12' plane at 16" o.c. takes 8 full panels + 2 halves = 9 sheets).
func runRoofLayoutTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-3) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    let d = FramingDetail()

    // A flat 24' × 12' plane (single slope at 0/12), rafters 16" o.c. from the end.
    var sh = RoofInputs(); sh.template = .shed; sh.length = 288; sh.width = 144; sh.pitch = 0
    let flat = RoofModel.make(sh).0!
    let ff = RoofFraming.make(flat, d)
    var tight = SheathingSettings(); tight.gap = 0; tight.kerf = 0
    if let l = SheathingLayout.make(flat, framing: ff, rafterThickness: 1.5, spacing: 16, tight) {
        check(l.fullPanels == 8 && l.cutPieces == 2 && l.sheets == 9, "sheathing: 8 full + 2 halves = 9 sheets")
        check(l.unsupportedCount == 0, "sheathing: every end joint on a rafter")
        check(n(l.pieces.reduce(0) { $0 + $1.area }, 288 * 144, 1e-6), "sheathing: pieces cover the plane exactly")
    } else { check(false, "sheathing: layout builds") }
    // With 1/8" gaps and kerf: joints stay on the rafters, the two halves still come from one sheet.
    if let l = SheathingLayout.make(flat, framing: ff, rafterThickness: 1.5, spacing: 16, SheathingSettings()) {
        check(l.fullPanels == 8 && l.sheets == 9 && l.unsupportedCount == 0, "sheathing: gaps and kerf, still 9 sheets")
    }

    // Regular hip 40 × 24, 6/12: pieces tile every plane, joints on the jacks and commons.
    var h = RoofInputs(); h.template = .hip; h.length = 480; h.width = 288; h.pitch = 6
    let hm = RoofModel.make(h).0!
    let hl = SheathingLayout.make(hm, framing: RoofFraming.make(hm, d), rafterThickness: 1.5, spacing: 16, tight)!
    check(n(hl.pieces.reduce(0) { $0 + $1.area }, hm.totalArea, 1e-2), "sheathing: hip pieces cover the roof exactly")
    check(hl.unsupportedCount == 0, "sheathing: hip joints on rafters at 16\"")
    check(hl.sheets >= Int((hm.totalArea / (48 * 96)).rounded(.up)) && hl.shared > 0, "sheathing: hip sheets at least the area minimum, offcuts reused")
    // Rafters at 20" can't catch 8' joints: flagged.
    var d20 = d; d20.spacing = 20
    let l20 = SheathingLayout.make(flat, framing: RoofFraming.make(flat, d20), rafterThickness: 1.5, spacing: 20, tight)!
    check(l20.unsupportedCount > 0, "sheathing: joints off the rafters flagged")

    // Two slanted row ends from one sheet: 40" and 30" at the bottom, 20" and 10" at the top fit in 96".
    let s = SheathingSettings()
    func piece(_ id: String, _ wb: Double, _ wt: Double) -> SheathingPiece {
        SheathingPiece(id: id, plane: "A", row: 1, column: 1, rect: (0, wb, 0, 48), shape: [(0, 0), (wb, 0), (wt, 48), (0, 48)], full: false, aroundOpening: false)
    }
    check(SheathingLayout.pack([piece("a", 40, 20), piece("b", 30, 10)], s) == (1, 2), "sheathing: slanted ends share a sheet turned end for end")
    check(SheathingLayout.pack([piece("a", 90, 70), piece("b", 60, 40)], s).0 == 2, "sheathing: too wide to share")
    // Hip-end triangles from two different planes, 48" at the base, nest one up and one down in one sheet.
    func tri(_ id: String, _ plane: String) -> SheathingPiece {
        SheathingPiece(id: id, plane: plane, row: 1, column: 1, rect: (0, 48, 0, 30), shape: [(0, 0), (48, 0), (24, 30)], full: false, aroundOpening: false)
    }
    check(SheathingLayout.pack([tri("a", "C"), tri("b", "D")], s) == (1, 2), "sheathing: triangles from two planes share a sheet")
    // Both ends slanted (a parallelogram) pairs with a row end.
    let para = SheathingPiece(id: "p", plane: "B", row: 2, column: 1, rect: (0, 50, 0, 48), shape: [(0, 0), (30, 0), (50, 48), (20, 48)], full: false, aroundOpening: false)
    check(SheathingLayout.pack([para, piece("e", 40, 20)], s) == (1, 2), "sheathing: a piece slanted both ends pairs too")

    // Metal: 36" coverage on the flat plane, 8 panels of 12'; runs over the maximum split with an end lap.
    var ms = MetalSettings(); ms.maxLength = 480
    check(MetalLayout.make(flat, ms)?.count == 8 && n(MetalLayout.make(flat, ms)?.panels.first?.length, 144), "metal: 8 panels of 12'")
    ms.maxLength = 100
    let split = MetalLayout.make(flat, ms)!
    check(split.count == 16 && n(split.panels[0].pieces.first, 75), "metal: 12' runs in two 75\" panels with a 6\" lap")
    ms.maxLength = 480
    check(n(MetalLayout.make(hm, ms)?.panels.first?.length, 36 * 1.25.squareRoot()), "metal: hip end panel cut to the hip line")

    // Takeoff on the 24 × 40 gable, 6/12.
    var g = RoofInputs(); g.length = 480; g.width = 288; g.pitch = 6
    let gm = RoofModel.make(g).0!
    var t = RoofTakeoffSettings()
    t.iceWater = true; t.ridgeVent = true
    let tk = RoofTakeoff.make(gm, t)
    func q(_ id: String) -> Int? { tk.lines.first { $0.id == id }?.quantity }
    check(q("sheathing") == 37 && q("shingles") == 36, "takeoff: 37 sheets, 36 bundles")
    check(q("underlayment") == 5, "takeoff: underlayment 5 rolls (3' × 100', 4\" head lap, 6\" end lap)")
    check(q("icewater") == 2, "takeoff: ice & water 3' up both eaves, 2 rolls")
    check(q("ridgevent") == 10, "takeoff: ridge vent 40' less 6\" each end, 4' pieces")
    t.soffit = true; t.soffitPanel = 12 * 144
    g.eave1 = 18; g.eave2 = 18
    check(RoofTakeoff.make(RoofModel.make(g).0!, t).lines.first { $0.id == "soffit" }?.quantity == 10, "takeoff: soffit under 18\" eaves, 10 panels")

    // Openings come off the area, and only where they're on the roof.
    var o = RoofInputs(); o.length = 480; o.width = 288; o.pitch = 6
    o.openings = [RoofOpening(plane: "A", width: 30, height: 48, fromLeft: 100, fromEave: 40)]
    let om = RoofModel.make(o).0!
    check(n(om.netArea, om.totalArea - 1440), "takeoff: skylight off the area")
    o.openings[0].fromLeft = 470
    check(n(RoofModel.make(o).0!.openingArea, 10 * 48), "takeoff: opening past the edge only counts what's on the roof")

    // Prices.
    let cost = RoofTakeoff.cost(tk.lines, prices: ["sheathing": 20], tax: 15)
    check(n(cost?.subtotal, 740) && n(cost?.total, 851), "takeoff: price × quantity + tax")
    check(RoofTakeoff.cost(tk.lines, prices: [:], tax: 15) == nil, "takeoff: no prices, no total")
}

// Trim editor: changing a corner moves the shorter side.
func runTrimAnchorTests() {
    var p = TrimProfile()
    p.segments = [TrimSegment(length: 1), TrimSegment(length: 1.25, bend: TrimBend(included: 60, turn: .right)),
                  TrimSegment(length: 3, bend: TrimBend(included: 60, turn: .left))]
    check(p.resolve(.auto, section: 1, bend: true) == .end, "trim anchor: corner by a 1\" flap moves the flap")
    check(p.resolve(.auto, section: 2, bend: true) == .end, "trim anchor: 2 1/4\" before the corner, 3\" after: the 3\" stays put")
    check(p.resolve(.start, section: 1, bend: true) == .start, "trim anchor: a chosen side is kept")
    let g0 = TrimGeometry(p, thickness: 0, radius: 0)
    var q = p
    q.setBend(1, TrimBend(included: 0, turn: .right), anchor: .auto)
    let g1 = TrimGeometry(q, thickness: 0, radius: 0)
    check((g1.points.last! - g0.points.last!).length < 1e-9, "trim anchor: folding the flap leaves the rest of the trim where it was")
}
