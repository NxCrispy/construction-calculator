import CoreGraphics
import CoreText
import Foundation

// The trim order form (TRIM / PLIAGE): header table, then a 3 × 3 grid of boxes, one trim per box with its
// quantity, colour, material, gauge, flat width and the dimensioned drawing on the grid. Nine trims per page.

enum TrimOrderForm {
    static let perPage = 9

    /// Heights of the left column of a box, top to bottom (label, value, label, value…), from the paper form.
    private static let column: [CGFloat] = [28, 40, 25, 40, 25, 40, 25, 40, 25, 37]

    static func make(_ order: TrimOrder, options: TrimPDFOptions, date: Date = Date()) -> Data {
        let size = options.paper.size  // the form is always portrait
        let items = order.items.enumerated().filter { $0.element.includeInExport }.map { ($0.offset + 1, $0.element) }
        let pageCount = max(1, Int(ceil(Double(items.count) / Double(perPage))))
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        let l = options.language
        let title = tr("Trim order", l) + (order.orderNumber.isEmpty ? "" : " " + order.orderNumber)
        let meta: [CFString: Any] = [kCGPDFContextTitle: title, kCGPDFContextCreator: "BuildKey"]
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, meta as CFDictionary) else { return Data() }
        for page in 0..<pageCount {
            ctx.beginPDFPage(nil)
            ctx.saveGState()
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            let slice = Array(items.dropFirst(page * perPage).prefix(perPage))
            drawPage(order, items: slice, page: page + 1, of: pageCount, size: size, date: date, options: options, ctx: ctx)
            ctx.restoreGState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }

    // MARK: Text

    private struct Words {
        let tagline1, tagline2, title: String
        let contact, phone, preparedBy, contractName, deliveryDate, submissionDate, contractNumber, projectManager: String
        let qty, colour, material, gauge, flat, operatorLabel: String

        init(_ l: TrimLanguage) {
            if l == .fr {
                tagline1 = "Acier - Aluminium - Vinyle"; tagline2 = "Résidentiel - Commercial - Industriel"; title = "PLIAGE"
                contact = "CONTACT :"; phone = "N° DE TÉL. :"; preparedBy = "PRÉPARÉ PAR :"; contractName = "NOM DU CONTRAT :"
                deliveryDate = "DATE DE LIVRAISON :"; submissionDate = "DATE DE TRANSMISSION :"; contractNumber = "N° DU CONTRAT :"
                projectManager = "NOM DU CHARGÉ DE PROJET :"
                qty = "QTÉ"; colour = "COULEUR"; material = "MAT."; gauge = "CAL."; flat = "FLAT"; operatorLabel = "PLIEUR"
            } else {
                tagline1 = "Steel - Aluminum - Vinyl"; tagline2 = "Residential - Commercial - Industrial"; title = "TRIM"
                contact = "CONTACT :"; phone = "PHONE No. :"; preparedBy = "PREPARED BY :"; contractName = "CONTRACT NAME :"
                deliveryDate = "DELIVERY DATE :"; submissionDate = "SUBMISSION DATE :"; contractNumber = "CONTRACT No. :"
                projectManager = "PROJECT MANAGER :"
                qty = "QTY"; colour = "COLOR"; material = "MATERIAL"; gauge = "GAUGE"; flat = "FLAT"; operatorLabel = "OPERATOR"
            }
        }
    }

    private static func font(_ size: CGFloat, bold: Bool = false) -> CTFont { TrimText.font(size, bold: bold) }

