import XCTest
@testable import FretmapCore

/// Draws a guitar neck seen from an angle, with wood grain, frets, strings, dots and optionally a hand.
func drawNeck(_ n: NeckGeometry, hand: Point? = nil, light: Float = 1, noise: UInt64 = 0) -> GrayImage {
    let w = 640, h = 360
    var px = [Float](repeating: 0, count: w * h), rng = Noise(s: noise + 99)
    let frets = (0...14).map { NeckGeometry.along(fret: $0) }
    func grain(_ a: Double, _ b: Double) -> Double { // smooth, never repeating exactly
        sin(a * 91 + 3 * sin(b * 7)) + sin(a * 37.3 + b * 11.1) + sin(a * 143.7 - b * 5.3)
    }
    for y in 0..<h { for x in 0..<w {
        let p = Point(Double(x), Double(y))
        var v = 120 + 25 * sin(Double(x) / 23) * cos(Double(y) / 31) // room behind, which doesn't move
        let (u, a) = n.neck(p)
        if u > -0.02, u < 0.62, a > -0.12, a < 1.12 {
            v = 60 + 8 * grain(u, a)
            if frets.contains(where: { abs($0 - u) < 0.0025 }) { v = 210 }
            if (0..<6).contains(where: { abs(Double($0) / 5 - a) < 0.035 }) { v = 165 }
            for f in [3, 5, 7, 9] where hypot((u - (frets[f] + frets[f - 1]) / 2) * 648, (a - 0.5) * 40) < 4 { v = 235 }
        }
        if let hand, length(p - hand) < 38 { v = 190 + 10 * sin(p.x / 5) }
        px[y * w + x] = Float(v) * light + (noise > 0 ? Float.random(in: -4...4, using: &rng) : 0)
    } }
    return GrayImage(width: w, height: h, pixels: px)
}

final class VisionTests: XCTestCase {
    let start = NeckGeometry(nutLow: Point(110, 120), nutHigh: Point(116, 170), fretLow: Point(400, 172), fretHigh: Point(398, 236))!

    func testClickedPointsMapBack() {
        let n = start
        XCTAssertLessThan(length(n.image(along: 0, across: 0) - Point(110, 120)), 1e-6)
        XCTAssertLessThan(length(n.image(along: 0.5, across: 1) - Point(398, 236)), 1e-6)
        for s in 0..<6 { for f in 1...12 {
            let p = n.position(of: n.image(string: s, fret: f))
            XCTAssertEqual(p?.string, s); XCTAssertEqual(p?.fret, f)
        } }
        XCTAssertNil(n.position(of: Point(600, 20)))
    }

    func testMarkingAtAnotherFretAgrees() {
        let n = start, u = NeckGeometry.along(fret: 5)
        let m = NeckGeometry(nutLow: n.image(along: 0, across: 0), nutHigh: n.image(along: 0, across: 1),
                             fretLow: n.image(along: u, across: 0), fretHigh: n.image(along: u, across: 1), fret: 5)!
        XCTAssertLessThan(length(m.image(string: 2, fret: 12) - n.image(string: 2, fret: 12)), 0.01)
    }

    func testBadClicksAreRefused() {
        XCTAssertNil(NeckGeometry(nutLow: Point(5, 5), nutHigh: Point(5, 5), fretLow: Point(5, 5), fretHigh: Point(5, 5)))
        XCTAssertNil(NeckGeometry(nutLow: Point(110, 120), nutHigh: Point(116, 170), fretLow: Point(398, 236), fretHigh: Point(400, 172)), "strings crossed over")
        XCTAssertNotNil(NeckGeometry(nutLow: Point(530, 120), nutHigh: Point(524, 170), fretLow: Point(240, 172), fretHigh: Point(242, 236)), "mirrored is fine")
    }

