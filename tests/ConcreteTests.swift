import Foundation

// Concrete engine checks (the spec's tests A–L plus edge cases). Lengths in inches unless converted.
func runConcreteTests() {
    func n(_ a: Double?, _ b: Double, _ tol: Double = 1e-6) -> Bool { a.map { abs($0 - b) < tol } ?? false }
    let m = 1 / 0.0254                       // inches per metre
    let ft3 = ConcreteUnits.ft3, m3 = ConcreteUnits.m3

    // A — the existing slab
    let a = ConcreteCalc.rectangularSlab(length: 90, width: 80, thickness: 10)
    check(n(m3(a.net), 1.179868608, 1e-9), "concrete A: net 1.179868608 m³")
    let at = ConcreteCalc.totals(nets: [a.net], wastePercent: 10)!
    check(n(m3(at.required), 1.2978554688, 1e-9) && n(ConcreteUnits.yd3(at.required), 1.697530864, 1e-8), "concrete A: with waste 1.2978554688 m³ / 1.6975 yd³")
    check(ConcreteCalc.bags(requiredCubicInches: at.required, yieldLitres: 14) == 93, "concrete A: 93 bags of 30 kg at 14 L")

    // B — metric slab
    let b = ConcreteCalc.rectangularSlab(length: 6 * m, width: 4 * m, thickness: 0.15 * m)
    check(n(m3(b.net), 3.6) && n(m3(ConcreteCalc.totals(nets: [b.net], wastePercent: 10)!.required), 3.96), "concrete B: 3.6 m³, 3.96 with waste")

    // C — round pier
    check(n(m3(ConcreteCalc.cylinder(diameter: 0.4 * m, height: 1.5 * m).net), 0.188495559, 1e-8), "concrete C: pier 0.188495559 m³")

    // D — perimeter footing, corners once
    let d = ConcreteCalc.perimeterFooting(.outside, length: 10 * m, width: 8 * m, footingWidth: 0.5 * m, depth: 0.3 * m)
    check(n(ConcreteCalc.ringArea(outsideLength: 10, outsideWidth: 8, ring: 0.5), 17) && n(m3(d.net), 5.1), "concrete D: 17 m² footprint, 5.1 m³")
    let dInside = ConcreteCalc.perimeterFooting(.inside, length: 9 * m, width: 7 * m, footingWidth: 0.5 * m, depth: 0.3 * m)
    let dCentre = ConcreteCalc.perimeterFooting(.centreline, length: 9.5 * m, width: 7.5 * m, footingWidth: 0.5 * m, depth: 0.3 * m)
    check(n(m3(dInside.net), 5.1) && n(m3(dCentre.net), 5.1), "concrete D: same from inside and centreline")

    // E — foundation wall from outside / inside / centreline
    let e = ConcreteCalc.rectangularFoundation(.outside, length: 360, width: 240, height: 96, thickness: 8)
    let eIn = ConcreteCalc.rectangularFoundation(.inside, length: 344, width: 224, height: 96, thickness: 8)
    let eC = ConcreteCalc.rectangularFoundation(.centreline, length: 352, width: 232, height: 96, thickness: 8)
    check(n(ft3(e.net), 519.111111) && n(ft3(eIn.net), 519.111111) && n(ft3(eC.net), 519.111111), "concrete E: 519.111 ft³ from every reference")

    // F — wall with a through opening
    let f = ConcreteCalc.wallWithOpenings(length: 10 * m, height: 2.5 * m, thickness: 0.2 * m,
                                          openings: [DepthRect(x: 2 * m, y: 1 * m, w: 1 * m, h: 1 * m, depth: 1 * m)])
    check(n(m3(f.gross), 5) && n(m3(f.deductions), 0.2) && n(m3(f.net), 4.8), "concrete F: 5 − 0.2 = 4.8 m³")

    // G — solid stairs
    let g = ConcreteCalc.solidStairs(treads: 4, tread: 10, riser: 7.5, width: 48)
    check(n(ft3(g.net), 20.833333), "concrete G: solid stairs 20.833 ft³")

    // H — suspended profile
    let h = ConcreteCalc.suspendedStairs(modules: 4, tread: 10, riser: 7.5, width: 48, waist: 6, slopedLength: 50)
    check(n(ft3(h.parts[0].volume), 8.333333) && n(ft3(h.parts[1].volume), 4.166667) && n(ft3(h.net), 12.5), "concrete H: 8.333 + 4.167 = 12.5 ft³")

    // I — monolithic slab, footings on all four sides
    let i = ConcreteCalc.monolithic(length: 360, width: 240, thickness: 4, edgeWidth: 16, edgeDepth: 20)
    check(i.isValid && n(ft3(i.parts[0].volume), 200) && n(ft3(i.parts[1].volume), 168.296296) && n(ft3(i.net), 368.296296),
          "concrete I: 200 + 168.296 = 368.296 ft³ (corners once)")
    let i2 = ConcreteCalc.monolithic(length: 360, width: 240, thickness: 4, edgeWidth: 16, edgeDepth: 20, edges: [.north, .south])
    check(n(ft3(i2.net), 200 + 2 * 360 * 16 * 16 / 1728.0), "concrete I: two selected edges only")
    check(ConcreteCalc.monolithic(length: 360, width: 240, thickness: 4, edgeWidth: 16, edgeDepth: 4).issues == [.depthBelowSlab], "concrete I: footing must be deeper than the slab")

    // J — footing intersection counted once
    let j = [DepthRect(x: 0, y: 1.75, w: 4, h: 0.5, depth: 0.3), DepthRect(x: 1.75, y: 0, w: 0.5, h: 4, depth: 0.3)]
    check(n(ConcreteCalc.unionArea(j), 3.75) && n(ConcreteCalc.depthIntegral(j), 1.125), "concrete J: 3.75 m², 1.125 m³")
    let deeper = [DepthRect(x: 0, y: 0, w: 2, h: 1, depth: 0.3), DepthRect(x: 1, y: 0, w: 2, h: 1, depth: 0.5)]
    check(n(ConcreteCalc.depthIntegral(deeper), 0.3 + 1.0), "concrete J: overlap uses the deepest strip once")

    // K — waste once, on the total
    let k = ConcreteCalc.totals(nets: [1, 2], wastePercent: 10)!
    check(n(k.net, 3) && n(k.required, 3.3) && n(k.waste, 0.3), "concrete K: 3 m³ net, 3.3 to order")

    // L — supplier rounding
    check(n(ConcreteCalc.supplierOrder(required: 8.42, increment: 0.25), 8.5), "concrete L: 8.42 → 8.50")
    check(n(ConcreteCalc.supplierOrder(required: 8.5, increment: 0.25), 8.5) && n(ConcreteCalc.supplierOrder(required: 0.1 + 0.2, increment: 0.1), 0.3)
          && n(ConcreteCalc.supplierOrder(required: 0.7 * 3, increment: 0.7), 2.1), "concrete L: exact boundaries don't add an increment")
    check(n(ConcreteCalc.supplierOrder(required: 0.4, increment: 0.25, minimum: 1), 1), "concrete L: supplier minimum")
    check(ConcreteCalc.loads(order: 18.5, truck: 8).map { $0.loads == 3 && abs($0.last - 2.5) < 1e-9 } == true, "concrete L: 3 loads, last 2.5")

    // Edge cases
    check(ConcreteCalc.rectangularSlab(length: 90, width: nil, thickness: 10).issues == [.missing], "concrete: missing value")
    check(ConcreteCalc.rectangularSlab(length: 90, width: 0, thickness: 10).issues == [.notPositive], "concrete: zero rejected")
    check(ConcreteCalc.rectangularSlab(length: 90, width: 80, thickness: 10, quantity: 0).issues == [.quantity], "concrete: quantity 0 rejected")
    check(n(ConcreteCalc.rectangularSlab(length: 90, width: 80, thickness: 10, quantity: 3).net, 216000), "concrete: quantity multiplies")
    check(ConcreteCalc.lShapedSlab(length: 100, width: 50, cutLength: 100, cutWidth: 10, thickness: 4).issues == [.cutoutTooBig], "concrete: L cut-out too big")
    check(n(ConcreteCalc.lShapedSlab(length: 100, width: 50, cutLength: 40, cutWidth: 20, thickness: 4).net, (5000 - 800) * 4), "concrete: L-shaped slab")
    check(n(ConcreteCalc.triangularSlab(base: 120, height: 60, thickness: 4).net, 14400), "concrete: triangle uses perpendicular height")
    check(n(ConcreteCalc.variableSlab(length: 100, width: 100, thickness1: 4, thickness2: 6).net, 50000), "concrete: average thickness")
    let overlap = ConcreteCalc.slabWithOpenings(length: 100, width: 100, thickness: 4,
                                                openings: [DepthRect(x: 10, y: 10, w: 20, h: 20, depth: 4), DepthRect(x: 20, y: 20, w: 20, h: 20, depth: 4)])
    check(n(overlap.deductions, (400 + 400 - 100) * 4), "concrete: overlapping openings come off once")
    check(ConcreteCalc.slabWithOpenings(length: 100, width: 100, thickness: 4,
                                        openings: [DepthRect(x: 90, y: 10, w: 20, h: 20, depth: 4)]).issues == [.openingOutside], "concrete: opening past the edge")
    check(n(ConcreteCalc.taperedPad(bottom: (24, 24), top: (24, 24), height: 12).net, 6912), "concrete: tapered pad with equal ends is a box")
    check(n(ConcreteCalc.frustum(10, 10, height: 10), .pi * 25 * 10), "concrete: frustum with equal ends is a cylinder")
    let post = ConcreteCalc.postHole(diameter: 12, holeDepth: 48, gravel: 6, post: .rectangle(3.5, 3.5), embedded: 36)
    check(n(post.net, .pi * 36 * 42 - 3.5 * 3.5 * 36), "concrete: post hole minus gravel and embedded post")
    check(ConcreteCalc.postHole(diameter: 12, holeDepth: 48, post: .round(4), embedded: 60).issues == [.postTooDeep], "concrete: post deeper than the concrete")
    check(ConcreteCalc.treads(risers: 4, top: .landing) == 3 && ConcreteCalc.treads(risers: 4, top: .tread) == 4, "concrete: treads vs risers")
    let fill = ConcreteCalc.stairsOverFill(treads: 4, tread: 10, riser: 7.5, width: 48, thickness: 4)
    check(fill.isValid && fill.net > 0 && fill.net < g.net, "concrete: steps over fill use less than solid")
    let landing = ConcreteCalc.solidStairs(treads: 3, tread: 10, riser: 7.5, width: 48, landing: (length: 36, thickness: nil))
    check(n(landing.net, 48 * 10 * 7.5 * 6 + 36 * 48 * 30), "concrete: solid landing at full height")
    let steps = ConcreteCalc.steppedFooting([(length: 120, width: 20, depth: 8), (length: 96, width: 20, depth: 8)])
    check(n(steps.net, 216 * 20 * 8), "concrete: stepped footing")
    check(n(ConcreteCalc.taperedWall(length: 100, height: 96, topThickness: 8, bottomThickness: 12).net, 96000), "concrete: tapered wall")
    let r = 1.2978554688
    check(n(ConcreteUnits.m3(ConcreteUnits.fromM3(r)), r, 1e-12) && n(ConcreteUnits.yd3(ConcreteUnits.fromYd3(2.5)), 2.5, 1e-12), "concrete: unit round trips")

    // Connected walls: an L measured outside, inside and on the centreline gives the same concrete.
    let lo = ConcreteCalc.connectedWalls([120, 96], reference: .outside, height: 96, thickness: 8)
    let li = ConcreteCalc.connectedWalls([112, 88], reference: .inside, height: 96, thickness: 8)
    let lc = ConcreteCalc.connectedWalls([116, 92], reference: .centreline, height: 96, thickness: 8)
    check(n(lo.net, (120 + 96 - 8) * 8 * 96) && n(li.net, lo.net) && n(lc.net, lo.net), "concrete: L walls, corner once, any reference")
    let u3 = ConcreteCalc.connectedWalls([96, 240, 96], reference: .outside, height: 48, thickness: 8)
    check(n(u3.net, (96 + 240 + 96 - 16) * 8 * 48), "concrete: U walls, two corners")
    check(ConcreteCalc.connectedWalls([4, 96], reference: .outside, height: 48, thickness: 8).issues == [.perimeterTooSmall], "concrete: wall shorter than its corner")
}
