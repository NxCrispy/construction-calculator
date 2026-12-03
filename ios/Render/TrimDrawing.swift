import CoreGraphics
import CoreText
import Foundation

// Trim drawing: lays out dimensions and draws a profile into any CGContext (editor canvas, thumbnails, PDF).
// Coordinates here are "view" points: x right, y down. World geometry comes only from TrimGeometry.

/// World (inches, y up) ↔ view (points, y down).
struct TrimViewTransform: Equatable {
    var scale: CGFloat = 40
    var offset: CGPoint = .zero

    func point(_ v: Vec2) -> CGPoint { CGPoint(x: offset.x + CGFloat(v.x) * scale, y: offset.y - CGFloat(v.y) * scale) }
    func world(_ p: CGPoint) -> Vec2 { Vec2(x: Double((p.x - offset.x) / scale), y: Double((offset.y - p.y) / scale)) }

    /// Fits world bounds inside `rect`, leaving `padding` points around for dimensions.
    static func fit(_ b: (min: Vec2, max: Vec2), in rect: CGRect, padding: CGFloat) -> TrimViewTransform {
        let w = max(b.max.x - b.min.x, 0.25), h = max(b.max.y - b.min.y, 0.25)
        let availW = max(rect.width - 2 * padding, 10), availH = max(rect.height - 2 * padding, 10)
        let s = min(availW / CGFloat(w), availH / CGFloat(h))
        let cx = (b.min.x + b.max.x) / 2, cy = (b.min.y + b.max.y) / 2
        return TrimViewTransform(scale: s, offset: CGPoint(x: rect.midX - CGFloat(cx) * s, y: rect.midY + CGFloat(cy) * s))
    }
}

/// Things on the drawing you can tap.
enum TrimHit: Equatable {
    case segment(Int), bend(Int), hem(TrimEnd), dimension(Int), hemDimension(TrimEnd), finishLabel
}

struct TrimStyle {
    var line: CGColor
    var finish: CGColor
    var dimension: CGColor
    var text: CGColor
    var subtle: CGColor
    var selection: CGColor
    var error: CGColor
    var grid: CGColor?
    var lineWidth: CGFloat = 2
    /// What's behind the drawing (vent holes are cut out in it). Nil: white paper.
    var background: CGColor?
    var fontSize: CGFloat = 12

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }

    /// Editor: amber lines on charcoal.
    static let screen = TrimStyle(line: rgb(1, 0.667, 0), finish: rgb(1, 1, 1), dimension: rgb(0.557, 0.557, 0.576),
                                  text: rgb(1, 1, 1), subtle: rgb(0.557, 0.557, 0.576), selection: rgb(0.35, 0.78, 1),
                                  error: rgb(1, 0.27, 0.23), grid: rgb(0.5, 0.5, 0.55, 0.13), background: rgb(22 / 255, 23 / 255, 26 / 255))

    /// Paper: black ink on white, optional colour accents.
    static func paper(colour: Bool) -> TrimStyle {
        TrimStyle(line: rgb(0, 0, 0), finish: colour ? rgb(0.85, 0.5, 0) : rgb(0, 0, 0), dimension: rgb(0.1, 0.1, 0.1),
                  text: rgb(0, 0, 0), subtle: rgb(0.35, 0.35, 0.35), selection: rgb(0, 0, 0), error: colour ? rgb(0.8, 0, 0) : rgb(0, 0, 0),
                  grid: nil, lineWidth: 1.4, fontSize: 8.5)
    }
}

struct TrimDrawOptions {
    var dimensions = true
    var selection: TrimHit?
    var issues: [TrimIssue] = []
    /// Show the finished-face line and label.
    var finish = true
    /// Thumbnails: just the shape.
    var thumbnail = false
    /// Paper: level text, short hem callouts, no corner dots. 90° bends and fold backs aren't labelled; every other angle is.
    var clean = false
    /// Editor: measurements hidden with the eraser show faded (so they can be brought back). Paper leaves them out.
    var showHidden = false
    /// Order sheet: each length written right beside its section (no dimension lines), so the trim can be drawn big.
    var legLabels = false
    /// Order sheet: the metal itself sits in the middle of the box (top to bottom and left to right); the measurements
    /// and the colour label only limit how big it can be drawn.
    var centreShape = false
    /// Editor: measurements placed exactly as on the order sheet (level text, 90° bends not marked), so what overlaps
    /// on paper overlaps here too. Drawn in the editor's style.
    var paperLabels = false
    var levelLayout: Bool { clean || paperLabels }
    /// Editor with the keypad up (less room): 90° bends aren't marked unless picked, so the lengths can be read.
    var quietRightAngles = false
    /// Keep the colour label inside this area (the order-sheet box) when there's room.
    var labelArea: CGRect?
}

struct TrimDimensionMark {
    var target: TrimHit
    var a: CGPoint
    var b: CGPoint
    var extensions: [(CGPoint, CGPoint)]
    var text: String
    var subtext: String?
    var textCenter: CGPoint
    var angle: CGFloat
    var textSize: CGSize
    var faded = false
    /// Box around the text as drawn (turned text takes its turned footprint).
    var textRect: CGRect {
        let c = abs(cos(angle)), s = abs(sin(angle))
        let w = textSize.width * c + textSize.height * s, h = textSize.width * s + textSize.height * c
        return CGRect(x: textCenter.x - w / 2 - 2, y: textCenter.y - h / 2 - 2, width: w + 4, height: h + 4)
    }
}

struct TrimAngleMark {
    var bend: Int?
    var center: CGPoint
    var arc: [CGPoint]
    var text: String
    var textCenter: CGPoint
    var textSize: CGSize
    var faded = false
    var textRect: CGRect { CGRect(x: textCenter.x - textSize.width / 2, y: textCenter.y - textSize.height / 2,
                                  width: textSize.width, height: textSize.height) }
}

/// Lays out a profile: the drawing, its dimensions (no duplicates, no overlaps where it can help it) and the finish label.
struct TrimLayout {
    let geometry: TrimGeometry
    let view: TrimViewTransform
    let main: [CGPoint]
    /// Each section's own ends (they differ from the corners only at a fold back), and the sheet as drawn.
    let sections: [(CGPoint, CGPoint)]
    /// Sections with vent holes, and the vented band of each (fractions of the section).
    let ventSpans: [(Int, (Double, Double))]
    var ventedSections: [Int] { ventSpans.map(\.0) }
    /// How each vented section is punched.
    let ventStyles: [Int: TrimVentStyle]
    let sheet: [CGPoint]
    let startHem: [CGPoint]
    let endHem: [CGPoint]
    var dimensions: [TrimDimensionMark] = []
    var angles: [TrimAngleMark] = []
    var finishLine: [CGPoint] = []
    var finishText: String?
    var finishLabelCenter: CGPoint = .zero
    var finishLabelSize: CGSize = .zero
    var finishLeaderEnd: CGPoint = .zero
    let fontSize: CGFloat

    var finishLabelRect: CGRect {
        CGRect(x: finishLabelCenter.x - finishLabelSize.width / 2 - 3, y: finishLabelCenter.y - finishLabelSize.height / 2 - 2,
               width: finishLabelSize.width + 6, height: finishLabelSize.height + 4)
    }

