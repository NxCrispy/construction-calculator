import CoreGraphics
import CoreText
import Foundation

// Trim order sheets as vector PDF (CoreGraphics + CoreText): white paper, black ink, any language.

struct TrimPDFOptions: Equatable {
    enum Paper: String, CaseIterable, Identifiable {
        case letter, a4, legal
        var id: String { rawValue }
        var size: CGSize {
            switch self {
            case .letter: return CGSize(width: 612, height: 792)
            case .a4: return CGSize(width: 595.28, height: 841.89)
            case .legal: return CGSize(width: 612, height: 1008)
            }
        }
    }

    enum Layout: String, CaseIterable, Identifiable {
        /// The TRIM / PLIAGE order form: nine trims per page in a 3 × 3 grid (always portrait).
        case form
        /// One block per trim with full specifications.
        case detailed
        var id: String { rawValue }
    }

    var paper: Paper = .letter
    var landscape = false
    var language: TrimLanguage = .en
    var colour = false
    var metric = false
    var precision = 16
    var marks = true
    var layout: Layout = .form
    /// Order form: size of the measurement text in each trim box (points), and lengths written beside the sections
    /// instead of on dimension lines.
    var formTextSize: CGFloat = 6
    var formLegLabels = false

    var pageSize: CGSize { landscape ? CGSize(width: paper.size.height, height: paper.size.width) : paper.size }

    var format: TrimFormat {
        TrimFormat(metric: metric, precision: precision, decimals: 3, marks: language == .fr ? false : marks, language: language)
    }
}

enum TrimPDF {
    private static let margin: CGFloat = 36

    /// Builds the order sheet for the order's trims marked "include in export".
    static func make(_ order: TrimOrder, options: TrimPDFOptions, date: Date = Date()) -> Data {
        if options.layout == .form { return TrimOrderForm.make(order, options: options, date: date) }
        let l = options.language
        let size = options.pageSize
        let style = TrimStyle.paper(colour: options.colour)
        let content = CGRect(x: margin, y: margin + 54, width: size.width - 2 * margin, height: size.height - 2 * margin - 54 - 26)
        let items = order.items.enumerated().filter { $0.element.includeInExport }

        // Blocks: project info, one per trim, then the summary. Each knows its height for the width it gets.
        struct Block { var height: CGFloat; var width: CGFloat; var draw: (CGContext, CGRect) -> Void }
        var blocks: [Block] = []
        let fullWidth = content.width
        // Install sheet: six trims a page (2 across × 3 down, or 3 across × 2 down in landscape).
        let columns = options.landscape ? 3 : 2
        let rows: CGFloat = options.landscape ? 2 : 3
        let trimWidth = (fullWidth - CGFloat(columns - 1) * 14) / CGFloat(columns)

        // Project on one line (notes on the next), so the trims get the page.
        let project = [order.projectName, order.jobsite, order.company, order.supplier, order.contact, order.phone]
            .filter { !$0.isEmpty }.joined(separator: "  ·  ")
        var infoLines = wrap(project, width: fullWidth, font: font(8.5, bold: true)).filter { !$0.isEmpty }
        let noteLines = order.notes.isEmpty ? [] : wrap(tr("Notes", l) + (l == .fr ? " : " : ": ") + order.notes, width: fullWidth, font: font(8))
        infoLines += noteLines
        var infoHeight: CGFloat = 0
        if !infoLines.isEmpty {
            infoHeight = CGFloat(infoLines.count) * 11 + 8
            let boldCount = infoLines.count - noteLines.count
            blocks.append(Block(height: infoHeight, width: fullWidth) { ctx, r in
                for (k, line) in infoLines.enumerated() {
                    TrimText.draw(line, topLeft: CGPoint(x: r.minX, y: r.minY + CGFloat(k) * 11), font: font(k < boldCount ? 8.5 : 8, bold: k < boldCount),
                                  color: style.text, in: ctx)
                }
            })
        }
        // A little under a third (half in landscape) of the page, so rounding never pushes a row over.
        let blockHeight = floor((content.height - infoHeight) / rows) - 3
        for (index, item) in items {
            let lines = installLines(item, options: options)
            let specHeight = labelValueHeight(lines, width: trimWidth, columns: 1, dense: true)
            let drawingHeight = max(108, blockHeight - 20 - 5 - specHeight - 9)
            let h = max(blockHeight, 20 + drawingHeight + 5 + specHeight + 9)
            blocks.append(Block(height: h, width: trimWidth) { ctx, r in
                drawTrim(item, number: index + 1, lines: lines, in: r, drawingHeight: drawingHeight, options: options, style: style, ctx: ctx)
            })
        }

        // Pages: fill rows left to right, top to bottom; a block never splits.
        var pages: [[(Block, CGRect)]] = [[]]
        var y = content.minY
        var x = content.minX
        var rowHeight: CGFloat = 0
        for block in blocks {
            let full = block.width >= fullWidth - 1
            if full || x + block.width > content.maxX + 1 {
                if x > content.minX { y += rowHeight; x = content.minX; rowHeight = 0 }
            }
            if y + block.height > content.maxY && !(pages[pages.count - 1].isEmpty) {
                pages.append([])
                y = content.minY
                x = content.minX
                rowHeight = 0
            }
            let height = min(block.height, content.height)
            pages[pages.count - 1].append((block, CGRect(x: x, y: y, width: block.width, height: height)))
            if full {
                y += height
            } else {
                rowHeight = max(rowHeight, height)
                x += block.width + 14
            }
        }

        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        let title = tr("TRIM INSTALLATION", l) + (order.orderNumber.isEmpty ? "" : " " + order.orderNumber)
        let meta: [CFString: Any] = [kCGPDFContextTitle: title, kCGPDFContextCreator: "BuildKey"]
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, meta as CFDictionary) else { return Data() }
        for (n, page) in pages.enumerated() {
            ctx.beginPDFPage(nil)
            ctx.saveGState()
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            drawHeader(order, page: n + 1, of: pages.count, size: size, date: date, style: style, options: options, ctx: ctx)
            for (block, rect) in page { block.draw(ctx, rect) }
            drawFooter(size: size, style: style, language: l, ctx: ctx)
            ctx.restoreGState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }

