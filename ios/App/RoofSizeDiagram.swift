import SwiftUI

// Material order, Roof size: the roof drawn in 3D with its sizes on it. Tap a size to type it, like the other tools.
// Length, width, and either the slope or the height (the other is worked out); one slope all around or one per side.

extension QuickRoof {
    /// The roof from what's typed in Material order.
    static func typed(_ store: CalculatorStore, hip: Bool, perSide: Bool, split: Bool) -> QuickRoof {
        let v = { (k: String) in store.toolValues[k]?.value }
        let w = v("mo.w") ?? 0
        let one: Double = {
            if !perSide, let h = v("mo.h"), let p = QuickRoof.slope(height: h, width: hip ? min(w, v("mo.l") ?? w) : w) { return p }
            return v("mo.p") ?? 0
        }()
        let oh = v("mo.oh") ?? 0
        // A hip's ridge runs along the longer side, whichever box got the bigger number.
        let l0 = v("mo.l") ?? 0
        if hip, w > l0, l0 > 0 {
            var r = QuickRoof(shape: .hip, length: w, width: l0, front: one, back: perSide ? (v("mo.p2") ?? one) : one,
                              ends: perSide ? (v("mo.pe") ?? one) : one,
                              eave: split ? (v("mo.eave") ?? 0) : oh, gableOverhang: split ? (v("mo.gable") ?? 0) : oh)
            r.swapped = true
            return r
        }
        return QuickRoof(shape: hip ? .hip : .gable, length: l0, width: w,
                         front: one, back: perSide ? (v("mo.p2") ?? one) : one, ends: perSide ? (v("mo.pe") ?? one) : one,
                         eave: split ? (v("mo.eave") ?? 0) : oh, gableOverhang: split ? (v("mo.gable") ?? 0) : oh)
    }

    /// The same roof for the 3D model and the plywood layout, when the model can draw it.
    var modelInputs: RoofInputs? {
        guard check == nil else { return nil }
        var i = RoofInputs()
        i.length = length; i.width = width; i.pitch = front
        i.eave1 = eave; i.eave2 = eave; i.gable1 = gableOverhang; i.gable2 = gableOverhang
        switch shape {
        case .gable:
            i.template = abs(front - back) < 1e-9 ? .gable : .asymGable
            i.pitch2 = back
        case .hip:
            guard abs(front - back) < 1e-9 else { return nil }
            i.template = .hip
            i.pitch2 = abs(ends - front) < 1e-9 ? nil : ends
        }
        return i
    }
}

struct RoofSizeDiagram: View {
    @Environment(CalculatorStore.self) private var store
    let roof: QuickRoof
    let perSide: Bool
    /// The main roof and wings as parts, and what shows of each plane (empty until the sizes work).
    var parts: [RoofPartSpec] = []
    var faces: [RoofCompositeFace] = []

    private func v(_ k: String) -> Double? { store.toolValues[k]?.value }

