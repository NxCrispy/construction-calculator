import SwiftUI

// Concrete 2.0: six kinds of pour, each with a live drawing built from its measurements, and My Pour
// to add parts together and order (waste once, supplier rounding, bags, trucks, cost).

enum ConcreteCategory: String, CaseIterable, Identifiable {
    case slabs, footings, walls, stairs, monolithic, piers
    var id: String { rawValue }
    var title: String {
        switch self {
        case .slabs: return tx("Slabs")
        case .footings: return tx("Footings")
        case .walls: return tx("Walls")
        case .stairs: return tx("Stairs")
        case .monolithic: return tx("Monolithic")
        case .piers: return tx("Piers & columns")
        }
    }
    var subtitle: String {
        switch self {
        case .slabs: return tx("Flat pours of any shape")
        case .footings: return tx("Strip, perimeter, pads")
        case .walls: return tx("Straight, connected, foundation")
        case .stairs: return tx("Solid, on fill, suspended")
        case .monolithic: return tx("Slab with thickened edges")
        case .piers: return tx("Piers, columns, post holes")
        }
    }
    var kinds: [ConcreteKind] { ConcreteKind.allCases.filter { $0.category == self } }
}

enum ConcreteKind: String, CaseIterable, Identifiable {
    case slabRect, slabRound, slabTriangle, slabL, slabSloped
    case footStrip, footPerimeter, footPad, footPadRound, footTapered, footStepped
    case wallStraight, wallFoundation, wallTapered, wallRun
    case stairSolid, stairFill, stairSuspended
    case mono
    case pierRound, pierSquare, pierBelled, pierOnPad, postHole
    var id: String { rawValue }

    var category: ConcreteCategory {
        switch self {
        case .slabRect, .slabRound, .slabTriangle, .slabL, .slabSloped: return .slabs
        case .footStrip, .footPerimeter, .footPad, .footPadRound, .footTapered, .footStepped: return .footings
        case .wallStraight, .wallFoundation, .wallTapered, .wallRun: return .walls
        case .stairSolid, .stairFill, .stairSuspended: return .stairs
        case .mono: return .monolithic
        case .pierRound, .pierSquare, .pierBelled, .pierOnPad, .postHole: return .piers
        }
    }

    var title: String {
        switch self {
        case .slabRect: return tx("Rectangle")
        case .slabRound: return tx("Round")
        case .slabTriangle: return tx("Triangle")
        case .slabL: return tx("L-shape")
        case .slabSloped: return tx("Uneven thickness")
        case .footStrip: return tx("Strip")
        case .footPerimeter: return tx("Perimeter")
        case .footPad: return tx("Square pad")
        case .footPadRound: return tx("Round pad")
        case .footTapered: return tx("Tapered pad")
        case .footStepped: return tx("Stepped")
        case .wallRun: return tx("Connected walls")
        case .wallStraight: return tx("Straight")
        case .wallFoundation: return tx("Foundation")
        case .wallTapered: return tx("Tapered")
        case .stairSolid: return tx("Solid")
        case .stairFill: return tx("On fill")
        case .stairSuspended: return tx("Suspended")
        case .mono: return tx("Monolithic slab")
        case .pierRound: return tx("Round pier")
        case .pierSquare: return tx("Column")
        case .pierBelled: return tx("Belled pier")
        case .pierOnPad: return tx("Column on a pad")
        case .postHole: return tx("Post hole")
        }
    }
}

/// One measurement a concrete type asks for. `sample` (inches) draws the shape before it's typed.
struct ConcreteField {
    var key: String
    var title: String
    var sample: Double
    var kind: ValueInput.Kind = .length
    var optional = false
}

/// Everything a concrete calculation depends on. The volume and the drawing both come from here.
struct ConcreteSetup {
    var kind: ConcreteKind
    var values: [String: Double] = [:]
    var quantity = 1
    var reference = ConcreteCalc.Reference.outside
    var risers = 4
    var stairTop = ConcreteCalc.StairTop.tread
    var openings = 0
    var edgesRaw = "NESW"
    var postRaw = 0
    var stepCount = 2
    var wallCount = 2
    var slabOpenings = 0
    var monoStrips = 0

    func v(_ key: String) -> Double? { values[key] }
    func title(_ key: String) -> String { fields.first { $0.key == key }?.title ?? "" }

    // MARK: Fields

    var fields: [ConcreteField] {
        func f(_ key: String, _ title: String, _ sample: Double, optional: Bool = false) -> ConcreteField {
            ConcreteField(key: key, title: tx(title), sample: sample, optional: optional)
        }
        switch kind {
        case .slabRect:
            var list = [f("cc.len", "Length", 240), f("cc.wid", "Width", 144), f("cc.thick", "Thickness", 4)]
            if slabOpenings > 0 { list += [f("cc.sol", "Opening length", 36), f("cc.sow", "Opening width", 24)] }
            return list
        case .footStepped:
            var list = [f("cc.fwid", "Footing width", 20)]
            for i in 0..<stepCount {
                list.append(ConcreteField(key: "cc.sl\(i)", title: tx("Step {0} length", "\(i + 1)"), sample: 96))
                list.append(ConcreteField(key: "cc.sd\(i)", title: tx("Step {0} depth", "\(i + 1)"), sample: 8))
            }
            return list
        case .wallRun:
            var list: [ConcreteField] = (0..<wallCount).map { i in
                ConcreteField(key: "cc.wl\(i)", title: tx("Wall {0} length", "\(i + 1)"), sample: i % 2 == 0 ? 240 : 144)
            }
            list += [f("cc.whei", "Height", 96), f("cc.wthk", "Thickness", 8)]
            return list
        case .slabRound: return [f("cc.dia", "Diameter", 144), f("cc.thick", "Thickness", 4)]
        case .slabTriangle: return [f("cc.base", "Base", 192), f("cc.height", "Height (square to the base)", 144), f("cc.thick", "Thickness", 4)]
        case .slabL: return [f("cc.len", "Length", 240), f("cc.wid", "Width", 144), f("cc.cutLen", "Cut-out length", 96),
                             f("cc.cutWid", "Cut-out width", 60), f("cc.thick", "Thickness", 4)]
        case .slabSloped: return [f("cc.len", "Length", 240), f("cc.wid", "Width", 144), f("cc.thick1", "Thickness at the front", 4),
                                  f("cc.thick2", "Thickness at the back", 8)]
        case .footStrip: return [f("cc.flen", "Length", 240), f("cc.fwid", "Footing width", 20), f("cc.fdep", "Footing depth", 8)]
        case .footPerimeter: return [f("cc.plen", "Length", 360), f("cc.pwid", "Width", 288), f("cc.fwid", "Footing width", 20),
                                     f("cc.fdep", "Footing depth", 8)]
        case .footPad: return [f("cc.padA", "Pad length", 24), f("cc.padB", "Pad width", 24), f("cc.fdep", "Footing depth", 10)]
        case .footPadRound: return [f("cc.padD", "Diameter", 24), f("cc.fdep", "Footing depth", 10)]
        case .footTapered: return [f("cc.padA", "Bottom length", 36), f("cc.padB", "Bottom width", 36), f("cc.topA", "Top length", 16),
                                   f("cc.topB", "Top width", 16), f("cc.fdep", "Height", 18)]
        case .wallStraight:
            var list = [f("cc.wlen", "Length", 240), f("cc.whei", "Height", 96), f("cc.wthk", "Thickness", 8)]
            if openings > 0 { list += [f("cc.owid", "Opening width", 36), f("cc.ohei", "Opening height", 24)] }
            return list
        case .wallFoundation: return [f("cc.plen", "Length", 360), f("cc.pwid", "Width", 288), f("cc.whei", "Height", 96),
                                      f("cc.wthk", "Thickness", 8)]
        case .wallTapered: return [f("cc.wlen", "Length", 240), f("cc.whei", "Height", 72), f("cc.wtop", "Top thickness", 8),
                                   f("cc.wbot", "Bottom thickness", 14)]
        case .stairSolid:
            var list = [f("cc.tread", "Tread depth", 11), f("cc.riser", "Riser height", 7.5), f("cc.swid", "Stair width", 48),
                        f("cc.base", "Base under the steps", 0, optional: true)]
            if stairTop == .landing { list.insert(f("cc.land", "Landing depth", 48), at: 3) }
            return list
        case .stairFill: return [f("cc.tread", "Tread depth", 11), f("cc.riser", "Riser height", 7.5), f("cc.swid", "Stair width", 48),
                                 f("cc.sthk", "Concrete thickness", 4)]
        case .stairSuspended: return [f("cc.tread", "Tread depth", 11), f("cc.riser", "Riser height", 7.5), f("cc.swid", "Stair width", 48),
                                      f("cc.waist", "Waist thickness", 6)]
        case .mono: return [f("cc.len", "Length", 360), f("cc.wid", "Width", 240), f("cc.thick", "Slab thickness", 4),
                            f("cc.ewid", "Footing width", 16), f("cc.edep", "Footing depth (total)", 20)]
        case .pierRound: return [f("cc.dia2", "Diameter", 12), f("cc.phei", "Height", 48)]
        case .pierSquare: return [f("cc.ca", "Width", 16), f("cc.cb", "Depth", 16), f("cc.phei", "Height", 96)]
        case .pierOnPad: return [f("cc.ca", "Column width", 12), f("cc.phei", "Column height", 48), f("cc.pad", "Pad size", 30),
                                 f("cc.padt", "Pad thickness", 10)]
        case .pierBelled: return [f("cc.dia2", "Shaft diameter", 12), f("cc.phei", "Shaft height", 36), f("cc.bell", "Bell diameter", 30),
                                  f("cc.bellh", "Bell height", 12)]
        case .postHole:
            var list = [f("cc.hdia", "Hole diameter", 12), f("cc.hdep", "Hole depth", 48), f("cc.grav", "Gravel at the bottom", 0, optional: true)]
            if postRaw != 0 { list += [f("cc.post", postRaw == 1 ? "Post diameter" : "Post size", 3.5), f("cc.embed", "Post depth in concrete", 0, optional: true)] }
            return list
        }
    }

