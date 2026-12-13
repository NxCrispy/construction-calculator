import SwiftUI

// Material order, Roof size: the roof drawn in 3D with its sizes on it. Tap a size to type it, like the other tools.
// Length, width, and either the slope or the height (the other is worked out); one slope all around or one per side.

extension QuickRoof {
    /// The roof from what's typed in Material order.
    static func typed(_ store: CalculatorStore, hip: Bool, perSide: Bool, split: Bool) -> QuickRoof {
        let v = { (k: String) in store.toolValues[k]?.value }
        let w = v("mo.w") ?? 0
        let one: Double = {
            if !perSide, let h = v("mo.h"), let p = QuickRoof.slope(height: h, width: w) { return p }
            return v("mo.p") ?? 0
        }()
        let oh = v("mo.oh") ?? 0
        return QuickRoof(shape: hip ? .hip : .gable, length: v("mo.l") ?? 0, width: w,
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

    private func v(_ k: String) -> Double? { store.toolValues[k]?.value }

    var body: some View {
        // A sample roof to draw until the sizes are in; the labels still show what's typed.
        let real = roof.check == nil
        var r = roof
        if !real {
            r.length = roof.length > 0 ? roof.length : 480
            r.width = roof.width > 0 ? roof.width : 288
            if r.front <= 0 { r.front = 6 }
            if r.back <= 0 { r.back = r.front }
            if r.ends <= 0 { r.ends = r.front }
            if r.check == .flatEnds { r.ends = max(r.ends, r.height * 24 / max(r.length, 1)) }
        }
        let L = r.length, W = r.width, H = r.height, y0 = r.ridgeFromFront, e = r.shape == .hip ? min(r.endRun, L / 2) : 0
        let wallH = min(L, W) * 0.22

        // Seen from the front-right corner, from above, so both slopes and the right end show.
        let d = (x: 1.0, y: -1.0, z: 1.6)
        let right = (x: 1 / 2.0.squareRoot(), y: 1 / 2.0.squareRoot(), z: 0.0)
        let upRaw = (x: -d.y * right.z + d.z * right.y, y: d.z * right.x - d.x * right.z, z: d.x * right.y - d.y * right.x)
        let un = (upRaw.x * upRaw.x + upRaw.y * upRaw.y + upRaw.z * upRaw.z).squareRoot()
        let up = (x: upRaw.x / un, y: upRaw.y / un, z: upRaw.z / un)
        func scr(_ x: Double, _ y: Double, _ z: Double) -> (Double, Double) {
            (x * right.x + y * right.y + z * right.z, -(x * up.x + y * up.y + z * up.z))
        }
        let top = wallH + H
        let corners: [(Double, Double, Double)] = [(0, 0, 0), (L, 0, 0), (L, W, 0), (0, W, 0), (0, 0, top), (L, W, top), (L, 0, top), (0, W, top)]
        let pts = corners.map { scr($0.0, $0.1, $0.2) }
        let minX = pts.map(\.0).min()!, maxX = pts.map(\.0).max()!, minY = pts.map(\.1).min()!, maxY = pts.map(\.1).max()!
        let aspect = 1.5
        let s = min(aspect * 0.72 / (maxX - minX), 0.66 / (maxY - minY))
        let ox = (aspect - (maxX - minX) * s) / 2, oy = 0.53 - (maxY - minY) * s / 2
        func p(_ x: Double, _ y: Double, _ z: Double) -> Sketch.P {
            let q = scr(x, y, z)
            return ((ox + (q.0 - minX) * s) / aspect, oy + (q.1 - minY) * s)
        }
        func depth(_ c: [(Double, Double, Double)]) -> Double {
            let n = Double(c.count)
            return c.reduce(0) { $0 + $1.0 * d.x + $1.1 * d.y + $1.2 * d.z } / n
        }

        // Faces: walls, then the roof planes.
        typealias Face = (pts: [(Double, Double, Double)], color: Color, roof: Bool)
        var faces: [Face] = [
            ([(0, 0, 0), (L, 0, 0), (L, 0, wallH), (0, 0, wallH)], Color.white.opacity(0.05), false),
            ([(L, 0, 0), (L, W, 0), (L, W, wallH), (L, 0, wallH)], Color.white.opacity(0.08), false),
        ]
        let zr = wallH + H
        let brand = Color.brand
        switch r.shape {
        case .gable:
            faces.append(([(0, W, wallH), (L, W, wallH), (L, y0, zr), (0, y0, zr)], Color(red: 0.17, green: 0.22, blue: 0.27), true))
            faces.append(([(L, 0, wallH), (L, W, wallH), (L, y0, zr)], Color.white.opacity(0.08), false))
            faces.append(([(0, 0, wallH), (L, 0, wallH), (L, y0, zr), (0, y0, zr)], brand.opacity(0.28), true))
        case .hip:
            faces.append(([(0, W, wallH), (L, W, wallH), (L - e, y0, zr), (e, y0, zr)], Color(red: 0.17, green: 0.22, blue: 0.27), true))
            faces.append(([(0, 0, wallH), (0, W, wallH), (e, y0, zr)], Color(red: 0.2, green: 0.24, blue: 0.2), true))
            faces.append(([(L, 0, wallH), (L, W, wallH), (L - e, y0, zr)], Color(red: 0.23, green: 0.2, blue: 0.27), true))
            faces.append(([(0, 0, wallH), (L, 0, wallH), (L - e, y0, zr), (e, y0, zr)], brand.opacity(0.28), true))
        }
        faces.sort { depth($0.pts) < depth($1.pts) }

        // Sizes on the drawing.
        var labels: [DiagramLabel] = []
        let lenAt = p(L / 2, -W * 0.16, 0)
        labels.append(store.inputLabel("mo.l", tx("Length"), lenAt.0, lenAt.1))
        let widAt = p(L + L * 0.1, W / 2, 0)
        labels.append(store.inputLabel("mo.w", tx("Width"), widAt.0, widAt.1))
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

        return ToolDiagram(aspect: aspect, labels: labels) { sk in
            for f in faces {
                let poly = f.pts.map { p($0.0, $0.1, $0.2) }
                sk.fill(poly, color: f.color)
                sk.stroke(poly, closed: true, width: f.roof ? 1.8 : 1, color: f.roof ? brand.opacity(real ? 1 : 0.5) : Color.white.opacity(0.35))
            }
            // Length along the front, width along the right end, height at the ridge's end.
            sk.ext(p(0, 0, 0), p(0, -W * 0.18, 0))
            sk.ext(p(L, 0, 0), p(L, -W * 0.18, 0))
            sk.dimension(p(0, -W * 0.14, 0), p(L, -W * 0.14, 0))
            sk.ext(p(L, 0, 0), p(L + L * 0.12, 0, 0))
            sk.ext(p(L, W, 0), p(L + L * 0.12, W, 0))
            sk.dimension(p(L + L * 0.09, 0, 0), p(L + L * 0.09, W, 0))
            sk.ext(p(hx, y0, zr), p(hx + L * 0.1, y0, zr))
            sk.ext(p(L, y0, wallH), p(hx + L * 0.1, y0, wallH))
            sk.dimension(p(hx + L * 0.08, y0, wallH), p(hx + L * 0.08, y0, zr))
        }
    }
}