    /// The true position of the neck in each picture: drifting, turning and getting closer.
    func truth(_ i: Int) -> NeckGeometry {
        let t = Double(i), a = 0.12 * sin(t / 14), s = 1 + 0.12 * sin(t / 19), c = Point(250, 180)
        let m = [s * cos(a), -s * sin(a), 0, s * sin(a), s * cos(a), 0, 0.00012 * sin(t / 17), 0, 1]
        let shift = Point(30 * sin(t / 11), 18 * sin(t / 9))
        let h = Homography(m: [1, 0, c.x + shift.x, 0, 1, c.y + shift.y, 0, 0, 1]) * Homography(m: m) * Homography(m: [1, 0, -c.x, 0, 1, -c.y, 0, 0, 1])
        return start.moved(by: h)!
    }

    func testFollowsAMovingNeckWithAHandOnIt() {
        var worst = 0.0, lost = 0
        let tr = NeckTracker(marked: truth(0), in: drawNeck(truth(0), noise: 1))
        for i in 1...70 {
            let real = truth(i), hand = real.image(along: 0.12 + 0.08 * sin(Double(i) / 8), across: 0.7)
            let got = tr.update(drawNeck(real, hand: hand, light: 1 + 0.1 * Float(sin(Double(i) / 10)), noise: UInt64(i + 1)),
                                covers: [.init(at: hand, radius: 42)])
            guard let got else { lost += 1; continue }
            for f in [1, 5, 12] { for s in [0, 5] { worst = max(worst, length(got.image(string: s, fret: f) - real.image(string: s, fret: f))) } }
        }
        print("tracking: worst error px", worst, "lost", lost, "confidence", tr.confidence)
        XCTAssertEqual(lost, 0)
        XCTAssertLessThan(worst, 4)
    }

    func testAdmitsItHasLostTheNeck() {
        let tr = NeckTracker(marked: start, in: drawNeck(start))
        let empty = GrayImage(width: 640, height: 360, pixels: (0..<640 * 360).map { Float(120 + ($0 % 640) / 20) })
        for _ in 0..<5 { XCTAssertNil(tr.update(empty)) }
        XCTAssertNil(tr.neck); XCTAssertEqual(tr.confidence, 0)
    }

    // MARK: fingers + sound

    func fingers(_ list: [(Finger, Int, Int)]) -> [FingerOnNeck] {
        list.map { FingerOnNeck(finger: $0.0, position: NeckPosition(string: $0.1, fret: $0.2, stringCertainty: 1), certainty: 0.9) }
    }

    func testFingersSettleACloseCall() {
        let c = ChordBook.find("C")!, add9 = ChordBook.find("Cadd9")!
        let r = ChordReading(level: 0.1, ranked: [.init(chord: add9, score: 0.80), .init(chord: c, score: 0.79)], mono: 0.3)
        let hand = fingers([(.index, 4, 1), (.middle, 2, 2), (.ring, 1, 3)])
        let f = Fusion.combine(r, fingers: hand)
        XCTAssertEqual(f.ranked[0].chord.name, "C"); XCTAssertEqual(f.chord(.normal)?.name, "C")
        XCTAssertNil(r.chord(.normal), "the sound alone was too close to call")
    }

    func testFingersCannotOverruleAClearSound() {
        let r = ChordReading(level: 0.1, ranked: [.init(chord: ChordBook.find("G")!, score: 0.9), .init(chord: ChordBook.find("C")!, score: 0.75)], mono: 0.3)
        XCTAssertEqual(Fusion.combine(r, fingers: fingers([(.index, 4, 1), (.middle, 2, 2), (.ring, 1, 3)])).ranked[0].chord.name, "G")
        XCTAssertEqual(Fusion.combine(r, fingers: []).ranked[0].score, 0.9)
    }

    func testEveryShapeAgreesWithItselfMost() {
        for c in ["C", "G", "D", "Am", "Em", "E", "Dm", "F"].map({ ChordBook.find($0)! }) {
            let hand = c.frets.enumerated().filter { $0.element > 0 }.map { FingerOnNeck(finger: .index, position: NeckPosition(string: $0.offset, fret: $0.element, stringCertainty: 1), certainty: 1) }
            XCTAssertGreaterThan(Fusion.agreement(c.frets, hand), 0.9, c.name)
        }
    }
}