    /// Typed value, or the sample size to draw with.
    func d(_ key: String) -> Double {
        if let x = v(key), x > 0 { return x }
        return fields.first { $0.key == key }?.sample ?? 0
    }

    // MARK: Calculation (same measurements as the drawing)

    var steps: Int { kind == .stairSolid ? ConcreteCalc.treads(risers: risers, top: stairTop) : risers }

    var result: ConcreteResult {
        let q = quantity
        switch kind {
        case .slabRect:
            guard slabOpenings > 0 else {
                return ConcreteCalc.rectangularSlab(length: v("cc.len"), width: v("cc.wid"), thickness: v("cc.thick"), quantity: q)
            }
            guard let l = v("cc.len"), let w = v("cc.wid"), let t = v("cc.thick") else { return .fail(.missing) }
            guard let holes = slabHoles(length: l, width: w, thickness: t) else {
                return .fail(v("cc.sol") == nil || v("cc.sow") == nil ? .missing : .openingOutside)
            }
            return times(ConcreteCalc.slabWithOpenings(length: l, width: w, thickness: t, openings: holes), q)
        case .footStepped:
            guard let w = v("cc.fwid") else { return .fail(.missing) }
            var parts: [(length: Double, width: Double, depth: Double)] = []
            for i in 0..<stepCount {
                guard let l = v("cc.sl\(i)"), let dd = v("cc.sd\(i)") else { return .fail(.missing) }
                parts.append((length: l, width: w, depth: dd))
            }
            return times(ConcreteCalc.steppedFooting(parts), q)
        case .wallRun:
            var lengths: [Double] = []
            for i in 0..<wallCount {
                guard let l = v("cc.wl\(i)") else { return .fail(.missing) }
                lengths.append(l)
            }
            return times(ConcreteCalc.connectedWalls(lengths, reference: reference, height: v("cc.whei"), thickness: v("cc.wthk")), q)
        case .slabRound: return ConcreteCalc.circularSlab(diameter: v("cc.dia"), thickness: v("cc.thick"), quantity: q)
        case .slabTriangle: return ConcreteCalc.triangularSlab(base: v("cc.base"), height: v("cc.height"), thickness: v("cc.thick"), quantity: q)
        case .slabL: return times(ConcreteCalc.lShapedSlab(length: v("cc.len"), width: v("cc.wid"), cutLength: v("cc.cutLen"),
                                                           cutWidth: v("cc.cutWid"), thickness: v("cc.thick")), q)
        case .slabSloped: return times(ConcreteCalc.variableSlab(length: v("cc.len"), width: v("cc.wid"),
                                                                  thickness1: v("cc.thick1"), thickness2: v("cc.thick2")), q)
        case .footStrip: return ConcreteCalc.stripFooting(length: v("cc.flen"), width: v("cc.fwid"), depth: v("cc.fdep"), quantity: q)
        case .footPerimeter: return times(ConcreteCalc.perimeterFooting(reference, length: v("cc.plen"), width: v("cc.pwid"),
                                                                        footingWidth: v("cc.fwid"), depth: v("cc.fdep")), q)
        case .footPad:
            guard let a = v("cc.padA"), let b = v("cc.padB") else { return .fail(.missing) }
            return ConcreteCalc.padFooting(.rectangle(a, b), depth: v("cc.fdep"), quantity: q)
        case .footPadRound:
            guard let a = v("cc.padD") else { return .fail(.missing) }
            return ConcreteCalc.padFooting(.circle(a), depth: v("cc.fdep"), quantity: q)
        case .footTapered:
            guard let a = v("cc.padA"), let b = v("cc.padB"), let c = v("cc.topA"), let e = v("cc.topB"), let h = v("cc.fdep")
            else { return .fail(.missing) }
            return ConcreteCalc.taperedPad(bottom: (a, b), top: (c, e), height: h, quantity: q)
        case .wallStraight:
            guard let l = v("cc.wlen"), let h = v("cc.whei"), let t = v("cc.wthk") else { return .fail(.missing) }
            let holes = wallOpenings(length: l, height: h, thickness: t)
            if openings > 0 && holes == nil { return .fail(v("cc.owid") == nil || v("cc.ohei") == nil ? .missing : .openingOutside) }
            return times(ConcreteCalc.wallWithOpenings(length: l, height: h, thickness: t, openings: holes ?? []), q)
        case .wallFoundation: return times(ConcreteCalc.rectangularFoundation(reference, length: v("cc.plen"), width: v("cc.pwid"),
                                                                             height: v("cc.whei"), thickness: v("cc.wthk")), q)
        case .wallTapered: return times(ConcreteCalc.taperedWall(length: v("cc.wlen"), height: v("cc.whei"),
                                                                 topThickness: v("cc.wtop"), bottomThickness: v("cc.wbot")), q)
        case .stairSolid:
            let landing: (length: Double, thickness: Double?)? = stairTop == .landing ? (v("cc.land") ?? 0, nil) : nil
            if stairTop == .landing && v("cc.land") == nil { return .fail(.missing) }
            return times(ConcreteCalc.solidStairs(treads: steps, tread: v("cc.tread"), riser: v("cc.riser"), width: v("cc.swid"),
                                                  base: v("cc.base") ?? 0, landing: landing), q)
        case .stairFill: return times(ConcreteCalc.stairsOverFill(treads: steps, tread: v("cc.tread"), riser: v("cc.riser"),
                                                                  width: v("cc.swid"), thickness: v("cc.sthk")), q)
        case .stairSuspended: return times(ConcreteCalc.suspendedStairs(modules: steps, tread: v("cc.tread"), riser: v("cc.riser"),
                                                                        width: v("cc.swid"), waist: v("cc.waist")), q)
        case .mono:
            guard !edges.isEmpty || monoStrips > 0 else {
                return times(ConcreteCalc.rectangularSlab(length: v("cc.len"), width: v("cc.wid"), thickness: v("cc.thick")), q)
            }
            return times(ConcreteCalc.monolithic(length: v("cc.len"), width: v("cc.wid"), thickness: v("cc.thick"),
                                                 edgeWidth: v("cc.ewid"), edgeDepth: v("cc.edep"), edges: edges,
                                                 interior: interiorStrips(length: v("cc.len") ?? 0, width: v("cc.wid") ?? 0, strip: v("cc.ewid") ?? 0,
                                                                          depth: v("cc.edep") ?? 0)), q)
        case .pierRound: return ConcreteCalc.cylinder(diameter: v("cc.dia2"), height: v("cc.phei"), quantity: q)
        case .pierSquare: return ConcreteCalc.column(width: v("cc.ca"), depth: v("cc.cb"), height: v("cc.phei"), quantity: q)
        case .pierOnPad: return ConcreteCalc.columnOnPad(column: v("cc.ca"), columnHeight: v("cc.phei"), pad: v("cc.pad"),
                                                         padThickness: v("cc.padt"), quantity: q)
        case .pierBelled: return ConcreteCalc.belledPier(shaft: v("cc.dia2"), shaftHeight: v("cc.phei"), bell: v("cc.bell"),
                                                         bellHeight: v("cc.bellh"), quantity: q)
        case .postHole:
            var post: ConcreteCalc.Post?
            if postRaw != 0 {
                guard let p = v("cc.post") else { return .fail(.missing) }
                post = postRaw == 1 ? .round(p) : .rectangle(p, p)
            }
            return ConcreteCalc.postHole(diameter: v("cc.hdia"), holeDepth: v("cc.hdep"), gravel: v("cc.grav") ?? 0, post: post,
                                         embedded: v("cc.embed"), quantity: q)
        }
    }

    func times(_ r: ConcreteResult, _ q: Int) -> ConcreteResult {
        guard q > 1, r.isValid else { return r }
        var x = r
        x.parts = r.parts.map { ConcretePart(name: $0.name, volume: $0.volume * Double(q)) }
        return x
    }