    // MARK: Content

    static func materialLine(_ m: MaterialSpec, _ l: TrimLanguage) -> String {
        let material = TrimNames.material(m, l), colour = TrimNames.colour(m, l)
        return l == .fr ? "\(material) \(colour.lowercased())" : "\(colour) \(material.lowercased())"
    }

    static func projectLines(_ o: TrimOrder, _ l: TrimLanguage) -> [(String, String)] {
        var out: [(String, String)] = []
        for (label, value) in [("Project", o.projectName), ("Jobsite", o.jobsite), ("Company", o.company),
                               ("Supplier", o.supplier), ("Contact", o.contact), ("Notes", o.notes)] where !value.isEmpty {
            out.append((tr(label, l), value))
        }
        return out
    }

    static func quantityLines(_ q: TrimQuantity, format f: TrimFormat, _ l: TrimLanguage) -> [(String, String)] {
        var out: [(String, String)] = []
        let s = TrimOrderMath.summarize(q)
        switch q.method {
        case .linear:
            break
        case .pieces:
            let runs = q.runs.filter { $0.groups.contains { $0.count > 0 && $0.length > 0 } }
            for (k, run) in runs.enumerated() {
                let text = run.groups.filter { $0.count > 0 && $0.length > 0 }
                    .map { tr("{0} pcs × {1}", l, "\($0.count)", f.long($0.length)) }.joined(separator: ", ")
                let label = runs.count > 1 ? (run.name.isEmpty ? tr("Run {0}", l, "\(k + 1)") : run.name) : tr("Quantity", l)
                out.append((label, text))
            }
        case .coverage:
            for (k, run) in q.runs.enumerated() where (run.required ?? 0) > 0 {
                let n = k < s.stockPieces.count ? s.stockPieces[k] : 0
                let text = tr("{0} pcs × {1} for {2} installed", l, "\(n)", f.long(q.stockLength ?? 0), f.long(run.required ?? 0))
                let label = q.runs.count > 1 ? (run.name.isEmpty ? tr("Run {0}", l, "\(k + 1)") : run.name) : tr("Quantity", l)
                out.append((label, text))
            }
        }
        if q.overlap > 0 && q.method != .linear {
            out.append((tr("Overlap per joint", l), f.short(q.overlap)))
            out.append((tr("Installed coverage", l), f.long(s.coverage)))
        }
        out.append((tr("Total", l), f.linear(s.ordered)))
        if q.wastePercent > 0 {
            out.append((tr("With {0} waste", l, f.percent(q.wastePercent)), f.linear(s.orderedWithWaste)))
        }
        return out
    }

