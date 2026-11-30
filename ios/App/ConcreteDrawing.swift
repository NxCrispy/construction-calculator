import SwiftUI

// Concrete drawings: solids in real units (inches), projected isometrically and drawn with the tool Sketch.
// The solids are built from the same measurements the volumes use, so the picture shows what's counted.

typealias V3 = SIMD3<Double>

private func cross(_ a: V3, _ b: V3) -> V3 {
    V3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}
private func dot(_ a: V3, _ b: V3) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }

/// A solid between two outlines with the same number of corners (a prism when the top is the bottom moved up).
struct Solid {
    enum Style { case concrete, opening, fill, post, hidden }
    var bottom: [V3]
    var top: [V3]
    var style: Style = .concrete
    /// Round things: no lines between the little side faces, only the outline.
    var smooth = false
    /// Its top is under other concrete (thickened footing under a slab): not drawn.
    var hideTop = false
    /// Draw the edges you can't see as dashed lines.
    var showHidden = false
    /// Drawn after lower layers whatever their depth (a slab over its footings).
    var layer = 0

    static func prism(_ base: [V3], _ up: V3, _ style: Style = .concrete, smooth: Bool = false) -> Solid {
        Solid(bottom: base, top: base.map { $0 + up }, style: style, smooth: smooth)
    }

    static func box(_ x0: Double, _ y0: Double, _ z0: Double, _ x1: Double, _ y1: Double, _ z1: Double,
                    _ style: Style = .concrete) -> Solid {
        prism([V3(x0, y0, z0), V3(x1, y0, z0), V3(x1, y1, z0), V3(x0, y1, z0)], V3(0, 0, z1 - z0), style)
    }

    static func circle(_ cx: Double, _ cy: Double, _ r: Double, z: Double, sides: Int = 40) -> [V3] {
        (0..<sides).map { i in
            let a = Double(i) / Double(sides) * 2 * .pi
            return V3(cx + r * cos(a), cy + r * sin(a), z)
        }
    }

    static func cylinder(_ cx: Double, _ cy: Double, _ d: Double, z0: Double, z1: Double, _ style: Style = .concrete) -> Solid {
        prism(circle(cx, cy, d / 2, z: z0), V3(0, 0, z1 - z0), style, smooth: true)
    }

    static func frustum(_ cx: Double, _ cy: Double, bottom d0: Double, top d1: Double, z0: Double, z1: Double) -> Solid {
        Solid(bottom: circle(cx, cy, d0 / 2, z: z0), top: circle(cx, cy, d1 / 2, z: z1), smooth: true)
    }

    /// An outline in the side view (x along, z up), pushed back `width` along y.
    static func profile(_ points: [(Double, Double)], width: Double, _ style: Style = .concrete) -> Solid {
        prism(points.map { V3($0.0, 0, $0.1) }, V3(0, width, 0), style)
    }

    /// An outline in the end view (y across, z up), pushed along x.
    static func endProfile(_ points: [(Double, Double)], length: Double) -> Solid {
        prism(points.map { V3(0, $0.0, $0.1) }, V3(length, 0, 0))
    }
}

/// A measurement on the drawing: a dimension line along a..b, pushed out by `offset`, with a tappable value.
struct SolidDim {
    var a: V3
    var b: V3
    var offset: V3
    var key: String
    var title: String
    var kind: ValueInput.Kind = .length
}

struct ConcreteScene {
    var solids: [Solid] = []
    var dims: [SolidDim] = []
    /// Where the answer tag goes.
    var resultAt: V3?

    /// Up is stretched when the concrete is very thin next to its length, so its thickness can be seen.
    var zScale: Double {
        let pts = solids.flatMap { $0.bottom + $0.top }
        guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(), let minY = pts.map(\.y).min(),
              let maxY = pts.map(\.y).max(), let minZ = pts.map(\.z).min(), let maxZ = pts.map(\.z).max() else { return 1 }
        let plan = max(maxX - minX, maxY - minY), tall = maxZ - minZ
        guard tall > 0, plan > 0 else { return 1 }
        return min(4, max(1, 0.14 * plan / tall))
    }
    var exaggerated: Bool { zScale > 1.05 }

    /// Fits the drawing into the box (fractions of its width and height).
    struct Projector {
        let zs: Double
        let scale: Double
        let ox: Double, oy: Double
        let aspect: Double
        func raw(_ v: V3, zs: Double) -> (Double, Double) {
            ((v.x - v.y) * 0.8660254, (v.x + v.y) * 0.5 - v.z * zs)
        }
        func p(_ v: V3) -> Sketch.P {
            let r = raw(v, zs: zs)
            return ((r.0 * scale + ox) / aspect, r.1 * scale + oy)
        }
    }

