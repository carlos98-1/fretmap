// From four clicked points on the neck to "which string, which fret".
import Foundation

public typealias Point = SIMD2<Double>
func length(_ p: Point) -> Double { (p.x * p.x + p.y * p.y).squareRoot() }

/// A perspective map between two flat surfaces.
public struct Homography: Sendable {
    var m: [Double] // 3x3, row by row

    public func apply(_ p: Point) -> Point {
        let w = m[6] * p.x + m[7] * p.y + m[8]
        return Point((m[0] * p.x + m[1] * p.y + m[2]) / w, (m[3] * p.x + m[4] * p.y + m[5]) / w)
    }

    public var inverse: Homography? {
        let a = m
        let c = [a[4] * a[8] - a[5] * a[7], a[2] * a[7] - a[1] * a[8], a[1] * a[5] - a[2] * a[4],
                 a[5] * a[6] - a[3] * a[8], a[0] * a[8] - a[2] * a[6], a[2] * a[3] - a[0] * a[5],
                 a[3] * a[7] - a[4] * a[6], a[1] * a[6] - a[0] * a[7], a[0] * a[4] - a[1] * a[3]]
        let det = a[0] * c[0] + a[1] * c[3] + a[2] * c[6]
        guard abs(det) > 1e-18, det.isFinite else { return nil }
        return Homography(m: c.map { $0 / det })
    }

    static func * (l: Homography, r: Homography) -> Homography {
        var o = [Double](repeating: 0, count: 9)
        for i in 0..<3 { for j in 0..<3 { for k in 0..<3 { o[i * 3 + j] += l.m[i * 3 + k] * r.m[k * 3 + j] } } }
        return Homography(m: o)
    }

    /// Best fit for 4 or more matching points.
    public static func fit(from a: [Point], to b: [Point]) -> Homography? {
        guard a.count == b.count, a.count >= 4 else { return nil }
        // centre and scale both sides first, or the sums lose precision
        func normaliser(_ p: [Point]) -> Homography? {
            let c = p.reduce(Point(0, 0), +) / Double(p.count)
            let d = p.map { length($0 - c) }.reduce(0, +) / Double(p.count)
            guard d > 1e-9 else { return nil }
            let s = 2.0.squareRoot() / d
            return Homography(m: [s, 0, -s * c.x, 0, s, -s * c.y, 0, 0, 1])
        }
        guard let na = normaliser(a), let nb = normaliser(b), let nbInv = nb.inverse else { return nil }
        var M = [[Double]](repeating: .init(repeating: 0, count: 9), count: 8) // normal equations | rhs
        for (p0, q0) in zip(a, b) {
            let p = na.apply(p0), q = nb.apply(q0)
            for (row, r) in [([p.x, p.y, 1, 0, 0, 0, -q.x * p.x, -q.x * p.y], q.x),
                             ([0, 0, 0, p.x, p.y, 1, -q.y * p.x, -q.y * p.y], q.y)] {
                for i in 0..<8 where row[i] != 0 {
                    for j in 0..<8 { M[i][j] += row[i] * row[j] }
                    M[i][8] += row[i] * r
                }
            }
        }
        for i in 0..<8 {
            let piv = (i..<8).max { abs(M[$0][i]) < abs(M[$1][i]) }!
            guard abs(M[piv][i]) > 1e-12 else { return nil }
            M.swapAt(i, piv)
            for r in 0..<8 where r != i {
                let f = M[r][i] / M[i][i]
                if f != 0 { for c in i..<9 { M[r][c] -= f * M[i][c] } }
            }
        }
        return nbInv * Homography(m: (0..<8).map { M[$0][8] / M[$0][$0] } + [1]) * na
    }
}

public struct NeckPosition: Equatable, Sendable {
    /// 0 = low E ... 5 = high E.
    public let string: Int
    /// 0 = behind the nut or right on it.
    public let fret: Int
    /// 1 = in the middle of the string, 0 = halfway to the next.
    public let stringCertainty: Double

    public init(string: Int, fret: Int, stringCertainty: Double) {
        self.string = string; self.fret = fret; self.stringCertainty = stringCertainty
    }
}

/// Places on the neck are (along, across): along 0 = nut, 1 = bridge; across 0 = low E, 1 = high E.
public struct NeckGeometry: Sendable {
    public let toImage: Homography
    private let toNeck: Homography

