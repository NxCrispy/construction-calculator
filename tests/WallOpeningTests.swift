import Foundation

// Wall openings: the spec's worked examples (section 8) and acceptance tests (section 12).
func runWallOpeningTests() {
    // Top plate marks on a rake wall follow the slope: 16 in level is 16 × √(1 + (16/120)²) along a 96→112 in top.
    do {
        let rake = WallFraming.frame([WallPoint(x: 0, h: 96), WallPoint(x: 120, h: 112)], settings: FramingSettings())
        let k = (1 + (16.0 / 120) * (16.0 / 120)).squareRoot()
        check(abs(WallFraming.alongTop(rake, 16) - 16 * k) < 1e-9 && abs(WallFraming.alongTop(rake, 120) - 120 * k) < 1e-9,
              "wall: top plate marks along a rake")
    }
    do {
        let gable = WallFraming.frame([WallPoint(x: 0, h: 96), WallPoint(x: 60, h: 126), WallPoint(x: 120, h: 96)], settings: FramingSettings())
        let half = (60.0 * 60 + 30 * 30).squareRoot()
        check(abs(WallFraming.alongTop(gable, 120) - 2 * half) < 1e-9 && abs(WallFraming.alongTop(gable, 90) - (half + half / 2)) < 1e-9,
              "wall: top plate marks over a gable peak")
    }
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-6) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    var s = FramingSettings()          // 16 in OC, double top plate, single bottom plate
    s.studDepth = 5.5                   // 2×6
    let flat108 = WallFraming.rake(length: 144, low: 108, high: 108, highOnLeft: false)
    func window(_ change: (inout WallOpening) -> Void = { _ in }) -> WallOpening {
        var o = WallOpening(tag: "W01")
        o.exactRO = true
        o.roWidthEntered = 61.25
        o.roHeightEntered = 49.25
        o.position = 37
        o.headerDepth = 7.25
        change(&o)
        return o
    }
    func frame(_ o: WallOpening, _ st: FramingSettings? = nil, points: [WallPoint]? = nil) -> FramedWall {
        WallFraming.frame(points ?? flat108, settings: st ?? s, openings: [o])
    }
    func members(_ w: FramedWall, _ r: MemberRole) -> [WallMember] { w.members.filter { $0.role == r } }

    // Clearance: 60 × 48 unit + 1 1/4 total = 61 1/4 × 49 1/4; exact RO never gets more; width and height apart.
    var unit = WallOpening()
    unit.unitWidth = 60; unit.unitHeight = 48
    check(n(unit.roWidth, 61.25) && n(unit.roHeight, 49.25), "openings: 60 × 48 + 1 1/4 → 61 1/4 × 49 1/4")
    unit.clearanceHeight = 0.75
    check(n(unit.roWidth, 61.25) && n(unit.roHeight, 48.75), "openings: width and height clearances apart")
    let exact = window()
    check(n(exact.roWidth, 61.25) && n(exact.roHeight, 49.25), "openings: exact rough opening never gets clearance")

    // Section 8, header against the top plates, maximum height, one bottom flat between the jacks.
    let w = frame(window())
    guard let lo = w.openings.first else { check(false, "openings: section 8 frames"); return }
    check(n(lo.headerTop, 105) && n(lo.headerBottom, 97.75) && n(lo.roHead, 96.25) && n(lo.roBottom, 47), "openings: header 105 / 97 3/4, head 96 1/4, sill 47")
    check(members(w, .king).allSatisfy { n($0.length, 103.5) } && members(w, .king).count == 2, "openings: kings 103 1/2")
    let jacks = members(w, .jack)
    check(jacks.count == 2 && jacks.allSatisfy { n($0.length, 96.25) && n($0.top, lo.headerBottom) }, "openings: jacks 96 1/4, both touch the header")
    let header = members(w, .header).first
    check(n(header?.length, 64.25) && header?.pieces == 2 && n(header?.x, 35.5), "openings: header plies 64 1/4 over both jacks")
    let hf = members(w, .headFlat).first
    check(n(hf?.length, 61.25) && n(hf?.x, 37) && n(hf.map { $0.x + $0.width }, 98.25) && n(hf?.bottom, 96.25) && n(hf?.top, 97.75),
          "openings: head flat 61 1/4, strictly between the jacks")
    check(jacks.allSatisfy { j in hf.map { j.x + j.width <= $0.x + 1e-9 || j.x >= $0.x + $0.width - 1e-9 } ?? false },
          "openings: the flat never sits on a jack")
    check(n(members(w, .sill).first?.length, 61.25), "openings: sill 61 1/4")
    let lower = members(w, .lowerCripple)
    check(lower.count == 4 && lower.allSatisfy { n($0.length, 44) && n($0.short, 44) && $0.bevel == 0 }, "openings: four lower cripples, 44 square")
    check(lower.map(\.x) == [47.25, 63.25, 79.25, 95.25], "openings: cripples on the wall grid, edges 47 1/4, 63 1/4, 79 1/4, 95 1/4")
    check(members(w, .upperCripple).isEmpty && members(w, .infill).isEmpty, "openings: no upper cripples with the header against the plates")
    check(!w.studs.contains { $0.x < lo.zoneRight && $0.x + 1.5 > lo.zoneLeft }, "openings: no full studs through the opening")

    // Head fixed at 84, header follows the opening.
    let follows = frame(window { $0.heightMode = .head; $0.elevation = 84; $0.headerPlacement = .followsOpening })
    let f = follows.openings[0]
    check(n(f.headerBottom, 85.5) && n(f.headerTop, 92.75) && n(members(follows, .jack).first?.length, 84), "openings: head 84 → header 85 1/2, jack 84")
    let upper = members(follows, .upperCripple)
    check(upper.count == 4 && upper.allSatisfy { n($0.length, 12.25) } && upper.map(\.x) == [47.25, 63.25, 79.25, 95.25],
          "openings: upper cripples 12 1/4 on the grid")
    check(n(f.roBottom, 34.75) && members(follows, .lowerCripple).allSatisfy { n($0.length, 31.75) }, "openings: sill 34 3/4, cripples 31 3/4")
    let noFlat = frame(window { $0.heightMode = .head; $0.elevation = 84; $0.headerPlacement = .followsOpening; $0.headFlat = false })
    check(n(members(noFlat, .jack).first?.length, 82.5) && members(noFlat, .upperCripple).allSatisfy { n($0.length, 13.75) }
          && members(noFlat, .headFlat).isEmpty, "openings: no flat → jack 1 1/2 shorter, cripple 1 1/2 longer")
    let maxNoFlat = frame(window { $0.headFlat = false })
    check(n(maxNoFlat.openings[0].roHead - w.openings[0].roHead, 1.5), "openings: maximum height rises by the flat")
    // Raised header kept at the plates, opening lowered: jacks unchanged, infill between flat and header.
    let raised = frame(window { $0.heightMode = .head; $0.elevation = 84 })
    let infill = members(raised, .infill)
    check(n(members(raised, .jack).first?.length, 96.25) && n(raised.openings[0].infillHeight, 12.25), "openings: raised header, jacks still 96 1/4, infill 12 1/4")
    check(infill.count == 4 && infill.allSatisfy { n($0.bottom, 85.5) && n($0.top, 97.75) } && n(members(raised, .headFlat).first?.bottom, 84),
          "openings: infill from the head flat to the header, on the grid")
    let clash = frame(window { $0.heightMode = .head; $0.elevation = 97 })
    check(clash.openings[0].issues.contains(.tooTallForHeader), "openings: a fixed head above a fixed header is a conflict, not moved")
    let tooHigh = frame(window { $0.heightMode = .head; $0.elevation = 100; $0.headerPlacement = .followsOpening })
    check(tooHigh.openings[0].issues.contains(.headerAboveTop), "openings: header pushed into the plates flagged")

    // Continuous grid: never restarts at the opening.
    var r = s
    r.layoutFromRight = true
    let rev = frame(window(), r, points: WallFraming.rake(length: 150, low: 108, high: 108, highOnLeft: false))
    check(members(rev, .lowerCripple).map(\.centre) == [38, 54, 70, 86], "openings: layout from the right, cripples at 38, 54, 70, 86")
    var c8 = s
    c8.firstOffset = 8
    check(members(frame(window(), c8), .lowerCripple).map(\.centre) == [40, 56, 72, 88], "openings: carried-over layout")
    check(members(frame(window { $0.position = 40 }), .lowerCripple).map(\.centre) == [48, 64, 80, 96], "openings: moved opening, same grid")
    let changed = frame(window { $0.headerDepth = 9.25; $0.sills = 2 })
    check(members(changed, .lowerCripple).map(\.centre) == [48, 64, 80, 96], "openings: header and sill changes don't move cripples")
    for (sp, want) in [(12.0, [48.0, 60, 72, 84, 96]), (19.2, [38.4, 57.6, 76.8, 96]), (24, [48, 72, 96]), (20, [40, 60, 80])] {
        var g = s
        g.spacing = sp
        let got = members(frame(window(), g), .lowerCripple).map(\.centre)
        check(got.count == want.count && zip(got, want).allSatisfy { n($0, $1, 1e-9) }, "openings: \(sp) in grid → \(want)")
    }
    let collide = frame(window { $0.position = 35.5 })
    check(collide.openings[0].issues.contains(.collision(32)) && !collide.members.contains { $0.role == .support }, "openings: a mark beside the king is flagged, not moved")
    var sup = s
    sup.collisionSupports = true
    let supported = frame(window { $0.position = 35.5 }, sup)
    check(supported.members.contains { $0.role == .support && n($0.x, 31) }, "openings: support added beside the king only when asked")
    check(!frame(window { $0.position = 34.5 }).openings[0].issues.contains { if case .collision = $0 { return true }; return false },
          "openings: a mark inside the king isn't a collision")

    // Sloped sill: 3/8 drop across 5 1/2, the high (interior) point keeps the clear height.
    let sloped = frame(window { $0.sillDrop = 0.375 })
    let sl = sloped.openings[0]
    let sc = members(sloped, .lowerCripple)
    check(n(sl.bevel, 3.9005, 1e-4) && sc.allSatisfy { n($0.length, 44) && n($0.short, 43.625) && $0.bevelNote == .interiorLong },
          "openings: 3/8 drop → LP 44 interior, SP 43 5/8 exterior, 3.90°")
    check(n(sl.roHeight, 49.25) && n(sl.exteriorHeight, 49.625) && n(sl.roWidth, 61.25) && n(members(sloped, .header).first?.length, 64.25),
          "openings: RO kept at the high point, 49 5/8 outside, width and header unchanged")
    var mirrored = s
    mirrored.layoutFromRight = true
    check(members(frame(window { $0.sillDrop = 0.375 }, mirrored), .lowerCripple).allSatisfy { $0.bevelNote == .interiorLong },
          "openings: mirrored layout still drains outward")
    let neg = frame(window { $0.sillDrop = -0.5 })
    check(neg.openings[0].bevel == 0 && members(neg, .lowerCripple).allSatisfy { $0.length == $0.short }, "openings: no inward slope")
    let run35 = frame(window { $0.sillDrop = 0.375; $0.sillRun = 3.5 })
    check(n(run35.openings[0].bevel, 6.1155, 1e-4), "openings: 3/8 over 3 1/2 → 6.12°")
    let rigid = frame(window { $0.sillDrop = 0.375; $0.sillGeometry = .rigidBoard })
    let theta = atan(0.375 / 5.5)
    check(members(rigid, .lowerCripple).allSatisfy { n($0.length, 47 - 1.5 / cos(theta) - 1.5) && n($0.length - $0.short, 0.375) },
          "openings: rigid board uses t ÷ cos θ")
    let shim = frame(window { $0.sillDrop = 0.375; $0.sillMethod = .taperedShim })
    check(members(shim, .lowerCripple).allSatisfy { n($0.length, 43.625) && n($0.short, 43.625) } && !members(shim, .shim).isEmpty,
          "openings: tapered shim method, square cripples")
    let lowEdge = frame(window { $0.sillDrop = 0.375; $0.heightMode = .sill; $0.elevation = 34.375; $0.sillLowEdge = true })
    check(n(lowEdge.openings[0].roBottom, 34.75) && n(lowEdge.openings[0].roHead, 84), "openings: low-edge sill elevation → high edge + drop")
    var inside = s
    inside.exteriorWall = false
    check(frame(window { $0.sillDrop = 0.375 }, inside).openings[0].issues.contains(.slopedOnInteriorWall), "openings: sloped sill only on exterior walls")

    // Double sill, uneven packs, two bottom plates, doors.
    check(members(frame(window { $0.sills = 2 }), .lowerCripple).allSatisfy { n($0.length, 42.5) }, "openings: double sill → 42 1/2")
    let packs = frame(window { $0.jacksLeft = 2; $0.kingsRight = 2 })
    check(members(packs, .jack).count == 3 && members(packs, .king).count == 3 && n(members(packs, .header).first?.length, 65.75)
          && n(packs.openings[0].zoneLeft, 32.5) && n(packs.openings[0].zoneRight, 102.75), "openings: two jacks left, two kings right")
    var twoBottom = s
    twoBottom.bottomPlates = 2
    let tb = frame(window(), twoBottom)
    check(members(tb, .king).allSatisfy { n($0.length, 102) } && members(tb, .jack).allSatisfy { n($0.length, 94.75) }, "openings: two bottom plates")
    var door = WallOpening(tag: "D01", kind: .door)
    door.exactRO = true; door.roWidthEntered = 38; door.roHeightEntered = 82.5; door.position = 50
    let dw = frame(door)
    check(n(dw.openings[0].roBottom, 0) && n(dw.openings[0].roHead, 82.5) && members(dw, .sill).isEmpty && members(dw, .lowerCripple).isEmpty
          && members(dw, .jack).allSatisfy { n($0.length, 82.5 + 1.5 - 1.5) }, "openings: door from the subfloor, no sill")
    door.removePlate = false
    check(n(frame(door).openings[0].roBottom, 1.5), "openings: door on the plate")
    let two = WallFraming.frame(flat108, settings: s, openings: [window(), { var d = door; d.position = 90; return d }()])
    check(two.openings.allSatisfy { $0.issues.contains { if case .overlaps = $0 { return true }; return false } }, "openings: overlapping openings flagged")

    // Rake wall: a level header fits the low side; cripples above it follow the slope.
    let rake = WallFraming.frame(WallFraming.rake(length: 144, low: 108, high: 132, highOnLeft: false), settings: s, openings: [window()])
    let rl = rake.openings[0]
    check(n(rl.headerTop, WallFraming.studTop(rake, 35.5)), "openings: rake wall, header against the low side")
    check(members(rake, .upperCripple).allSatisfy { $0.bevelNote == .rakeLongRight } && !members(rake, .upperCripple).isEmpty
          && members(rake, .king).allSatisfy { $0.bevel > 0 }, "openings: rake wall cripples and kings cut to the slope")

    // Quick opening.
    let quickNo = WallFraming.quickOpening(window(), wallHeight: 108, settings: s, layoutReference: nil)
    check(quickNo.openings[0].issues.contains(.gridUnknown) && !quickNo.members.contains { $0.role == .lowerCripple }
          && n(quickNo.openings[0].lowerCripple?.long, 44), "openings: quick opening without layout → cripple length, count unknown")
    let quick = WallFraming.quickOpening(window(), wallHeight: 108, settings: s, layoutReference: 37)
    check(quick.members.filter { $0.role == .lowerCripple }.map(\.centre) == [48, 64, 80, 96] && quick.members.allSatisfy { $0.opening == "W01" },
          "openings: quick opening with the layout reference")

    // Materials: lumber sizes kept apart, kerf counted, plates over stock length.
    let mats = WallFraming.materials(w.members, studStocks: [92.625, 104.625], longStocks: [96, 120, 144, 192])
    check(Set(mats.map(\.stock)) == ["2×6", "2×6 plate", "2×8 header"], "openings: studs, plates and headers ordered apart")
    check(mats.first { $0.stock == "2×8 header" }?.pieces == 2, "openings: one header line per ply")
    let pair = RoofCutList.pack([(47.9, "a"), (47.9, "b")], stocks: [96], kerf: 0.125).0.count
    let tight = RoofCutList.pack([(48, "a"), (48, "b")], stocks: [96], kerf: 0.125).0.count
    check(pair == 1 && tight == 2, "openings: the saw kerf is counted")
    let sh = WallFraming.sheathing(w)
    check(sh.sheets == 6 && sh.net < sh.gross, "openings: sheathing by columns, the opening doesn't take a sheet off")
    check(WallFraming.groups(w.members).reduce(0) { $0 + $1.count } == w.members.reduce(0) { $0 + $1.pieces }, "openings: cut list, drawing and totals from the same pieces")
    let marks = WallFraming.marks(w)
    check(marks.contains { $0.symbol == "J" && n($0.near, 35.5) } && marks.contains { $0.symbol == "C" && n($0.near, 47.25) }, "openings: plate marks for jacks and cripples")

    // Saved openings come back the same (and old data without new fields still loads).
    let saved = window { $0.sillDrop = 0.375 }
    let data = try? JSONEncoder().encode(saved)
    let back = data.flatMap { try? JSONDecoder().decode(WallOpening.self, from: $0) }
    check(back == saved && (try? JSONDecoder().decode(WallOpening.self, from: Data("{\"tag\":\"W09\"}".utf8)))?.tag == "W09",
          "openings: save and reload")
    check(WallOpening.nextTag(.window, in: [window()]) == "W02" && WallOpening.nextTag(.door, in: [window()]) == "D01", "openings: W01, W02, D01 tags")
    // The walls without openings frame exactly as before.
    check(WallFraming.frame(flat108, settings: s, openings: []).studs.count == WallFraming.frame(flat108, settings: s).studs.count, "openings: no openings, same wall")
}

