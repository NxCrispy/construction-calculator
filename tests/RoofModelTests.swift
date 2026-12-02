import Foundation

// Roof Builder model checks. Expected values are the spec's reference cases or worked out by hand
// (plan area × √(1 + slope²), Pythagoras), not taken from the model itself.
func runRoofModelTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-4) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    let ft = 12.0, sqft = 144.0

    // 24 × 40 symmetrical gable, 6/12, no overhangs (spec).
    var g = RoofInputs(); g.template = .gable; g.length = 40 * ft; g.width = 24 * ft; g.pitch = 6
    let (gm, gi) = RoofModel.make(g)
    check(gi == nil && gm != nil, "roof model: gable builds")
    if let m = gm {
        check(n(m.footprint / sqft, 960), "roof model: 960 ft² footprint")
        check(n(m.totalArea / sqft, 1073.312629), "roof model: gable 1,073.312629 ft²")
        check(n(m.total(.ridge) / ft, 40) && n(m.total(.eave) / ft, 80), "roof model: 40' ridge, 80' of eaves")
        check(n(m.total(.rake) / ft, 4 * 13.416408), "roof model: 4 rakes of 13.416408'")
        check(n(m.commonRafter("A").map { $0.length / ft }, 13.416408) && n(m.commonRafter("A")?.angle, 26.565051), "roof model: common rafter 13.416408', 26.565051°")
        check(n(m.ridgeHeight / ft, 6), "roof model: 6' rise")
        let mat = RoofMaterials.make(m, RoofMaterialSettings())
        check(mat?.sheetsMinimum == 34 && mat?.sheets == 37, "roof materials: 34 sheets minimum, 37 with 10%")
        check(mat?.fieldBundles == 36, "roof materials: 36 bundles at 3 / square + 10%")
        check(mat?.starterBundles == nil && mat?.capBundles == nil, "roof materials: starter and caps only when their coverage is given")
        var s = RoofMaterialSettings(); s.starterPerBundle = 100 * ft; s.capPerBundle = 20 * ft
        let m2 = RoofMaterials.make(m, s)
        check(m2?.starterBundles == 1 && m2?.capBundles == 2 && m2?.fieldBundles == 36, "roof materials: starter and caps counted apart from field shingles")
        // Drip edge, 10' pieces, eaves and rakes, each edge on its own: 40' → 4 per eave, 13.42' → 2 per rake.
        check(m2?.dripPieces == 4 + 4 + 2 * 4, "roof materials: drip edge 16 pieces")
    }

    // Overhangs: 18" eaves, 12" gable ends. Each plane is (12' + 18") × 1.118034 by (40' + 2').
    g.eave1 = 18; g.eave2 = 18; g.gable1 = 12; g.gable2 = 12
    if let m = RoofModel.make(g).0 {
        let plane = (144.0 + 18) * (1 + 0.25).squareRoot() * (480 + 24)
        check(n(m.totalArea, 2 * plane, 1e-6), "roof model: area with overhangs")
        check(n(m.totalWallArea / sqft, 1073.312629), "roof model: area to the wall lines unchanged")
        check(n(m.commonRafter("A").map { $0.length + 18 * 1.118034 }.map { $0 / ft }, 15.093459), "roof model: rafter + 18\" tail = 15.093459'")
    }

    // Asymmetrical: 24' wide, 6/12 and 12/12, same plates → ridge 16' from side 1, 8' rise.
    var a = RoofInputs(); a.template = .asymGable; a.length = 30 * ft; a.width = 24 * ft; a.pitch = 6; a.pitch2 = 12
    if let m = RoofModel.make(a).0 {
        check(n(m.ridgeOffset / ft, 16) && n(m.ridgeHeight / ft, 8), "roof model: unequal pitches meet 16' in, 8' up")
        check(n(m.totalArea / sqft, 30 * (16 * 1.25.squareRoot() + 8 * 2.0.squareRoot())), "roof model: unequal-pitch area")
    } else { check(false, "roof model: asymmetrical builds") }
    // Side-2 plate 12" higher: r·0.5 = 12 + (288 − r) → r = 200", rise 100".
    a.plateDifference = 12
    check(n(RoofModel.make(a).0?.ridgeOffset, 200) && n(RoofModel.make(a).0?.ridgeHeight, 100), "roof model: different plate heights")
    a.plateDifference = -400   // side 2 so low the slopes cross outside the building
    check(RoofModel.make(a).1 == .noRidge, "roof model: impossible plate difference refused")

    // Regular hip 40 × 24, 6/12 (spec): hip run 16.970563', rise 6', length 18', 19.471221°.
    var h = RoofInputs(); h.template = .hip; h.length = 40 * ft; h.width = 24 * ft; h.pitch = 6
    if let m = RoofModel.make(h).0, let hip = m.hipRafter {
        check(n(hip.run / ft, 16.970563) && n(hip.rise / ft, 6) && n(hip.length / ft, 18) && n(hip.angle, 19.471221), "roof model: regular hip rafter")
        check(n(m.total(.ridge) / ft, 16), "roof model: hip ridge 16'")
        check(n(m.totalArea / sqft, 960 * 1.25.squareRoot()), "roof model: hip area = plan × 1.118034")
        check(n(m.total(.hip) / ft, 4 * 18) && n(m.total(.eave) / ft, 128), "roof model: 4 hips of 18', 128' of eaves")
        check(m.planes.count == 4 && m.edges.count == 9, "roof model: hip has 4 planes, 9 edges")
    } else { check(false, "roof model: hip builds") }
    // The same hip entered the other way round.
    h.length = 24 * ft; h.width = 40 * ft
    check(n(RoofModel.make(h).0.map { $0.total(.ridge) / ft }, 16), "roof model: hip entered sideways")
    // Hip with a 2' overhang all around: a 44 × 28 hip.
    h.length = 40 * ft; h.width = 24 * ft; h.eave1 = 24
    check(n(RoofModel.make(h).0.map { $0.totalArea / sqft }, 44 * 28 * 1.25.squareRoot()), "roof model: hip overhang area")

    // Pyramid 20 × 20, 12/12: 4 triangles, no ridge.
    var p = RoofInputs(); p.template = .pyramid; p.width = 20 * ft; p.pitch = 12
    if let m = RoofModel.make(p).0 {
        check(m.count(.ridge) == 0 && n(m.totalArea / sqft, 400 * 2.0.squareRoot()), "roof model: pyramid")
        check(n(m.hipRafter?.length, ((120 * 2.0.squareRoot()) * (120 * 2.0.squareRoot()) + 120 * 120).squareRoot()), "roof model: pyramid hip")
    }

    // Shed, flat and steep.
    var s = RoofInputs(); s.template = .shed; s.length = 20 * ft; s.width = 10 * ft; s.pitch = 0
    check(n(RoofModel.make(s).0.map { $0.totalArea / sqft }, 200), "roof model: flat roof = plan area")
    s.pitch = 24
    check(n(RoofModel.make(s).0.map { $0.totalArea / sqft }, 200 * 5.0.squareRoot()), "roof model: very steep 24/12")
    s.pitch = 4.5
    check(n(RoofModel.make(s).0?.ridgeHeight, 120 * 4.5 / 12), "roof model: fractional pitch 4 1/2")
    // Metric: 6000 × 9000 mm gable at 4/12 (1000 mm per 3000 mm).
    var mm = RoofInputs(); mm.length = 9000 / 25.4; mm.width = 6000 / 25.4; mm.pitch = 4
    check(n(RoofModel.make(mm).0.map { $0.totalArea * 25.4 * 25.4 / 1e6 }, 54 * (1 + 1.0 / 9).squareRoot()), "roof model: metric gable m²")

    // Single-slope room from its walls: 8' front, 10' back, 12' deep → 2/12, 2' rise.
    var sw = RoofInputs(); sw.template = .shed; sw.length = 192; sw.width = 144; sw.pitchFromWalls = true
    sw.frontHeight = 96; sw.backHeight = 120
    if let m = RoofModel.make(sw).0 {
        check(n(m.planes[0].pitch, 2) && n(m.ridgeHeight, 24), "roof model: pitch from wall heights 2/12")
        check(n(m.totalArea, 192 * (144 * 144 + 24 * 24).squareRoot()), "roof model: shed from walls area")
        let cut = RafterCut.shed(run: 144, pitch: m.planes[0].pitch, low: 0, high: 0, detail: FramingDetail())
        check(n(cut.lineLength, (144 * 144 + 24 * 24).squareRoot()), "roof model: shed rafter over the walls")
    } else { check(false, "roof model: shed from walls builds") }
    sw.backHeight = 90
    check(RoofModel.make(sw).1 == .backLower, "roof model: back wall lower than the front refused")
    sw.backHeight = nil
    check(RoofModel.make(sw).1 == .missing, "roof model: shed waits for both heights")

    // Missing and invalid input.
    check(RoofModel.make(RoofInputs()).1 == .missing, "roof model: nothing entered")
    var z = g; z.width = 0
    check(RoofModel.make(z).1 == .zero, "roof model: zero width")
    var f = g; f.pitch = 0
    check(RoofModel.make(f).1 == .flatGable, "roof model: flat gable refused")
    var neg = g; neg.eave1 = -1
    check(RoofModel.make(neg).1 == .negative, "roof model: negative overhang")

    // Saved project round trip.
    let proj = RoofProject(name: "Garage", inputs: g)
    let back = try? JSONDecoder().decode(RoofProject.self, from: JSONEncoder().encode(proj))
    check(back == proj, "roof model: project saves and reopens")
}
