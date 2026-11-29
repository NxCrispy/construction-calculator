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
var fascia = item(.fascia, "Fascia", pieces: 5, length: 144)
fascia.quantity = TrimQuantity(method: .linear, linearTotal: 720, wastePercent: 10)
order.items = [base, head, corner, cap, fascia]

func extract(_ data: Data) -> String { PDFDocument(data: data)?.string ?? "" }

let setups: [(String, TrimPDFOptions)] = [
    ("order-en-letter.pdf", TrimPDFOptions(paper: .letter, landscape: false, language: .en)),
    ("order-fr-letter.pdf", TrimPDFOptions(paper: .letter, landscape: false, language: .fr)),
    ("order-en-a4-landscape-colour.pdf", TrimPDFOptions(paper: .a4, landscape: true, language: .en, colour: true)),
    ("order-fr-legal.pdf", TrimPDFOptions(paper: .legal, landscape: false, language: .fr)),
    ("order-en-metric.pdf", TrimPDFOptions(paper: .letter, language: .en, metric: true)),
]
for (name, options) in setups {
    let data = TrimPDF.make(order, options: options)
    try? data.write(to: outDir.appendingPathComponent(name))
    let doc = PDFDocument(data: data)
    check((doc?.pageCount ?? 0) >= 1, "pdf: \(name) has pages (\(doc?.pageCount ?? 0))")
    let size = doc?.page(at: 0)?.bounds(for: .mediaBox).size ?? .zero
    check(abs(size.width - options.pageSize.width) < 1 && abs(size.height - options.pageSize.height) < 1, "pdf: \(name) page size")
}
let en = extract(TrimPDF.make(order, options: TrimPDFOptions(language: .en)))
let fr = extract(TrimPDF.make(order, options: TrimPDFOptions(language: .fr)))
for needle in ["TRIM ORDER", "A-1024", "Trim #1", "Base flashing", "12 pcs × 10'", "120 lin. ft", "BLACK", "Outside dimensions",
               "Installed coverage", "118' 2\"", "North wall", "Charcoal", "QC-8832", "Drip kick", "Schematic drawing"] {
    check(en.contains(needle), "pdf en: contains \(needle)")
}
for needle in ["COMMANDE DE MOULURES", "Moulure #1", "12 morceaux de 10 pi", "120 pi lin.", "NOIR", "BLANC", "Épaisseur",
               "0,032 po", "Chantier", "Dessin schématique", "Larmier"] {
    check(fr.contains(needle), "pdf fr: contains \(needle)")
}
// Dimensions printed match the stored geometry.
let fmt = TrimPDFOptions(language: .en).format
for seg in base.profile.segments {
    check(en.contains(fmt.short(seg.length)), "pdf: base flashing dimension \(fmt.short(seg.length)) printed")
}
var excluded = order
excluded.items[1].includeInExport = false
check(!extract(TrimPDF.make(excluded, options: TrimPDFOptions(language: .en))).contains("Window head"), "pdf: excluded trims are left out")

print(failures == 0 ? "All render checks passed." : "\(failures) render check(s) failed.")
exit(failures == 0 ? 0 : 1)