    // Real sizes in mm. The strings spread towards the body; without this the taper would be
    // mistaken for perspective and the frets would land in the wrong place.
    static let scaleLength = 648.0, nutSpread = 36.0, twelfthSpread = 44.0
    private static func mm(_ along: Double, _ across: Double) -> Point {
        let spread = nutSpread + (twelfthSpread - nutSpread) * along * 2
        return Point(along * scaleLength, (across - 0.5) * spread)
    }

    /// Clicked points: low E and high E at the nut, then low E and high E at `fret`.
    public init?(nutLow: Point, nutHigh: Point, fretLow: Point, fretHigh: Point, fret: Int = 12) {
        let u = Self.along(fret: fret)
        // the four points must go round the neck without crossing over
        let ring = [nutLow, fretLow, fretHigh, nutHigh]
        let bends = (0..<4).map { i -> Double in
            let a = ring[(i + 1) % 4] - ring[i], b = ring[(i + 2) % 4] - ring[(i + 1) % 4]
            return a.x * b.y - a.y * b.x
        }
        guard fret > 0, bends.allSatisfy({ $0 > 1 }) || bends.allSatisfy({ $0 < -1 }),
              let h = Homography.fit(from: [Self.mm(0, 0), Self.mm(0, 1), Self.mm(u, 0), Self.mm(u, 1)],
                                     to: [nutLow, nutHigh, fretLow, fretHigh]) else { return nil }
        self.init(toImage: h)
    }
    init?(toImage h: Homography) {
        guard let inv = h.inverse else { return nil }
        toImage = h; toNeck = inv
    }
    /// The same neck after the picture has moved.
    public func moved(by h: Homography) -> NeckGeometry? { NeckGeometry(toImage: h * toImage) }

    /// Where a fret wire sits, as a fraction of the string length.
    public static func along(fret n: Int) -> Double { 1 - pow(2, -Double(n) / 12) }

    public func image(along: Double, across: Double) -> Point { toImage.apply(Self.mm(along, across)) }
    public func image(string: Int, fret: Int) -> Point {
        let u = fret == 0 ? 0 : (Self.along(fret: fret - 1) + Self.along(fret: fret)) / 2
        return image(along: u, across: Double(string) / 5)
    }
    public func neck(_ p: Point) -> (along: Double, across: Double) {
        let q = toNeck.apply(p), along = q.x / Self.scaleLength
        let spread = Self.nutSpread + (Self.twelfthSpread - Self.nutSpread) * along * 2
        return (along, q.y / spread + 0.5)
    }

    /// The string and fret under a fingertip, or nil when it is off the fingerboard.
    public func position(of p: Point) -> NeckPosition? {
        let (u, v) = neck(p)
        // half a string of slack at the edges, and room up to the 15th fret
        guard u.isFinite, v.isFinite, u > -0.02, u <= Self.along(fret: 15), v > -0.12, v < 1.12 else { return nil }
        let s = max(0, min(5, v * 5)), string = Int(s.rounded())
        let fret = u <= 0.004 ? 0 : (1...15).first { Self.along(fret: $0) >= u } ?? 15
        return NeckPosition(string: string, fret: fret, stringCertainty: 1 - 2 * abs(s - s.rounded()))
    }

    /// The neck slid along by up to 3 frets and across by up to 2 strings, as movements of the picture.
    /// Sliding by one fret is the same as shrinking everything towards the bridge.
    func slides() -> [Homography] {
        var out: [Homography] = []
        for f in -3...3 { for s in -2...2 where f != 0 || s != 0 {
            let r = pow(2, Double(f) / 12), x = Self.scaleLength
            let slide = Homography(m: [r, 0, x - r * x, 0, 1, Double(s) * Self.nutSpread / 5 * 1.1, 0, 0, 1])
            out.append(toImage * slide * toNeck)
        } }
        return out
    }

    /// Corners of the fingerboard up to a fret, for drawing.
    public func outline(toFret n: Int = 12) -> [Point] {
        let u = Self.along(fret: n)
        return [image(along: 0, across: -0.08), image(along: u, across: -0.08), image(along: u, across: 1.08), image(along: 0, across: 1.08)]
    }
}
