import Foundation

// Common sheet metal trims (roofing, siding, gutters) built the way a user would in the editor: straight sections,
// bends at any angle, 180° fold backs, and hems at the ends. Dimensions are typical, not a manufacturer's.

private let l = TrimTurn.left, r = TrimTurn.right

private func cat(_ heading: Double, _ parts: [(Double, Double, TrimTurn)], start: TrimHem? = nil, end: TrimHem? = nil,
                 face: TrimFace = .a) -> TrimProfile {
    var p = TrimProfile()
    p.heading = heading
    for (k, part) in parts.enumerated() {
        p.segments.append(TrimSegment(length: part.0, bend: k == 0 ? nil : TrimBend(included: part.1, turn: part.2)))
    }
    p.startHem = start
    p.endHem = end
    p.finishedFace = face
    p.showOverall = false
    return p
}

private func closed(_ to: TrimFace = .b, _ len: Double = 0.5) -> TrimHem { TrimHem(type: .closed, length: len, toward: to) }
private func open(_ to: TrimFace = .b) -> TrimHem { TrimHem(type: .open, length: 0.5, gap: 0.125, toward: to) }
private func kick(_ to: TrimFace = .a) -> TrimHem { TrimHem(type: .dripKick, length: 0.5, included: 135, toward: to) }
private func teardrop(_ to: TrimFace = .b) -> TrimHem { TrimHem(type: .teardrop, length: 0.5, gap: 0.125, toward: to) }

let trimCatalog: [(name: String, profile: TrimProfile)] = [
    // Roofing
    ("Eave flashing", cat(-18, [(4, 0, l), (3, 108, r)], end: kick())),
    ("Eave, teardrop hem", cat(-18, [(4, 0, l), (3, 108, r)], end: teardrop())),
    ("Gable / rake trim", cat(90, [(1, 0, l), (4, 90, r), (4, 90, r)], end: kick())),
    ("Ridge cap", cat(18, [(6, 0, l), (6, 144, r)], start: closed(), end: closed())),
    ("Ridge cap, raised peak", cat(18, [(5, 0, l), (1, 108, l), (2, 90, r), (1, 90, r), (5, 108, l)], start: closed(), end: closed())),
    ("Hip cap", cat(25, [(6, 0, l), (6, 130, r)], start: open(), end: open())),
    ("Sidewall flashing", cat(0, [(4, 0, l), (5, 90, l)], end: closed())),
    ("Endwall / headwall", cat(-90, [(5, 0, l), (6, 108, l)], start: closed())),
    ("Transition (pitch change)", cat(-10, [(6, 0, l), (6, 155, r)])),
    ("W-valley", cat(-20, [(8, 0, l), (1, 90, l), (1, 40, r), (8, 90, l)], start: open(), end: open())),
    ("High side / peak (shed)", cat(18, [(5, 0, l), (4, 72, r)], end: kick())),
    ("Counter flashing (reglet)", cat(0, [(0.75, 0, l), (4, 90, r)], end: closed())),
    ("Step flashing", cat(0, [(4, 0, l), (4, 90, l)])),
    ("Drip edge", TrimTemplate.dripEdge.profile),
    ("Gutter apron", cat(-18, [(4, 0, l), (2, 108, r), (1, 120, r)])),
    ("Coping / parapet cap", TrimTemplate.parapetCap.profile),
    ("Fascia cover", TrimTemplate.fascia.profile),
    // Gutters
    ("Box gutter", cat(-90, [(6, 0, l), (5, 90, l), (5, 90, l)], end: closed(.a))),
    ("K-style gutter (faceted)", cat(-90, [(5, 0, l), (4.5, 90, l), (1, 90, l), (1.5, 135, r), (1.5, 135, l), (1, 135, l), (1, 135, r)], end: closed(.a))),
    // Siding and walls
    ("J-trim", TrimTemplate.jChannel.profile),
    ("Outside corner", TrimTemplate.outsideCorner.profile),
    ("Outside corner, 2 fins", cat(0, [(2.125, 0, l), (0.875, 90, l), (0.875, 0, r), (2.125, 90, l), (2.125, 0, r), (6, 90, l)])),
    ("Stepped (reveal) corner", cat(0, [(3, 0, l), (0.5, 90, r), (0.5, 90, l), (3, 90, r)])),
    ("Inside corner", TrimTemplate.insideCorner.profile),
    ("Inside corner with lips", cat(0, [(0.5, 0, l), (3.5, 90, l), (3.5, 90, r), (0.5, 90, l)])),
    ("Base flashing", TrimTemplate.baseFlashing.profile),
    ("Starter strip", cat(-90, [(2, 0, l), (0.5, 90, l), (0.5, 45, l)])),
    ("Z-flashing", TrimTemplate.zFlashing.profile),
    ("F-channel (soffit)", cat(-90, [(2.25, 0, l), (0.75, 0, l), (0.5, 90, r), (0.375, 90, l)])),
    ("Window head / drip cap", TrimTemplate.windowHead.profile),
    ("Window sill", TrimTemplate.windowSill.profile),
    ("Window / door jamb", cat(0, [(1.5, 0, l), (1, 90, r), (2.5, 90, l), (0.5, 90, l)])),
    ("Door jamb, hemmed", cat(0, [(4, 0, l), (3.5, 90, l)], start: closed(), end: closed())),
    ("Corner with kick lip", cat(0, [(4, 0, l), (4, 90, l), (0.5, 135, r)])),
    ("Hat channel", TrimTemplate.hatChannel.profile),
    // Drawn on a phone (two fold backs): its measurements used to pile up on the order form.
    ("Phone sample, 2 folds", cat(0, [(2.25, 0, l), (1.5, 90, l), (1.25, 90, l), (3.5, 0, r), (3.5, 90, r), (1.25, 0, r), (1.5, 90, l), (2.25, 90, l)])),
]