// Window schedules: written sizes only, rough opening vs unit vs nominal kept apart, tags counted once.
func runWindowScheduleTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-6) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    let lines: [(text: String, page: Int)] = [
        ("WINDOW SCHEDULE", 1),
        ("W01   60\" x 48\"   ACTUAL UNIT", 1),
        ("W02   36 1/2 x 48 1/2   R.O.", 1),
        ("W-3   3050   CASEMENT", 1),
        ("W4    36 x 48  QTY 2", 1),
        ("D1    3'-0\" x 6'-8\"", 1),
        ("W01   60 x 48", 2),
        ("W02   36 x 48 1/2   R.O.", 3),
        ("W05   1524 x 1219", 3),
    ]
    let rows = WindowSchedule.parse(lines)
    let by = Dictionary(uniqueKeysWithValues: rows.map { ($0.tag, $0) })
    check(rows.count == 6, "schedule: six openings, W01 seen twice counted once")
    check(by["W01"]?.kind == .unit && n(by["W01"]?.width, 60) && n(by["W01"]?.height, 48), "schedule: W01 actual unit 60 × 48")
    check(by["W02"]?.kind == .roughOpening && n(by["W02"]?.width, 36.5) && n(by["W02"]?.height, 48.5), "schedule: W02 rough opening 36 1/2 × 48 1/2")
    check(by["W02"]?.conflict != nil && by["W01"]?.conflict == nil, "schedule: a different size for the same tag is a conflict")
    check(by["W03"]?.kind == .nominal && n(by["W03"]?.width, 36) && n(by["W03"]?.height, 60), "schedule: 3050 is nominal, never a rough opening")
    check(by["W04"]?.quantity == 2 && by["W04"]?.kind == .unknown, "schedule: quantity 2, size type not stated")
    check(by["D01"].map { n($0.width, 36) && n($0.height, 80) } == true, "schedule: door 3'-0\" × 6'-8\" in inches")
    check(by["W05"]?.assumedMetric == true && n(by["W05"]?.width, 60), "schedule: bare 1524 × 1219 read as mm, flagged")
    check(by["W01"]?.source.contains("ACTUAL UNIT") == true && by["W01"]?.page == 1, "schedule: keeps the literal text and page")
    let roOnly = WindowSchedule.parse([("ROUGH OPENING SCHEDULE", 1), ("W07 36 x 48", 1)])
    check(roOnly.first?.kind == .roughOpening, "schedule: a rough opening schedule heading applies to its rows")
    check(WindowSchedule.parse([("NOTES: SEE DETAIL 3", 1)]).isEmpty, "schedule: no invented openings")
}