    /// Bounds of everything drawn, in view points.
    /// What a vent says on the order: VENTED, its width (centred or not), the kind of holes and the shop note.
    static func ventText(_ seg: TrimSegment, format: TrimFormat, language: TrimLanguage, width: Double? = nil,
                         centred: Bool = false) -> String {
        var t: String
        if let w = width {
            t = centred ? tr("VENTED {0} CENTRE", language, format.short(w)) : tr("VENTED {0}", language, format.short(w))
        } else {
            t = tr("VENTED", language)
        }
        // The hole spec says it all when there is one (1/4" HOLES @ 1/2" O.C.); otherwise the kind of vent.
        let note = seg.ventNote.trimmingCharacters(in: .whitespaces)
        if !note.isEmpty {
            t += " · " + note.uppercased()
        } else {
            switch seg.ventStyle {
            case .hatch: break
            case .holes: t += " · " + tr("HOLES", language)
            case .slots: t += " · " + tr("SLOTS", language)
            case .louvers: t += " · " + tr("LOUVERS", language)
            }
        }
        return t
    }

    /// Middle of the metal as drawn (hems and folds included), without any text.
    var shapeCenter: CGPoint? {
        let pts = main + startHem + endHem + sheet
        guard let x0 = pts.map(\.x).min(), let x1 = pts.map(\.x).max(), let y0 = pts.map(\.y).min(), let y1 = pts.map(\.y).max()
        else { return nil }
        return CGPoint(x: (x0 + x1) / 2, y: (y0 + y1) / 2)
    }

    /// The metal and its measurements, without the colour label.
    var contentBounds: CGRect {
        var r = CGRect.null
        for p in main + startHem + endHem + sheet { r = r.union(CGRect(x: p.x, y: p.y, width: 0, height: 0)) }
        for d in dimensions { r = r.union(d.textRect).union(CGRect(origin: d.a, size: .zero)).union(CGRect(origin: d.b, size: .zero)) }
        for a in angles { r = r.union(a.textRect) }
        return r
    }

    var drawnBounds: CGRect {
        var r = CGRect.null
        for p in main + startHem + endHem + sheet { r = r.union(CGRect(x: p.x, y: p.y, width: 0, height: 0)) }
        for d in dimensions { r = r.union(d.textRect).union(CGRect(origin: d.a, size: .zero)).union(CGRect(origin: d.b, size: .zero)) }
        for a in angles { r = r.union(a.textRect) }
        if finishText != nil { r = r.union(finishLabelRect) }
        return r
    }

    /// Fits a profile with its dimensions inside `rect` (two passes so labels near the edge still fit).
    static func fitted(_ item: TrimItem, in rect: CGRect, format: TrimFormat, language: TrimLanguage, fontSize: CGFloat,
                       options: TrimDrawOptions) -> TrimLayout {
        // If the labels can't fit at this size (many short sections in a small box), step the text down a little.
        var best: TrimLayout?
        for k in [1.0, 0.9, 0.8, 0.72] as [CGFloat] {
            let l = fittedOnce(item, in: rect, format: format, language: language, fontSize: fontSize * k, options: options)
            if rect.insetBy(dx: -1, dy: -1).contains(l.drawnBounds) { return l }
            if best == nil { best = l }
        }
        return best!
    }

    private static func fittedOnce(_ item: TrimItem, in rect: CGRect, format: TrimFormat, language: TrimLanguage, fontSize: CGFloat,
                                   options: TrimDrawOptions) -> TrimLayout {
        let base = TrimGeometry(item.profile, thickness: item.material.thickness, radius: item.fabrication.insideRadius)
        let b = base.bounds
        let pad: CGFloat = options.legLabels ? fontSize * 2.2 : (options.dimensions ? fontSize * 4.5 : 6)
        let start = TrimViewTransform.fit(b, in: rect, padding: pad)

        // Grows or shrinks the drawing until what `measure` covers just fits (labels keep their size, so in a small
        // box this takes a few steps), then places it.
        func fit(_ options: TrimDrawOptions, measure: (TrimLayout) -> CGRect) -> TrimLayout {
            func make(_ s: CGFloat) -> TrimLayout {
                TrimLayout(item, view: start.withScale(s, in: rect, bounds: b), format: format, language: language,
                           fontSize: fontSize, options: options)
            }
            func fill(_ l: TrimLayout) -> CGFloat {
                let d = measure(l)
                guard !d.isNull, d.width > 1, d.height > 1 else { return 0 }
                return min(rect.width / d.width, rect.height / d.height)
            }
            // Quick way first: grow or shrink until it just fits (labels keep their size, so this takes a few steps).
            var quick = start.scale
            var quickFill = fill(make(quick))
            for _ in 0..<12 {
                if quickFill > 0.98 && quickFill < 1.03 { break }
                let next = max(quick * min(max(quickFill * 0.98, 0.5), 1.6), start.scale * 0.05)
                if abs(next - quick) < 1e-6 { break }
                quick = next
                quickFill = fill(make(quick))
            }
            // When short sections are crowded, a smaller drawing pushes the measurements further out, so shrinking
            // can run away to a dot. Then try sizes from small to large and keep the biggest that fits.
            let collapsed = quickFill < 0.98 || quick < start.scale * 0.5
            var fits: CGFloat? = collapsed ? nil : quick
            var best: (scale: CGFloat, fill: CGFloat) = (quick, quickFill)
            if collapsed {
                for k in 0..<12 {
                    let s = start.scale * 0.3 * pow(1.35, CGFloat(k))
                    let f = fill(make(s))
                    if f >= 0.98 { fits = s }
                    if f > best.fill { best = (s, f) }
                }
            }
            var scale = best.scale
            if collapsed, let s = fits {
                var lo = s, hi = s * 1.35
                for _ in 0..<5 { let m = (lo + hi) / 2; if fill(make(m)) >= 0.98 { lo = m } else { hi = m } }
                scale = lo
            } else if let s = fits { scale = s }
            var view = start.withScale(scale, in: rect, bounds: b)
            let layout = make(scale)
            let d = measure(layout)
            guard !d.isNull else { return layout }
            var shift = CGPoint(x: rect.midX - d.midX, y: rect.midY - d.midY)
            if options.centreShape, let c = layout.shapeCenter {
                // The metal in the middle, as far as the measurements allow without leaving the box.
                func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat, _ fallback: CGFloat) -> CGFloat {
                    lo > hi ? fallback : min(max(v, lo), hi)
                }
                shift.x = clamp(rect.midX - c.x, rect.minX - d.minX, rect.maxX - d.maxX, shift.x)
                shift.y = clamp(rect.midY - c.y, rect.minY - d.minY, rect.maxY - d.maxY, shift.y)
            }
            view.offset.x += shift.x
            view.offset.y += shift.y
            return TrimLayout(item, view: view, format: format, language: language, fontSize: fontSize, options: options)
        }