    static func hemText(_ hem: TrimHem, end: TrimEnd, item: TrimItem, format f: TrimFormat, _ l: TrimLanguage) -> String {
        var parts = [TrimNames.hem(hem.type, l) + " " + f.short(hem.length)]
        if hem.type.usesGap { parts.append(tr("opening {0}", l, f.short(hem.gap))) }
        if hem.type.usesAngle { parts.append(f.angle(hem.included)) }
        if let face = item.profile.finishedFace {
            parts.append(hem.toward == face ? tr("folded toward the finished side", l) : tr("folded toward the back side", l))
        }
        return parts.joined(separator: ", ")
    }

    static func specLines(_ item: TrimItem, number: Int, options: TrimPDFOptions) -> [(String, String)] {
        let l = options.language, f = options.format
        let m = item.material
        var out: [(String, String)] = []
        if !item.location.isEmpty { out.append((tr("Location", l), item.location)) }
        out.append((tr("Material", l), TrimNames.material(m, l) + (m.grade.isEmpty ? "" : " — " + m.grade)))
        out.append((tr("Thickness", l), (m.thickness.map { f.thickness($0) } ?? tr("Not specified", l)) + (m.gauge.isEmpty ? "" : " (\(tr("gauge", l)) \(m.gauge))")))
        var colour = TrimNames.colour(m, l)
        if !m.colourCode.isEmpty { colour += " — " + m.colourCode }
        if m.gloss != .unspecified { colour += ", " + TrimNames.gloss(m.gloss, l).lowercased() }
        if !m.texture.isEmpty { colour += ", " + m.texture }
        out.append((tr("Colour", l), colour))
        if item.profile.finishedFace != nil {
            out.append((tr("Finished side", l), tr("{0} — arrow on the drawing", l, TrimNames.finishLabel(m, l))))
        } else {
            out.append((tr("Finished side", l), tr("Not specified", l)))
        }
        if m.coating != .unspecified { out.append((tr("Coating", l), TrimNames.coating(m.coating, l))) }
        if let film = m.protectiveFilm { out.append((tr("Protective film", l), film ? tr("Yes", l) : tr("No", l))) }
        out.append((tr("Measured to", l), TrimNames.reference(item.profile.reference, l)))
        for end in TrimEnd.allCases {
            if let hem = item.profile.hem(end) {
                out.append((tr("Folded edge ({0})", l, TrimNames.end(end, l).lowercased()), hemText(hem, end: end, item: item, format: f, l)))
            }
        }
        out += quantityLines(item.quantity, format: f, l)
        if !item.profile.segments.isEmpty { out.append((tr("Flat length", l), f.short(item.profile.flatLength))) }
        let vents = item.profile.segments.indices.filter { item.profile.segments[$0].vented }
        if !vents.isEmpty {
            let parts = vents.map { i -> String in
                let seg = item.profile.segments[i]
                var where_: String
                if let band = seg.ventBand, band.width < seg.length - 1e-9 {
                    where_ = seg.ventOffset == nil ? tr("section {0}: {1} centred", l, "\(i + 1)", f.short(band.width))
                        : tr("section {0}: {1} starting {2} in", l, "\(i + 1)", f.short(band.width), f.short(band.start))
                } else {
                    where_ = tr("section {0}: full width", l, "\(i + 1)")
                }
                let kind = TrimLayout.ventText(seg, format: f, language: l)
                return where_ + " (" + kind + ")"
            }
            out.append((tr("Vented", l), parts.joined(separator: "; ")))
        }
        if let width = TrimFabrication.estimate(item).width {
            out.append((tr("Flat width", l), "≈ " + f.short(width) + " " + tr("(estimate — confirm with your shop)", l)))
        }
        if !item.notes.isEmpty { out.append((tr("Notes", l), item.notes)) }
        if !m.notes.isEmpty { out.append((tr("Material notes", l), m.notes)) }
        return out
    }

