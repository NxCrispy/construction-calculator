import Foundation

// The roof's material takeoff: every quantity from the same roof model, each category on or off,
// optional prices. Coverages, laps and allowances are the product's: entered, never assumed approved.

enum RoofCovering: String, Codable, CaseIterable { case shingles, metal, other }

struct RoofTakeoffSettings: Equatable {
    var covering: RoofCovering = .shingles
    var shingles = RoofMaterialSettings()
    var nailsPerSquare: Double = 0              // 0 = not counted
    var metal = MetalSettings()
    /// Other coverings (tile, roll roofing…): area one unit covers, and waste.
    var otherCoverage: Double = 0
    var otherWaste: Double = 10

    var sheathingLayout = false                 // false = area estimate
    var sheathing = SheathingSettings()

    var underlayment = true
    var underlaymentWidth: Double = 36
    var underlaymentLength: Double = 1200
    var underlaymentHeadLap: Double = 4
    var underlaymentEndLap: Double = 6

    var iceWater = false
    /// Up the slope from the eave edge.
    var iceWaterUp: Double = 36
    var iceWaterWidth: Double = 36
    var iceWaterLength: Double = 780
    var iceWaterEndLap: Double = 6

    var drip = true
    var fascia = false
    var fasciaLength: Double = 192
    var fasciaOnRakes = true
    var soffit = false
    /// Area one soffit panel covers.
    var soffitPanel: Double = 0
    var ridgeVent = false
    var ridgeVentPiece: Double = 48
    var ridgeVentStop: Double = 6
    var clipsPerSpan: Double = 0
    var wallFlashing: Double = 0
    var flashingPiece: Double = 120
    /// Valley flashing: piece length and lap between pieces.
    /// Step flashing along dormer walls: one piece per shingle course (exposure).
    var stepExposure: Double = 5
    var valleyFlashing = true
    var valleyPiece: Double = 120
    var valleyLap: Double = 6

    /// Deduct openings from these.
    var deductSheathing = true
    var deductCovering = true
    var deductUnderlayment = true
}

enum TakeoffUnit: String { case sheets, bundles, panels, rolls, pieces, units, clips, nails, boards }

struct TakeoffLine: Identifiable, Equatable {
    let id: String
    let title: String
    let quantity: Int
    let unit: TakeoffUnit
    /// What it covers: area or length (inches / square inches), for the detail line.
    let length: Double?
    let area: Double?
    let note: String?
}

struct RoofTakeoff: Equatable {
    let lines: [TakeoffLine]
    let grossArea: Double
    let netArea: Double

    static func up(_ x: Double) -> Int { max(0, Int((x - 1e-9).rounded(.up))) }