        guard options.centreShape else { return fit(options, measure: \.drawnBounds) }
        // Order sheet: size by the metal and its measurements; the colour label goes in the room that's left.
        // Only if there's no room for it anywhere does it make the drawing smaller.
        var inBox = options
        inBox.labelArea = rect
        let big = fit(inBox, measure: \.contentBounds)
        if big.finishText == nil || rect.insetBy(dx: -1, dy: -1).contains(big.finishLabelRect) { return big }
        return fit(inBox, measure: \.drawnBounds)
    }

    init(_ item: TrimItem, view: TrimViewTransform, format: TrimFormat, language: TrimLanguage, fontSize: CGFloat,
         options: TrimDrawOptions) {
        let profile = item.profile
        self.fontSize = fontSize
        // Closed folds get a hairline of separation on screen (never more than a few points) so both layers show.
        // On paper the fold opens a little more so you can see which way it turns.
        // Editor showing the paper layout: everything in proportion to the text, as on the order sheet scaled up.
        let unit: CGFloat = options.paperLabels ? fontSize / 6 : 1
        let visualGap = Double((options.levelLayout ? 3.2 * unit : 1.8) / max(view.scale, 0.01))
        // A fold back is drawn as two layers you can tell apart at a glance.
        let foldGap = Double((options.levelLayout ? 4.2 * unit : 5.5) / max(view.scale, 0.01))
        let g = TrimGeometry(profile, thickness: item.material.thickness, radius: item.fabrication.insideRadius, visualGap: visualGap,
                             foldGap: foldGap)
        geometry = g
        self.view = view
        main = g.points.map(view.point)
        sections = g.sections.map { (view.point($0.0), view.point($0.1)) }
        ventStyles = Dictionary(uniqueKeysWithValues: item.profile.segments.indices.filter { item.profile.segments[$0].vented }
            .map { ($0, item.profile.segments[$0].ventStyle) })
        ventSpans = item.profile.segments.indices.compactMap { i in
            guard i < g.sections.count, let span = item.profile.segments[i].ventSpan else { return nil }
            return (i, span)
        }
        sheet = g.path.map(view.point)
        startHem = g.startHem.map(view.point)
        endHem = g.endHem.map(view.point)
        guard !options.thumbnail else { return }

        let font = TrimText.font(fontSize, bold: false)
        let allPoints = main + startHem + endHem
        let centroid = allPoints.isEmpty ? CGPoint.zero
            : CGPoint(x: allPoints.map(\.x).reduce(0, +) / CGFloat(allPoints.count), y: allPoints.map(\.y).reduce(0, +) / CGFloat(allPoints.count))
        var occupied: [CGRect] = []
        let drawnSegments: [(CGPoint, CGPoint)] = Self.pairs(sheet) + Self.pairs(startHem) + Self.pairs(endHem)
        func blocked(_ r: CGRect) -> Bool {
            occupied.contains { $0.intersects(r) } || drawnSegments.contains { Self.segment($0.0, $0.1, hits: r.insetBy(dx: 1, dy: 1)) }
        }

        // Finished face: a line beside the sheet on the finished side.
        if options.finish, let face = profile.finishedFace, g.points.count >= 2 {
            let d = Double(3.5 / view.scale) * (face == .a ? 1 : -1)
            finishLine = TrimGeometry.offset(g.path, by: d).map(view.point)
        }

        // Measurement lines already placed, so the next ones keep clear of them.
        var dimLines: [(CGPoint, CGPoint)] = []
        /// How badly a measurement would collide: its text over other text, the sheet or other lines; its lines through text,
        /// across other measurement lines or across the sheet.
        func conflicts(_ m: TrimDimensionMark) -> Int {
            var c = 0
            let r = m.textRect.insetBy(dx: 1, dy: 1)
            if occupied.contains(where: { $0.intersects(r) }) { c += 3 }
            if drawnSegments.contains(where: { Self.segment($0.0, $0.1, hits: r) }) { c += 3 }
            if dimLines.contains(where: { Self.segment($0.0, $0.1, hits: r) }) { c += 2 }
            for (p, q) in [(m.a, m.b)] + m.extensions {
                if occupied.contains(where: { Self.segment(p, q, hits: $0.insetBy(dx: 1, dy: 1)) }) { c += 2 }
                if dimLines.contains(where: { Self.linesCross(p, q, $0.0, $0.1) }) { c += 1 }
            }
            if drawnSegments.contains(where: { Self.linesCross(m.a, m.b, $0.0, $0.1) }) { c += 1 }
            return c
        }

        if options.dimensions {
            // Sections: aligned dimensions on the outside of the shape.
            for (i, seg) in profile.segments.enumerated() {
                // The folded-back layer of a fin is the same length as the one before it: one measurement is enough.
                if i > 0, let b = seg.bend, b.included < 0.5, abs(seg.length - profile.segments[i - 1].length) < 1e-6 { continue }
                if seg.hideLength && !options.showHidden { continue }
                let (p0, p1) = sections[i]
                // A vented section says so on its measurement, so the shop can't miss it.
                var text = format.short(seg.length)
                let narrowBand = seg.ventSpan.map { $0.1 - $0.0 < 1 - 1e-9 } ?? false
                if seg.vented && !narrowBand { text += " " + Self.ventText(seg, format: format, language: language) }
                let size = TrimText.size(text, font)
                let worldLeft = Self.worldLeft(p0, p1)
                var mark: TrimDimensionMark
                if options.legLabels {
                    // Beside the section, outside first, as close as it fits.
                    let mid = CGPoint(x: (p0.x + p1.x) / 2, y: (p0.y + p1.y) / 2)
                    let outside: CGFloat = (mid.x - centroid.x) * worldLeft.x + (mid.y - centroid.y) * worldLeft.y >= 0 ? 1 : -1
                    var best: (TrimDimensionMark, CGFloat)?
                    for side in [outside, -outside] {
                        for (step, distance) in [fontSize * 0.2, fontSize * 0.9, fontSize * 1.8, fontSize * 3].enumerated() {
                            var m = Self.aligned(p0, p1, normal: worldLeft * side, distance: distance, text: text, size: size,
                                                 target: .dimension(i), fontSize: fontSize, level: true)
                            m.a = m.textCenter; m.b = m.textCenter; m.extensions = []
                            let score = CGFloat(conflicts(m)) * 100 + CGFloat(step) + (side == outside ? 0 : 0.5)
                            if score < (best?.1 ?? .infinity) { best = (m, score) }
                        }
                    }
                    mark = best!.0
                } else if let manual = seg.dimensionOffset {
                    mark = Self.aligned(p0, p1, normal: worldLeft * (manual >= 0 ? 1 : -1), distance: min(max(8, CGFloat(abs(manual))), fontSize * 9),
                                        text: text, size: size, target: .dimension(i), fontSize: fontSize, level: options.levelLayout)
                } else {
                    // Try both sides at a few distances; keep the spot that overlaps the least (outside the shape first).
                    let mid = CGPoint(x: (p0.x + p1.x) / 2, y: (p0.y + p1.y) / 2)
                    let outside: CGFloat = (mid.x - centroid.x) * worldLeft.x + (mid.y - centroid.y) * worldLeft.y >= 0 ? 1 : -1
                    var best: (TrimDimensionMark, CGFloat)?
                    for side in [outside, -outside] {
                        for step in 0..<5 {
                            let distance = fontSize * (1.4 + 1.2 * CGFloat(step))
                            let m = Self.aligned(p0, p1, normal: worldLeft * side, distance: distance, text: text, size: size,
                                                 target: .dimension(i), fontSize: fontSize, level: options.levelLayout)
                            let score = CGFloat(conflicts(m)) * 100 + CGFloat(step) + (side == outside ? 0 : 0.5)
                            if score < (best?.1 ?? .infinity) { best = (m, score) }
                        }
                    }
                    mark = best!.0
                }
                if seg.hideLength {
                    mark.faded = true
                } else {
                    occupied.append(mark.textRect)
                    dimLines.append((mark.a, mark.b))
                    dimLines += mark.extensions
                }
                dimensions.append(mark)

                // A vent band narrower than the section gets its own measurements, beside the section's:
                // how far in it starts (unless centred) and how wide it is.
                if seg.vented, narrowBand, let band = seg.ventBand {
                    let along = CGPoint(x: p1.x - p0.x, y: p1.y - p0.y)
                    func at(_ d: Double) -> CGPoint {
                        let t = CGFloat(d / max(seg.length, 1e-9))
                        return CGPoint(x: p0.x + along.x * t, y: p0.y + along.y * t)
                    }
                    let b0 = at(band.start), b1 = at(band.start + band.width)
                    let mid = CGPoint(x: (p0.x + p1.x) / 2, y: (p0.y + p1.y) / 2)
                    let outside: CGFloat = (mid.x - centroid.x) * worldLeft.x + (mid.y - centroid.y) * worldLeft.y >= 0 ? 1 : -1
                    var pieces: [(CGPoint, CGPoint, String)] = []
                    if seg.ventOffset != nil, band.start > 1e-6 { pieces.append((p0, b0, format.short(band.start))) }
                    let bandText = Self.ventText(seg, format: format, language: language, width: band.width,
                                                 centred: seg.ventOffset == nil)
                    pieces.append((b0, b1, bandText))
                    // Same side as nothing else, if it fits: try the other side of the section first, then further out.
                    let sideOfSection: CGFloat = {
                        let d = (mark.textCenter.x - mid.x) * worldLeft.x + (mark.textCenter.y - mid.y) * worldLeft.y
                        return d >= 0 ? 1 : -1
                    }()
                    for (a, b, t) in pieces {
                        let sz = TrimText.size(t, font)
                        var best: (TrimDimensionMark, CGFloat)?
                        for side in [-sideOfSection, sideOfSection] {
                            for step in 0..<5 {
                                let distance = fontSize * (1.4 + 1.2 * CGFloat(step) + (side == sideOfSection ? 1.6 : 0))
                                let m = Self.aligned(a, b, normal: worldLeft * side, distance: distance, text: t, size: sz,
                                                     target: .dimension(i), fontSize: fontSize, level: options.levelLayout)
                                let score = CGFloat(conflicts(m)) * 100 + CGFloat(step) + (side == -sideOfSection ? 0 : 0.5)
                                    + (side == outside ? 0 : 0.2)
                                if score < (best?.1 ?? .infinity) { best = (m, score) }
                            }
                        }
                        let m = best!.0
                        occupied.append(m.textRect)
                        dimLines.append((m.a, m.b))
                        dimLines += m.extensions
                        dimensions.append(m)
                    }
                }
            }

            // Folded edges: one dimension for the whole fold.
            for end in TrimEnd.allCases {
                guard let hem = profile.hem(end), !hem.hideLength || options.showHidden else { continue }
                let path = end == .start ? startHem : endHem
                guard path.count >= 2, let e = path.first, let tip = path.last else { continue }
                let text = format.short(hem.length)
                let sub = TrimNames.hem(hem.type, language).lowercased()
                let size = TrimText.size(text, font)
                if hem.type.usesAngle {
                    let normal = Self.worldLeft(e, tip)
                    let mid = CGPoint(x: (e.x + tip.x) / 2, y: (e.y + tip.y) / 2)
                    let side: CGFloat = (mid.x - centroid.x) * normal.x + (mid.y - centroid.y) * normal.y >= 0 ? 1 : -1
                    var mark = Self.aligned(e, tip, normal: normal * side, distance: fontSize * 1.4, text: text, size: size,
                                            target: .hemDimension(end), fontSize: fontSize, level: options.levelLayout)
                    mark.subtext = options.levelLayout ? nil : sub
                    mark.faded = hem.hideLength
                    occupied.append(mark.textRect)
                    dimensions.append(mark)
                    // Fold angle between the flange and the fold.
                    let flangeBack = end == .start ? main[1] : main[main.count - 2]
                    if !((options.clean || options.quietRightAngles) && abs(hem.included - 90) < 0.01),
                       let a = Self.angleMark(at: e, toward: flangeBack, and: tip, degrees: hem.included, format: format,
                                              font: font, fontSize: fontSize, bend: nil) {
                        occupied.append(a.textRect)
                        angles.append(a)
                    }
                } else {
                    // Measured along the flange from the fold edge, set out past the folded layer.
                    // Straight along the flange it folds back onto (not corner to corner across the fold gap).
                    let flangeFrom = end == .start ? main[1] : main[main.count - 2]
                    let along = CGPoint(x: e.x - flangeFrom.x, y: e.y - flangeFrom.y)
                    let al = max(hypot(along.x, along.y), 0.001)
                    let u = CGPoint(x: along.x / al, y: along.y / al)
                    let len = CGFloat(hem.length) * view.scale
                    let foldSide = path.dropFirst().reduce(CGPoint.zero) { acc, p in
                        CGPoint(x: acc.x + (p.x - e.x), y: acc.y + (p.y - e.y))
                    }
                    let n0 = CGPoint(x: -u.y, y: u.x)
                    let sideSign: CGFloat = n0.x * foldSide.x + n0.y * foldSide.y >= 0 ? 1 : -1
                    let normal = n0 * sideSign
                    let back = CGPoint(x: e.x - u.x * len, y: e.y - u.y * len)
                    let gapPoints = path.map { ($0.x - e.x) * normal.x + ($0.y - e.y) * normal.y }.max() ?? 0
                    var mark = Self.aligned(back, e, normal: normal, distance: gapPoints + fontSize * 1.3, text: text, size: size,
                                            target: .hemDimension(end), fontSize: fontSize, level: options.levelLayout)
                    mark.subtext = options.levelLayout ? nil : sub
                    mark.faded = hem.hideLength
                    occupied.append(mark.textRect)
                    dimensions.append(mark)
                }
            }

            // Included angles, as arcs between the sections.
            if profile.showAngles {
                for i in profile.segments.indices.dropFirst() {
                    guard let bend = profile.segments[i].bend, bend.included < 179.5, bend.included > 0.5 else { continue }
                    if options.clean && abs(bend.included - 90) < 0.01 { continue }  // paper only: "all bends 90° unless marked"
                    if options.quietRightAngles && abs(bend.included - 90) < 0.01 && options.selection != .bend(i) { continue }
                    if profile.segments[i].hideAngle && !options.showHidden { continue }
                    if let a = Self.angleMark(at: main[i], toward: main[i - 1], and: main[i + 1], degrees: bend.included,
                                              format: format, font: font, fontSize: fontSize, bend: i) {
                        var mark = a
                        let dir = CGPoint(x: a.textCenter.x - a.center.x, y: a.textCenter.y - a.center.y)
                        for k in [1.5, 2.0, 2.6, 3.2] as [CGFloat] where blocked(mark.textRect) {
                            mark.textCenter = CGPoint(x: a.center.x + dir.x * k, y: a.center.y + dir.y * k)
                        }
                        mark.faded = profile.segments[i].hideAngle
                        if !mark.faded { occupied.append(mark.textRect) }
                        angles.append(mark)
                    }
                }
            }

        }

        // Finish label with a leader to the finished side, placed where it's clear.
        if options.finish, let face = profile.finishedFace, g.points.count >= 2 {
            let text = TrimNames.finishLabel(item.material, language)
            finishText = text
            finishLabelSize = TrimText.size(text, TrimText.font(fontSize * (options.levelLayout ? 1.1 : 0.9), bold: true))
            let order = profile.segments.indices.sorted { profile.segments[$0].length > profile.segments[$1].length }
            // Everything the label and its arrow must stay off: measurement text and measurement lines.
            let dimLines: [(CGPoint, CGPoint)] = dimensions.flatMap { d in d.a == d.b ? [] : [(d.a, d.b)] + d.extensions }
            func crosses(_ p: CGPoint, _ q: CGPoint) -> Bool {
                if occupied.contains(where: { Self.segment(p, q, hits: $0) }) { return true }
                return dimLines.contains { Self.linesCross(p, q, $0.0, $0.1) }
            }
            // Try spots beside each section (straight out and angled), and keep the one with the fewest conflicts.
            var chosen: (CGPoint, CGPoint)?
            var best = CGFloat.greatestFiniteMagnitude
            for (rank, i) in order.enumerated() {
                let (p0, p1) = sections[i]
                let n = Self.worldLeft(p0, p1) * (face == .a ? 1 : -1)
                for t in [0.5, 0.32, 0.68, 0.2, 0.8] as [CGFloat] {
                    let at = CGPoint(x: p0.x + (p1.x - p0.x) * t, y: p0.y + (p1.y - p0.y) * t)
                    let touch: CGFloat = options.levelLayout ? 1.6 * unit : 4
                    let end = CGPoint(x: at.x + n.x * touch, y: at.y + n.y * touch)
                    for turn in [0, 0.6, -0.6] as [CGFloat] {
                        let dir = CGPoint(x: n.x * cos(turn) - n.y * sin(turn), y: n.x * sin(turn) + n.y * cos(turn))
                        for dist in [fontSize * 2.6, fontSize * 4, fontSize * 5.5, fontSize * 7, fontSize * 9] {
                            let c = CGPoint(x: at.x + dir.x * dist, y: at.y + dir.y * dist)
                            let rect = CGRect(x: c.x - finishLabelSize.width / 2 - 3, y: c.y - finishLabelSize.height / 2 - 2,
                                              width: finishLabelSize.width + 6, height: finishLabelSize.height + 4)
                            let edge = CGPoint(x: min(max(end.x, rect.minX), rect.maxX), y: min(max(end.y, rect.minY), rect.maxY))
                            var score = dist / fontSize * 0.3 + CGFloat(rank) * 0.4 + abs(turn) + abs(t - 0.5)
                            // Worst: the label on top of something. An arrow crossing a thin measurement line is minor.
                            if blocked(rect) { score += 30 }
                            if let area = options.labelArea, !area.insetBy(dx: -1, dy: -1).contains(rect) { score += 40 }
                            if dimLines.contains(where: { Self.segment($0.0, $0.1, hits: rect) }) { score += 25 }
                            if occupied.contains(where: { Self.segment(edge, end, hits: $0) }) { score += 20 }
                            if dimLines.contains(where: { Self.linesCross(edge, end, $0.0, $0.1) }) { score += 4 }
                            if drawnSegments.contains(where: { Self.linesCross(edge, end, $0.0, $0.1) }) { score += 15 }
                            // The arrow has to be long enough to see.
                            if hypot(edge.x - end.x, edge.y - end.y) < fontSize * 1.3 { score += 12 }
                            if score < best { best = score; chosen = (c, end) }
                        }
                    }
                }
            }
            if let (c, end) = chosen {
                let manual = profile.finishLabelOffset.map { CGPoint(x: $0.x, y: $0.y) } ?? .zero
                finishLabelCenter = CGPoint(x: c.x + manual.x, y: c.y + manual.y)
                finishLeaderEnd = end
            }
        }
    }

    // MARK: Helpers

    static func pairs(_ p: [CGPoint]) -> [(CGPoint, CGPoint)] {
        p.count < 2 ? [] : (0..<(p.count - 1)).map { (p[$0], p[$0 + 1]) }
    }

    /// Unit normal on the world-left of travel p0 → p1, in view coordinates.
    static func worldLeft(_ p0: CGPoint, _ p1: CGPoint) -> CGPoint {
        let dx = p1.x - p0.x, dy = p1.y - p0.y
        let l = max(hypot(dx, dy), 0.0001)
        return CGPoint(x: dy / l, y: -dx / l)
    }

    /// True when segments a–b and c–d cross (touching ends don't count).
    static func linesCross(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
        func cross(_ o: CGPoint, _ p: CGPoint, _ q: CGPoint) -> CGFloat { (p.x - o.x) * (q.y - o.y) - (p.y - o.y) * (q.x - o.x) }
        let d1 = cross(c, d, a), d2 = cross(c, d, b), d3 = cross(a, b, c), d4 = cross(a, b, d)
        return ((d1 > 0.01 && d2 < -0.01) || (d1 < -0.01 && d2 > 0.01)) && ((d3 > 0.01 && d4 < -0.01) || (d3 < -0.01 && d4 > 0.01))
    }

    static func segment(_ a: CGPoint, _ b: CGPoint, hits r: CGRect) -> Bool {
        if r.contains(a) || r.contains(b) { return true }
        let steps = max(2, Int(hypot(b.x - a.x, b.y - a.y) / 3))
        for k in 0...steps {
            let t = CGFloat(k) / CGFloat(steps)
            if r.contains(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)) { return true }
        }
        return false
    }

    /// An aligned dimension for p0–p1, set `distance` points out along `normal`.
    static func aligned(_ p0: CGPoint, _ p1: CGPoint, normal n: CGPoint, distance: CGFloat, text: String, size: CGSize,
                        target: TrimHit, fontSize: CGFloat, level: Bool = false) -> TrimDimensionMark {
        let gap: CGFloat = 3, over: CGFloat = 3
        let a = CGPoint(x: p0.x + n.x * distance, y: p0.y + n.y * distance)
        let b = CGPoint(x: p1.x + n.x * distance, y: p1.y + n.y * distance)
        let ext = [(CGPoint(x: p0.x + n.x * gap, y: p0.y + n.y * gap), CGPoint(x: a.x + n.x * over, y: a.y + n.y * over)),
                   (CGPoint(x: p1.x + n.x * gap, y: p1.y + n.y * gap), CGPoint(x: b.x + n.x * over, y: b.y + n.y * over))]
        var angle = atan2(b.y - a.y, b.x - a.x)
        if angle > .pi / 2 + 0.001 { angle -= .pi }
        if angle <= -.pi / 2 - 0.001 { angle += .pi }
        let length = hypot(b.x - a.x, b.y - a.y)
        // Level text sits beside the line: half its width out from a vertical line, half its height from a flat one.
        let out = level ? abs(n.x) * size.width / 2 + abs(n.y) * size.height / 2 + 3 : size.height / 2 + 4
        if level { angle = 0 }
        var center = CGPoint(x: (a.x + b.x) / 2 + n.x * out, y: (a.y + b.y) / 2 + n.y * out)
        // Room the text needs along the line: its width, or for level text beside an upright line, its height.
        let ux = abs(b.x - a.x) / max(length, 0.001), uy = abs(b.y - a.y) / max(length, 0.001)
        let along = level ? ux * size.width + uy * size.height : size.width
        // Level text sits beside the line, clear of the arrows, so it never needs to move past the end.
        if !level && length < along + 18 {
            // Too short for the text between the arrows: put it outside, past the end.
            let u = CGPoint(x: (b.x - a.x) / max(length, 0.001), y: (b.y - a.y) / max(length, 0.001))
            let push = (level ? abs(u.x) * size.width / 2 + abs(u.y) * size.height / 2 : size.width / 2) + 12
            center = CGPoint(x: b.x + u.x * push, y: b.y + u.y * push)
        }
        return TrimDimensionMark(target: target, a: a, b: b, extensions: ext, text: text, subtext: nil,
                                 textCenter: center, angle: angle, textSize: size)
    }

    static func angleMark(at v: CGPoint, toward a: CGPoint, and b: CGPoint, degrees: Double, format: TrimFormat,
                          font: CTFont, fontSize: CGFloat, bend: Int?) -> TrimAngleMark? {
        let r1 = CGPoint(x: a.x - v.x, y: a.y - v.y), r2 = CGPoint(x: b.x - v.x, y: b.y - v.y)
        let l1 = hypot(r1.x, r1.y), l2 = hypot(r2.x, r2.y)
        guard l1 > 1, l2 > 1 else { return nil }
        let radius = min(fontSize * 1.25, 0.4 * min(l1, l2))
        let a1 = atan2(r1.y, r1.x), a2 = atan2(r2.y, r2.x)
        var delta = a2 - a1
        while delta > .pi { delta -= 2 * .pi }
        while delta <= -.pi { delta += 2 * .pi }
        let arc = (0...16).map { k -> CGPoint in
            let t = a1 + delta * CGFloat(k) / 16
            return CGPoint(x: v.x + radius * cos(t), y: v.y + radius * sin(t))
        }
        let mid = a1 + delta / 2
        let text = format.angle(degrees)
        let size = TrimText.size(text, font)
        let dist = radius + max(size.width, size.height) * 0.62 + 2
        return TrimAngleMark(bend: bend, center: v, arc: arc, text: text,
                             textCenter: CGPoint(x: v.x + dist * cos(mid), y: v.y + dist * sin(mid)), textSize: size)
    }

    // MARK: Tapping

    func hitTest(_ p: CGPoint) -> TrimHit? {
        if finishText != nil && finishLabelRect.insetBy(dx: -8, dy: -8).contains(p) { return .finishLabel }
        for d in dimensions where d.textRect.insetBy(dx: -8, dy: -8).contains(p) {
            if case .dimension(let i) = d.target, i < 0 { continue }
            return d.target
        }
        for a in angles where a.textRect.insetBy(dx: -8, dy: -8).contains(p) {
            if let b = a.bend { return .bend(b) }
        }
        // Bends first (small targets get priority), then hems, then sections.
        var best: (TrimHit, CGFloat)?
        for i in main.indices.dropFirst().dropLast() {
            let d = hypot(main[i].x - p.x, main[i].y - p.y)
            if d < 16, d < (best?.1 ?? .infinity) { best = (.bend(i), d) }
        }
        if let best { return best.0 }
        for (end, path) in [(TrimEnd.start, startHem), (TrimEnd.end, endHem)] {
            for (a, b) in Self.pairs(path) where Self.distance(p, a, b) < 14 { return .hem(end) }
        }
        var nearest: (Int, CGFloat)?
        for (i, (a, b)) in sections.enumerated() {
            let d = Self.distance(p, a, b)
            if d < 18, d < (nearest?.1 ?? .infinity) { nearest = (i, d) }
        }
        return nearest.map { .segment($0.0) }
    }

    static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let abx = b.x - a.x, aby = b.y - a.y
        let l2 = abx * abx + aby * aby
        guard l2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = min(1, max(0, ((p.x - a.x) * abx + (p.y - a.y) * aby) / l2))
        return hypot(p.x - (a.x + abx * t), p.y - (a.y + aby * t))
    }
}