    func projector(aspect: Double) -> Projector {
        let zs = zScale
        let probe = Projector(zs: zs, scale: 1, ox: 0, oy: 0, aspect: 1)
        var pts = solids.flatMap { $0.bottom + $0.top }
        for d in dims { pts += [d.a + d.offset * 1.6, d.b + d.offset * 1.6] }
        let raws = pts.map { probe.raw($0, zs: zs) }
        guard let x0 = raws.map(\.0).min(), let x1 = raws.map(\.0).max(), let y0 = raws.map(\.1).min(),
              let y1 = raws.map(\.1).max() else { return Projector(zs: zs, scale: 1, ox: 0, oy: 0, aspect: aspect) }
        let mx = 0.07 * aspect, my = 0.09
        let s = min((aspect - 2 * mx) / max(x1 - x0, 1e-9), (1 - 2 * my) / max(y1 - y0, 1e-9))
        let ox = (aspect - (x1 - x0) * s) / 2 - x0 * s
        let oy = (1 - (y1 - y0) * s) / 2 - y0 * s
        return Projector(zs: zs, scale: s, ox: ox, oy: oy, aspect: aspect)
    }

    // MARK: Drawing

    private struct Face {
        var points: [V3]
        var depth: Double
        var solid: Int
        var tint: Double
        var edges: [(V3, V3)]
    }

    func draw(_ s: Sketch, aspect: Double, showDims: Bool = true, lineWidth: CGFloat = 1.4) {
        let pr = projector(aspect: aspect)
        let view = V3(1, 1, 1 / pr.zs)
        var faces: [Face] = []
        var hidden: [(V3, V3)] = []

        for (si, solid) in solids.enumerated() where solid.style != .hidden {
            let n = solid.bottom.count
            guard n >= 3, solid.top.count == n else { continue }
            // Which way the outline turns, so side faces point outwards.
            var normal = V3(0, 0, 0)
            for i in 0..<n {
                let a = solid.bottom[i], b = solid.bottom[(i + 1) % n]
                normal += V3((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y))
            }
            let axis = solid.top[0] - solid.bottom[0]
            let ccw = dot(normal, axis) > 0
            var vis = [Bool](repeating: false, count: n)
            var sides: [Face] = []
            for i in 0..<n {
                let j = (i + 1) % n
                let b0 = solid.bottom[i], b1 = solid.bottom[j], t0 = solid.top[i], t1 = solid.top[j]
                var nrm = cross(b1 - b0, t0 - b0)
                if !ccw { nrm = -nrm }
                vis[i] = dot(nrm, view) > 1e-9
                let c = (b0 + b1 + t0 + t1) / 4
                let shade = abs(nrm.x) > abs(nrm.y) ? 0.11 : 0.07
                sides.append(Face(points: [b0, b1, t1, t0], depth: dot(c, view), solid: si, tint: shade,
                                  edges: [(b0, b1), (t0, t1)]))
            }
            for i in 0..<n where vis[i] {
                var f = sides[i]
                let prev = (i + n - 1) % n, next = (i + 1) % n
                if !solid.smooth || vis[prev] != vis[i] { f.edges.append((solid.bottom[i], solid.top[i])) }
                if !solid.smooth || vis[next] != vis[i] { f.edges.append((solid.bottom[next], solid.top[next])) }
                faces.append(f)
            }
            // Caps
            let topUp = dot(axis, view) > 0
            let capTop = Face(points: solid.top, depth: dot(solid.top.reduce(V3(0, 0, 0), +) / Double(n), view), solid: si,
                              tint: 0.16, edges: (0..<n).map { (solid.top[$0], solid.top[($0 + 1) % n]) })
            let capBottom = Face(points: solid.bottom, depth: dot(solid.bottom.reduce(V3(0, 0, 0), +) / Double(n), view),
                                 solid: si, tint: 0.16, edges: (0..<n).map { (solid.bottom[$0], solid.bottom[($0 + 1) % n]) })
            if topUp { if !solid.hideTop { faces.append(capTop) } } else { faces.append(capBottom) }
            if solid.showHidden {
                let back = topUp ? solid.bottom : solid.top
                for i in 0..<n where !vis[i] { hidden.append((back[i], back[(i + 1) % n])) }
                for i in 0..<n where !vis[i] && !vis[(i + n - 1) % n] && !solid.smooth { hidden.append((solid.bottom[i], solid.top[i])) }
                if solid.hideTop { hidden += capTop.edges }
            }
        }
        for solid in solids where solid.style == .hidden {
            let n = solid.bottom.count
            for i in 0..<n {
                hidden.append((solid.bottom[i], solid.bottom[(i + 1) % n]))
                hidden.append((solid.top[i], solid.top[(i + 1) % n]))
                if !solid.smooth { hidden.append((solid.bottom[i], solid.top[i])) }
            }
            if solid.smooth, n > 0 {
                hidden.append((solid.bottom[n / 8], solid.top[n / 8]))
                hidden.append((solid.bottom[5 * n / 8], solid.top[5 * n / 8]))
            }
        }

        // Ground and fill first, then concrete from back to front, then holes and posts on top.
        let order: [Solid.Style] = [.fill, .concrete, .opening, .post]
        for style in order {
            for f in faces.filter({ solids[$0.solid].style == style })
                .sorted(by: { (solids[$0.solid].layer, $0.depth) < (solids[$1.solid].layer, $1.depth) }) {
                let pts = f.points.map(pr.p)
                switch style {
                case .concrete:
                    s.fill(pts, color: Color.drawing)
                    s.fill(pts, color: Color.brand.opacity(f.tint))
                    for e in f.edges { s.stroke([pr.p(e.0), pr.p(e.1)], width: lineWidth) }
                case .fill:
                    s.fill(pts, color: Color.drawing)
                    s.fill(pts, color: Color.gray.opacity(0.22))
                    for e in f.edges { s.stroke([pr.p(e.0), pr.p(e.1)], width: 1, color: Color.gray.opacity(0.8)) }
                case .opening:
                    s.fill(pts, color: Color.drawing)
                    s.fill(pts, color: Color.black.opacity(0.35))
                    for e in f.edges { s.stroke([pr.p(e.0), pr.p(e.1)], width: 1.2, color: Color.brand.opacity(0.85)) }
                case .post:
                    s.fill(pts, color: Color.drawing)
                    s.fill(pts, color: Color.white.opacity(f.tint + 0.06))
                    for e in f.edges { s.stroke([pr.p(e.0), pr.p(e.1)], width: 1, color: Color.white.opacity(0.75)) }
                case .hidden: break
                }
            }
        }
        for e in hidden {
            s.stroke([pr.p(e.0), pr.p(e.1)], width: 0.8, color: Color.brand.opacity(0.45), dashed: true, record: false)
        }
        guard showDims else { return }
        for d in dims {
            let a = d.a + d.offset, b = d.b + d.offset
            s.ext(pr.p(d.a + d.offset * 0.15), pr.p(d.a + d.offset * 1.15))
            s.ext(pr.p(d.b + d.offset * 0.15), pr.p(d.b + d.offset * 1.15))
            s.dimension(pr.p(a), pr.p(b))
        }
    }