    /// Slab openings spread evenly along the length, centred across the width, full depth.
    func slabHoles(length l: Double, width w: Double, thickness t: Double) -> [DepthRect]? {
        guard let ol = v("cc.sol"), let ow = v("cc.sow"), ol > 0, ow > 0, Double(slabOpenings) * ol < l, ow < w else { return nil }
        return (0..<slabOpenings).map { i in
            let cx = l * (Double(i) + 0.5) / Double(slabOpenings)
            return DepthRect(x: cx - ol / 2, y: (w - ow) / 2, w: ol, h: ow, depth: t)
        }
    }

    /// Interior thickened strips across the width, spread evenly along the length (same width and depth as the edges).
    func interiorStrips(length l: Double, width w: Double, strip b: Double, depth: Double) -> [ConcreteCalc.Strip] {
        guard monoStrips > 0, l > 0, w > 0, b > 0, depth > 0 else { return [] }
        return (0..<monoStrips).map { i in
            let cx = l * Double(i + 1) / Double(monoStrips + 1)
            return ConcreteCalc.Strip(rect: DepthRect(x: cx - b / 2, y: 0, w: b, h: w, depth: depth))
        }
    }

    /// Openings spread evenly along the wall, centred on its height.
    func wallOpenings(length l: Double, height h: Double, thickness t: Double) -> [DepthRect]? {
        guard openings > 0 else { return [] }
        guard let w = v("cc.owid"), let oh = v("cc.ohei"), w > 0, oh > 0, Double(openings) * w < l, oh < h else { return nil }
        return (0..<openings).map { i in
            let cx = l * (Double(i) + 0.5) / Double(openings)
            return DepthRect(x: cx - w / 2, y: (h - oh) / 2, w: w, h: oh, depth: t)
        }
    }

    var edges: Set<ConcreteCalc.Edge> {
        var s = Set<ConcreteCalc.Edge>()
        for c in edgesRaw {
            switch c {
            case "N": s.insert(.north)
            case "E": s.insert(.east)
            case "S": s.insert(.south)
            case "W": s.insert(.west)
            default: break
            }
        }
        return s
    }

    // MARK: Drawing (from the same measurements)