extension TrimViewTransform {
    /// Same centre as `fit` would give, at a chosen scale.
    func withScale(_ s: CGFloat, in rect: CGRect, bounds b: (min: Vec2, max: Vec2)) -> TrimViewTransform {
        let cx = (b.min.x + b.max.x) / 2, cy = (b.min.y + b.max.y) / 2
        return TrimViewTransform(scale: s, offset: CGPoint(x: rect.midX - CGFloat(cx) * s, y: rect.midY + CGFloat(cy) * s))
    }
}

func * (p: CGPoint, s: CGFloat) -> CGPoint { CGPoint(x: p.x * s, y: p.y * s) }

// MARK: - Text

enum TrimText {
    static func font(_ size: CGFloat, bold: Bool) -> CTFont {
        CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    static func line(_ s: String, _ font: CTFont, _ color: CGColor? = nil) -> CTLine {
        var attrs: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
        if let color { attrs[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = color }
        return CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs))
    }

    static func size(_ s: String, _ font: CTFont) -> CGSize {
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let w = CTLineGetTypographicBounds(line(s, font), &ascent, &descent, &leading)
        return CGSize(width: CGFloat(w), height: ascent + descent)
    }

    /// Draws text centred on `center`, turned by `angle`, in a y-down context.
    static func draw(_ s: String, center: CGPoint, angle: CGFloat = 0, font: CTFont, color: CGColor, in ctx: CGContext) {
        let l = line(s, font, color)
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let w = CGFloat(CTLineGetTypographicBounds(l, &ascent, &descent, &leading))
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: -w / 2, y: (ascent - descent) / 2)
        CTLineDraw(l, ctx)
        ctx.restoreGState()
    }

    /// Draws left-aligned text with its top-left at `origin` (y-down). Returns its size.
    @discardableResult
    static func draw(_ s: String, topLeft origin: CGPoint, font: CTFont, color: CGColor, in ctx: CGContext) -> CGSize {
        let l = line(s, font, color)
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let w = CGFloat(CTLineGetTypographicBounds(l, &ascent, &descent, &leading))
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: origin.x, y: origin.y + ascent)
        CTLineDraw(l, ctx)
        ctx.restoreGState()
        return CGSize(width: w, height: ascent + descent)
    }
}

