// Follows the marked neck as the guitar moves: small textured spots are tracked from picture to
// picture (Lucas-Kanade), and always compared with how they looked when the neck was marked, so
// small errors don't add up.
import Foundation

public struct GrayImage: Sendable {
    public let width: Int, height: Int
    public var pixels: [Float] // 0...255

    public init(width: Int, height: Int, pixels: [Float]) {
        precondition(pixels.count == width * height)
        self.width = width; self.height = height; self.pixels = pixels
    }
    var half: GrayImage {
        let w = width / 2, h = height / 2
        var o = [Float](repeating: 0, count: w * h)
        pixels.withUnsafeBufferPointer { p in
            for y in 0..<h { for x in 0..<w {
                let i = y * 2 * width + x * 2
                o[y * w + x] = (p[i] + p[i + 1] + p[i + width] + p[i + width + 1]) / 4
            } }
        }
        return GrayImage(width: w, height: h, pixels: o)
    }
    var pyramid: [GrayImage] { let b = half, c = b.half; return [self, b, c] }

    /// Smoothly interpolated square patch, or nil when it leaves the picture.
    func patch(_ c: Point, radius r: Int, step: (Point) -> Point = { $0 }) -> [Float]? {
        var out = [Float](); out.reserveCapacity((2 * r + 1) * (2 * r + 1))
        for dy in -r...r { for dx in -r...r {
            let q = c + step(Point(Double(dx), Double(dy)))
            guard q.x >= 0, q.y >= 0, q.x < Double(width - 1), q.y < Double(height - 1) else { return nil }
            let x = Int(q.x), y = Int(q.y), fx = Float(q.x - Double(x)), fy = Float(q.y - Double(y)), i = y * width + x
            let a = pixels[i] + (pixels[i + 1] - pixels[i]) * fx
            let b = pixels[i + width] + (pixels[i + width + 1] - pixels[i + width]) * fx
            out.append(a + (b - a) * fy)
        } }
        return out
    }
}

public final class NeckTracker {
    /// Something covering the neck, such as a hand.
    public struct Cover: Sendable { let at: Point, radius: Double
        public init(at: Point, radius: Double) { self.at = at; self.radius = radius } }

    private struct Spot { var reference: Point; var now: Point; var look: [Float] }

    public private(set) var neck: NeckGeometry?
    /// 0...1. Below `enough`, hide the fret labels and ask to mark the neck again.
    public private(set) var confidence = 0.0
    public static let enough = 0.35

    private let marked: NeckGeometry
    private var spots: [Spot] = []
    private var last: [GrayImage]
    private var motion = Homography(m: [1, 0, 0, 0, 1, 0, 0, 0, 1])
    private let wanted = 90, radius = 5
    private var lostFor = 0

    public init(marked: NeckGeometry, in image: GrayImage, covers: [Cover] = []) {
        self.marked = marked; neck = marked
        last = image.pyramid
        findSpots(covers)
        confidence = spots.count >= 12 ? 1 : 0
    }

    @discardableResult
    public func update(_ image: GrayImage, covers: [Cover] = []) -> NeckGeometry? {
        let next = image.pyramid
        defer { last = next }
        guard next[0].width == last[0].width, next[0].height == last[0].height else { fail(); return nil }

        var moved: [Spot] = []
        for s in spots where !covered(s.now, covers) {
            if let p = follow(s.now, from: last, to: next), !covered(p, covers) {
                moved.append(Spot(reference: s.reference, now: p, look: s.look))
            }
        }
        guard moved.count >= 8, let (h, good) = robustFit(moved) else { fail(); return nil }

        // keep only spots that still look like they did when first seen
        let same = good.filter { looksRight($0, h, next[0]) }
        guard same.count >= 8, let refined = Homography.fit(from: same.map(\.reference), to: same.map(\.now)),
              let n = marked.moved(by: refined), sane(n) else { fail(); return nil }
        motion = refined; neck = n; lostFor = 0
        let share = Double(same.count) / Double(max(moved.count, 1))
        confidence = 0.6 * confidence + 0.4 * share * min(1, Double(same.count) / 20)
        spots = same
        if spots.count < wanted * 2 / 3 { last = next; findSpots(covers) }
        return confidence >= Self.enough ? n : nil
    }

    private func fail() {
        lostFor += 1
        confidence *= 0.5
        if lostFor > 3 { neck = nil; confidence = 0; spots = [] }
    }
    private func covered(_ p: Point, _ c: [Cover]) -> Bool { c.contains { length($0.at - p) < $0.radius } }

    /// The neck can't suddenly be tiny, huge or folded over.
    private func sane(_ n: NeckGeometry) -> Bool {
        func size(_ g: NeckGeometry) -> (Double, Double) {
            (length(g.image(along: 0.5, across: 0.5) - g.image(along: 0, across: 0.5)),
             length(g.image(along: 0.25, across: 1) - g.image(along: 0.25, across: 0)))
        }
        let a = size(marked), b = size(n)
        return (0.3...3).contains(b.0 / a.0) && (0.3...3).contains(b.1 / a.1)
    }

    // MARK: finding spots

