import Foundation

// Trim Designer engine tests. Compiled together with tests/main.swift and run on the Mac build machine.

private func same(_ a: Vec2, _ b: Vec2, _ tol: Double = 1e-6) -> Bool { abs(a.x - b.x) < tol && abs(a.y - b.y) < tol }
private func approx(_ a: Double?, _ b: Double, _ tol: Double = 1e-6) -> Bool { a.map { abs($0 - b) < tol } ?? false }

private func profile(_ heading: Double, _ parts: [(Double, Double, TrimTurn)], face: TrimFace? = .a) -> TrimProfile {
    var p = TrimProfile()
    p.heading = heading
    for (k, part) in parts.enumerated() {
        p.segments.append(TrimSegment(length: part.0, bend: k == 0 ? nil : TrimBend(included: part.1, turn: part.2)))
    }
    p.finishedFace = face
    return p
}

/// For each bend (in walking order): is the finish on the outside (convex side) of that corner?
/// Worked out from the actual geometry, not from the stored flags.
private func finishOutside(_ p: TrimProfile) -> [Bool] {
    let g = TrimGeometry(p, thickness: 0.032)
    guard let face = p.finishedFace else { return [] }
    var out: [Bool] = []
    for i in 1..<max(1, p.segments.count) {
        let d1 = Vec2.unit(degrees: g.directions[i - 1]), d2 = Vec2.unit(degrees: g.directions[i])
        guard (d2 - d1).length > 1e-9 else { continue }
        let normal = face == .a ? d1.leftNormal : -d1.leftNormal
        out.append(normal.dot(d2 - d1) < 0)
    }
    return out
}

/// Where the finish sits physically: the finished-side offset points of the whole shape, as a set
/// independent of walking direction (rounded so they can be compared).
private func finishPoints(_ p: TrimProfile) -> Set<String> {
    let g = TrimGeometry(p, thickness: 0.032)
    guard let face = p.finishedFace else { return [] }
    let side = TrimGeometry.offset(g.points, by: face == .a ? 0.05 : -0.05)
    func r(_ v: Double) -> Double { (v * 10_000).rounded() / 10_000 + 0.0 }
    return Set(side.map { String(format: "%.4f,%.4f", r($0.x), r($0.y)) })
}