    var scene: ConcreteScene {
        var sc = ConcreteScene()
        func dim(_ a: V3, _ b: V3, _ off: V3, _ key: String) {
            sc.dims.append(SolidDim(a: a, b: b, offset: off, key: key, title: title(key)))
        }
        switch kind {
        case .slabRect, .slabSloped:
            let l = d("cc.len"), w = d("cc.wid")
            let g = max(l, w) * 0.12
            if kind == .slabRect {
                let t = d("cc.thick")
                sc.solids = [.box(0, 0, 0, l, w, t)]
                dim(V3(l, 0, 0), V3(l, 0, t), V3(g, 0, 0), "cc.thick")
                if slabOpenings > 0 {
                    let ol = min(d("cc.sol"), l / Double(slabOpenings) * 0.8), ow = min(d("cc.sow"), w * 0.8)
                    for i in 0..<slabOpenings {
                        let cx = l * (Double(i) + 0.5) / Double(slabOpenings)
                        sc.solids.append(.box(cx - ol / 2, (w - ow) / 2, 0, cx + ol / 2, (w + ow) / 2, t, .opening))
                    }
                    let cx = l * (Double(slabOpenings) - 0.5) / Double(slabOpenings)
                    dim(V3(cx - ol / 2, (w + ow) / 2, t), V3(cx + ol / 2, (w + ow) / 2, t), V3(0, 0, 0), "cc.sol")
                    dim(V3(cx + ol / 2, (w - ow) / 2, t), V3(cx + ol / 2, (w + ow) / 2, t), V3(0, 0, 0), "cc.sow")
                }
            } else {
                let a = d("cc.thick1"), b = d("cc.thick2")
                sc.solids = [.profile([(0, 0), (l, 0), (l, a), (0, b)], width: w)]
                dim(V3(l, 0, 0), V3(l, 0, a), V3(g, 0, 0), "cc.thick1")
                dim(V3(0, 0, 0), V3(0, 0, b), V3(0, -g, 0), "cc.thick2")
            }
            dim(V3(0, w, 0), V3(l, w, 0), V3(0, g, 0), "cc.len")
            dim(V3(l, 0, 0), V3(l, w, 0), V3(g, 0, 0), "cc.wid")
            sc.resultAt = V3(l / 2, w / 2, 0)
        case .slabRound:
            let dia = d("cc.dia"), t = d("cc.thick"), r = dia / 2
            sc.solids = [.cylinder(r, r, dia, z0: 0, z1: t)]
            let g = dia * 0.12
            dim(V3(0, dia + g * 0.2, t), V3(dia, dia + g * 0.2, t), V3(0, g * 0.5, 0), "cc.dia")
            dim(V3(dia, r, 0), V3(dia, r, t), V3(g, 0, 0), "cc.thick")
            sc.resultAt = V3(r, r, t)
        case .slabTriangle:
            let b = d("cc.base"), h = d("cc.height"), t = d("cc.thick")
            sc.solids = [.prism([V3(0, h, 0), V3(b, h, 0), V3(b * 0.35, 0, 0)], V3(0, 0, t))]
            let g = max(b, h) * 0.12
            dim(V3(0, h, 0), V3(b, h, 0), V3(0, g, 0), "cc.base")
            dim(V3(b * 0.35, 0, t), V3(b * 0.35, h, t), V3(0, 0, 0), "cc.height")
            dim(V3(b, h, 0), V3(b, h, t), V3(g, 0, 0), "cc.thick")
            sc.resultAt = V3(b * 0.45, h * 0.66, t)
        case .slabL:
            let l = d("cc.len"), w = d("cc.wid"), cl = min(d("cc.cutLen"), l * 0.9), cw = min(d("cc.cutWid"), w * 0.9), t = d("cc.thick")
            // The missing corner is at the back right.
            sc.solids = [.prism([V3(0, 0, 0), V3(l - cl, 0, 0), V3(l - cl, cw, 0), V3(l, cw, 0), V3(l, w, 0), V3(0, w, 0)], V3(0, 0, t))]
            let g = max(l, w) * 0.12
            dim(V3(0, w, 0), V3(l, w, 0), V3(0, g, 0), "cc.len")
            dim(V3(l, cw, 0), V3(l, w, 0), V3(g, 0, 0), "cc.wid")
            dim(V3(l - cl, 0, t), V3(l, 0, t), V3(0, -g * 0.6, 0), "cc.cutLen")
            dim(V3(l + g * 0.25, 0, t), V3(l + g * 0.25, cw, t), V3(0, 0, 0), "cc.cutWid")
            dim(V3(0, w, 0), V3(0, w, t), V3(-g, 0, 0), "cc.thick")
            sc.resultAt = V3(l * 0.4, w * 0.5, t)
        case .footStrip:
            let l = d("cc.flen"), w = d("cc.fwid"), h = d("cc.fdep")
            sc.solids = [.box(0, 0, 0, l, w, h)]
            let g = max(l * 0.08, w * 0.5)
            dim(V3(0, w, 0), V3(l, w, 0), V3(0, g, 0), "cc.flen")
            dim(V3(l, 0, h), V3(l, w, h), V3(g, 0, 0), "cc.fwid")
            dim(V3(0, w, 0), V3(0, w, h), V3(-g, 0, 0), "cc.fdep")
            sc.resultAt = V3(l / 2, w / 2, h)
        case .footPerimeter, .wallFoundation:
            let foot = kind == .footPerimeter
            let b = foot ? d("cc.fwid") : d("cc.wthk"), h = foot ? d("cc.fdep") : d("cc.whei")
            let (lo, wo) = ConcreteCalc.ringOutside(reference, length: d("cc.plen"), width: d("cc.pwid"), ring: b)
            let bb = min(b, min(lo, wo) * 0.45)
            sc.solids = ring(lo, wo, bb, z0: 0, z1: h)
            let g = max(lo, wo) * 0.1
            // Length and width shown where they were measured.
            let inset: Double = reference == .outside ? 0 : (reference == .inside ? bb : bb / 2)
            dim(V3(inset, wo - inset, h), V3(lo - inset, wo - inset, h), V3(0, g + inset, 0), "cc.plen")
            dim(V3(lo - inset, inset, h), V3(lo - inset, wo - inset, h), V3(g + inset, 0, 0), "cc.pwid")
            dim(V3(0, wo, h), V3(bb, wo, h), V3(0, g * 0.4, 0), foot ? "cc.fwid" : "cc.wthk")
            dim(V3(0, wo, 0), V3(0, wo, h), V3(-g * 0.5, 0, 0), foot ? "cc.fdep" : "cc.whei")
            sc.resultAt = V3(lo / 2, wo / 2, 0)
        case .footStepped:
            let w = d("cc.fwid")
            var x = 0.0, top = 0.0
            var total = 0.0
            for i in 0..<stepCount { total += d("cc.sl\(i)") }
            let g = max(total * 0.06, w * 0.6)
            for i in 0..<stepCount {
                let l = d("cc.sl\(i)"), dd = d("cc.sd\(i)")
                // Each step sits a little lower (elevation changes add no concrete).
                sc.solids.append(.box(x, 0, top - dd, x + l, w, top))
                dim(V3(x, w, top - dd), V3(x + l, w, top - dd), V3(0, g, 0), "cc.sl\(i)")
                if i == 0 { dim(V3(0, w, top - dd), V3(0, w, top), V3(-g, 0, 0), "cc.sd0") }
                x += l
                top -= dd * 0.6
            }
            dim(V3(x, 0, top + d("cc.sd\(stepCount - 1)") * 0.6), V3(x, w, top + d("cc.sd\(stepCount - 1)") * 0.6), V3(g, 0, 0), "cc.fwid")
            sc.resultAt = V3(total / 2, w / 2, 0)
        case .wallRun:
            let t = d("cc.wthk"), h = d("cc.whei")
            // Centreline from the measured lengths (same rule as the volume), each wall turning left.
            var p = (0.0, 0.0)
            var dir = (1.0, 0.0)
            var total = 0.0
            for i in 0..<wallCount { total += d("cc.wl\(i)") }
            let g = total * 0.05
            for i in 0..<wallCount {
                let ends = Double((i > 0 ? 1 : 0) + (i < wallCount - 1 ? 1 : 0))
                let measured = d("cc.wl\(i)")
                let c = reference == .outside ? measured - ends * t / 2 : (reference == .inside ? measured + ends * t / 2 : measured)
                let start = (p.0 - dir.0 * (i > 0 ? t / 2 : 0), p.1 - dir.1 * (i > 0 ? t / 2 : 0))
                let q = (p.0 + dir.0 * c, p.1 + dir.1 * c)
                let end = (q.0 + dir.0 * (i < wallCount - 1 ? t / 2 : 0), q.1 + dir.1 * (i < wallCount - 1 ? t / 2 : 0))
                let side = (dir.1 * t / 2, -dir.0 * t / 2)        // right of travel: the outside of left turns
                sc.solids.append(.box(min(start.0, end.0) - abs(side.0), min(start.1, end.1) - abs(side.1), 0,
                                      max(start.0, end.0) + abs(side.0), max(start.1, end.1) + abs(side.1), h))
                let off = V3(dir.1 * g * 1.6, -dir.0 * g * 1.6, 0)
                dim(V3(start.0 + side.0, start.1 + side.1, 0), V3(end.0 + side.0, end.1 + side.1, 0), off, "cc.wl\(i)")
                p = q
                dir = (-dir.1, dir.0)
            }
            dim(V3(0, -t / 2, 0), V3(0, -t / 2, h), V3(0, -g * 1.4, 0), "cc.whei")
            dim(V3(0, -t / 2, h), V3(0, t / 2, h), V3(-g * 0.4, 0, g * 0.8), "cc.wthk")
            sc.resultAt = V3(d("cc.wl0") / 2, 0, h)
        case .footPad, .pierSquare:
            let pad = kind == .footPad
            let a = d(pad ? "cc.padA" : "cc.ca"), b = d(pad ? "cc.padB" : "cc.cb"), h = d(pad ? "cc.fdep" : "cc.phei")
            sc.solids = [.box(0, 0, 0, a, b, h)]
            let g = max(a, b, h) * 0.14
            dim(V3(0, b, 0), V3(a, b, 0), V3(0, g, 0), pad ? "cc.padA" : "cc.ca")
            dim(V3(a, 0, 0), V3(a, b, 0), V3(g, 0, 0), pad ? "cc.padB" : "cc.cb")
            dim(V3(0, b, 0), V3(0, b, h), V3(-g, 0, 0), pad ? "cc.fdep" : "cc.phei")
            sc.resultAt = V3(a / 2, b / 2, h)
        case .footPadRound, .pierRound:
            let pad = kind == .footPadRound
            let dia = d(pad ? "cc.padD" : "cc.dia2"), h = d(pad ? "cc.fdep" : "cc.phei"), r = dia / 2
            sc.solids = [.cylinder(r, r, dia, z0: 0, z1: h)]
            let g = max(dia, h) * 0.14
            dim(V3(0, dia, h), V3(dia, dia, h), V3(0, g * 0.4, 0), pad ? "cc.padD" : "cc.dia2")
            dim(V3(dia, r, 0), V3(dia, r, h), V3(g, 0, 0), pad ? "cc.fdep" : "cc.phei")
            sc.resultAt = V3(r, r, h)
        case .footTapered:
            let a = d("cc.padA"), b = d("cc.padB"), c = min(d("cc.topA"), a), e = min(d("cc.topB"), b), h = d("cc.fdep")
            let x0 = (a - c) / 2, y0 = (b - e) / 2
            sc.solids = [Solid(bottom: [V3(0, 0, 0), V3(a, 0, 0), V3(a, b, 0), V3(0, b, 0)],
                               top: [V3(x0, y0, h), V3(x0 + c, y0, h), V3(x0 + c, y0 + e, h), V3(x0, y0 + e, h)])]
            let g = max(a, b) * 0.14
            dim(V3(0, b, 0), V3(a, b, 0), V3(0, g, 0), "cc.padA")
            dim(V3(a, 0, 0), V3(a, b, 0), V3(g, 0, 0), "cc.padB")
            dim(V3(x0, y0, h), V3(x0 + c, y0, h), V3(0, -g * 0.8, 0), "cc.topA")
            dim(V3(x0, y0, h), V3(x0, y0 + e, h), V3(-g * 0.8, 0, 0), "cc.topB")
            dim(V3(0, b, 0), V3(0, b, h), V3(-g, 0, 0), "cc.fdep")
            sc.resultAt = V3(a / 2, b / 2, h)
        case .wallStraight, .wallTapered:
            let l = d("cc.wlen"), h = d("cc.whei")
            let g = max(l, h) * 0.1
            if kind == .wallStraight {
                let t = d("cc.wthk")
                sc.solids = [.box(0, 0, 0, l, t, h)]
                dim(V3(l, 0, h), V3(l, t, h), V3(g * 0.6, 0, 0), "cc.wthk")
                if openings > 0 {
                    let w = min(d("cc.owid"), l / Double(openings) * 0.8), oh = min(d("cc.ohei"), h * 0.8)
                    for i in 0..<openings {
                        let cx = l * (Double(i) + 0.5) / Double(openings)
                        sc.solids.append(.box(cx - w / 2, 0, (h - oh) / 2, cx + w / 2, t, (h + oh) / 2, .opening))
                    }
                    let cx = l * (Double(openings) - 0.5) / Double(openings)
                    dim(V3(cx - w / 2, t, 0), V3(cx + w / 2, t, 0), V3(0, g * 0.45, 0), "cc.owid")
                    dim(V3(cx - w / 2, t, (h - oh) / 2), V3(cx - w / 2, t, (h + oh) / 2), V3(-w * 0.35, 0, 0), "cc.ohei")
                }
                dim(V3(0, t, 0), V3(l, t, 0), V3(0, g, 0), "cc.wlen")
            } else {
                let a = d("cc.wtop"), b = d("cc.wbot")
                sc.solids = [.endProfile([(0, 0), (b, 0), ((b + a) / 2, h), ((b - a) / 2, h)], length: l)]
                dim(V3(l, (b - a) / 2, h), V3(l, (b + a) / 2, h), V3(g * 0.6, 0, 0), "cc.wtop")
                dim(V3(l, 0, 0), V3(l, b, 0), V3(g * 0.6, 0, 0), "cc.wbot")
                dim(V3(0, b, 0), V3(l, b, 0), V3(0, g, 0), "cc.wlen")
            }
            dim(V3(0, 0, 0), V3(0, 0, h), V3(-g * 0.5, 0, 0), "cc.whei")
            sc.resultAt = V3(l / 2, 0, h)
        case .stairSolid, .stairFill, .stairSuspended:
            stairScene(&sc)
        case .mono:
            let l = d("cc.len"), w = d("cc.wid"), t = d("cc.thick")
            let b = min(d("cc.ewid"), min(l, w) * 0.4), de = max(d("cc.edep"), t * 1.2)
            var slab = Solid.box(0, 0, 0, l, w, t)
            slab.layer = 1
            sc.solids = [slab]
            let below = t - de
            // Strips under the slab, split so the corners are drawn once (same rule as the volume).
            let e = edges
            let y0 = e.contains(.south) ? b : 0, y1 = e.contains(.north) ? w - b : w
            var strips: [Solid] = []
            if e.contains(.south) { strips.append(.box(0, 0, below, l, b, 0)) }
            if e.contains(.north) { strips.append(.box(0, w - b, below, l, w, 0)) }
            if e.contains(.west) { strips.append(.box(0, y0, below, b, y1, 0)) }
            if e.contains(.east) { strips.append(.box(l - b, y0, below, l, y1, 0)) }
            for s in interiorStrips(length: l, width: w, strip: b, depth: de) {
                strips.append(.box(s.rect.x0, y0, below, s.rect.x1, y1, 0))
            }
            for i in strips.indices { strips[i].hideTop = true; strips[i].showHidden = true }
            sc.solids = strips + sc.solids
            let g = max(l, w) * 0.1
            dim(V3(0, w, t), V3(l, w, t), V3(0, g, 0), "cc.len")
            dim(V3(l, 0, t), V3(l, w, t), V3(g, 0, 0), "cc.wid")
            dim(V3(l, 0, 0), V3(l, 0, t), V3(g * 0.45, 0, 0), "cc.thick")
            if !e.isEmpty {
                dim(V3(0, w, below), V3(0, w, t), V3(-g * 0.7, 0, 0), "cc.edep")
                if e.contains(.east) {
                    dim(V3(l - b, w, below), V3(l, w, below), V3(0, g * 0.5, 0), "cc.ewid")
                } else if e.contains(.north) {
                    dim(V3(l, w - b, below), V3(l, w, below), V3(g * 0.5, 0, 0), "cc.ewid")
                } else {
                    let ex = e.contains(.west) ? 0.0 : l - b
                    dim(V3(ex, 0, t), V3(ex + b, 0, t), V3(0, -g * 0.5, 0), "cc.ewid")
                }
            }
            sc.resultAt = V3(l / 2, w / 2, t)
        case .pierOnPad:
            let c = min(d("cc.ca"), d("cc.pad")), hc = d("cc.phei"), f = d("cc.pad"), tf = d("cc.padt")
            let o = (f - c) / 2
            sc.solids = [.box(0, 0, 0, f, f, tf), .box(o, o, tf, o + c, o + c, tf + hc)]
            let g = max(f, hc) * 0.14
            dim(V3(0, f, 0), V3(f, f, 0), V3(0, g, 0), "cc.pad")
            dim(V3(f, 0, 0), V3(f, 0, tf), V3(g * 0.8, 0, 0), "cc.padt")
            dim(V3(o, o + c, tf + hc), V3(o + c, o + c, tf + hc), V3(0, g * 0.6, 0), "cc.ca")
            dim(V3(o + c, o, tf), V3(o + c, o, tf + hc), V3(g, 0, 0), "cc.phei")
            sc.resultAt = V3(f / 2, f / 2, tf)
        case .pierBelled:
            let ds = d("cc.dia2"), hs = d("cc.phei"), db = max(d("cc.bell"), ds), hb = d("cc.bellh"), r = db / 2
            sc.solids = [.frustum(r, r, bottom: db, top: ds, z0: 0, z1: hb), .cylinder(r, r, ds, z0: hb, z1: hb + hs)]
            let g = db * 0.2
            dim(V3(r - ds / 2, r + ds / 2, hb + hs), V3(r + ds / 2, r + ds / 2, hb + hs), V3(0, g, 0), "cc.dia2")
            dim(V3(r + ds / 2, r, hb), V3(r + ds / 2, r, hb + hs), V3(g, 0, 0), "cc.phei")
            dim(V3(0, db, 0), V3(db, db, 0), V3(0, g * 0.6, 0), "cc.bell")
            dim(V3(0, r, 0), V3(0, r, hb), V3(-g, 0, 0), "cc.bellh")
            sc.resultAt = V3(r, r, hb + hs)
        case .postHole:
            let dia = d("cc.hdia"), h = d("cc.hdep"), gr = min(v("cc.grav") ?? 0, h * 0.8), r = dia / 2
            if gr > 0 { sc.solids.append(.cylinder(r, r, dia, z0: 0, z1: gr, .fill)) }
            sc.solids.append(.cylinder(r, r, dia, z0: gr, z1: h))
            let g = max(dia, h) * 0.14
            if postRaw != 0 {
                let p = min(d("cc.post"), dia * 0.7), emb = min(v("cc.embed") ?? (h - gr), h - gr)
                let above = h * 0.35
                if postRaw == 1 {
                    sc.solids.append(.cylinder(r, r, p, z0: h, z1: h + above, .post))
                    sc.solids.append(.cylinder(r, r, p, z0: h - emb, z1: h, .hidden))
                } else {
                    sc.solids.append(.box(r - p / 2, r - p / 2, h, r + p / 2, r + p / 2, h + above, .post))
                    sc.solids.append(.box(r - p / 2, r - p / 2, h - emb, r + p / 2, r + p / 2, h, .hidden))
                }
                dim(V3(r - p / 2, r + p / 2, h + above), V3(r + p / 2, r + p / 2, h + above), V3(0, g * 0.5, 0), "cc.post")
                dim(V3(r - p / 2, r - p / 2, h - emb), V3(r - p / 2, r - p / 2, h), V3(-r - g * 0.9, 0, 0), "cc.embed")
            }
            dim(V3(0, dia, 0), V3(dia, dia, 0), V3(0, g * 0.7, 0), "cc.hdia")
            dim(V3(dia, r, 0), V3(dia, r, h), V3(g * 1.3, 0, 0), "cc.hdep")
            if gr > 0 { dim(V3(dia, r, 0), V3(dia, r, gr), V3(g * 0.5, 0, 0), "cc.grav") }
            sc.resultAt = V3(r, r, h * 0.6)
        }
        return sc
    }

