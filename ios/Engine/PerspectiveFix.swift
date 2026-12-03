import Foundation

// Straightening a photo of a drawing taken at an angle: four taps on the corners of something rectangular, mapped
// to a true rectangle by a projective transform. Pixel coordinates, y down. If its real size is given, the
// rectangle gets the right proportions and the drawing's scale comes with it.

struct Homography: Equatable {
    /// Row-major 3×3, last entry 1.
    let m: [Double]

    func apply(_ p: (Double, Double)) -> (Double, Double)? {
        let w = m[6] * p.0 + m[7] * p.1 + m[8]
        guard w > 1e-12 else { return nil }
        return ((m[0] * p.0 + m[1] * p.1 + m[2]) / w, (m[3] * p.0 + m[4] * p.1 + m[5]) / w)
    }

    /// The transform taking each `from` point to the matching `to` point (four of each, no three in a line).
    static func mapping(_ from: [(Double, Double)], to: [(Double, Double)]) -> Homography? {
        guard from.count == 4, to.count == 4 else { return nil }
        var a = [[Double]](repeating: [Double](repeating: 0, count: 9), count: 8)
        for i in 0..<4 {
            let (x, y) = from[i], (u, v) = to[i]
            a[2 * i] = [x, y, 1, 0, 0, 0, -u * x, -u * y, u]
            a[2 * i + 1] = [0, 0, 0, x, y, 1, -v * x, -v * y, v]
        }
        // Gaussian elimination with partial pivoting.
        for c in 0..<8 {
            guard let p = (c..<8).max(by: { abs(a[$0][c]) < abs(a[$1][c]) }), abs(a[p][c]) > 1e-12 else { return nil }
            a.swapAt(c, p)
            for r in 0..<8 where r != c {
                let f = a[r][c] / a[c][c]
                if f != 0 { for k in c..<9 { a[r][k] -= f * a[c][k] } }
            }
        }
        var h = (0..<8).map { a[$0][8] / a[$0][$0] }
        h.append(1)
        return Homography(m: h)
    }
}

enum PerspectiveFix {
    typealias Pt = (Double, Double)

    /// Four taps put in order: top left, top right, bottom right, bottom left.
    static func order(_ p: [Pt]) -> [Pt]? {
        guard p.count == 4 else { return nil }
        let tl = p.min { $0.0 + $0.1 < $1.0 + $1.1 }!, br = p.max { $0.0 + $0.1 < $1.0 + $1.1 }!
        let tr = p.max { $0.0 - $0.1 < $1.0 - $1.1 }!, bl = p.min { $0.0 - $0.1 < $1.0 - $1.1 }!
        let out = [tl, tr, br, bl]
        for i in 0..<4 { for j in (i + 1)..<4 where abs(out[i].0 - out[j].0) < 1e-6 && abs(out[i].1 - out[j].1) < 1e-6 { return nil } }
        // Convex, all turning the same way.
        var sign = 0.0
        for i in 0..<4 {
            let a = out[i], b = out[(i + 1) % 4], c = out[(i + 2) % 4]
            let cross = (b.0 - a.0) * (c.1 - b.1) - (b.1 - a.1) * (c.0 - b.0)
            guard abs(cross) > 1e-9 else { return nil }
            if sign == 0 { sign = cross } else if (cross > 0) != (sign > 0) { return nil }
        }
        return out
    }

    struct Result {
        let transform: Homography
        /// Where the tapped rectangle lands.
        let rect: (w: Double, h: Double)
        /// Inches per pixel, when the real width was given.
        let scale: Double?
    }

    /// The straightening for four ordered corners. Size: the average of opposite sides, or the real proportions.
    static func make(_ corners: [Pt], realWidth: Double? = nil, realHeight: Double? = nil) -> Result? {
        guard let q = order(corners) else { return nil }
        func d(_ a: Pt, _ b: Pt) -> Double { hypot(b.0 - a.0, b.1 - a.1) }
        var w = (d(q[0], q[1]) + d(q[3], q[2])) / 2
        var h = (d(q[0], q[3]) + d(q[1], q[2])) / 2
        if let rw = realWidth, let rh = realHeight, rw > 0, rh > 0 {
            // Keep about the same number of pixels, with the real proportions.
            let area = w * h
            w = (area * rw / rh).squareRoot()
            h = w * rh / rw
        }
        guard w > 1, h > 1, let t = Homography.mapping(q, to: [(0, 0), (w, 0), (w, h), (0, h)]) else { return nil }
        return Result(transform: t, rect: (w, h), scale: realWidth.flatMap { $0 > 0 ? $0 / w : nil })
    }
}