    /// The install sheet's short list: where it goes, how much, which side shows, folds and notes.
    static func installLines(_ item: TrimItem, options: TrimPDFOptions) -> [(String, String)] {
        let l = options.language, f = options.format
        let m = item.material
        var out: [(String, String)] = []
        if !item.location.isEmpty { out.append((tr("Location", l), item.location)) }
        // Overlap and coverage on one line, so the drawing keeps its room.
        let q = item.quantity
        let s = TrimOrderMath.summarize(q)
        var lines = quantityLines(q, format: f, l).filter { $0.0 != tr("Overlap per joint", l) }
        if let i = lines.firstIndex(where: { $0.0 == tr("Installed coverage", l) }) {
            lines[i].1 = tr("{0} ({1} overlaps)", l, f.long(s.coverage), f.short(q.overlap))
        }
        out += lines
        if item.profile.finishedFace != nil {
            out.append((tr("Finished side", l), tr("{0} — arrow on the drawing", l, TrimNames.finishLabel(m, l))))
        }
        for end in TrimEnd.allCases {
            if let hem = item.profile.hem(end) {
                out.append((tr("Folded edge ({0})", l, TrimNames.end(end, l).lowercased()), hemText(hem, end: end, item: item, format: f, l)))
            }
        }
        if item.profile.reference != .outside { out.append((tr("Measured to", l), TrimNames.reference(item.profile.reference, l))) }
        if !item.notes.isEmpty { out.append((tr("Notes", l), item.notes)) }
        return out
    }

    static func summaryRow(_ item: TrimItem, number: Int, options: TrimPDFOptions) -> [String] {
        let l = options.language, f = options.format
        let s = TrimOrderMath.summarize(item.quantity)
        let title = item.description.isEmpty ? (item.template.map { TrimNames.template($0, l) } ?? "") : item.description
        return ["#\(number)", title, materialLine(item.material, l), s.pieces > 0 ? "\(s.pieces)" : "—", f.linear(s.ordered)]
    }

    // MARK: Drawing pieces

    private static func font(_ size: CGFloat, bold: Bool = false) -> CTFont { TrimText.font(size, bold: bold) }

    static func wrap(_ text: String, width: CGFloat, font: CTFont) -> [String] {
        var lines: [String] = []
        for paragraph in text.components(separatedBy: "\n") {
            var current = ""
            for word in paragraph.split(separator: " ").map(String.init) {
                let candidate = current.isEmpty ? word : current + " " + word
                if TrimText.size(candidate, font).width <= width || current.isEmpty {
                    current = candidate
                } else {
                    lines.append(current)
                    current = word
                }
            }
            lines.append(current)
        }
        return lines
    }

    private static let labelSize: CGFloat = 7.6
    private static let valueSize: CGFloat = 8.4
    private static let lineGap: CGFloat = 11

    static func labelValueHeight(_ lines: [(String, String)], width: CGFloat, columns: Int, dense: Bool = false) -> CGFloat {
        let colWidth = (width - CGFloat(columns - 1) * 12) / CGFloat(columns)
        let valueWidth = colWidth * 0.64
        let perColumn = Int(ceil(Double(lines.count) / Double(columns)))
        var heights = Array(repeating: CGFloat(0), count: columns)
        let labelWidth = colWidth * 0.34
        for (i, line) in lines.enumerated() {
            let col = min(i / max(perColumn, 1), columns - 1)
            heights[col] += rowHeight(line, labelWidth: labelWidth, valueWidth: valueWidth, dense: dense)
        }
        return heights.max() ?? 0
    }

    /// A row is as tall as its wrapped value or its wrapped label, whichever is taller.
    static func rowHeight(_ line: (String, String), labelWidth: CGFloat, valueWidth: CGFloat, dense: Bool = false) -> CGFloat {
        let t = TextSizes(dense)
        let valueLines = wrap(line.1, width: valueWidth, font: font(t.value, bold: true)).count
        let labelLines = min(2, wrap(line.0 + " :", width: labelWidth, font: font(t.label)).count)
        return max(CGFloat(valueLines) * t.gap, CGFloat(labelLines) * t.labelGap + 2) + (dense ? 1 : 2)
    }

    /// Text sizes for label / value lists (smaller on the install sheet so six trims fit a page).
    struct TextSizes {
        let label, value, gap, labelGap: CGFloat
        init(_ dense: Bool) {
            label = dense ? 6.6 : labelSize
            value = dense ? 7.3 : valueSize
            gap = dense ? 9.2 : lineGap
            labelGap = dense ? 7.8 : 9
        }
    }