    static func make(_ model: RoofModel, _ s: RoofTakeoffSettings, framing: RoofFraming? = nil, detail: FramingDetail? = nil) -> RoofTakeoff {
        var lines: [TakeoffLine] = []
        let gross = model.totalArea, net = model.netArea
        let edges = { (k: RoofEdgeKind) in model.edges.filter { $0.kind == k }.map { model.edgeLength($0) }.filter { $0 > 1e-9 } }
        let eaves = edges(.eave), rakes = edges(.rake), ridges = edges(.ridge), hips = edges(.hip)

        // Sheathing.
        let sheathArea = s.deductSheathing ? net : gross
        if s.sheathingLayout, let layout = SheathingLayout.make(model, framing: framing, rafterThickness: detail?.rafter.thickness ?? 1.5,
                                                                 spacing: detail?.spacingValue ?? 16, s.sheathing) {
            lines.append(TakeoffLine(id: "sheathing", title: "Sheathing sheets", quantity: layout.sheets, unit: .sheets, length: nil, area: sheathArea,
                                     note: "Panel layout"))
            if s.clipsPerSpan > 0, let detail, detail.spacingValue > 0 {
                // A clip in each rafter bay along every edge between two rows.
                var spans = 0.0
                for p in layout.planes {
                    let rows = Set(p.pieces.map(\.row))
                    for r in rows where rows.contains(r + 1) {
                        let width = p.pieces.filter { $0.row == r }.reduce(0) { $0 + $1.width }
                        spans += (width / detail.spacingValue).rounded(.up)
                    }
                }
                lines.append(TakeoffLine(id: "clips", title: "Panel clips", quantity: up(spans * s.clipsPerSpan), unit: .clips, length: nil, area: nil, note: nil))
            }
        } else {
            let sheet = s.shingles.sheetWidth * s.shingles.sheetLength
            if sheet > 0 {
                lines.append(TakeoffLine(id: "sheathing", title: "Sheathing sheets", quantity: up(sheathArea * (1 + s.shingles.sheetWaste / 100) / sheet),
                                         unit: .sheets, length: nil, area: sheathArea, note: "Area estimate"))
            }
        }

        // Roof covering.
        let coverArea = s.deductCovering ? net : gross
        switch s.covering {
        case .shingles:
            if let m = RoofMaterials.make(area: coverArea, eaves: eaves, rakes: rakes, ridges: ridges.reduce(0, +), hips: hips.reduce(0, +), s.shingles) {
                lines.append(TakeoffLine(id: "shingles", title: "Field shingles", quantity: m.fieldBundles, unit: .bundles, length: nil, area: coverArea, note: nil))
                if let b = m.starterBundles { lines.append(TakeoffLine(id: "starter", title: "Starter strip", quantity: b, unit: .bundles, length: m.starterLength, area: nil, note: nil)) }
                if let b = m.capBundles { lines.append(TakeoffLine(id: "cap", title: "Hip & ridge cap", quantity: b, unit: .bundles, length: m.capLength, area: nil, note: nil)) }
                if s.nailsPerSquare > 0 {
                    lines.append(TakeoffLine(id: "nails", title: "Roofing nails", quantity: up(m.squares * (1 + s.shingles.shingleWaste / 100) * s.nailsPerSquare),
                                             unit: .nails, length: nil, area: nil, note: nil))
                }
            }
        case .metal:
            if let m = MetalLayout.make(model, s.metal) {
                lines.append(TakeoffLine(id: "metal", title: "Metal panels", quantity: m.count, unit: .panels, length: m.totalLength, area: nil,
                                         note: nil))
            }
        case .other:
            if s.otherCoverage > 0 {
                lines.append(TakeoffLine(id: "other", title: "Roof covering", quantity: up(coverArea * (1 + s.otherWaste / 100) / s.otherCoverage),
                                         unit: .units, length: nil, area: coverArea, note: nil))
            }
        }

        // Underlayment: each course covers its width less the head lap, each roll its length less one end lap.
        let underArea = s.deductUnderlayment ? net : gross
        if s.underlayment {
            let eff = (s.underlaymentWidth - s.underlaymentHeadLap) * (s.underlaymentLength - s.underlaymentEndLap)
            if eff > 0 {
                lines.append(TakeoffLine(id: "underlayment", title: "Underlayment", quantity: up(underArea / eff), unit: .rolls, length: nil, area: underArea, note: nil))
            }
        }
        if s.iceWater, s.iceWaterUp > 0 {
            // The strip up from each eave, on the real surface of each plane.
            var area = 0.0
            for p in model.planes {
                guard let f = RoofPlaneFrame(model, p.id) else { continue }
                area += RoofGeometry2D.area(RoofGeometry2D.clip(f.polygon, u0: -1e9, u1: 1e9, v0: 0, v1: s.iceWaterUp))
            }
            let eff = s.iceWaterWidth * (s.iceWaterLength - s.iceWaterEndLap)
            if eff > 0 {
                lines.append(TakeoffLine(id: "icewater", title: "Ice & water membrane", quantity: up(area / eff), unit: .rolls, length: nil, area: area, note: nil))
            }
        }

        // Linear trims.
        if s.drip, let m = RoofMaterials.make(area: max(gross, 1), eaves: eaves, rakes: rakes, ridges: 0, hips: 0, s.shingles), let n = m.dripPieces {
            lines.append(TakeoffLine(id: "drip", title: "Drip edge", quantity: n, unit: .pieces, length: m.dripLength, area: nil, note: nil))
        }
        if s.fascia, s.fasciaLength > 0 {
            let runs = eaves + (s.fasciaOnRakes ? rakes : [])
            lines.append(TakeoffLine(id: "fascia", title: "Fascia", quantity: runs.reduce(0) { $0 + up($1 / s.fasciaLength) }, unit: .boards,
                                     length: runs.reduce(0, +), area: nil, note: nil))
        }
        if s.soffit, s.soffitPanel > 0 {
            // Level area under the eaves: the roof's plan area beyond the walls (gable ends closed separately).
            let eaveOnly: Double
            switch model.inputs.template {
            case .hip, .pyramid: eaveOnly = model.planArea - model.footprint
            default: eaveOnly = model.length * (model.inputs.eave1 + (model.inputs.template == .shed ? 0 : model.inputs.eave2))
            }
            if eaveOnly > 0 {
                lines.append(TakeoffLine(id: "soffit", title: "Soffit", quantity: up(eaveOnly / s.soffitPanel), unit: .panels, length: nil, area: eaveOnly, note: nil))
            }
        }
        if s.ridgeVent, s.ridgeVentPiece > 0 {
            let runs = ridges.map { max(0, $0 - 2 * s.ridgeVentStop) }.filter { $0 > 0 }
            if !runs.isEmpty {
                lines.append(TakeoffLine(id: "ridgevent", title: "Ridge vent", quantity: runs.reduce(0) { $0 + up($1 / s.ridgeVentPiece) }, unit: .pieces,
                                         length: runs.reduce(0, +), area: nil, note: nil))
            }
        }
        let valleys = edges(.valley)
        if s.valleyFlashing, !valleys.isEmpty, s.valleyPiece > s.valleyLap {
            let n = valleys.reduce(0) { $0 + max(1, up(($1 - s.valleyLap) / (s.valleyPiece - s.valleyLap))) }
            lines.append(TakeoffLine(id: "valley", title: "Valley flashing", quantity: n, unit: .pieces, length: valleys.reduce(0, +), area: nil, note: nil))
        }
        let df = model.dormerFlashing
        if df.step > 0, s.stepExposure > 0 {
            lines.append(TakeoffLine(id: "step", title: "Step flashing", quantity: up(df.step / s.stepExposure), unit: .pieces, length: df.step, area: nil, note: nil))
        }
        if df.apron > 0, s.flashingPiece > 0 {
            lines.append(TakeoffLine(id: "apron", title: "Dormer apron flashing", quantity: up(df.apron / s.flashingPiece), unit: .pieces, length: df.apron, area: nil, note: nil))
        }
        if s.wallFlashing > 0, s.flashingPiece > 0 {
            lines.append(TakeoffLine(id: "flashing", title: "Wall flashing", quantity: up(s.wallFlashing / s.flashingPiece), unit: .pieces,
                                     length: s.wallFlashing, area: nil, note: nil))
        }

        // Framing lumber from the cut list.
        if let framing, let detail {
            let list = RoofCutList.make(framing, detail)
            for lumber in list.boards.keys.sorted(by: { $0.depth < $1.depth }) {
                let byStock = Dictionary(grouping: list.boards[lumber] ?? [], by: \.stock)
                for (stock, b) in byStock.sorted(by: { $0.key > $1.key }) {
                    lines.append(TakeoffLine(id: "lumber.\(lumber.thickness)x\(lumber.depth).\(stock)", title: "Framing lumber", quantity: b.count, unit: .boards,
                                             length: stock, area: nil, note: "\(lumber.thickness)x\(lumber.depth)"))
                }
            }
            if framing.ridge > 0, detail.ridgeBoard {
                lines.append(TakeoffLine(id: "ridgeboard", title: "Ridge board", quantity: 1, unit: .boards, length: framing.ridge, area: nil, note: nil))
            }
        }
        return RoofTakeoff(lines: lines, grossArea: gross, netArea: net)
    }

    /// Prices by line id, tax in %: subtotal, tax, total (nil when no line has a price).
    static func cost(_ lines: [TakeoffLine], prices: [String: Double], tax: Double) -> (subtotal: Double, tax: Double, total: Double)? {
        let priced = lines.compactMap { l in prices[l.id].map { Double(l.quantity) * $0 } }
        guard !priced.isEmpty else { return nil }
        let sub = priced.reduce(0, +)
        return (sub, sub * tax / 100, sub * (1 + tax / 100))
    }
}