// MARK: - Drawing

enum TrimRenderer {
    /// Blueprint grid in world units, spaced so lines stay a comfortable distance apart.
    static func drawGrid(_ view: TrimViewTransform, rect: CGRect, style: TrimStyle, in ctx: CGContext) {
        guard let grid = style.grid else { return }
        let steps: [Double] = [0.0625, 0.125, 0.25, 0.5, 1, 2, 3, 6, 12, 24, 48, 96]
        let step = steps.first { CGFloat($0) * view.scale >= 16 } ?? 96
        let a = view.world(CGPoint(x: rect.minX, y: rect.maxY)), b = view.world(CGPoint(x: rect.maxX, y: rect.minY))
        ctx.saveGState()
        ctx.setStrokeColor(grid)
        ctx.setLineWidth(0.5)
        var x = (a.x / step).rounded(.down) * step
        while x <= b.x {
            let p = view.point(Vec2(x: x, y: 0))
            ctx.move(to: CGPoint(x: p.x, y: rect.minY)); ctx.addLine(to: CGPoint(x: p.x, y: rect.maxY))
            x += step
        }
        var y = (a.y / step).rounded(.down) * step
        while y <= b.y {
            let p = view.point(Vec2(x: 0, y: y))
            ctx.move(to: CGPoint(x: rect.minX, y: p.y)); ctx.addLine(to: CGPoint(x: rect.maxX, y: p.y))
            y += step
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func draw(_ layout: TrimLayout, style: TrimStyle, options: TrimDrawOptions, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let errorSegments = Set(options.issues.compactMap { issue -> Int? in
            if issue.severity == .error, case .segment(let i) = issue.target { return i }
            if issue.severity == .error, case .bend(let i) = issue.target { return i }
            return nil
        })
        let errorHems = Set(options.issues.compactMap { issue -> TrimEnd? in
            if issue.severity == .error, case .hem(let e) = issue.target { return e }
            return nil
        })
        let crossing = options.issues.contains { $0.severity == .error && $0.target == .profile && $0.message.contains("crosses") }

        // Finished side.
        if layout.finishLine.count >= 2 && !options.clean {
            ctx.setStrokeColor(style.finish)
            ctx.setLineWidth(max(1.2, style.lineWidth * 0.9))
            ctx.setLineDash(phase: 0, lengths: options.thumbnail ? [] : [1.5, 2.5])
            ctx.addLines(between: layout.finishLine)
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
        }

        // The sheet.
        func stroke(_ pts: [CGPoint], color: CGColor, width: CGFloat) {
            guard pts.count >= 2 else { return }
            ctx.setStrokeColor(color)
            ctx.setLineWidth(width)
            ctx.addLines(between: pts)
            ctx.strokePath()
        }
        let w = options.thumbnail ? max(1.2, style.lineWidth * 0.8) : style.lineWidth
        ctx.setLineJoin(.round)
        stroke(layout.sheet, color: crossing ? style.error : style.line, width: w)
        for (i, (a, b)) in layout.sections.enumerated() {
            let selected = options.selection == .segment(i)
            guard selected || errorSegments.contains(i) else { continue }
            stroke([a, b], color: selected ? style.selection : style.error, width: selected ? w + 1.5 : w)
        }
        for (end, path) in [(TrimEnd.start, layout.startHem), (TrimEnd.end, layout.endHem)] {
            let selected = options.selection == .hem(end)
            stroke(path, color: errorHems.contains(end) ? style.error : (selected ? style.selection : style.line), width: selected ? w + 1.5 : w)
        }
        // Vented band: short ticks across the line, the way it's drawn by hand on an order.
        for (i, span) in layout.ventSpans {
            let (a, b) = layout.sections[i]
            let len = hypot(b.x - a.x, b.y - a.y)
            guard len > 1 else { continue }
            let ux = (b.x - a.x) / len, uy = (b.y - a.y) / len
            let half = max(w * (options.thumbnail ? 1.6 : 2.2), options.thumbnail ? 2 : 3.2)
            let step = max(half * 0.95, 2.4)
            let from = len * CGFloat(span.0), to = len * CGFloat(span.1)
            let n = max(Int((to - from) / step), 1)
            let gap = (to - from) / CGFloat(n)
            ctx.setStrokeColor(errorSegments.contains(i) ? style.error : style.line)
            ctx.setLineWidth(max(0.7, w * 0.5))
            let ventStyle = layout.ventStyles[i] ?? .hatch
            let hole = max(half * 0.75, 1.6)
            let bg = style.background ?? CGColor(gray: 1, alpha: 1)
            switch ventStyle {
            case .hatch:
                for k in 0...n {
                    let d = from + CGFloat(k) * gap
                    let c = CGPoint(x: a.x + ux * d, y: a.y + uy * d)
                    ctx.move(to: CGPoint(x: c.x - uy * half, y: c.y + ux * half))
                    ctx.addLine(to: CGPoint(x: c.x + uy * half, y: c.y - ux * half))
                }
                ctx.strokePath()
            case .holes:
                let m = max(Int((to - from) / (hole * 3)), 1)
                for k in 0...m {
                    let d = from + (to - from) * CGFloat(k) / CGFloat(m)
                    let c = CGPoint(x: a.x + ux * d, y: a.y + uy * d)
                    let r = CGRect(x: c.x - hole, y: c.y - hole, width: hole * 2, height: hole * 2)
                    ctx.setFillColor(bg); ctx.fillEllipse(in: r); ctx.strokeEllipse(in: r)
                }
            case .slots:
                let slot = hole * 3.2
                let m = max(Int((to - from) / (slot * 1.6)), 1)
                for k in 0..<m {
                    let d = from + (to - from) * (CGFloat(k) + 0.5) / CGFloat(m)
                    let c = CGPoint(x: a.x + ux * d, y: a.y + uy * d)
                    let path = CGMutablePath()
                    let r = CGRect(x: -slot / 2, y: -hole, width: slot, height: hole * 2)
                    path.addRoundedRect(in: r, cornerWidth: hole, cornerHeight: hole,
                                        transform: CGAffineTransform(a: ux, b: uy, c: -uy, d: ux, tx: c.x, ty: c.y))
                    ctx.setFillColor(bg); ctx.addPath(path); ctx.fillPath(); ctx.addPath(path); ctx.strokePath()
                }
            case .louvers:
                let lw = hole * 3
                let m = max(Int((to - from) / (lw * 1.5)), 1)
                for k in 0..<m {
                    let d = from + (to - from) * (CGFloat(k) + 0.5) / CGFloat(m)
                    let c = CGPoint(x: a.x + ux * d, y: a.y + uy * d)
                    let s0 = CGPoint(x: c.x - ux * lw / 2, y: c.y - uy * lw / 2)
                    let s1 = CGPoint(x: c.x + ux * lw / 2, y: c.y + uy * lw / 2)
                    // A hood standing off the metal on the drawing's left of the section.
                    let top = CGPoint(x: c.x - uy * hole * 1.8, y: c.y + ux * hole * 1.8)
                    ctx.move(to: s0); ctx.addQuadCurve(to: s1, control: top)
                }
                ctx.strokePath()
            }
        }
        if layout.main.count == 1 && !options.thumbnail, let p = layout.main.first {
            ctx.setFillColor(style.line)
            ctx.fillEllipse(in: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
        }
        guard !options.thumbnail else { return }

        // Bend points (not on paper).
        for i in layout.main.indices.dropFirst().dropLast() where !options.clean || options.selection == .bend(i) {
            let p = layout.main[i]
            let selected = options.selection == .bend(i)
            ctx.setFillColor(errorSegments.contains(i) ? style.error : (selected ? style.selection : style.line))
            let r: CGFloat = selected ? 4.5 : 2.2
            ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        }

        let font = TrimText.font(layout.fontSize, bold: false)
        let small = TrimText.font(layout.fontSize * 0.78, bold: false)

        // Dimensions: thin lines, extension lines with a gap at the part, filled arrowheads.
        for d in layout.dimensions {
            ctx.saveGState()
            defer { ctx.restoreGState() }
            if d.faded { ctx.setAlpha(0.28) }
            let selected = options.selection == d.target || {
                if case .dimension(let i) = d.target { return options.selection == .segment(i) }
                if case .hemDimension(let e) = d.target { return options.selection == .hem(e) }
                return false
            }()
            let color = selected ? style.selection : style.dimension
            if d.a == d.b {
                // A callout: just the text.
                TrimText.draw(d.text, center: d.textCenter, angle: 0, font: font, color: selected ? style.selection : style.text, in: ctx)
                continue
            }
            ctx.setStrokeColor(color)
            ctx.setLineWidth(options.clean ? 0.45 : 0.7)
            for (a, b) in d.extensions {
                ctx.move(to: a); ctx.addLine(to: b)
            }
            let span = hypot(d.b.x - d.a.x, d.b.y - d.a.y)
            if span < 16 && span > 0.5 {
                // Too short for arrows inside: arrows outside, pointing in (drafting convention).
                let u = CGPoint(x: (d.b.x - d.a.x) / span, y: (d.b.y - d.a.y) / span)
                let outA = CGPoint(x: d.a.x - u.x * 8, y: d.a.y - u.y * 8), outB = CGPoint(x: d.b.x + u.x * 8, y: d.b.y + u.y * 8)
                ctx.move(to: outA); ctx.addLine(to: outB)
                ctx.strokePath()
                if options.clean {
                    openArrow(at: d.a, from: outA, color: color, in: ctx)
                    openArrow(at: d.b, from: outB, color: color, in: ctx)
                } else {
                    arrow(at: d.a, from: outA, color: color, in: ctx)
                    arrow(at: d.b, from: outB, color: color, in: ctx)
                }
            } else {
            ctx.move(to: d.a); ctx.addLine(to: d.b)
            ctx.strokePath()
            if options.clean {
                openArrow(at: d.a, from: d.b, color: color, in: ctx)
                openArrow(at: d.b, from: d.a, color: color, in: ctx)
            } else {
                arrow(at: d.a, from: d.b, color: color, in: ctx)
                arrow(at: d.b, from: d.a, color: color, in: ctx)
            }
            }
            TrimText.draw(d.text, center: d.textCenter, angle: d.angle, font: font, color: selected ? style.selection : style.text, in: ctx)
            if let sub = d.subtext {
                let n = CGPoint(x: -sin(d.angle), y: cos(d.angle))
                let off = d.textSize.height * 0.5 + layout.fontSize * 0.45
                let flip: CGFloat = (d.textCenter.x - (d.a.x + d.b.x) / 2) * n.x + (d.textCenter.y - (d.a.y + d.b.y) / 2) * n.y >= 0 ? 1 : -1
                TrimText.draw(sub, center: CGPoint(x: d.textCenter.x + n.x * off * flip, y: d.textCenter.y + n.y * off * flip),
                              angle: d.angle, font: small, color: style.subtle, in: ctx)
            }
        }

        // Angles.
        for a in layout.angles {
            ctx.saveGState()
            defer { ctx.restoreGState() }
            if a.faded { ctx.setAlpha(0.28) }
            let selected = a.bend.map { options.selection == .bend($0) } ?? false
            let color = selected ? style.selection : style.dimension
            ctx.setStrokeColor(color)
            ctx.setLineWidth(options.clean ? 0.45 : 0.7)
            if a.arc.count > 1 {
                ctx.addLines(between: a.arc)
                ctx.strokePath()
            }
            TrimText.draw(a.text, center: a.textCenter, font: font, color: selected ? style.selection : style.text, in: ctx)
        }

        // Finish label and leader.
        if let text = layout.finishText {
            let selected = options.selection == .finishLabel
            let color = selected ? style.selection : style.finish
            let r = layout.finishLabelRect
            let c = layout.finishLabelCenter
            // Leader from the nearest point of the label box to the finished side.
            let start = CGPoint(x: min(max(layout.finishLeaderEnd.x, r.minX), r.maxX), y: min(max(layout.finishLeaderEnd.y, r.minY), r.maxY))
            ctx.setStrokeColor(color)
            ctx.setLineWidth(options.clean ? 0.5 : 0.8)
            ctx.move(to: start)
            ctx.addLine(to: layout.finishLeaderEnd)
            ctx.strokePath()
            if options.clean {
                // Paper: bold colour name, no box, a thin line touching the finished side.
                TrimText.draw(text, center: c, font: TrimText.font(layout.fontSize * 1.1, bold: true), color: color, in: ctx)
                return
            } else {
                ctx.setFillColor(color)
                ctx.fillEllipse(in: CGRect(x: layout.finishLeaderEnd.x - 1.8, y: layout.finishLeaderEnd.y - 1.8, width: 3.6, height: 3.6))
            }
            ctx.setLineWidth(0.8)
            ctx.stroke(r)
            TrimText.draw(text, center: c, font: TrimText.font(layout.fontSize * 0.9, bold: true), color: color, in: ctx)
        }
    }

    /// Open, thin arrowhead (paper): two short strokes, like a hand-drafted dimension.
    static func openArrow(at tip: CGPoint, from: CGPoint, color: CGColor, in ctx: CGContext) {
        let angle = atan2(tip.y - from.y, tip.x - from.x)
        let len: CGFloat = 5, half: CGFloat = 2.4
        let base = CGPoint(x: tip.x - len * cos(angle), y: tip.y - len * sin(angle))
        let n = CGPoint(x: -sin(angle), y: cos(angle))
        ctx.setStrokeColor(color)
        ctx.setLineWidth(0.45)
        ctx.move(to: CGPoint(x: base.x + n.x * half, y: base.y + n.y * half))
        ctx.addLine(to: tip)
        ctx.addLine(to: CGPoint(x: base.x - n.x * half, y: base.y - n.y * half))
        ctx.strokePath()
    }

    static func arrow(at tip: CGPoint, from: CGPoint, color: CGColor, in ctx: CGContext) {
        let angle = atan2(tip.y - from.y, tip.x - from.x)
        let len: CGFloat = 6, half: CGFloat = 2.2
        let base = CGPoint(x: tip.x - len * cos(angle), y: tip.y - len * sin(angle))
        let n = CGPoint(x: -sin(angle), y: cos(angle))
        ctx.setFillColor(color)
        ctx.move(to: tip)
        ctx.addLine(to: CGPoint(x: base.x + n.x * half, y: base.y + n.y * half))
        ctx.addLine(to: CGPoint(x: base.x - n.x * half, y: base.y - n.y * half))
        ctx.closePath()
        ctx.fillPath()
    }
}