    static func drawLabelValues(_ lines: [(String, String)], in r: CGRect, columns: Int, style: TrimStyle, ctx: CGContext,
                                language: TrimLanguage, dense: Bool = false) {
        let t = TextSizes(dense)
        let colWidth = (r.width - CGFloat(columns - 1) * 12) / CGFloat(columns)
        let labelWidth = colWidth * 0.34, valueWidth = colWidth * 0.64
        let perColumn = Int(ceil(Double(lines.count) / Double(columns)))
        var y = Array(repeating: r.minY, count: columns)
        for (i, line) in lines.enumerated() {
            let col = min(i / max(perColumn, 1), columns - 1)
            let x = r.minX + CGFloat(col) * (colWidth + 12)
            let label = line.0 + (language == .fr ? " :" : ":")
            let height = rowHeight(line, labelWidth: labelWidth, valueWidth: valueWidth, dense: dense)
            for (k, part) in wrap(label, width: labelWidth, font: font(t.label)).prefix(2).enumerated() {
                TrimText.draw(part, topLeft: CGPoint(x: x, y: y[col] + 1 + CGFloat(k) * t.labelGap), font: font(t.label),
                              color: style.subtle, in: ctx)
            }
            let bold = line.0 == tr("Total", language) || line.0 == tr("Location", language)
            let value = wrap(line.1, width: valueWidth, font: font(t.value, bold: bold))
            for (k, part) in value.enumerated() {
                TrimText.draw(part, topLeft: CGPoint(x: x + labelWidth + 4, y: y[col] + CGFloat(k) * t.gap),
                              font: font(t.value, bold: bold), color: style.text, in: ctx)
            }
            y[col] += height
        }
    }