    /// Four walls (or footings) around a rectangle, corners counted once.
    func ring(_ lo: Double, _ wo: Double, _ b: Double, z0: Double, z1: Double) -> [Solid] {
        [.box(0, 0, z0, lo, b, z1), .box(0, b, z0, b, wo - b, z1), .box(lo - b, b, z0, lo, wo - b, z1),
         .box(0, wo - b, z0, lo, wo, z1)]
    }

    func stairScene(_ sc: inout ConcreteScene) {
        func dim(_ a: V3, _ b: V3, _ off: V3, _ key: String) {
            sc.dims.append(SolidDim(a: a, b: b, offset: off, key: key, title: title(key)))
        }
        let n = max(1, steps), t = d("cc.tread"), r = d("cc.riser"), w = d("cc.swid")
        let run = Double(n) * t
        // Side view: x from the bottom step (x = 0) back to the top, z up. Drawn rising away from you.
        var outline: [(Double, Double)] = [(0, 0)]
        for k in 1...n { outline.append((Double(k - 1) * t, Double(k) * r)); outline.append((Double(k) * t, Double(k) * r)) }
        func flip(_ p: [(Double, Double)]) -> [(Double, Double)] { p.map { (run - $0.0, $0.1) } }
        let g = max(run, w) * 0.12
        switch kind {
        case .stairSolid:
            let base = v("cc.base") ?? 0
            var top = Double(n) * r
            var back = run
            var pts = outline
            if stairTop == .landing {
                let land = d("cc.land")
                top = Double(n + 1) * r
                pts.append((run, top)); pts.append((run + land, top))
                back = run + land
            }
            pts.append((back, 0))
            sc.solids = [.profile(flip(pts).map { ($0.0, $0.1 + base) }, width: w)]
            if base > 0 { sc.solids.append(.box(run - back, 0, 0, run, w, base)) }
            if stairTop == .landing { dim(V3(-(back - run), w, top + base), V3(0, w, top + base), V3(0, g, 0), "cc.land") }
            if base > 0 { dim(V3(run, w, 0), V3(run, w, base), V3(g * 0.6, 0, 0), "cc.base") }
            dim(V3(run - t, w, base), V3(run, w, base), V3(0, g, 0), "cc.tread")
            dim(V3(run, 0, base), V3(run, 0, r + base), V3(g * 0.7, 0, 0), "cc.riser")
            dim(V3(run - back, 0, top + base), V3(run - back, w, top + base), V3(-g * 0.7, 0, 0), "cc.swid")
            sc.resultAt = V3(run * 0.4, w / 2, top + base)
        case .stairFill:
            let c = d("cc.sthk"), m = r / t, drop = c * (1 + m * m).squareRoot()
            let topY = Double(n) * r - c, x0 = drop / m, xTop = (topY + drop) / m
            var concrete = outline + [(run, Double(n) * r)]
            var fill: [(Double, Double)]
            if xTop <= run {
                concrete += [(run, topY), (xTop, topY), (x0, 0)]
                fill = [(x0, 0), (xTop, topY), (run, topY), (run, 0)]
            } else {
                let yEnd = m * run - drop
                concrete += [(run, yEnd), (x0, 0)]
                fill = [(x0, 0), (run, yEnd), (run, 0)]
            }
            if x0 < run, topY > 0 {
                sc.solids = [.profile(flip(fill), width: w, .fill), .profile(flip(concrete), width: w)]
            } else {
                sc.solids = [.profile(flip(outline + [(run, Double(n) * r), (run, 0)]), width: w)]
            }
            dim(V3(run - t, w, 0), V3(run, w, 0), V3(0, g, 0), "cc.tread")
            dim(V3(run, 0, 0), V3(run, 0, r), V3(g * 0.7, 0, 0), "cc.riser")
            dim(V3(0, w, Double(n) * r - c), V3(0, w, Double(n) * r), V3(-g * 0.6, 0, 0), "cc.sthk")
            dim(V3(0, 0, Double(n) * r), V3(0, w, Double(n) * r), V3(-g * 0.7, 0, g * 0.3), "cc.swid")
            sc.resultAt = V3(run * 0.4, w / 2, Double(n) * r)
        default:
            let c = d("cc.waist"), m = r / t, drop = c * (1 + m * m).squareRoot()
            let pts: [(Double, Double)] = [(0.0, -drop)] + outline.dropFirst() + [(run, Double(n) * r - drop)]
            sc.solids = [.profile(flip(Array(pts)), width: w)]
            dim(V3(run - t, w, -drop), V3(run, w, -drop), V3(0, g, 0), "cc.tread")
            dim(V3(run, 0, 0), V3(run, 0, r), V3(g * 0.7, 0, 0), "cc.riser")
            dim(V3(0, w, Double(n) * r - drop), V3(0, w, Double(n) * r), V3(-g * 0.6, 0, 0), "cc.waist")
            dim(V3(0, 0, Double(n) * r), V3(0, w, Double(n) * r), V3(-g * 0.7, 0, g * 0.3), "cc.swid")
            sc.resultAt = V3(run * 0.4, w / 2, Double(n) * r)
        }
    }

}