    private func findSpots(_ covers: [Cover]) {
        guard let neck, let back = motion.inverse else { return }
        let img = last[0], w = img.width
        let quad = neck.outline(toFret: 14)
        let margin = 12
        let x0 = max(margin, Int(quad.map(\.x).min()!)), x1 = min(img.width - margin - 1, Int(quad.map(\.x).max()!))
        let y0 = max(margin, Int(quad.map(\.y).min()!)), y1 = min(img.height - margin - 1, Int(quad.map(\.y).max()!))
        guard x0 < x1, y0 < y1 else { return }
        var found: [(Float, Point)] = []
        let p = img.pixels
        for y in stride(from: y0, through: y1, by: 2) { for x in stride(from: x0, through: x1, by: 2) {
            let at = Point(Double(x), Double(y)), n = neck.neck(at)
            guard n.along > -0.02, n.along < 0.58, n.across > -0.1, n.across < 1.1 else { continue }
            var a: Float = 0, b: Float = 0, c: Float = 0
            for dy in -2...2 { for dx in -2...2 {
                let i = (y + dy) * w + x + dx
                let gx = p[i + 1] - p[i - 1], gy = p[i + w] - p[i - w]
                a += gx * gx; b += gx * gy; c += gy * gy
            } }
            // the weaker direction of texture: high only at corners, not along a bare string
            let weak = (a + c) / 2 - (((a - c) / 2) * ((a - c) / 2) + b * b).squareRoot()
            if weak > 400 { found.append((weak, at)) }
        } }
        found.sort { $0.0 > $1.0 }
        for (_, at) in found where spots.count < wanted {
            if covered(at, covers) || spots.contains(where: { length($0.now - at) < 9 }) { continue }
            let ref = back.apply(at)
            // stored as it would look in the marked picture, so later comparisons are like for like
            guard let look = img.patch(at, radius: radius, step: warp(at: ref)) else { continue }
            spots.append(Spot(reference: ref, now: at, look: look))
        }
    }

    /// Small steps around a reference place -> the same steps in the picture now.
    private func warp(at ref: Point, _ h: Homography? = nil) -> (Point) -> Point {
        let h = h ?? motion, o = h.apply(ref)
        let ex = h.apply(ref + Point(1, 0)) - o, ey = h.apply(ref + Point(0, 1)) - o
        return { ex * $0.x + ey * $0.y }
    }

    private func looksRight(_ s: Spot, _ h: Homography, _ img: GrayImage) -> Bool {
        guard let q = img.patch(s.now, radius: radius, step: warp(at: s.reference, h)) else { return false }
        let n = Float(q.count), ma = q.reduce(0, +) / n, mb = s.look.reduce(0, +) / n
        var ab: Float = 0, aa: Float = 0, bb: Float = 0
        for i in q.indices { let a = q[i] - ma, b = s.look[i] - mb; ab += a * b; aa += a * a; bb += b * b }
        return aa > 0 && bb > 0 && ab / (aa * bb).squareRoot() > 0.7
    }

    // MARK: following spots

    private func follow(_ p: Point, from a: [GrayImage], to b: [GrayImage]) -> Point? {
        let r = 6
        var guess = Point(0, 0)
        for level in stride(from: a.count - 1, through: 0, by: -1) {
            let scale = Double(1 << level), c = p / scale
            guess = level == a.count - 1 ? guess : guess * 2
            guard let t = a[level].patch(c, radius: r + 1) else {
                if level > 0 { continue } // too near the edge at this size: try the finer one
                return nil
            }
            let side = 2 * r + 3
            var gx = [Float](), gy = [Float](), tv = [Float]()
            for y in 1..<side - 1 { for x in 1..<side - 1 {
                let i = y * side + x
                gx.append((t[i + 1] - t[i - 1]) / 2); gy.append((t[i + side] - t[i - side]) / 2); tv.append(t[i])
            } }
            var xx: Float = 0, xy: Float = 0, yy: Float = 0
            for i in gx.indices { xx += gx[i] * gx[i]; xy += gx[i] * gy[i]; yy += gy[i] * gy[i] }
            let det = xx * yy - xy * xy
            guard det > 1 else { if level > 0 { continue }; return nil }
            for _ in 0..<10 {
                guard let q = b[level].patch(c + guess, radius: r) else { if level > 0 { break }; return nil }
                var ex: Float = 0, ey: Float = 0
                for i in q.indices { let d = tv[i] - q[i]; ex += d * gx[i]; ey += d * gy[i] }
                let d = Point(Double((yy * ex - xy * ey) / det), Double((xx * ey - xy * ex) / det))
                guard length(d) < 20 else { if level > 0 { break }; return nil }
                guess += d
                if length(d) < 0.02 { break }
            }
        }
        return p + guess
    }

    /// Ignores spots that disagree with the rest (RANSAC, fixed seed so results repeat).
    private func robustFit(_ s: [Spot]) -> (Homography, [Spot])? {
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func random(_ n: Int) -> Int {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            return Int(seed % UInt64(n))
        }
        func agreeing(_ h: Homography) -> [Spot] { s.filter { length(h.apply($0.reference) - $0.now) < 2.0 } }
        var best = agreeing(motion)
        for _ in 0..<80 {
            if best.count * 10 > s.count * 9, best.count >= 8 { break }
            var pick = Set<Int>()
            while pick.count < 4 { pick.insert(random(s.count)) }
            let q = pick.sorted().map { s[$0] }
            guard let h = Homography.fit(from: q.map(\.reference), to: q.map(\.now)) else { continue }
            let a = agreeing(h)
            if a.count > best.count { best = a }
        }
        guard best.count >= 8, let h = Homography.fit(from: best.map(\.reference), to: best.map(\.now)) else { return nil }
        let final = agreeing(h)
        return final.count >= 8 ? (h, final) : nil
    }
}