    static func drawTrim(_ item: TrimItem, number: Int, lines: [(String, String)], in r: CGRect, drawingHeight: CGFloat,
                         options: TrimPDFOptions, style: TrimStyle, ctx: CGContext) {
        let l = options.language
        let name = item.description.isEmpty ? (item.template.map { TrimNames.template($0, l) } ?? "") : item.description
        var title = tr("Trim #{0}", l, "\(number)") + (name.isEmpty ? "" : " — " + name)
        if item.revision > 0 { title += "   " + tr("Rev. {0}", l, "\(item.revision)") }
        ctx.setFillColor(options.colour ? TrimStyle.rgb(1, 0.667, 0, 0.18) : TrimStyle.rgb(0.92, 0.92, 0.92))
        ctx.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: 25))
        TrimText.draw(title, topLeft: CGPoint(x: r.minX + 5, y: r.minY + 3), font: font(9, bold: true), color: style.text, in: ctx)
        // Material, colour (code) and thickness under the title.
        var sub = materialLine(item.material, l)
        if !item.material.colourCode.isEmpty { sub += " · " + item.material.colourCode }
        if let g = TrimGauge.label(item.material) { sub += " · " + g }
        if let t = item.material.thickness { sub += " · " + options.format.thickness(t) }
        TrimText.draw(sub, topLeft: CGPoint(x: r.minX + 5, y: r.minY + 15.5), font: font(7), color: style.subtle, in: ctx)

        let drawRect = CGRect(x: r.minX, y: r.minY + 26, width: r.width, height: drawingHeight - 6)
        let specRect = CGRect(x: r.minX + 2, y: drawRect.maxY + 5, width: r.width - 4, height: r.maxY - drawRect.maxY - 5)
        ctx.setStrokeColor(TrimStyle.rgb(0.75, 0.75, 0.75))
        ctx.setLineWidth(0.5)
        ctx.stroke(drawRect)
        if !item.profile.segments.isEmpty {
            var opts = TrimDrawOptions()
            opts.dimensions = true
            opts.clean = true
            var item = item
            item.profile.showOverall = false
            let layout = TrimLayout.fitted(item, in: drawRect.insetBy(dx: 6, dy: 6), format: options.format, language: l,
                                           fontSize: 7, options: opts)
            ctx.saveGState()
            ctx.clip(to: drawRect)
            TrimRenderer.draw(layout, style: style, options: opts, in: ctx)
            ctx.restoreGState()
        }
        drawLabelValues(lines, in: specRect, columns: 1, style: style, ctx: ctx, language: l, dense: true)
    }

    static func drawSummary(_ rows: [[String]], in r: CGRect, style: TrimStyle, ctx: CGContext, language l: TrimLanguage) {
        TrimText.draw(tr("Summary", l), topLeft: CGPoint(x: r.minX, y: r.minY + 4), font: font(10, bold: true), color: style.text, in: ctx)
        let widths: [CGFloat] = [0.07, 0.38, 0.27, 0.1, 0.18].map { $0 * r.width }
        let headers = ["#", tr("Description", l), tr("Material", l), tr("Pieces", l), tr("Total", l)]
        var y = r.minY + 22
        for (k, row) in ([headers] + rows).enumerated() {
            var x = r.minX
            for (i, cell) in row.enumerated() {
                let f = font(8.2, bold: k == 0 || i == 4)
                let text = wrap(cell, width: widths[i] - 6, font: f).first ?? ""
                TrimText.draw(text, topLeft: CGPoint(x: x, y: y), font: f, color: k == 0 ? style.subtle : style.text, in: ctx)
                x += widths[i]
            }
            y += 14
            ctx.setStrokeColor(TrimStyle.rgb(0.85, 0.85, 0.85))
            ctx.setLineWidth(0.4)
            ctx.move(to: CGPoint(x: r.minX, y: y - 3)); ctx.addLine(to: CGPoint(x: r.maxX, y: y - 3))
            ctx.strokePath()
        }
    }

    static func drawHeader(_ order: TrimOrder, page: Int, of pages: Int, size: CGSize, date: Date, style: TrimStyle,
                           options: TrimPDFOptions, ctx: CGContext) {
        let l = options.language
        let brand = options.colour ? TrimStyle.rgb(0.85, 0.55, 0) : style.text
        TrimText.draw("BuildKey", topLeft: CGPoint(x: margin, y: margin), font: font(16, bold: true), color: brand, in: ctx)
        TrimText.draw(tr("TRIM INSTALLATION", l), topLeft: CGPoint(x: margin, y: margin + 21), font: font(11.5, bold: true), color: style.text, in: ctx)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: l == .fr ? "fr_CA" : "en_CA")
        formatter.dateStyle = .long
        var right = [tr("Date", l) + (l == .fr ? " : " : ": ") + formatter.string(from: order.date)]
        if !order.orderNumber.isEmpty { right.insert(tr("Order #", l) + (l == .fr ? " : " : ": ") + order.orderNumber, at: 0) }
        right.append(tr("Revision", l) + (l == .fr ? " : " : ": ") + "\(order.revision)")
        right.append(tr("Page {0} of {1}", l, "\(page)", "\(pages)"))
        for (k, line) in right.enumerated() {
            let f = font(8.4, bold: k == 0 && !order.orderNumber.isEmpty)
            let w = TrimText.size(line, f).width
            TrimText.draw(line, topLeft: CGPoint(x: size.width - margin - w, y: margin + 1 + CGFloat(k) * 11), font: f, color: style.text, in: ctx)
        }
        ctx.setStrokeColor(style.text)
        ctx.setLineWidth(0.8)
        ctx.move(to: CGPoint(x: margin, y: margin + 46)); ctx.addLine(to: CGPoint(x: size.width - margin, y: margin + 46))
        ctx.strokePath()
        _ = date
    }

    static func drawFooter(size: CGSize, style: TrimStyle, language l: TrimLanguage, ctx: CGContext) {
        let y = size.height - margin - 10
        ctx.setStrokeColor(TrimStyle.rgb(0.7, 0.7, 0.7))
        ctx.setLineWidth(0.4)
        ctx.move(to: CGPoint(x: margin, y: y - 4)); ctx.addLine(to: CGPoint(x: size.width - margin, y: y - 4))
        ctx.strokePath()
        TrimText.draw(tr("All bends are 90° unless marked.", l) + "  " + tr("Schematic drawing — not to scale. Do not measure from this drawing; written dimensions govern.", l),
                      topLeft: CGPoint(x: margin, y: y), font: font(7), color: style.subtle, in: ctx)
        let made = tr("Made with BuildKey", l)
        let w = TrimText.size(made, font(7)).width
        TrimText.draw(made, topLeft: CGPoint(x: size.width - margin - w, y: y), font: font(7), color: style.subtle, in: ctx)
    }
}