struct ConcreteTool: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("cc.kind") private var kindRaw = ConcreteKind.slabRect.rawValue
    @AppStorage("cc.qty") private var quantity = 1
    @AppStorage("cc.reference") private var referenceRaw = ConcreteCalc.Reference.outside.rawValue
    @AppStorage("cc.risers") private var risers = 4
    @AppStorage("cc.stairTop") private var stairTopRaw = ConcreteCalc.StairTop.tread.rawValue
    @AppStorage("cc.landing") private var hasLanding = false
    @AppStorage("cc.openings") private var openings = 0
    @AppStorage("cc.edges") private var edgesRaw = "NESW"
    @AppStorage("cc.post") private var postRaw = 0          // 0 none, 1 round, 2 square
    @AppStorage("cc.stepCount") private var stepCount = 2
    @AppStorage("cc.wallCount") private var wallCount = 2
    @AppStorage("cc.slabOpenings") private var slabOpenings = 0
    @AppStorage("cc.monoStrips") private var monoStrips = 0
    @AppStorage("cc.answerMetric") private var answerMetric = false
    @AppStorage("cc.bag") private var bagName = ConcreteCalc.bagPresets[0].name
    @AppStorage("cc.migrated") private var migrated = false
    @AppStorage("cc.pour") private var pourData = Data()
    @State private var showPour = false
    @State private var showTypes = false
    @State private var showMore = false
    @State private var added = false

    private var kind: ConcreteKind { ConcreteKind(rawValue: kindRaw) ?? .slabRect }
    private var stairTop: ConcreteCalc.StairTop { ConcreteCalc.StairTop(rawValue: stairTopRaw) ?? .tread }
    private func v(_ key: String) -> Double? { store.toolValues[key]?.value }

    private var setup: ConcreteSetup {
        ConcreteSetup(kind: kind, values: store.toolValues.filter { $0.key.hasPrefix("cc.") }.mapValues(\.value),
                      quantity: quantity, reference: ConcreteCalc.Reference(rawValue: referenceRaw) ?? .outside,
                      risers: risers, stairTop: stairTop, openings: openings, edgesRaw: edgesRaw, postRaw: postRaw,
                      stepCount: stepCount, wallCount: wallCount, slabOpenings: slabOpenings, monoStrips: monoStrips)
    }
    private var fields: [ConcreteField] { setup.fields }
    private var steps: Int { setup.steps }

    // MARK: Screen

    var body: some View {
        let su = setup
        let res = su.result
        let anyTyped = fields.contains { v($0.key) != nil }
        let unit: DisplayUnit = answerMetric ? .cuMeters : .cuYards
        let volume = res.isValid ? store.text(Quantity(value: res.net, dimension: 3), as: unit).text : nil
        Form {
            if let volume {
                let waste = v("cc.waste") ?? 10
                let req = ConcreteCalc.totals(nets: [res.net], wastePercent: waste)?.required ?? res.net
                Section {
                    AnswerCard(items: [AnswerItem(label: tx("Concrete"), value: volume, big: true),
                                       AnswerItem(label: tx("With {0}% waste", store.number(waste, places: 0)),
                                                  value: store.text(Quantity(value: req, dimension: 3), as: unit).text, big: true)])
                }
            }
            Section {
                SystemPicker()
                typeButton
                ConcreteDiagram(scene: su.scene, result: (tx("Concrete"), volume))
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                kindChips
            }
            optionsSection
            Section {
                ForEach(fields.filter { !$0.optional }, id: \.key) { f in
                    MeasureField(title: f.title, key: f.key)
                }
                if let issue = res.issues.first, anyTyped, issue != .missing {
                    Label(tx(issue.rawValue), systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(.red)
                }
            } footer: {
                Text(tx("Tap a measurement on the drawing or here. Mix units freely (ft, in, mm, m)."))
            }
            let extra = fields.filter(\.optional)
            if !extra.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showMore) {
                        ForEach(extra, id: \.key) { f in MeasureField(title: f.title, key: f.key, placeholder: tx("None")) }
                    } label: { Text(tx("Optional")) }
                }
            }
            Section {
                QuantityStepper(tx("Quantity: {0}", "\(quantity)"), value: $quantity, in: 1...500)
                MeasureField(title: tx("Extra for waste"), key: "cc.waste", kind: .number, suffix: "%", placeholder: "10%")
            }
            if res.isValid { resultsSection(res) }
            Section {
                Button {
                    addToPour(res)
                } label: {
                    Label(added ? tx("Added to My Pour") : tx("Add to My Pour"), systemImage: added ? "checkmark" : "plus.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .disabled(!res.isValid)
            } footer: {
                Text(tx("Concrete quantities are estimates based on entered dimensions. Confirm construction dimensions, concrete specifications and structural requirements using project drawings and applicable professional guidance."))
            }
        }
        .navigationTitle(tx("Concrete"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { store.endEdit(); showPour = true } label: {
                    Label(tx("My Pour") + (pour.isEmpty ? "" : " (\(pour.count))"), systemImage: "list.bullet.rectangle")
                        .labelStyle(.titleAndIcon)
                }
            }
        }
        .sheet(isPresented: $showPour) {
            NavigationStack { ConcretePourView(answerMetric: $answerMetric) }
                .environment(store)
        }
        .sheet(isPresented: $showTypes) {
            NavigationStack { typeGrid }
                .presentationDetents([.medium, .large])
        }
        .charcoalBackground()
        .toolKeypad(fields.map { ToolField(key: $0.key, title: $0.title) } + [ToolField(key: "cc.waste", title: tx("Extra for waste"), kind: .number)])
        .onAppear(perform: migrate)
        .onChange(of: kindRaw) { added = false }
        .onDisappear { store.toolEdit = nil }
    }

    private var typeButton: some View {
        Button { store.endEdit(); showTypes = true } label: {
            HStack(spacing: 12) {
                ConcreteThumb(scene: ConcreteSetup(kind: kind.category.kinds[0]).scene).frame(width: 56, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.category.title).font(.headline).foregroundStyle(.primary)
                    Text(kind.category.subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(tx("Change")).font(.subheadline).foregroundStyle(Color.brand)
            }
        }
    }

    private var typeGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(ConcreteCategory.allCases) { c in
                    Button {
                        if kind.category != c { kindRaw = c.kinds[0].rawValue }
                        showTypes = false
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ConcreteThumb(scene: ConcreteSetup(kind: c.kinds[0]).scene).frame(height: 70)
                            Text(c.title).font(.headline).foregroundStyle(kind.category == c ? Color.brand : .primary)
                            Text(c.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12).fill(kind.category == c ? Color.brand.opacity(0.14) : Color.white.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(kind.category == c ? Color.brand : Color.clear, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
        .navigationTitle(tx("Concrete type"))
        .navigationBarTitleDisplayMode(.inline)
        .charcoalBackground()
    }

    @ViewBuilder private var kindChips: some View {
        let kinds = kind.category.kinds
        if kinds.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(kinds) { k in
                        Button { store.endEdit(); kindRaw = k.rawValue } label: {
                            Text(k.title).font(.subheadline.weight(.medium))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Capsule().fill(k == kind ? Color.brand.opacity(0.2) : Color.white.opacity(0.06)))
                                .overlay(Capsule().stroke(k == kind ? Color.brand : Color.clear, lineWidth: 1))
                                .foregroundStyle(k == kind ? Color.brand : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder private var optionsSection: some View {
        switch kind {
        case .slabRect:
            Section {
                QuantityStepper(tx("Openings: {0}", "\(slabOpenings)"), value: $slabOpenings, in: 0...12)
            } footer: {
                if slabOpenings > 0 { Text(tx("Full-depth openings, spread along the slab.")) }
            }
        case .footStepped:
            Section {
                QuantityStepper(tx("Steps: {0}", "\(stepCount)"), value: $stepCount, in: 2...8)
            } footer: { Text(tx("Each step: its own length and depth. Changes in height add no concrete.")) }
        case .wallRun:
            Section {
                QuantityStepper(tx("Walls: {0}", "\(wallCount)"), value: $wallCount, in: 2...8)
                Picker(tx("Measured to"), selection: $referenceRaw) {
                    Text(tx("Outside")).tag(ConcreteCalc.Reference.outside.rawValue)
                    Text(tx("Inside")).tag(ConcreteCalc.Reference.inside.rawValue)
                    Text(tx("Centre")).tag(ConcreteCalc.Reference.centreline.rawValue)
                }
                .pickerStyle(.segmented)
            } footer: { Text(tx("Square corners, joined end to end. Corners are counted once.")) }
        case .footPerimeter, .wallFoundation:
            Section {
                Picker(tx("Measured to"), selection: $referenceRaw) {
                    Text(tx("Outside")).tag(ConcreteCalc.Reference.outside.rawValue)
                    Text(tx("Inside")).tag(ConcreteCalc.Reference.inside.rawValue)
                    Text(tx("Centre")).tag(ConcreteCalc.Reference.centreline.rawValue)
                }
                .pickerStyle(.segmented)
            } footer: { Text(tx("Corners are counted once.")) }
        case .stairSolid, .stairFill, .stairSuspended:
            Section {
                QuantityStepper(tx("Risers: {0}", "\(risers)"), value: $risers, in: kind == .stairSolid ? 1...30 : 2...30)
                if kind == .stairSolid {
                    Picker(tx("At the top"), selection: $stairTopRaw) {
                        Text(tx("Concrete step")).tag(ConcreteCalc.StairTop.tread.rawValue)
                        Text(tx("Landing")).tag(ConcreteCalc.StairTop.landing.rawValue)
                        Text(tx("Floor")).tag(ConcreteCalc.StairTop.floor.rawValue)
                    }
                    .pickerStyle(.segmented)
                }
            } footer: {
                Text(tx("Treads: {0}", "\(steps)"))
            }
        case .wallStraight:
            Section {
                QuantityStepper(tx("Openings: {0}", "\(openings)"), value: $openings, in: 0...12)
            } footer: {
                if openings > 0 { Text(tx("Openings go through the wall and are spread evenly.")) }
            }
        case .mono:
            Section {
                ForEach([("W", "back left"), ("S", "back right"), ("E", "front right"), ("N", "front left")], id: \.0) { code, name in
                    Toggle(tx("Footing on the {0} side", tx(name)), isOn: Binding(
                        get: { edgesRaw.contains(code) },
                        set: { on in
                            var s = edgesRaw.replacingOccurrences(of: code, with: "")
                            if on { s += code }
                            edgesRaw = s
                        }))
                }
                QuantityStepper(tx("Interior footings: {0}", "\(monoStrips)"), value: $monoStrips, in: 0...6)
            } footer: { Text(tx("Only the concrete below the slab is added for each footing; corners count once. Interior footings run across the width, same size as the edges.")) }
        case .postHole:
            Section {
                Picker(tx("Post in the hole"), selection: $postRaw) {
                    Text(tx("None")).tag(0)
                    Text(tx("Round")).tag(1)
                    Text(tx("Square")).tag(2)
                }
                .pickerStyle(.segmented)
            }
        default:
            EmptyView()
        }
    }

    private func resultsSection(_ res: ConcreteResult) -> some View {
        let waste = v("cc.waste") ?? 10
        let total = ConcreteCalc.totals(nets: [res.net], wastePercent: waste)
        let req = total?.required ?? res.net
        let bag = currentBag
        let bags = bag.flatMap { ConcreteCalc.bags(requiredCubicInches: req, yieldLitres: $0.yieldLitres) }
        func vol(_ x: Double, _ u: DisplayUnit) -> String { store.text(Quantity(value: x, dimension: 3), as: u).text }
        let main: DisplayUnit = answerMetric ? .cuMeters : .cuYards
        let other: DisplayUnit = answerMetric ? .cuYards : .cuMeters
        return Section {
            Picker(tx("Answer in"), selection: $answerMetric) {
                Text("m³").tag(true)
                Text("yd³").tag(false)
            }
            .pickerStyle(.segmented)
            ResultRow(tx("Concrete"), vol(res.net, main))
            if res.deductions > 0 { ResultRow(tx("Before deductions"), vol(res.gross, main)) }
            if res.parts.count > 1 {
                ForEach(Array(res.parts.enumerated()), id: \.offset) { _, p in
                    ResultRow("  " + p.name, (p.volume < 0 ? "− " : "") + vol(abs(p.volume), main))
                }
            }
            ResultRow(tx("With {0}% waste", store.number(waste, places: 1)), vol(req, main), highlight: true)
            ResultRow(tx("Same in {0}", other == .cuMeters ? "m³" : "yd³"), vol(req, other) + " · " + vol(req, .cuFeet))
            Picker(tx("Bags"), selection: $bagName) {
                ForEach(ConcreteCalc.bagPresets) { Text($0.name).tag($0.name) }
                Text(tx("Custom yield")).tag("custom")
            }
            if bagName == "custom" {
                MeasureField(title: tx("Litres per bag"), key: "cc.yield", kind: .number, suffix: " L")
            }
            if let bags {
                ResultRow(tx("Bags needed"), "\(bags)")
            }
        } header: {
            Text(tx("Result"))
        } footer: {
            if let bag, !bag.published { Text(tx("Typical yield: check the bag you buy.")) }
            else if bag != nil { Text(tx("Yield from the manufacturer. Bags are rounded up.")) }
        }
    }

    private var currentBag: ConcreteCalc.BagPreset? {
        if bagName == "custom" {
            guard let y = v("cc.yield"), y > 0 else { return nil }
            return ConcreteCalc.BagPreset(name: tx("Custom"), yieldLitres: y, published: true)
        }
        return ConcreteCalc.bagPresets.first { $0.name == bagName } ?? ConcreteCalc.bagPresets[0]
    }

    // MARK: My Pour

    private var pour: [PourItem] { (try? JSONDecoder().decode([PourItem].self, from: pourData)) ?? [] }

    private func addToPour(_ res: ConcreteResult) {
        store.endEdit()
        guard res.isValid else { return }
        let sizes = fields.compactMap { f -> String? in
            guard let x = v(f.key) else { return nil }
            return store.length(x)
        }.joined(separator: " × ")
        var items = pour
        let name = kind.category == .monolithic ? kind.title : kind.category.title + " · " + kind.title
        items.append(PourItem(name: name, detail: (quantity > 1 ? "\(quantity) × " : "") + sizes, net: res.net,
                              parts: res.parts.map { PourItem.Part(name: $0.name, volume: $0.volume) }))
        pourData = (try? JSONEncoder().encode(items)) ?? pourData
        added = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// The old Concrete screen's values carry over once.
    private func migrate() {
        guard !migrated else { return }
        migrated = true
        answerMetric = store.isMetric
        let moves = [("concrete.length", "cc.len"), ("concrete.width", "cc.wid"), ("concrete.depth", "cc.thick"),
                     ("concrete.diameter", "cc.hdia"), ("concrete.holeDepth", "cc.hdep"), ("concrete.waste", "cc.waste")]
        for (old, new) in moves where store.toolValues[new] == nil {
            if let q = store.toolValues[old] { store.toolValues[new] = q }
        }
    }
}

struct PourItem: Codable, Identifiable, Equatable {
    struct Part: Codable, Equatable { var name: String; var volume: Double }
    var id = UUID()
    var name: String
    var detail: String
    /// Cubic inches, no waste.
    var net: Double
    var parts: [Part] = []
}

/// Everything added for one pour: net total, waste once, what to order, bags, trucks and cost.
struct ConcretePourView: View {
    @Environment(CalculatorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var answerMetric: Bool
    @AppStorage("cc.pour") private var pourData = Data()
    @AppStorage("cc.bag") private var bagName = ConcreteCalc.bagPresets[0].name
    @AppStorage("cc.pourName") private var pourName = ""
    @State private var pdfURL: URL?

    private var items: [PourItem] { (try? JSONDecoder().decode([PourItem].self, from: pourData)) ?? [] }
    private func save(_ list: [PourItem]) { pourData = (try? JSONEncoder().encode(list)) ?? pourData }
    private func v(_ key: String) -> Double? { store.toolValues[key]?.value }
    private var unit: DisplayUnit { answerMetric ? .cuMeters : .cuYards }
    private var unitName: String { answerMetric ? "m³" : "yd³" }
    private func vol(_ x: Double, _ u: DisplayUnit? = nil) -> String { store.text(Quantity(value: x, dimension: 3), as: u ?? unit).text }
    /// Cubic inches ↔ the answer unit (for supplier increments, trucks and prices).
    private func toUnit(_ in3: Double) -> Double { answerMetric ? ConcreteUnits.m3(in3) : ConcreteUnits.yd3(in3) }
    private func fromUnit(_ x: Double) -> Double { answerMetric ? ConcreteUnits.fromM3(x) : ConcreteUnits.fromYd3(x) }

    var body: some View {
        let list = items
        let waste = v("cc.waste") ?? 10
        let totals = ConcreteCalc.totals(nets: list.map(\.net), wastePercent: waste)
        Form {
            Section {
                Picker(tx("Answer in"), selection: $answerMetric) {
                    Text("m³").tag(true)
                    Text("yd³").tag(false)
                }
                .pickerStyle(.segmented)
            }
            Section {
                if list.isEmpty {
                    Text(tx("Nothing yet. Use Add to My Pour on the Concrete screen.")).foregroundStyle(.secondary)
                }
                ForEach(list) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(item.name)
                            Spacer()
                            Text(vol(item.net)).foregroundStyle(Color.brand)
                        }
                        if !item.detail.isEmpty { Text(item.detail).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .onDelete { idx in var l = list; l.remove(atOffsets: idx); save(l) }
                .onMove { from, to in var l = list; l.move(fromOffsets: from, toOffset: to); save(l) }
            } header: { Text(tx("Parts")) } footer: {
                if !list.isEmpty { Text(tx("Volumes without waste. Swipe to remove.")) }
            }
            if let totals, !list.isEmpty {
                Section {
                    ResultRow(tx("Net concrete"), vol(totals.net))
                    MeasureField(title: tx("Extra for waste"), key: "cc.waste", kind: .number, suffix: "%", placeholder: "10%")
                    ResultRow(tx("Waste"), vol(totals.waste))
                    ResultRow(tx("Concrete needed"), vol(totals.required), highlight: true)
                } header: { Text(tx("Total")) } footer: { Text(tx("Waste is added once, to the whole pour.")) }
                orderSection(totals.required)
                bagSection(totals.required)
                Section {
                    ShareLink(item: summary(list, totals)) {
                        Label(tx("Share the pour"), systemImage: "square.and.arrow.up")
                    }
                    if let url = pdfURL {
                        ShareLink(item: url) { Label(tx("Share the pour (PDF)"), systemImage: "doc.richtext") }
                    }
                    Button(pdfURL == nil ? tx("Make a PDF") : tx("Update the PDF"), systemImage: "printer") {
                        store.endEdit()
                        pdfURL = pdf(list, totals)
                    }
                    Button(tx("Clear the pour"), role: .destructive) { save([]) }
                }
            }
        }
        .navigationTitle(tx("My Pour"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button(tx("Done")) { store.endEdit(); dismiss() } }
            ToolbarItem(placement: .topBarLeading) { if !list.isEmpty { EditButton() } }
        }
        .charcoalBackground()
        .toolKeypad([ToolField(key: "cc.waste", title: tx("Extra for waste"), kind: .number),
                     ToolField(key: "cc.inc", title: tx("Order in steps of"), kind: .number),
                     ToolField(key: "cc.min", title: tx("Minimum order"), kind: .number),
                     ToolField(key: "cc.truck", title: tx("Truck holds"), kind: .number),
                     ToolField(key: "cc.price", title: tx("Price per {0}", unitName), kind: .number)])
    }

    private func orderSection(_ required: Double) -> some View {
        let inc = v("cc.inc") ?? (answerMetric ? 0.25 : 0.25)
        let order = ConcreteCalc.supplierOrder(required: toUnit(required), increment: inc, minimum: v("cc.min") ?? 0)
        let loads = order.flatMap { o in v("cc.truck").flatMap { ConcreteCalc.loads(order: o, truck: $0) } }
        return Section {
            MeasureField(title: tx("Order in steps of"), key: "cc.inc", kind: .number, suffix: " " + unitName,
                         placeholder: "0.25 " + unitName)
            MeasureField(title: tx("Minimum order"), key: "cc.min", kind: .number, suffix: " " + unitName, placeholder: tx("None"))
            MeasureField(title: tx("Truck holds"), key: "cc.truck", kind: .number, suffix: " " + unitName, placeholder: tx("Optional"))
            MeasureField(title: tx("Price per {0}", unitName), key: "cc.price", kind: .number, suffix: " $", placeholder: tx("Optional"))
            if let order {
                ResultRow(tx("Order"), store.number(order, places: 2) + " " + unitName, highlight: true)
                if let loads {
                    ResultRow(tx("Truck loads"), loads.loads == 1 ? "1" :
                                tx("{0} (last {1})", "\(loads.loads)", store.number(loads.last, places: 2) + " " + unitName))
                }
                if let price = v("cc.price") {
                    ResultRow(tx("Concrete cost"), "$" + store.number(order * price, places: 2))
                }
            }
        } header: { Text(tx("Ready-mix order")) } footer: {
            Text(tx("Rounded up to your supplier's steps. Delivery fees, short-load charges and taxes aren't included."))
        }
    }

    private func bagSection(_ required: Double) -> some View {
        let bag: ConcreteCalc.BagPreset? = bagName == "custom"
            ? v("cc.yield").map { ConcreteCalc.BagPreset(name: tx("Custom"), yieldLitres: $0, published: true) }
            : (ConcreteCalc.bagPresets.first { $0.name == bagName } ?? ConcreteCalc.bagPresets[0])
        return Section {
            Picker(tx("Bags"), selection: $bagName) {
                ForEach(ConcreteCalc.bagPresets) { Text($0.name).tag($0.name) }
                Text(tx("Custom yield")).tag("custom")
            }
            if let bag, let n = ConcreteCalc.bags(requiredCubicInches: required, yieldLitres: bag.yieldLitres) {
                ResultRow(tx("Bags needed"), "\(n)")
            }
        } header: { Text(tx("Bagged concrete")) } footer: {
            Text(tx("{0} L per bag. Check the bag you buy.", store.number(bag?.yieldLitres ?? 0, places: 2)))
        }
    }

    /// White, printable page of the pour (same numbers as the screen).
    @MainActor private func pdf(_ list: [PourItem], _ t: ConcreteCalc.Totals) -> URL? {
        let lines = summary(list, t).components(separatedBy: "\n")
        let page = VStack(alignment: .leading, spacing: 5) {
            Text(lines.first ?? "").font(.title2.bold())
            ForEach(Array(lines.dropFirst().enumerated()), id: \.offset) { _, line in
                Text(line).font(line.hasPrefix("•") ? .callout.bold() : .callout)
            }
        }
        .padding(40)
        .frame(width: 612, alignment: .leading)
        .foregroundStyle(.black)
        .background(.white)
        let renderer = ImageRenderer(content: page)
        renderer.proposedSize = ProposedViewSize(width: 612, height: nil)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(tx("Concrete pour") + ".pdf")
        var ok = false
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: CGSize(width: size.width, height: max(size.height, 792)))
            guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            ctx.beginPDFPage(nil)
            ctx.translateBy(x: 0, y: box.height - size.height)
            draw(ctx)
            ctx.endPDFPage()
            ctx.closePDF()
            ok = true
        }
        return ok ? url : nil
    }

    private func summary(_ list: [PourItem], _ t: ConcreteCalc.Totals) -> String {
        var s = [tx("Concrete pour") + (pourName.isEmpty ? "" : " — " + pourName), ""]
        for i in list {
            s.append("• " + i.name + ": " + vol(i.net) + (i.detail.isEmpty ? "" : " (" + i.detail + ")"))
            if i.parts.count > 1 {
                for p in i.parts { s.append("    " + p.name + ": " + (p.volume < 0 ? "−" : "") + vol(abs(p.volume))) }
            }
        }
        s.append("")
        s.append(tx("Net concrete") + ": " + vol(t.net) + " (" + vol(t.net, answerMetric ? .cuYards : .cuMeters) + ")")
        s.append(tx("Waste") + " " + store.number(t.wastePercent, places: 1) + "%: " + vol(t.waste))
        s.append(tx("Concrete needed") + ": " + vol(t.required) + " (" + vol(t.required, answerMetric ? .cuYards : .cuMeters) + ")")
        if let o = ConcreteCalc.supplierOrder(required: toUnit(t.required), increment: v("cc.inc") ?? 0.25, minimum: v("cc.min") ?? 0) {
            s.append(tx("Order") + ": " + store.number(o, places: 2) + " " + unitName)
            if let truck = v("cc.truck"), let l = ConcreteCalc.loads(order: o, truck: truck) {
                s.append(tx("Truck loads") + ": " + (l.loads == 1 ? "1" : tx("{0} (last {1})", "\(l.loads)", store.number(l.last, places: 2) + " " + unitName)))
            }
            if let price = v("cc.price") { s.append(tx("Concrete cost") + ": $" + store.number(o * price, places: 2)) }
        }
        let bag: ConcreteCalc.BagPreset? = bagName == "custom"
            ? v("cc.yield").map { ConcreteCalc.BagPreset(name: tx("Custom"), yieldLitres: $0, published: true) }
            : ConcreteCalc.bagPresets.first { $0.name == bagName }
        if let bag, let n = ConcreteCalc.bags(requiredCubicInches: t.required, yieldLitres: bag.yieldLitres) {
            s.append(tx("Bags needed") + ": \(n) × " + bag.name)
        }
        s.append("")
        s.append(tx("Concrete quantities are estimates based on entered dimensions. Confirm construction dimensions, concrete specifications and structural requirements using project drawings and applicable professional guidance."))
        return s.joined(separator: "\n")
    }
}