    func labels(_ store: CalculatorStore, aspect: Double, result: (String, String?)?) -> [DiagramLabel] {
        let pr = projector(aspect: aspect)
        var out: [DiagramLabel] = dims.map { d in
            let m = pr.p((d.a + d.b) / 2 + d.offset)
            return store.inputLabel(d.key, d.title, m.0, m.1, kind: d.kind)
        }
        if let result, let at = resultAt {
            let m = pr.p(at)
            out.append(store.resultLabel("volume", result.0, m.0, m.1, result.1))
        }
        return out
    }
}

/// The drawing on screen: the solids with their measurements, tap a measurement to type it.
struct ConcreteDiagram: View {
    @Environment(CalculatorStore.self) private var store
    let scene: ConcreteScene
    var result: (String, String?)?
    var aspect: Double = 1.45

    var body: some View {
        ToolDiagram(aspect: aspect, labels: scene.labels(store, aspect: aspect, result: result)) { s in
            scene.draw(s, aspect: aspect)
        }
        .overlay(alignment: .bottomLeading) {
            if scene.exaggerated {
                Text(tx("Thickness drawn larger to be seen"))
                    .font(.caption2).foregroundStyle(.secondary)
                    .padding(8)
            }
        }
    }
}

/// A small picture of a concrete type for the type buttons (same drawing, no measurements).
struct ConcreteThumb: View {
    let scene: ConcreteScene
    var body: some View {
        Canvas { context, size in
            scene.draw(Sketch(context: context, size: size), aspect: size.width / max(size.height, 1), showDims: false, lineWidth: 1)
        }
    }
}