    /// Draws text centred in a box: shrinks it (down to `minSize`) and wraps it to fit.
    private static func fit(_ text: String, in r: CGRect, size: CGFloat, minSize: CGFloat = 5.5, bold: Bool = false,
                            color: CGColor, ctx: CGContext, alignLeft: Bool = false) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, r.width > 4, r.height > 4 else { return }
        var s = size
        var lines: [String] = [t]
        // Short text: shrink a little to stay on one line before wrapping.
        if !t.contains("\n") {
            var one = size
            while one > max(minSize, size * 0.78) && TrimText.size(t, font(one, bold: bold)).width > r.width { one -= 0.5 }
            if TrimText.size(t, font(one, bold: bold)).width <= r.width && one * 1.18 <= r.height { s = one }
        }
        while true {
            let f = font(s, bold: bold)
            lines = t.components(separatedBy: "\n").flatMap { TrimPDF.wrap($0, width: r.width, font: f) }
            let lineHeight = s * 1.18
            let widest = lines.map { TrimText.size($0, f).width }.max() ?? 0
            if (CGFloat(lines.count) * lineHeight <= r.height && widest <= r.width) || s <= minSize { break }
            s -= 0.5
        }
        let f = font(s, bold: bold)
        let lineHeight = s * 1.18
        let maxLines = max(1, Int(r.height / lineHeight))
        if lines.count > maxLines {
            lines = Array(lines.prefix(maxLines))
            lines[maxLines - 1] += "…"
        }
        var y = r.midY - CGFloat(lines.count) * lineHeight / 2
        for line in lines {
            let w = TrimText.size(line, f).width
            let x = alignLeft ? r.minX : r.midX - w / 2
            TrimText.draw(line, topLeft: CGPoint(x: x, y: y + (lineHeight - s) / 2 - s * 0.1), font: f, color: color, in: ctx)
            y += lineHeight
        }
    }

    private static func stroke(_ r: CGRect, _ width: CGFloat, _ color: CGColor, _ ctx: CGContext) {
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.stroke(r)
    }

    private static func line(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat, _ color: CGColor, _ ctx: CGContext) {
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.move(to: a)
        ctx.addLine(to: b)
        ctx.strokePath()
    }

    // MARK: Page

    private static func drawPage(_ order: TrimOrder, items: [(Int, TrimItem)], page: Int, of pages: Int, size: CGSize,
                                 date: Date, options: TrimPDFOptions, ctx: CGContext) {
        let l = options.language
        let w = Words(l)
        let ink = options.colour ? TrimStyle.rgb(0.6, 0.07, 0.1) : TrimStyle.rgb(0, 0, 0)
        let faint = options.colour ? TrimStyle.rgb(0.6, 0.07, 0.1, 0.22) : TrimStyle.rgb(0, 0, 0, 0.16)
        let black = TrimStyle.rgb(0, 0, 0)
        let W = size.width, H = size.height
        let left = W * 0.04, right = W * 0.96, formW = right - left

        // Top right: tagline | TRIM.
        let titleFont = font(23, bold: true)
        let titleW = TrimText.size(w.title, titleFont).width
        let barX = right - titleW - 13
        TrimText.draw(w.title, topLeft: CGPoint(x: right - titleW, y: H * 0.017), font: titleFont, color: ink, in: ctx)
        line(CGPoint(x: barX, y: H * 0.011), CGPoint(x: barX, y: H * 0.046), 1.2, ink, ctx)
        let tagFont = font(9.5)
        for (k, t) in [w.tagline1, w.tagline2].enumerated() {
            let tw = TrimText.size(t, tagFont).width
            TrimText.draw(t, topLeft: CGPoint(x: barX - 12 - tw, y: H * (0.012 + 0.019 * CGFloat(k))), font: tagFont, color: ink, in: ctx)
        }

        // Top left box: the shop's order number for the bending job (blank to write in by hand).
        let logo = CGRect(x: left + formW * 0.017, y: H * 0.09, width: formW * 0.19, height: H * 0.038)
        stroke(logo, 1.6, black, ctx)
        TrimText.draw(tr("SHOP ORDER No.", l), topLeft: CGPoint(x: logo.minX + 4, y: logo.minY + 2.5), font: font(5.5, bold: true),
                      color: ink, in: ctx)
        fit(order.shopOrderNumber, in: CGRect(x: logo.minX + 4, y: logo.minY + 9, width: logo.width - 8, height: logo.height - 10),
            size: 12, bold: true, color: black, ctx: ctx)

        // Header table.
        let df = DateFormatter()
        df.locale = Locale(identifier: l == .fr ? "fr_CA" : "en_CA")
        df.dateStyle = .medium
        let xs = [left, left + formW / 3, left + formW * 2 / 3, right]
        let ys = [H * 0.103, H * 0.1435, H * 0.184, H * 0.2245]
        let cells: [(Int, Int, String, String)] = [
            (0, 1, w.contact, order.contact), (0, 2, w.phone, order.phone),
            (1, 0, w.preparedBy, order.preparedBy), (1, 1, w.contractName, order.projectName),
            (1, 2, w.deliveryDate, order.deliveryDate.map { df.string(from: $0) } ?? ""),
            (2, 0, w.submissionDate, df.string(from: order.date)), (2, 1, w.contractNumber, order.orderNumber),
            (2, 2, w.projectManager, order.projectManager),
        ]
        for (row, col, label, value) in cells {
            let r = CGRect(x: xs[col], y: ys[row], width: xs[col + 1] - xs[col], height: ys[row + 1] - ys[row])
            stroke(r, 1.3, ink, ctx)
            TrimText.draw(label, topLeft: CGPoint(x: r.minX + 4, y: r.minY + 4), font: font(7.5, bold: true), color: ink, in: ctx)
            fit(value, in: CGRect(x: r.minX + 5, y: r.minY + 14, width: r.width - 10, height: r.height - 16), size: 9, minSize: 6,
                color: black, ctx: ctx, alignLeft: true)
        }
        stroke(CGRect(x: left, y: ys[1], width: formW, height: ys[3] - ys[1]), 1.8, ink, ctx)
        stroke(CGRect(x: xs[1], y: ys[0], width: right - xs[1], height: ys[3] - ys[0]), 1.8, ink, ctx)

        // 3 × 3 boxes.
        let gridTop = H * 0.251, gridBottom = H * 0.935
        let cellW = formW / 3, cellH = (gridBottom - gridTop) / 3
        for k in 0..<perPage {
            let r = CGRect(x: left + CGFloat(k % 3) * cellW, y: gridTop + CGFloat(k / 3) * cellH, width: cellW, height: cellH)
            let entry = k < items.count ? items[k] : nil
            drawBox(r, entry: entry, words: w, ink: ink, faint: faint, options: options, ctx: ctx)
        }
        stroke(CGRect(x: left, y: gridTop, width: formW, height: gridBottom - gridTop), 1.8, ink, ctx)

        // Bottom: jobsite and notes, the schematic note, page number.
        var info: [String] = []
        if !order.jobsite.isEmpty { info.append(tr("Jobsite", l) + " : " + order.jobsite) }
        if !order.company.isEmpty { info.append(tr("Company", l) + " : " + order.company) }
        if !order.supplier.isEmpty { info.append(tr("Supplier", l) + " : " + order.supplier) }
        if order.revision > 0 { info.append(tr("Rev. {0}", l, "\(order.revision)")) }
        if !order.notes.isEmpty { info.append(tr("Notes", l) + " : " + order.notes) }
        fit(info.joined(separator: "   ·   "), in: CGRect(x: left, y: H * 0.941, width: formW, height: H * 0.02), size: 8, minSize: 6,
            color: black, ctx: ctx, alignLeft: true)
        let small = font(6.5)
        let note = tr("All bends are 90° unless marked.", l) + "  " + tr("Schematic drawing — not to scale. Do not measure from this drawing; written dimensions govern.", l)
        TrimText.draw(note, topLeft: CGPoint(x: left, y: H * 0.966), font: small, color: TrimStyle.rgb(0.35, 0.35, 0.35), in: ctx)
        let pageText = "BuildKey — " + tr("Page {0} of {1}", l, "\(page)", "\(pages)")
        let pw = TrimText.size(pageText, small).width
        TrimText.draw(pageText, topLeft: CGPoint(x: right - pw, y: H * 0.966), font: small, color: TrimStyle.rgb(0.35, 0.35, 0.35), in: ctx)
    }

    // MARK: One box

    private static func drawBox(_ r: CGRect, entry: (Int, TrimItem)?, words w: Words, ink: CGColor, faint: CGColor,
                                options: TrimPDFOptions, ctx: CGContext) {
        let k = r.height / column.reduce(0, +)
        let labelW = r.width * 0.243
        let black = TrimStyle.rgb(0, 0, 0)
        let headerH = column[0] * k
        let colourBottom = r.minY + (column[0] + column[1]) * k
        let drawing = CGRect(x: r.minX + labelW, y: colourBottom, width: r.width - labelW, height: r.maxY - colourBottom)

        // Light grid where the profile is drawn.
        let step: CGFloat = 15.5
        ctx.setStrokeColor(faint)
        ctx.setLineWidth(0.5)
        var gx = drawing.minX + step
        while gx < drawing.maxX - 1 { ctx.move(to: CGPoint(x: gx, y: drawing.minY)); ctx.addLine(to: CGPoint(x: gx, y: drawing.maxY)); gx += step }
        var gy = drawing.minY + step
        while gy < drawing.maxY - 1 { ctx.move(to: CGPoint(x: drawing.minX, y: gy)); ctx.addLine(to: CGPoint(x: drawing.maxX, y: gy)); gy += step }
        ctx.strokePath()

        // Left column: label bands.
        var y = r.minY
        var valueRects: [CGRect] = []
        for (i, h) in column.enumerated() {
            let band = CGRect(x: r.minX, y: y, width: labelW, height: h * k)
            if i % 2 == 0 {
                let label = [w.qty, w.material, w.gauge, w.flat, w.operatorLabel][i / 2]
                if i > 0 {
                    line(CGPoint(x: band.minX, y: band.minY), CGPoint(x: band.maxX, y: band.minY), 1, ink, ctx)
                    line(CGPoint(x: band.minX, y: band.maxY), CGPoint(x: band.maxX, y: band.maxY), 1, ink, ctx)
                }
                fit(label, in: band.insetBy(dx: 2, dy: 1), size: i == 0 ? 11 : 8, minSize: 5.5, bold: true, color: ink, ctx: ctx)
            } else {
                valueRects.append(band.insetBy(dx: 3, dy: 2))
            }
            y += h * k
        }
        // Header band and colour row.
        line(CGPoint(x: r.minX, y: r.minY + headerH), CGPoint(x: r.maxX, y: r.minY + headerH), 1.1, ink, ctx)
        line(CGPoint(x: r.minX + labelW, y: colourBottom), CGPoint(x: r.maxX, y: colourBottom), 0.8, ink, ctx)
        fit(w.colour, in: CGRect(x: r.minX + labelW, y: r.minY, width: r.width - labelW, height: headerH).insetBy(dx: 2, dy: 1),
            size: 11, bold: true, color: ink, ctx: ctx)
        line(CGPoint(x: r.minX + labelW, y: r.minY), CGPoint(x: r.minX + labelW, y: r.maxY), 1.6, ink, ctx)
        stroke(r, 1.6, ink, ctx)

        guard let entry else { return }
        let (number, item) = entry
        let l = options.language
        let f = options.format

        // Values.
        fit(quantityText(item, format: f, l), in: valueRects[0], size: 8, minSize: 5.5, color: black, ctx: ctx)
        fit(TrimNames.material(item.material, l), in: valueRects[1], size: 8, minSize: 5.5, color: black, ctx: ctx)
        // Gauge (24 ga, 26 ga…), worked out from the thickness when it matches the material's chart.
        let gauge = TrimGauge.label(item.material) ?? item.material.thickness.map { f.thickness($0) } ?? ""
        fit(gauge, in: valueRects[2], size: 8, minSize: 5.5, color: black, ctx: ctx)
        // Flat: the total width of sheet the trim uses (every section and fold added up).
        if !item.profile.segments.isEmpty {
            fit(f.short(item.profile.flatLength), in: valueRects[3], size: 8, minSize: 5.5, color: black, ctx: ctx)
        }
        var colour = TrimNames.colour(item.material, l)
        if !item.material.colourCode.isEmpty { colour += " · " + item.material.colourCode }
        if item.material.gloss != .unspecified { colour += " · " + TrimNames.gloss(item.material.gloss, l).lowercased() }
        fit(colour, in: CGRect(x: r.minX + labelW + 4, y: r.minY + headerH + 1, width: r.width - labelW - 8,
                               height: colourBottom - r.minY - headerH - 2), size: 9, minSize: 6, color: black, ctx: ctx)

        // Trim number and name, then the drawing; location and notes along the bottom.
        let name = item.description.isEmpty ? (item.template.map { TrimNames.template($0, l) } ?? "") : item.description
        var tag = "#\(number)" + (name.isEmpty ? "" : " " + name)
        if item.revision > 0 { tag += " · " + tr("Rev. {0}", l, "\(item.revision)") }
        let tagFont = font(6, bold: true)
        TrimText.draw(tag, topLeft: CGPoint(x: drawing.minX + 4, y: drawing.minY + 3), font: tagFont, color: black, in: ctx)
        // Only what the shop needs: no location or notes in the box.
        var foot: [String] = []
        if item.profile.reference != .outside { foot.append(TrimNames.reference(item.profile.reference, l)) }
        let footH: CGFloat = foot.isEmpty ? 0 : 10
        if !foot.isEmpty {
            fit(foot.joined(separator: " · "), in: CGRect(x: drawing.minX + 4, y: drawing.maxY - footH - 1, width: drawing.width - 8, height: footH),
                size: 6, minSize: 5, color: TrimStyle.rgb(0.3, 0.3, 0.3), ctx: ctx, alignLeft: true)
        }
        guard !item.profile.segments.isEmpty else { return }
        let (layout, opts) = boxLayout(item, drawing: drawing, format: f, language: l, textSize: options.formTextSize,
                                       legLabels: options.formLegLabels)
        var style = TrimStyle.paper(colour: false)
        style.lineWidth = 1.2
        ctx.saveGState()
        ctx.clip(to: drawing.insetBy(dx: 1, dy: 1))
        TrimRenderer.draw(layout, style: style, options: opts, in: ctx)
        ctx.restoreGState()
    }

    /// Size of the area a trim is drawn in, in one box of a letter page (the editor's Fit frames the drawing the same way).
    static var boxDrawingSize: CGSize {
        let page = TrimPDFOptions.Paper.letter.size
        let cellW = page.width * 0.92 / 3, cellH = page.height * (0.935 - 0.251) / 3
        return CGSize(width: cellW * (1 - 0.243), height: cellH * (1 - (column[0] + column[1]) / column.reduce(0, +)))
    }

    /// Where the trim may go in a box's drawing area: clear of the box lines, the name along the top and the note at the bottom.
    static func boxArea(_ item: TrimItem, drawing: CGRect) -> CGRect {
        let footH: CGFloat = item.profile.reference != .outside ? 10 : 0
        return CGRect(x: drawing.minX + 6, y: drawing.minY + 12, width: drawing.width - 12, height: drawing.height - 17 - footH)
    }

    /// How a trim is laid out in a box's drawing area: as big as fits, the metal centred, with a little room
    /// from the box lines (the name sits along the top).
    static func boxLayout(_ item: TrimItem, drawing: CGRect, format f: TrimFormat, language l: TrimLanguage, textSize: CGFloat = 6,
                          legLabels: Bool = false) -> (TrimLayout, TrimDrawOptions) {
        let area = boxArea(item, drawing: drawing)
        var opts = TrimDrawOptions()
        opts.dimensions = true
        opts.clean = true
        opts.legLabels = legLabels
        opts.centreShape = true
        // The section lengths and angles are what gets bent: overall sizes would only crowd the small box.
        var drawn = item
        drawn.profile.showOverall = false
        return (TrimLayout.fitted(drawn, in: area, format: f, language: l, fontSize: textSize, options: opts), opts)
    }

    /// What goes in the QTY box: the total length to bend, e.g. 120' (waste allowance included).
    static func quantityText(_ item: TrimItem, format f: TrimFormat, _ l: TrimLanguage) -> String {
        let s = TrimOrderMath.summarize(item.quantity)
        return s.orderedWithWaste > 0 ? f.long(s.orderedWithWaste) : ""
    }
}