func runTrimTests() {
    print("— Trim Designer —")

    // Profiles
    var strip = profile(0, [(6, 0, .left)])
    var g = TrimGeometry(strip, thickness: nil)
    check(g.points.count == 2 && same(g.points[1], Vec2(x: 6, y: 0)), "trim: straight strip")

    let l = TrimTemplate.lFlashing.profile
    g = TrimGeometry(l, thickness: nil)
    check(same(g.points[1], Vec2(x: 0, y: -4)) && same(g.points[2], Vec2(x: 3, y: -4)), "trim: L profile corners")

    let z = TrimTemplate.zFlashing.profile
    g = TrimGeometry(z, thickness: nil)
    check(approx(g.directions[0], 90) && approx(g.directions[1], 0) && approx(g.directions[2], 90), "trim: Z profile, opposite bend directions")

    let u = TrimTemplate.uChannel.profile
    g = TrimGeometry(u, thickness: nil)
    check(same(g.points[3], Vec2(x: 1.5, y: 0)), "trim: U channel closes level")

    g = TrimGeometry(TrimTemplate.jChannel.profile, thickness: nil)
    check(same(g.points[3], Vec2(x: 0.75, y: -1.0)), "trim: J channel")

    let cap = TrimTemplate.parapetCap.profile
    g = TrimGeometry(cap, thickness: 0.032)
    check(g.startHem.count > 2 && g.endHem.count > 2, "trim: parapet cap has hems at both ends")
    check(same(g.endHem.last!, Vec2(x: 9.968 - 0.032, y: -1 + 0.5)), "trim: closed hem folds inward, tight (one thickness)")
    check(!TrimValidation.crossings(g), "trim: closed hem touching its flange is not a self-intersection")

    let p92 = profile(0, [(2, 0, .left), (3, 92, .left)])
    g = TrimGeometry(p92, thickness: nil)
    check(approx(g.directions[1], 88) && approx(p92.segments[1].bend?.fromFlat, 88), "trim: 92° included = 88° from flat")

    let acute = profile(0, [(2, 0, .left), (2, 30, .left)])
    g = TrimGeometry(acute, thickness: nil)
    check(approx(g.directions[1], 150), "trim: acute 30° bend")
    let obtuse = profile(0, [(2, 0, .left), (2, 150, .right)])
    g = TrimGeometry(obtuse, thickness: nil)
    check(approx(g.directions[1], -30), "trim: obtuse 150° bend, clockwise")

    let multi = profile(0, [(1, 0, .left), (2, 90, .left), (1, 135, .right), (0.5, 45, .left), (3, 120, .right)])
    g = TrimGeometry(multi, thickness: nil)
    check(g.points.count == 6 && approx(g.directions[4], 0 + 90 - 45 + 135 - 60), "trim: multiple custom bends")

    // Measurement references (thickness 0.032, 90°)
    var ref = profile(0, [(2, 0, .left), (3.5, 90, .left)])
    g = TrimGeometry(ref, thickness: 0.032)
    check(approx(g.centerLengths[0], 1.984) && approx(g.length(of: 0, as: .inside), 1.968) && approx(g.length(of: 0, as: .outside), 2),
          "trim: outside → centreline → inside")
    ref.reference = .inside
    g = TrimGeometry(ref, thickness: 0.032)
    check(approx(g.length(of: 0, as: .outside), 2.032), "trim: inside 2\" = outside 2.032\" at 0.032\"")
    g = TrimGeometry(profile(0, [(2, 0, .left), (3.5, 90, .left)]), thickness: 0.032, radius: 0.04)
    check(approx(g.length(of: 0, as: .tangent), 2 - 0.072), "trim: tangent length = outside − (R + T)·tan(θ/2)")
    let proj = TrimGeometry(profile(30, [(2, 0, .left)]), thickness: nil).projection(of: 0)
    check(approx(proj.horizontal, 2 * cos(.pi / 6)) && approx(proj.vertical, 1), "trim: angled section projections")

    // Editing
    var e = TrimTemplate.lFlashing.profile
    e.setLength(0, to: 5)
    g = TrimGeometry(e, thickness: nil)
    check(same(g.points[0], .zero) && same(g.points[2], Vec2(x: 3, y: -5)), "trim: edit length, start anchored")
    e = TrimTemplate.lFlashing.profile
    e.setLength(0, to: 5, anchor: .end)
    g = TrimGeometry(e, thickness: nil)
    check(same(g.points[1], Vec2(x: 0, y: -4)) && same(g.points[0], Vec2(x: 0, y: 1)), "trim: edit length, end anchored")
    e = TrimTemplate.lFlashing.profile
    e.setBend(1, TrimBend(included: 135, turn: .left))
    g = TrimGeometry(e, thickness: nil)
    check(approx(g.directions[1], -45), "trim: change an angle")
    e = TrimTemplate.lFlashing.profile
    e.setBend(1, TrimBend(included: 135, turn: .left), anchor: .end)
    g = TrimGeometry(e, thickness: nil)
    check(approx(g.directions[1], 0) && same(g.points[1], Vec2(x: 0, y: -4)), "trim: change an angle keeping the far side")
    e = TrimTemplate.lFlashing.profile
    e.append(length: 1, bend: TrimBend(included: 90, turn: .left))
    e.prepend(length: 1, bend: TrimBend(included: 90, turn: .right))
    g = TrimGeometry(e, thickness: nil)
    check(e.segments.count == 4 && same(g.points[1], .zero) && same(g.points[4], Vec2(x: 3, y: -3)), "trim: add sections at both ends")
    e.split(1)
    check(e.segments.count == 5 && approx(e.segments[1].length, 2) && e.segments[2].bend?.included == 180, "trim: split a section")
    e.delete(2)
    g = TrimGeometry(e, thickness: nil)
    check(e.segments.count == 4 && same(g.points[4], Vec2(x: 3, y: -1)), "trim: delete closes the gap, directions kept")
    e.insert(after: 0, length: 0.5, bend: TrimBend(included: 90, turn: .left))
    check(e.segments.count == 5, "trim: insert a section")

    // Transforms keep the finish on the same physical surface
    for template in [TrimTemplate.lFlashing, .zFlashing, .parapetCap, .hatChannel, .windowSill] {
        let base = template.profile
        let name = TrimNames.template(template, .en)
        var m = base; m.mirror()
        check(finishOutside(m) == finishOutside(base) && m.finishedFace != base.finishedFace, "trim finish: mirror keeps the finished surface (\(name))")
        var r = base; r.rotate(by: 90)
        check(finishOutside(r) == finishOutside(base), "trim finish: rotate (\(name))")
        var v = base; v.reverse(thickness: 0.032)
        check(finishOutside(v) == finishOutside(base).reversed() && finishPoints(v) == finishPoints(base), "trim finish: reverse keeps the same side (\(name))")
        var s = base; s.switchFace()
        check(finishOutside(s) == finishOutside(base).map { !$0 }, "trim finish: switch face moves it (\(name))")
        var twice = base; twice.mirror(); twice.mirror()
        check(finishPoints(twice) == finishPoints(base), "trim finish: mirror twice is the original (\(name))")
        var vg = base; vg.reverse(thickness: 0.032)
        let a = TrimGeometry(base, thickness: 0.032), b = TrimGeometry(vg, thickness: 0.032)
        check(same(a.points.first!, b.points.last!) && same(a.points.last!, b.points.first!), "trim: reverse walks the same shape (\(name))")
    }
    var hemFlip = TrimTemplate.parapetCap.profile
    let tipBefore = TrimGeometry(hemFlip, thickness: 0.032).endHem.last!
    hemFlip.reverse(thickness: 0.032)
    check(same(TrimGeometry(hemFlip, thickness: 0.032).startHem.last!, tipBefore), "trim: reverse keeps hems folding the same way")

    // Hems
    var h = profile(0, [(3, 0, .left)])
    h.endHem = TrimHem(type: .open, length: 0.5, gap: 0.125, toward: .a)
    g = TrimGeometry(h, thickness: 0.032)
    check(same(g.endHem.last!, Vec2(x: 2.5, y: 0.157)), "trim: open hem opening = gap + thickness")
    h.endHem = TrimHem(type: .angledReturn, length: 1, included: 45, toward: .b)
    g = TrimGeometry(h, thickness: 0.032)
    check(same(g.endHem.last!, Vec2(x: 3 - cos(.pi / 4), y: -sin(.pi / 4))), "trim: angled return")
    h.endHem = TrimHem(type: .doubleFold, length: 0.5, toward: .a)
    g = TrimGeometry(h, thickness: 0.032)
    check(same(g.endHem.last!, Vec2(x: 3, y: 0.064)), "trim: double fold")
    h.startHem = TrimHem(type: .closed, length: 0.5, toward: .a)
    g = TrimGeometry(h, thickness: 0.032)
    check(same(g.startHem.last!, Vec2(x: 0.5, y: 0.032)), "trim: hem at the start folds toward face A")

    // Self-intersection
    let crossing = profile(0, [(4, 0, .left), (2, 90, .left), (2, 90, .left), (3, 90, .left)])
    let crossItem = TrimItem(profile: crossing)
    check(TrimValidation.crossings(TrimGeometry(crossing, thickness: nil)), "trim: self-intersecting profile found")
    check(TrimValidation.status(TrimValidation.check(crossItem)) == .invalid, "trim: crossing profile is invalid")

    // Validation states
    var ready = TrimItem(profile: TrimTemplate.lFlashing.profile)
    ready.material.thickness = 0.032
    ready.quantity.runs = [TrimRun(groups: [PieceGroup(count: 12, length: 120)])]
    check(TrimValidation.status(TrimValidation.check(ready)) == .ready, "trim: complete trim is ready for quotation")
    var review = ready
    review.profile.finishedFace = nil
    check(TrimValidation.status(TrimValidation.check(review)) == .review, "trim: no finished face → review required")
    var bad = ready
    bad.profile.segments[1].length = 0
    check(TrimValidation.status(TrimValidation.check(bad)) == .invalid, "trim: zero-length section → invalid")
    bad = ready
    bad.profile.segments[1].length = -2
    check(TrimValidation.check(bad).contains { $0.target == .segment(1) }, "trim: negative length points at its section")
    bad = ready
    bad.profile.segments[1].bend?.included = -5
    check(TrimValidation.status(TrimValidation.check(bad)) == .invalid, "trim: negative angle → invalid")
    bad = ready
    bad.quantity.overlap = 130
    check(TrimValidation.status(TrimValidation.check(bad)) == .invalid, "trim: overlap longer than pieces → invalid")
    var shortFlange = TrimItem(profile: profile(0, [(0.25, 0, .left), (1, 90, .left)]))
    shortFlange.fabrication.minFlange = 0.375
    check(TrimValidation.check(shortFlange).contains { $0.target == .segment(0) }, "trim: short flange against shop minimum")

    // Fabrication (spec test case)
    let ba = TrimFabrication.bendAllowance(angle: 90, radius: 0.04, kFactor: 0.4, thickness: 0.032)
    let ossb = TrimFabrication.outsideSetback(angle: 90, radius: 0.04, thickness: 0.032)
    let bd = TrimFabrication.bendDeduction(angle: 90, radius: 0.04, kFactor: 0.4, thickness: 0.032)
    check(approx(ba, 0.08294, 1e-5) && approx(ossb, 0.072, 1e-9) && approx(bd, 0.06106, 1e-5), "trim fab: BA, OSSB, BD")
    let dw = TrimFabrication.developedWidth(outsideFlanges: [2, 3.5], bends: [90], radius: 0.04, kFactor: 0.4, thickness: 0.032)
    check(approx(dw, 5.43894, 1e-5), "trim fab: developed width from outside flanges")
    var fabItem = TrimItem(profile: profile(0, [(2, 0, .left), (3.5, 90, .left)]))
    fabItem.material.thickness = 0.032
    fabItem.fabrication = FabricationProfile(insideRadius: 0.04, kFactor: 0.4)
    let baseWidth = TrimFabrication.estimate(fabItem).width ?? 0
    check(approx(baseWidth, 5.43894, 1e-5), "trim fab: estimate from the drawn profile")
    for reference in [MeasurementReference.inside, .centerline, .tangent] {
        var converted = fabItem
        let geo = TrimGeometry(fabItem.profile, thickness: 0.032, radius: 0.04)
        converted.profile.reference = reference
        for i in converted.profile.segments.indices { converted.profile.segments[i].length = geo.length(of: i, as: reference) }
        check(approx(TrimFabrication.estimate(converted).width, baseWidth, 1e-9), "trim fab: same flat width from \(reference.rawValue) dimensions")
    }
    var noData = fabItem
    noData.fabrication.kFactor = nil
    check(TrimFabrication.estimate(noData).width == nil, "trim fab: no estimate without a K-factor")

    // Fold back in the middle (siding corner with two doubled fins)
    var fin = TrimItem(profile: profile(0, [(2.125, 0, .left), (0.875, 90, .left), (0.875, 0, .right), (2.125, 90, .left),
                                            (2.125, 0, .right), (6, 90, .left)]))
    fin.material.thickness = 0.018
    fin.fabrication = FabricationProfile(insideRadius: 0.02, kFactor: 0.4)
    let fg = TrimGeometry(fin.profile, thickness: 0.018)
    check(fg.points.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "trim fold: points are finite")
    check(approx(fg.directions[2], -90) && fg.points[3].x > fg.points[1].x, "trim fold: second layer comes back down beside the first")
    let up = fg.sections[1], down = fg.sections[2]
    check(approx(up.0.x, up.1.x) && approx(down.0.x, down.1.x) && down.0.x > up.0.x, "trim fold: the two layers are parallel")
    check(fg.path.count > fg.points.count, "trim fold: drawn with a round end")
    check(!TrimValidation.crossings(fg), "trim fold: doubled layers don't count as crossing")
    check(!TrimValidation.check(fin).contains { $0.severity == .error }, "trim fold: a 0° (folded) bend is valid")
    let fw = TrimFabrication.estimate(fin).width ?? .nan
    check(fw.isFinite && fw > 13 && fw < 15, "trim fold: flat width is sensible (\(fw))")
    var hemmed = fabItem
    hemmed.profile.endHem = TrimHem(type: .closed, length: 0.5, toward: .a)
    check(TrimFabrication.estimate(hemmed).width == nil, "trim fab: closed hem needs a shop hem allowance")

    // Order quantities
    var q = TrimQuantity()
    q.runs = [TrimRun(groups: [PieceGroup(count: 12, length: 120)])]
    q.overlap = 2
    var sum = TrimOrderMath.summarize(q)
    check(sum.pieces == 12 && approx(sum.ordered, 1440) && sum.joints == 11 && approx(sum.overlapTotal, 22) && approx(sum.coverage, 1418),
          "trim order: 12 × 10' with 2\" overlap = 118' 2\" installed")
    check(TrimFormat(marks: false).long(sum.coverage) == "118 ft 2 in", "trim order: coverage shown as 118 ft 2 in")
    q.runs = [TrimRun(groups: [PieceGroup(count: 4, length: 96), PieceGroup(count: 3, length: 120), PieceGroup(count: 2, length: 144)])]
    sum = TrimOrderMath.summarize(q)
    check(sum.pieces == 9 && approx(sum.ordered, 4 * 96 + 3 * 120 + 2 * 144) && sum.joints == 8, "trim order: mixed piece lengths")
    q.runs = [TrimRun(groups: [PieceGroup(count: 6, length: 120)]), TrimRun(groups: [PieceGroup(count: 6, length: 120)])]
    sum = TrimOrderMath.summarize(q)
    check(sum.joints == 10 && approx(sum.coverage, 1440 - 20), "trim order: separate runs don't share overlaps")
    q.runs = [TrimRun(groups: [PieceGroup(count: 0, length: 120)])]
    sum = TrimOrderMath.summarize(q)
    check(sum.pieces == 0 && sum.ordered == 0 && sum.joints == 0, "trim order: zero quantity")
    var cov = TrimQuantity(method: .coverage)
    cov.stockLength = 120
    cov.overlap = 2
    cov.runs = [TrimRun(required: 1000)]
    sum = TrimOrderMath.summarize(cov)
    check(sum.pieces == 9 && approx(sum.coverage, 1080 - 16) && approx(sum.excess, 64), "trim order: coverage → 9 stock pieces")
    var lin = TrimQuantity(method: .linear)
    lin.linearTotal = 1440
    lin.wastePercent = 10
    sum = TrimOrderMath.summarize(lin)
    check(approx(sum.orderedWithWaste, 1584), "trim order: linear footage with 10% waste")

    // Typing measurements
    let cases: [(String, Double)] = [("2\"", 2), ("1 1/4\"", 1.25), ("3/8\"", 0.375), ("2 7/16\"", 2.4375), ("3' 6 1/2\"", 42.5),
                                     ("3'-6\"", 42), ("45 mm", 45 / 25.4), ("0.032\"", 0.032), ("0,032 po", 0.032), ("1.2 m", 1200 / 25.4),
                                     ("12cm", 120 / 25.4), ("5 pi 2 po", 62), ("7", 7)]
    for (text, inches) in cases {
        check(approx(TrimMeasure.parse(text), inches, 1e-9), "trim parse: \(text)")
    }
    check(approx(TrimMeasure.parse("45", metricDefault: true), 45 / 25.4, 1e-9), "trim parse: bare number in metric is mm")
    check(TrimMeasure.parse("abc") == nil && TrimMeasure.parse("3 3") == nil && TrimMeasure.parse("") == nil, "trim parse: rejects bad input")

    // Showing measurements
    check(TrimFormat(precision: 16, marks: true).short(2.4375) == "2 7/16\"", "trim format: 1/16")
    check(TrimFormat(precision: 8, marks: true).short(2.4375) == "2 1/2\"", "trim format: rounds only for display (1/8)")
    check(TrimFormat(precision: 64, marks: true).short(1 / 64) == "1/64\"", "trim format: 1/64")
    check(TrimFormat(precision: 0, decimals: 3, marks: true).short(0.032) == "0.032\"", "trim format: decimal inches")
    check(TrimFormat(metric: true).short(45 / 25.4) == "45 mm", "trim format: mm")
    check(TrimFormat(marks: false, language: .fr).thickness(0.032) == "0,032 po", "trim format: French thickness")
    check(TrimFormat(language: .fr).linear(1440) == "120 pi lin.", "trim format: French linear feet")
    check(TrimFormat(language: .en).linear(1440) == "120 lin. ft", "trim format: linear feet")
    var drift = 2.4375
    for _ in 0..<50 { drift = TrimMeasure.parse(TrimFormat(metric: true).short(drift).replacingOccurrences(of: " mm", with: "mm"))! }
    check(abs(drift - 2.4375) < 0.01, "trim units: switching display units doesn't change stored values")
    var stored = TrimTemplate.lFlashing.profile
    stored.segments[0].length = 45 / 25.4
    check(stored.segments[0].length == 45 / 25.4, "trim units: stored lengths are never rounded")

    // Text
    check(tr("Black", .fr) == "Noir" && TrimNames.finishLabel(MaterialSpec(colour: .white), .fr) == "BLANC", "trim text: French colour names")
    check(tr("Section {0} needs a length more than zero", .fr, "2").contains("section 2"), "trim text: arguments")

    // Saving
    var library = TrimLibrary()
    var order = TrimOrder(projectName: "Test")
    order.items = [ready, TrimItem(profile: TrimTemplate.parapetCap.profile)]
    library.orders = [order]
    let data = try? JSONEncoder().encode(library)
    let back = data.flatMap { try? JSONDecoder().decode(TrimLibrary.self, from: $0) }
    check(back == library && back?.version == TrimLibrary.currentVersion, "trim save: library round-trips")
    check(ready.trimFingerprint == ready.trimFingerprint && ready.trimFingerprint != bad.trimFingerprint, "trim save: change fingerprint")

    // A straight (0°) corner joins two sections into one line.
    var zed = TrimTemplate.zFlashing.profile
    zed.merge(at: 1)
    check(zed.segments.count == 2 && zed.segments[0].length == 3.5 && zed.segments[1].bend?.included == 90, "trim: 0° corner merges two sections")
    // Gauges: each material has its own chart.
    check(TrimGauge.thickness(26, for: .paintedSteel) == 0.0217 && TrimGauge.thickness(24, for: .galvanized) == 0.0276,
          "gauge: steel 26 ga = 0.0217\", 24 ga = 0.0276\"")
    check(TrimGauge.thickness(24, for: .aluminum) == 0.0201 && TrimGauge.thickness(29, for: .aluminum) == nil, "gauge: aluminum chart")
    check(TrimGauge.gauge(for: 0.0187, material: .paintedSteel) == 28 && TrimGauge.gauge(for: 0.032, material: .aluminum) == nil,
          "gauge: worked out from thickness only when it matches")
    check(TrimGauge.available(.copper).isEmpty, "gauge: copper has no gauge chart")
    check(TrimGauge.label(MaterialSpec(material: .paintedSteel, thickness: 0.0276)) == "24 ga"
          && TrimGauge.label(MaterialSpec(gauge: "26")) == "26 ga"
          && TrimGauge.label(MaterialSpec(material: .aluminum, thickness: 0.032)) == nil, "gauge: label")
    // Orders saved before the order-form fields existed still open.
    let oldOrder = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","projectName":"Old","items":[]}"#
    let decodedOld = try? JSONDecoder().decode(TrimOrder.self, from: Data(oldOrder.utf8))
    check(decodedOld?.projectName == "Old" && decodedOld?.phone == "" && decodedOld?.deliveryDate == nil, "trim save: old orders open")

    // Flat length: every section and folded edge added up; hiding a measurement doesn't change it.
    var flat = TrimProfile()
    flat.segments = [TrimSegment(length: 2.5), TrimSegment(length: 3, bend: TrimBend(included: 95, turn: .right)),
                     TrimSegment(length: 0.375, bend: TrimBend(included: 90, turn: .right))]
    flat.endHem = TrimHem(type: .closed, length: 0.5, toward: .a)
    check(abs(flat.flatLength - 6.375) < 1e-9, "trim: flat length adds the sections and the hem")
    flat.segments[1].hideLength = true
    flat.segments[1].hideAngle = true
    check(abs(flat.flatLength - 6.375) < 1e-9, "trim: hiding a measurement keeps the flat length")
    // Trims saved before the eraser still open, with nothing hidden.
    let oldSeg = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","length":3}"#
    let seg = try? JSONDecoder().decode(TrimSegment.self, from: Data(oldSeg.utf8))
    check(seg?.length == 3 && seg?.hideLength == false && seg?.hideAngle == false, "trim save: old sections open")
    let roundTrip = try? JSONDecoder().decode(TrimProfile.self, from: JSONEncoder().encode(flat))
    check(roundTrip?.segments[1].hideLength == true && roundTrip?.endHem?.hideLength == false, "trim save: hidden measurements are kept")

    // Vented sections: saved, old files open unvented, flat length unchanged.
    check(seg?.vented == false, "trim save: old sections open without vents")
    flat.segments[2].vented = true
    let vented = try? JSONDecoder().decode(TrimProfile.self, from: JSONEncoder().encode(flat))
    check(vented?.segments[2].vented == true && vented?.segments[0].vented == false, "trim save: vented section is kept")
    check(abs(flat.flatLength - 6.375) < 1e-9, "trim: venting doesn't change the flat length")
    var band = TrimSegment(length: 24)
    band.vented = true
    check(band.ventSpan.map { $0 == (0, 1) } == true, "vent: whole section by default")
    band.ventWidth = 15
    check(band.ventSpan.map { abs($0.0 - 4.5 / 24) < 1e-9 && abs($0.1 - 19.5 / 24) < 1e-9 } == true, "vent: 15 in centred on 24 in")
    band.ventWidth = 30
    check(band.ventSpan.map { $0 == (0, 1) } == true, "vent: wider than the section means the whole section")
    // Off-centre band (dragged or typed): starts 3 in from the first end, 15 in wide.
    band.setVentBand(start: 3, end: 18)
    check(band.ventOffset == 3 && band.ventWidth == 15 && band.ventSpan.map { abs($0.0 - 3.0 / 24) < 1e-9 && abs($0.1 - 18.0 / 24) < 1e-9 } == true,
          "vent: band from 3 in to 18 in")
    band.setVentBand(start: 0, end: 24)
    check(band.ventWidth == nil && band.ventOffset == nil, "vent: dragged out to both ends = whole section")
    band.ventStyle = .slots
    band.ventNote = "1/4\" x 1\" slots"
    let styled = try? JSONDecoder().decode(TrimSegment.self, from: JSONEncoder().encode(band))
    check(styled?.ventStyle == .slots && styled?.ventNote == band.ventNote, "vent: type and hole spec are saved")

    // Standard profiles: hidden built-ins are saved; a library from before opens with everything shown.
    var lib = TrimLibrary()
    check(lib.shownTemplates.count == TrimTemplate.allCases.count - 1, "profiles: all built-ins shown by default")
    lib.hiddenTemplates = [TrimTemplate.jChannel.rawValue]
    let libBack = try? JSONDecoder().decode(TrimLibrary.self, from: JSONEncoder().encode(lib))
    check(libBack?.shownTemplates.contains(.jChannel) == false && libBack?.shownTemplates.contains(.fascia) == true, "profiles: hidden built-in stays hidden")
    var old = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(TrimLibrary())) as! [String: Any]
    old.removeValue(forKey: "hiddenTemplates")
    let oldLib = try? JSONDecoder().decode(TrimLibrary.self, from: JSONSerialization.data(withJSONObject: old))
    check(oldLib != nil && oldLib?.shownTemplates.count == TrimTemplate.allCases.count - 1, "profiles: older library opens")
}