    var body: some View {
        // A sample roof to draw until the sizes are in; the labels still show what's typed.
        let real = roof.check == nil && !faces.isEmpty
        var r = roof
        if roof.check != nil {
            r.length = roof.length > 0 ? roof.length : 480
            r.width = roof.width > 0 ? roof.width : 288
            if r.front <= 0 { r.front = 6 }
            if r.back <= 0 { r.back = r.front }
            if r.ends <= 0 { r.ends = r.front }
            if r.check == .flatEnds { r.ends = max(r.ends, r.height * 24 / max(r.length, 1)) }
        }
        let shownParts = real ? parts : r.parts([])
        let shownFaces = real ? faces : RoofComposite.faces(shownParts)
        let L = r.length, W = r.width, H = r.height, y0 = r.ridgeFromFront, e = r.shape == .hip ? min(r.endRun, L / 2) : 0
        let wallH = min(L, W) * 0.22

        // Seen from the front-right corner, from above, so both slopes and the right end show.
        let d = (x: 1.0, y: -1.0, z: 1.6)
        let right = (x: 1 / 2.0.squareRoot(), y: 1 / 2.0.squareRoot(), z: 0.0)
        let upRaw = (x: d.y * right.z - d.z * right.y, y: d.z * right.x - d.x * right.z, z: d.x * right.y - d.y * right.x)
        let un = (upRaw.x * upRaw.x + upRaw.y * upRaw.y + upRaw.z * upRaw.z).squareRoot()
        let up = (x: upRaw.x / un, y: upRaw.y / un, z: upRaw.z / un)
        func scr(_ x: Double, _ y: Double, _ z: Double) -> (Double, Double) {
            (x * right.x + y * right.y + z * right.z, -(x * up.x + y * up.y + z * up.z))
        }

        // Faces: walls (the main box and what each wing sticks out), gable ends, then the roof planes.
        typealias Face = (pts: [(Double, Double, Double)], color: Color, roof: Bool)
        var faces3: [Face] = []
        let wallColor = Color.white.opacity(0.06)
        func box(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
            faces3.append(([(x0, y0, 0), (x1, y0, 0), (x1, y0, wallH), (x0, y0, wallH)], wallColor, false))
            faces3.append(([(x1, y0, 0), (x1, y1, 0), (x1, y1, wallH), (x1, y0, wallH)], wallColor, false))
            faces3.append(([(x0, y1, 0), (x1, y1, 0), (x1, y1, wallH), (x0, y1, wallH)], wallColor, false))
            faces3.append(([(x0, y0, 0), (x0, y1, 0), (x0, y1, wallH), (x0, y0, wallH)], wallColor, false))
        }
        box(0, 0, L, W)
        for (n, p) in shownParts.enumerated() where n > 0 {
            // Only the part past the main walls.
            let x0 = p.x0 < 0 ? p.x0 : (p.x1 > L ? L : p.x0), x1 = p.x1 > L ? p.x1 : (p.x0 < 0 ? 0 : p.x1)
            let y0 = p.y0 < 0 ? p.y0 : (p.y1 > W ? W : p.y0), y1 = p.y1 > W ? p.y1 : (p.y0 < 0 ? 0 : p.y1)
            box(x0, y0, x1, y1)
            // A gable at the wing's outer end.
            let gEnd = Color.white.opacity(0.1)
            if p.y0 < 0, p.slopes[0] == nil, let s = p.slopes[2] {
                let h = (p.x1 - p.x0) / 2 * s / 12
                faces3.append(([(p.x0, p.y0, wallH), (p.x1, p.y0, wallH), ((p.x0 + p.x1) / 2, p.y0, wallH + h)], gEnd, false))
            }
            if p.y1 > W, p.slopes[1] == nil, let s = p.slopes[2] {
                let h = (p.x1 - p.x0) / 2 * s / 12
                faces3.append(([(p.x0, p.y1, wallH), (p.x1, p.y1, wallH), ((p.x0 + p.x1) / 2, p.y1, wallH + h)], gEnd, false))
            }
            if p.x0 < 0, p.slopes[2] == nil, let s = p.slopes[0] {
                let h = (p.y1 - p.y0) / 2 * s / 12
                faces3.append(([(p.x0, p.y0, wallH), (p.x0, p.y1, wallH), (p.x0, (p.y0 + p.y1) / 2, wallH + h)], gEnd, false))
            }
            if p.x1 > L, p.slopes[3] == nil, let s = p.slopes[0] {
                let h = (p.y1 - p.y0) / 2 * s / 12
                faces3.append(([(p.x1, p.y0, wallH), (p.x1, p.y1, wallH), (p.x1, (p.y0 + p.y1) / 2, wallH + h)], gEnd, false))
            }
        }
        if r.shape == .gable {
            faces3.append(([(0, 0, wallH), (0, W, wallH), (0, y0, wallH + H)], Color.white.opacity(0.1), false))
            faces3.append(([(L, 0, wallH), (L, W, wallH), (L, y0, wallH + H)], Color.white.opacity(0.1), false))
        }
        let shades: [Color] = [Color.brand.opacity(0.28), Color(red: 0.17, green: 0.22, blue: 0.27),
                               Color(red: 0.2, green: 0.24, blue: 0.2), Color(red: 0.23, green: 0.2, blue: 0.27)]
        for f in shownFaces {
            faces3.append((f.polygon.map { ($0.x, $0.y, f.z($0) + wallH) }, shades[f.side], true))
        }

        let allPts = faces3.flatMap { $0.pts }.map { scr($0.0, $0.1, $0.2) }
        let minX = allPts.map(\.0).min() ?? 0, maxX = allPts.map(\.0).max() ?? 1
        let minY = allPts.map(\.1).min() ?? 0, maxY = allPts.map(\.1).max() ?? 1
        let aspect = 1.5
        let s = min(aspect * 0.72 / max(maxX - minX, 1), 0.66 / max(maxY - minY, 1))
        let ox = (aspect - (maxX - minX) * s) / 2, oy = 0.53 - (maxY - minY) * s / 2
        func p(_ x: Double, _ y: Double, _ z: Double) -> Sketch.P {
            let q = scr(x, y, z)
            return ((ox + (q.0 - minX) * s) / aspect, oy + (q.1 - minY) * s)
        }
        func depth(_ c: [(Double, Double, Double)]) -> Double {
            let n = Double(max(c.count, 1))
            return c.reduce(0) { $0 + $1.0 * d.x + $1.1 * d.y + $1.2 * d.z } / n
        }
        faces3.sort { depth($0.pts) < depth($1.pts) }
        let zr = wallH + H
        let brand = Color.brand

        // Sizes on the drawing.
        var labels: [DiagramLabel] = []
        let minYW = shownParts.map(\.y0).min() ?? 0
        let lenAt = p(L / 2, minYW - W * 0.16, 0)
        labels.append(store.inputLabel(roof.swapped ? "mo.w" : "mo.l", roof.swapped ? tx("Width") : tx("Length"), lenAt.0, lenAt.1))
        let maxXW = shownParts.map(\.x1).max() ?? L
        let widAt = p(maxXW + L * 0.1, W / 2, 0)
        labels.append(store.inputLabel(roof.swapped ? "mo.l" : "mo.w", roof.swapped ? tx("Length") : tx("Width"), widAt.0, widAt.1))
        let frontAt = p(L * 0.42, y0 * 0.45, wallH + H * 0.45)
        let backAt = p(L * 0.5, (W + y0) / 2 + (W - y0) * 0.1, wallH + H * 0.5)
        let hText = { (key: String) in store.toolValues[key].map { store.number($0.value) + "/12" } }
        if perSide {
            labels.append(DiagramLabel(id: "mo.p", title: tx("Front"), point: CGPoint(x: frontAt.0, y: frontAt.1), role: .input,
                                       value: hText("mo.p"), editKey: "mo.p", kind: .number))
            labels.append(DiagramLabel(id: "mo.p2", title: tx("Back"), point: CGPoint(x: backAt.0, y: backAt.1), role: .input,
                                       value: hText("mo.p2") ?? hText("mo.p").map { tx("Same") + " · " + $0 }, editKey: "mo.p2", kind: .number))
            if r.shape == .hip {
                let endAt = p(L - e * 0.35, W * 0.55, wallH + H * 0.3)
                labels.append(DiagramLabel(id: "mo.pe", title: tx("Ends"), point: CGPoint(x: endAt.0, y: endAt.1), role: .input,
                                           value: hText("mo.pe") ?? hText("mo.p").map { tx("Same") + " · " + $0 }, editKey: "mo.pe", kind: .number))
            }
        } else if v("mo.h") != nil {
            // Height typed: the slope is worked out (tap it to type a slope instead).
            labels.append(store.resultLabel("slope", tx("Slope"), frontAt.0, frontAt.1, real ? store.number(roof.front) + "/12" : nil,
                                            editKey: "mo.p", prefill: real ? Quantity(value: roof.front, dimension: 0) : nil))
        } else {
            labels.append(DiagramLabel(id: "mo.p", title: tx("Slope"), point: CGPoint(x: frontAt.0, y: frontAt.1), role: .input,
                                       value: hText("mo.p"), editKey: "mo.p", kind: .number))
        }
        let hx = r.shape == .gable ? L : L - e
        let hAt = p(hx + L * 0.12, y0, wallH + H * 0.5)
        if !perSide, v("mo.h") != nil {
            labels.append(store.inputLabel("mo.h", tx("Height"), hAt.0, hAt.1))
        } else {
            labels.append(store.resultLabel("height", tx("Height"), hAt.0, hAt.1, real ? store.length(roof.height) : nil,
                                            editKey: perSide ? nil : "mo.h", prefill: real ? Quantity(value: roof.height, dimension: 1) : nil))
        }
        // Each wing named at its outer end, so its rows below are easy to match.
        for (n, part) in shownParts.enumerated() where n > 0 && real {
            let c: Sketch.P = part.y0 < 0 ? p((part.x0 + part.x1) / 2, part.y0 - W * 0.06, 0)
                : part.y1 > W ? p((part.x0 + part.x1) / 2, part.y1 + W * 0.06, wallH)
                : part.x0 < 0 ? p(part.x0 - L * 0.04, (part.y0 + part.y1) / 2, 0) : p(part.x1 + L * 0.04, (part.y0 + part.y1) / 2, 0)
            labels.append(store.resultLabel("wing\(n)", "", c.0, c.1, tx("Wing {0}", "\(n)"), bare: true))
        }

        return ToolDiagram(aspect: aspect, labels: labels) { sk in
            for f in faces3 {
                let poly = f.pts.map { p($0.0, $0.1, $0.2) }
                sk.fill(poly, color: f.color)
                sk.stroke(poly, closed: true, width: f.roof ? 1.8 : 1, color: f.roof ? brand.opacity(real ? 1 : 0.5) : Color.white.opacity(0.3))
            }
            // Length along the front, width along the right end, height at the ridge's end.
            sk.ext(p(0, 0, 0), p(0, minYW - W * 0.18, 0))
            sk.ext(p(L, 0, 0), p(L, minYW - W * 0.18, 0))
            sk.dimension(p(0, minYW - W * 0.14, 0), p(L, minYW - W * 0.14, 0))
            sk.ext(p(L, 0, 0), p(maxXW + L * 0.12, 0, 0))
            sk.ext(p(L, W, 0), p(maxXW + L * 0.12, W, 0))
            sk.dimension(p(maxXW + L * 0.09, 0, 0), p(maxXW + L * 0.09, W, 0))
            sk.ext(p(hx, y0, zr), p(hx + L * 0.1, y0, zr))
            sk.ext(p(L, y0, wallH), p(hx + L * 0.1, y0, wallH))
            sk.dimension(p(hx + L * 0.08, y0, wallH), p(hx + L * 0.08, y0, zr))
        }
    }
}
