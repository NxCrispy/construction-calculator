import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

// Mac-only check of the shared trim renderer and PDF export. Writes images and PDFs to the folder given
// (CI uploads them) and checks that exported text matches the stored geometry.
//   swiftc ios/Engine/*.swift ios/Render/*.swift tests/render/main.swift -o build/trim-render && build/trim-render build/artifacts/trim

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "trim-out")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
var failures = 0
func check(_ ok: Bool, _ label: String) {
    if ok { print("OK  \(label)") } else { failures += 1; print("FAIL \(label)") }
}

func png(_ name: String, size: CGSize, scale: CGFloat = 2, draw: (CGContext) -> Void) {
    let w = Int(size.width * scale), h = Int(size.height * scale)
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: scale, y: -scale)
    draw(ctx)
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(outDir.appendingPathComponent(name) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { return }
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

func item(_ t: TrimTemplate, _ description: String = "", pieces: Int = 12, length: Double = 120) -> TrimItem {
    var i = TrimItem(template: t, profile: t.profile)
    i.description = description
    i.material.thickness = 0.032
    i.quantity.runs = [TrimRun(groups: [PieceGroup(count: pieces, length: length)])]
    return i
}

// Every template, editor style (dark) and paper style.
let canvas = CGSize(width: 360, height: 300)
for t in TrimTemplate.allCases where t != .custom {
    var it = item(t)
    it.material.colour = .black
    var options = TrimDrawOptions()
    options.selection = .segment(0)
    let format = TrimFormat(precision: 16, marks: true, language: .en)
    let layout = TrimLayout.fitted(it, in: CGRect(origin: .zero, size: canvas).insetBy(dx: 12, dy: 12), format: format,
                                   language: .en, fontSize: 12, options: options)
    png("editor-\(t.rawValue).png", size: canvas) { ctx in
        ctx.setFillColor(CGColor(red: 0.086, green: 0.09, blue: 0.1, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: canvas))
        TrimRenderer.drawGrid(layout.view, rect: CGRect(origin: .zero, size: canvas), style: .screen, in: ctx)
        TrimRenderer.draw(layout, style: .screen, options: options, in: ctx)
    }
    let b = layout.drawnBounds
    check(CGRect(origin: .zero, size: canvas).insetBy(dx: -1, dy: -1).contains(b), "render: \(t.rawValue) fits its canvas")
    // No two dimension labels on top of each other.
    let rects = layout.dimensions.map(\.textRect) + layout.angles.map(\.textRect)
    var overlaps = 0
    for i in rects.indices { for j in rects.indices where j > i && rects[i].insetBy(dx: 2, dy: 2).intersects(rects[j].insetBy(dx: 2, dy: 2)) { overlaps += 1 } }
    check(overlaps == 0, "render: \(t.rawValue) labels don't overlap (\(overlaps))")
    // One dimension per section, one per hem — never one per piece of a fold.
    let sections = layout.dimensions.filter { if case .dimension(let i) = $0.target { return i >= 0 }; return false }.count
    let hems = layout.dimensions.filter { if case .hemDimension = $0.target { return true }; return false }.count
    check(sections == it.profile.segments.count && hems == [it.profile.startHem, it.profile.endHem].compactMap { $0 }.count,
          "render: \(t.rawValue) one dimension per section and per fold")
}

// A complete order, in English and French, several page setups.
var order = TrimOrder(projectName: "Siding project", jobsite: "123 Main St", company: "Example Construction",
                      supplier: "Metal shop", orderNumber: "A-1024", contact: "555-0100", notes: "Deliver Monday.")
var base = item(.baseFlashing, "Base flashing", pieces: 12, length: 120)
base.location = "Bottom of all walls"
base.quantity.overlap = 2
var head = item(.windowHead, "Window head", pieces: 6, length: 120)
head.material.colour = .white
var corner = item(.outsideCorner, "Outside corner", pieces: 4, length: 120)
corner.quantity.runs = [TrimRun(name: "North wall", groups: [PieceGroup(count: 2, length: 120)]),
                        TrimRun(name: "South wall", groups: [PieceGroup(count: 1, length: 96), PieceGroup(count: 1, length: 144)])]
var cap = item(.parapetCap, "Parapet cap", pieces: 8, length: 120)
cap.material.colour = .custom
cap.material.customColour = "Charcoal"
cap.material.colourCode = "QC-8832"
cap.notes = "Hems toward the wall."
cap.material.material = .paintedSteel
cap.material.thickness = 0.0217
var fascia = item(.fascia, "Fascia", pieces: 5, length: 144)
fascia.quantity = TrimQuantity(method: .linear, linearTotal: 720, wastePercent: 10)
order.items = [base, head, corner, cap, fascia]

func extract(_ data: Data) -> String { PDFDocument(data: data)?.string ?? "" }

order.phone = "418-555-0199"
order.preparedBy = "Marc Tremblay"
order.projectManager = "Julie Roy"
order.shopOrderNumber = "S-55821"
order.deliveryDate = Date(timeIntervalSince1970: 1_798_000_000)

let setups: [(String, TrimPDFOptions)] = [
    // Order form for the shop (TRIM / PLIAGE), nine per page.
    ("form-en-letter.pdf", TrimPDFOptions(paper: .letter, language: .en, colour: true, layout: .form)),
    ("form-fr-letter.pdf", TrimPDFOptions(paper: .letter, language: .fr, colour: true, layout: .form)),
    ("form-en-a4-bw.pdf", TrimPDFOptions(paper: .a4, language: .en, colour: false, layout: .form)),
    ("form-fr-legal.pdf", TrimPDFOptions(paper: .legal, language: .fr, colour: true, layout: .form)),
    // Install sheet for the crew, six per page.
    ("install-en-letter.pdf", TrimPDFOptions(paper: .letter, landscape: false, language: .en, layout: .detailed)),
    ("install-fr-letter.pdf", TrimPDFOptions(paper: .letter, landscape: false, language: .fr, layout: .detailed)),
    ("install-en-a4-landscape-colour.pdf", TrimPDFOptions(paper: .a4, landscape: true, language: .en, colour: true, layout: .detailed)),
    ("install-en-metric.pdf", TrimPDFOptions(paper: .letter, language: .en, metric: true, layout: .detailed)),
]
for (name, options) in setups {
    let data = TrimPDF.make(order, options: options)
    try? data.write(to: outDir.appendingPathComponent(name))
    let doc = PDFDocument(data: data)
    check((doc?.pageCount ?? 0) >= 1, "pdf: \(name) has pages (\(doc?.pageCount ?? 0))")
    let size = doc?.page(at: 0)?.bounds(for: .mediaBox).size ?? .zero
    check(abs(size.width - options.pageSize.width) < 1 && abs(size.height - options.pageSize.height) < 1, "pdf: \(name) page size")
}
// Order form previews: the same nine trims with measurement text at a few sizes, to pick the one that reads best.
var preview = order
preview.items = [TrimTemplate.windowSill, .jChannel, .windowHead, .fascia, .hatChannel, .dripEdge, .zFlashing, .parapetCap, .outsideCorner]
    .enumerated().map { k, t in item(t, ["Window drip edge", "J channel", "Window head flashing", "Fascia", "Hat channel", "Drip edge",
                                          "Z flashing", "Parapet cap", "Outside corner"][k]) }
for size in [5, 6, 7, 8] {
    var o = TrimPDFOptions(paper: .letter, language: .en, colour: true, layout: .form)
    o.formTextSize = CGFloat(size)
    try? TrimPDF.make(preview, options: o).write(to: outDir.appendingPathComponent("preview-text\(size).pdf"))
}
let shopForm = extract(TrimPDF.make(order, options: TrimPDFOptions(paper: .letter, language: .en, colour: true, layout: .form)))
check(shopForm.contains("SHOP ORDER No.") && shopForm.contains("S-55821"), "form: shop order number in the top box")
check(shopForm.contains("Example Construction"), "form: company still printed (footer)")
let en = extract(TrimPDF.make(order, options: TrimPDFOptions(language: .en, layout: .detailed)))
let fr = extract(TrimPDF.make(order, options: TrimPDFOptions(language: .fr, layout: .detailed)))
for needle in ["TRIM INSTALLATION", "A-1024", "Trim #1", "Base flashing", "Bottom of all walls", "12 pcs × 10'", "120 lin. ft", "BLACK",
               "Installed coverage", "118' 2\" (2\" overlaps)", "123 Main St", "Deliver Monday.", "North wall", "Charcoal", "QC-8832", "0.032\"", "Drip kick", "Schematic drawing"] {
    check(en.contains(needle), "install en: contains \(needle)")
}
for needle in ["POSE DES MOULURES", "Moulure #1", "12 morceaux de 10 pi", "120 pi lin.", "NOIR", "BLANC",
               "0,032 po", "123 Main St", "Dessin schématique", "Larmier"] {
    check(fr.contains(needle), "install fr: contains \(needle)")
}
let formEN = extract(TrimPDF.make(order, options: TrimPDFOptions(language: .en, layout: .form)))
let formFR = extract(TrimPDF.make(order, options: TrimPDFOptions(language: .fr, layout: .form)))
for needle in ["TRIM", "Steel - Aluminum - Vinyl", "CONTACT :", "PHONE No. :", "PREPARED BY :", "CONTRACT NAME :", "DELIVERY DATE :",
               "SUBMISSION DATE :", "CONTRACT No. :", "PROJECT MANAGER :", "QTY", "COLOR", "MATERIAL", "GAUGE", "FLAT", "OPERATOR",
               "418-555-0199", "Marc Tremblay", "Julie Roy", "Siding project", "A-1024", "Example Construction",
               "120'", "Black", "Aluminum", "0.032\"", "#1 Base flashing", "BLACK", "Charcoal · QC-8832", "40'", "66'",
               "123 Main St", "Deliver Monday.", "26 ga", "1/2\"", "3/8\"", "All bends are 90° unless marked."] {
    check(formEN.contains(needle), "form en: contains \(needle)")
}
for needle in ["PLIAGE", "Acier - Aluminium - Vinyle", "N° DE TÉL. :", "PRÉPARÉ PAR :", "NOM DU CONTRAT :", "DATE DE LIVRAISON :",
               "DATE DE TRANSMISSION :", "N° DU CONTRAT :", "NOM DU CHARGÉ DE PROJET :", "QTÉ", "COULEUR", "MAT.", "CAL.", "PLIEUR",
               "120 pi", "Noir", "Aluminium", "0,032 po", "NOIR", "40 pi"] {
    check(formFR.contains(needle), "form fr: contains \(needle)")
}
check(!formEN.contains("12 × 10'"), "form en: QTY is the total length, not pieces")
check(!formEN.contains("closed hem") && !formEN.contains("Drip kick") && !formEN.contains("overall") && !formEN.contains("Hems toward the wall") && !formEN.contains("Bottom of all walls"),
      "form en: just measurements — no fold names, notes or overall sizes")
// Nine trims a page on the form, six on the install sheet.
var big = order
big.items = (0..<12).map { k in item(TrimTemplate.allCases[k % 13], "Trim \(k + 1)") }
check(PDFDocument(data: TrimPDF.make(big, options: TrimPDFOptions(layout: .form)))?.pageCount == 2, "form: 12 trims on 2 pages")
let installPages = PDFDocument(data: TrimPDF.make(big, options: TrimPDFOptions(layout: .detailed)))?.pageCount ?? 0
check(installPages <= 3, "install sheet: 12 trims on 3 pages or fewer (\(installPages))")
// Short sections crowded together (a base flashing like a user's) still fill the box instead of collapsing.
do {
    var it = item(.dripEdge, "Base flashing")
    let lengths = [4, 3, 0.375, 2.25, 0.5, 0.375, 0.5]
    let bends: [(Double, TrimTurn)] = [(95, .right), (105, .right), (95, .left), (90, .left), (90, .right), (90, .right)]
    it.profile.segments = lengths.enumerated().map { i, l in
        TrimSegment(length: l, bend: i == 0 ? nil : TrimBend(included: bends[i - 1].0, turn: bends[i - 1].1))
    }
    it.profile.heading = 90
    it.profile.startHem = nil
    it.profile.endHem = nil
    for (name, box, size, paper) in [("order box", CGRect(x: 0, y: 0, width: 131, height: 118), CGFloat(6), true),
                                     ("editor", CGRect(x: 0, y: 0, width: 370, height: 330), CGFloat(16), false)] {
        var o = TrimDrawOptions()
        o.clean = paper
        o.paperLabels = !paper
        o.centreShape = true
        let l = TrimLayout.fitted(it, in: box, format: TrimFormat(precision: 16, marks: true, language: .en), language: .en,
                                  fontSize: size, options: o)
        let xs = l.main.map(\.x), ys = l.main.map(\.y)
        let fill = max((xs.max()! - xs.min()!) / box.width, (ys.max()! - ys.min()!) / box.height)
        check(fill > 0.4, "crowded trim, \(name): drawn big (\(Int(fill * 100))% of the box)")
    }
}

// A vented section is drawn with holes and its measurement says VENTED.
do {
    var it = item(.fascia, "Soffit vent")
    it.profile.segments[0].vented = true
    var o = TrimDrawOptions(); o.dimensions = true; o.clean = true
    let l = TrimLayout.fitted(it, in: CGRect(x: 0, y: 0, width: 300, height: 220), format: TrimFormat(precision: 16, marks: true, language: .en),
                              language: .en, fontSize: 8, options: o)
    check(l.ventedSections == [0], "vent: section 1 drawn with holes")
    check(l.dimensions.contains { $0.text.hasSuffix("VENTED") }, "vent: measurement marked VENTED")
    var order2 = order
    order2.items = [it]
    var band = it
    band.profile.segments[0].ventWidth = band.profile.segments[0].length / 2
    let lb = TrimLayout.fitted(band, in: CGRect(x: 0, y: 0, width: 300, height: 220), format: TrimFormat(precision: 16, marks: true, language: .en),
                               language: .en, fontSize: 8, options: o)
    check(lb.dimensions.contains { $0.text.contains("VENTED") && $0.text.hasSuffix("CENTRE") }, "vent: band width written, centred")
    check(lb.ventSpans.first.map { abs($0.1.0 - 0.25) < 1e-9 && abs($0.1.1 - 0.75) < 1e-9 } == true, "vent: hatching on the middle half")
    order2.items.append(band)
    var off = it
    off.profile.segments[0].setVentBand(start: off.profile.segments[0].length * 0.1, end: off.profile.segments[0].length * 0.6)
    off.profile.segments[0].ventStyle = .holes
    off.profile.segments[0].ventNote = "1/4\" holes @ 1/2\" o.c."
    let lo = TrimLayout.fitted(off, in: CGRect(x: 0, y: 0, width: 300, height: 220), format: TrimFormat(precision: 16, marks: true, language: .en),
                               language: .en, fontSize: 8, options: o)
    check(lo.dimensions.contains { $0.text.contains("VENTED") && $0.text.contains("HOLES") && $0.text.contains("O.C.") }, "vent: type and hole spec printed")
    check(lo.dimensions.count >= l.dimensions.count + 2, "vent: off-centre band gets its start and width measured")
    order2.items.append(off)
    try? TrimPDF.make(order2, options: TrimPDFOptions(paper: .letter, language: .en, colour: true, layout: .form))
        .write(to: outDir.appendingPathComponent("vent-form.pdf"))
}

// Every template fits a small order-form box.
for t in TrimTemplate.allCases where t != .custom {
    var it = item(t)
    it.profile.showOverall = false
    let box = CGRect(x: 0, y: 0, width: 131, height: 118)
    var clean = TrimDrawOptions()
    clean.clean = true
    clean.centreShape = true
    let layout = TrimLayout.fitted(it, in: box, format: TrimFormat(precision: 16, marks: true, language: .en), language: .en,
                                   fontSize: 6, options: clean)
    check(box.insetBy(dx: -1.5, dy: -1.5).contains(layout.drawnBounds), "form box: \(t.rawValue) fits")
    if let c = layout.shapeCenter {
        // Centred each way, unless the measurements already reach the box on the side it would move toward.
        let d0 = layout.drawnBounds
        let okX = abs(c.x - box.midX) < 0.5 || d0.minX - box.minX < 1.5 || box.maxX - d0.maxX < 1.5
        let okY = abs(c.y - box.midY) < 0.5 || d0.minY - box.minY < 1.5 || box.maxY - d0.maxY < 1.5
        check(okX && okY, "form box: \(t.rawValue) metal centred as far as fits (\(c))")
    }
    // As big as it can be: the text reaches close to the box on at least one side.
    let d = layout.drawnBounds
    let slack = min(d.minX - box.minX, box.maxX - d.maxX, d.minY - box.minY, box.maxY - d.maxY)
    check(slack < 8, "form box: \(t.rawValue) drawn as big as fits (slack \(slack))")
    if layout.finishText != nil {
        let r = layout.finishLabelRect, end = layout.finishLeaderEnd
        let edge = CGPoint(x: min(max(end.x, r.minX), r.maxX), y: min(max(end.y, r.minY), r.maxY))
        let hitsText = layout.dimensions.contains { TrimLayout.segment(edge, end, hits: $0.textRect.insetBy(dx: 1, dy: 1)) }
            || layout.dimensions.contains { r.intersects($0.textRect.insetBy(dx: 1, dy: 1)) }
        check(!hitsText, "form box: \(t.rawValue) colour arrow clear of measurements")
    }
}
var six = order
six.items = (0..<6).map { k in item(TrimTemplate.allCases[k], "Trim \(k + 1)") }
for landscape in [false, true] {
    let pages = PDFDocument(data: TrimPDF.make(six, options: TrimPDFOptions(landscape: landscape, layout: .detailed)))?.pageCount ?? 0
    check(pages == 1, "install sheet: six trims on one page (landscape \(landscape), \(pages) pages)")
}
try? TrimPDF.make(big, options: TrimPDFOptions(language: .en, colour: true, layout: .form)).write(to: outDir.appendingPathComponent("form-en-12.pdf"))
try? TrimPDF.make(big, options: TrimPDFOptions(language: .en, layout: .detailed)).write(to: outDir.appendingPathComponent("install-en-12.pdf"))

// Dimensions printed match the stored geometry.
let fmt = TrimPDFOptions(language: .en, layout: .detailed).format
for seg in base.profile.segments {
    check(en.contains(fmt.short(seg.length)), "pdf: base flashing dimension \(fmt.short(seg.length)) printed")
}
var excluded = order
excluded.items[1].includeInExport = false
check(!extract(TrimPDF.make(excluded, options: TrimPDFOptions(language: .en, layout: .detailed))).contains("Window head"), "pdf: excluded trims are left out")
check(!extract(TrimPDF.make(excluded, options: TrimPDFOptions(language: .en, layout: .form))).contains("Window head"), "form: excluded trims are left out")

// Common trims: each one can be built, is valid, doesn't cross itself and fits an order-form box.
let cell = CGSize(width: 160, height: 150), cols = 6
let rowsNeeded = (trimCatalog.count + cols - 1) / cols
let sheet = CGSize(width: cell.width * CGFloat(cols), height: cell.height * CGFloat(rowsNeeded))
var catalogLayouts: [(String, TrimLayout, TrimDrawOptions)] = []
for entry in trimCatalog {
    var it = TrimItem(profile: entry.profile)
    it.material.thickness = 0.024
    it.material.colour = .black
    let issues = TrimValidation.check(it)
    let g = TrimGeometry(it.profile, thickness: 0.024)
    check(TrimValidation.status(issues) != .invalid, "catalog: \(entry.name) is valid")
    if !issues.isEmpty { print("     \(entry.name): " + issues.map { $0.message.replacingOccurrences(of: "{0}", with: $0.argument) }.joined(separator: "; ")) }
    check(!TrimValidation.crossings(g), "catalog: \(entry.name) doesn't cross itself")
    var clean = TrimDrawOptions()
    clean.clean = true
    let box = CGRect(x: 0, y: 0, width: 131, height: 118)
    let layout = TrimLayout.fitted(it, in: box, format: TrimFormat(precision: 16, marks: true, language: .en), language: .en,
                                   fontSize: 6, options: clean)
    check(box.insetBy(dx: -1.5, dy: -1.5).contains(layout.drawnBounds), "catalog: \(entry.name) fits a form box")
    // Measurements and angles don't sit on top of each other.
    let labels = layout.dimensions.map { ($0.text, $0.textRect.insetBy(dx: 0.5, dy: 0.5)) } + layout.angles.map { ($0.text, $0.textRect.insetBy(dx: 0.5, dy: 0.5)) }
    var piled = 0
    for x in labels.indices { for y in labels.indices where y > x && labels[x].1.intersects(labels[y].1) {
        piled += 1
        print("     \(entry.name): \"\(labels[x].0)\" overlaps \"\(labels[y].0)\"")
    } }
    if entry.name.hasPrefix("Phone sample") || entry.name.contains("fins") {
        check(piled == 0, "catalog: \(entry.name) labels don't overlap")
    }
    // On paper: angles other than 90° are shown; 90° bends and fold backs aren't.
    let marked = entry.profile.segments.filter { b in b.bend.map { $0.included > 0.5 && $0.included < 179.5 && abs($0.included - 90) > 0.01 } ?? false }.count
    if entry.profile.showAngles {
        check(layout.angles.filter { $0.bend != nil }.count == marked, "catalog: \(entry.name) shows its \(marked) angle(s) that aren't 90°")
    }
    catalogLayouts.append((entry.name, layout, clean))
}
png("catalog.png", size: sheet) { ctx in
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(origin: .zero, size: sheet))
    for (k, entry) in catalogLayouts.enumerated() {
        let x = CGFloat(k % cols) * cell.width, y = CGFloat(k / cols) * cell.height
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(gray: 0.8, alpha: 1))
        ctx.stroke(CGRect(x: x + 2, y: y + 2, width: cell.width - 4, height: cell.height - 4))
        ctx.translateBy(x: x + 14, y: y + 6)
        TrimRenderer.draw(entry.1, style: .paper(colour: true), options: entry.2, in: ctx)
        ctx.restoreGState()
        _ = TrimText.draw(entry.0, topLeft: CGPoint(x: x + 8, y: y + cell.height - 18), font: TrimText.font(8, bold: true), color: CGColor(gray: 0, alpha: 1), in: ctx)
    }
}

print(failures == 0 ? "All render checks passed." : "\(failures) render check(s) failed.")
exit(failures == 0 ? 0 : 1)
