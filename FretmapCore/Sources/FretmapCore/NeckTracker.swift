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
    /// Same picture with rows cut or added at the bottom, for comparing windows of different shapes.
    public func fitted(height h: Int) -> GrayImage {
        if h == height { return self }
        let extra = max(0, h - height) * width
        return GrayImage(width: width, height: h, pixels: Array(pixels.prefix(h * width)) + [Float](repeating: 0, count: extra))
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

    /// Smoothly interpolated brightness, or nil outside the picture.
    func value(_ q: Point) -> Float? {
        guard q.x >= 0, q.y >= 0, q.x < Double(width - 1), q.y < Double(height - 1) else { return nil }
        let x = Int(q.x), y = Int(q.y), fx = Float(q.x - Double(x)), fy = Float(q.y - Double(y)), i = y * width + x
        let a = pixels[i] + (pixels[i + 1] - pixels[i]) * fx
        let b = pixels[i + width] + (pixels[i + width + 1] - pixels[i + width]) * fx
        return a + (b - a) * fy
    }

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
    private(set) var motion = Homography(m: [1, 0, 0, 0, 1, 0, 0, 0, 1])
    private let wanted = 90, radius = 5
    private var lostFor = 0
    /// Spots that agreed in the latest picture, and their share of all spots followed.
    private(set) var agreeing = 0, agreeingShare = 0.0
    private let firstCovers: [Cover]
    private var first: (spots: [Spot], picture: [GrayImage])

    public init(marked: NeckGeometry, in image: GrayImage, covers: [Cover] = []) {
        self.marked = marked; neck = marked
        last = image.pyramid
        first = ([], last); firstCovers = covers
        findSpots(covers)
        first = (spots, last)
        confidence = spots.count >= 12 ? 1 : 0
    }

    /// Too plain or too covered to follow.
    public var canFollow: Bool { first.spots.count >= 12 }

    /// Places all over the neck and how bright they were when it was marked, at half size.
    private lazy var checks: [(at: Point, value: Float)] = {
        let img = first.picture[1]
        return stride(from: 0.004, through: 0.56, by: 0.006).flatMap { u in
            stride(from: 0.0, through: 1.0, by: 0.1).compactMap { v in
                let p = marked.image(along: u, across: v)
                return covered(p, firstCovers) ? nil : img.value(p / 2).map { (p, $0) }
            }
        }
    }()

    /// How alike the whole neck looks to when it was marked, -1...1, if it had moved by `h`.
    /// `half` is the picture at half size; `every` skips places for a quick look.
    func likeness(_ half: GrayImage, _ h: Homography, covers: [Cover], every: Int = 1) -> Double {
        var n: Float = 0, a: Float = 0, b: Float = 0, ab: Float = 0, aa: Float = 0, bb: Float = 0
        var i = 0
        while i < checks.count {
            let c = checks[i]; i += every
            let p = h.apply(c.at)
            guard let y = half.value(p / 2), !covered(p, covers) else { continue }
            let x = c.value
            n += 1; a += x; b += y; ab += x * y; aa += x * x; bb += y * y
        }
        guard Int(n) * every * 3 > checks.count else { return 0 }
        let va = aa - a * a / n, vb = bb - b * b / n
        return va > 1 && vb > 1 ? Double((ab - a * b / n) / (va * vb).squareRoot()) : 0
    }

    /// Back to the picture the neck was marked in.
    func restart() {
        (spots, last) = first
        motion = Homography(m: [1, 0, 0, 0, 1, 0, 0, 0, 1])
        neck = marked; confidence = 1; lostFor = 0
    }

    @discardableResult
    public func update(_ image: GrayImage, covers: [Cover] = [], guess: Homography? = nil) -> NeckGeometry? {
        let next = image.pyramid
        defer { last = next }
        guard next[0].width == last[0].width, next[0].height == last[0].height else { fail(); return nil }

        var moved: [Spot] = []
        for s in spots where !covered(s.now, covers) {
            if let p = follow(s.now, from: last, to: next, hint: guess.map { $0.apply(s.reference) - s.now } ?? Point(0, 0)), !covered(p, covers) {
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
        agreeing = same.count; agreeingShare = share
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

    private func follow(_ p: Point, from a: [GrayImage], to b: [GrayImage], hint: Point) -> Point? {
        let r = 6
        var guess = hint / Double(1 << (a.count - 1))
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

/// Finds the neck again by itself: whenever it is lost, keeps comparing the live picture with the
/// one it was marked in, until the guitar is held roughly where it was.
///
/// Frets and strings repeat, so a neck can seem to match one fret off. Every lock is therefore
/// compared with the same neck slid by a few frets or strings, and the best one wins.
public final class NeckLock {
    public let marked: NeckGeometry
    public private(set) var isLocked = false
    private let tracker: NeckTracker
    private var attempt = 0, sinceCheck = 0, doubts = 0
    /// Movements that would put one fret or string on top of another.
    private let slides: [Homography]
    private static let turns: [(scale: Double, angle: Double)] = [
        (1, 0), (1.08, 0), (0.92, 0), (1, 0), (1, 0.08), (1, -0.08), (1, 0), (1.08, 0.08), (1.08, -0.08), (0.92, 0.08), (0.92, -0.08),
    ]

    /// Nil when the picture has too little detail on the neck to follow.
    public init?(marked: NeckGeometry, still: GrayImage, covers: [NeckTracker.Cover] = []) {
        self.marked = marked
        tracker = NeckTracker(marked: marked, in: still, covers: covers)
        slides = marked.slides()
        guard tracker.canFollow else { return nil }
    }

    /// Forget the current place and search again.
    public func release() { isLocked = false; doubts = 0 }

    public func update(_ image: GrayImage, covers: [NeckTracker.Cover] = []) -> NeckGeometry? {
        guard isLocked else { return search(image, covers) }
        let n = tracker.update(image, covers: covers)
        if tracker.neck == nil { release(); return nil }
        sinceCheck += 1
        if n != nil, sinceCheck >= 10 {
            sinceCheck = 0
            let half = image.half, now = tracker.likeness(half, tracker.motion, covers: covers)
            let slid = bestSlide(half, tracker.motion, covers).score
            doubts = now < 0.4 || slid > now + 0.03 ? doubts + 1 : 0
            if doubts >= 2 { release(); return nil }
        }
        return n
    }

    private func bestSlide(_ half: GrayImage, _ h: Homography, _ covers: [NeckTracker.Cover]) -> (move: Homography, score: Double) {
        slides.map { h * $0 }.map { ($0, tracker.likeness(half, $0, covers: covers, every: 2)) }.max { $0.1 < $1.1 }!
    }

    private func search(_ image: GrayImage, _ covers: [NeckTracker.Cover]) -> NeckGeometry? {
        let half = image.half
        let turn = Self.turns[attempt % Self.turns.count]
        attempt += 1
        let c = marked.image(along: 0.25, across: 0.5)
        func move(_ dx: Double, _ dy: Double) -> Homography {
            let a = turn.scale * cos(turn.angle), b = turn.scale * sin(turn.angle)
            return Homography(m: [a, -b, c.x + dx - a * c.x + b * c.y, b, a, c.y + dy - b * c.x - a * c.y, 0, 0, 1])
        }
        // a quick look everywhere nearby, then closely around the best place
        var best = (score: 0.0, dx: 0.0, dy: 0.0)
        for dy in stride(from: -48.0, through: 48, by: 4) { for dx in stride(from: -60.0, through: 60, by: 4) {
            let s = tracker.likeness(half, move(dx, dy), covers: covers, every: 7)
            if s > best.score { best = (s, dx, dy) }
        } }
        guard best.score > 0.35 else { return nil }
        let rough = best
        best.score = 0
        for dy in -3...3 { for dx in -3...3 {
            let x = rough.dx + Double(dx), y = rough.dy + Double(dy)
            let s = tracker.likeness(half, move(x, y), covers: covers, every: 2)
            if s > best.score { best = (s, x, y) }
        } }

        var guess = move(best.dx, best.dy)
        for _ in 0..<3 {
            tracker.restart()
            guard let n = tracker.update(image, covers: covers, guess: guess),
                  tracker.agreeing >= 15, tracker.agreeingShare >= 0.4 else { return nil }
            let here = tracker.likeness(half, tracker.motion, covers: covers), other = bestSlide(half, tracker.motion, covers)
            if other.score > here { guess = other.move; continue }
            guard here > 0.6, here > other.score + 0.03 else { return nil }
            isLocked = true; attempt = 0; sinceCheck = 0; doubts = 0
            return n
        }
        return nil
    }
}
