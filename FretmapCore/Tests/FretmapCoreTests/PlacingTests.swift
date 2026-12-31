import XCTest
@testable import FretmapCore

final class PlacingTests: XCTestCase {
    func testStrumDirection() {
        func strum(_ speed: Double) -> StrumDirection? {
            var m = StrumMotion()
            for i in 0..<8 { m.add(time: Double(i) / 30, height: 5 + speed * Double(i) / 30 * 0.2, handSize: 0.2) }
            return m.direction(at: 7.0 / 30)
        }
        XCTAssertEqual(strum(-4), .down); XCTAssertEqual(strum(4), .up); XCTAssertNil(strum(0.1))
        XCTAssertNil(StrumMotion().direction(at: 1))
        var m = StrumMotion()
        for i in 0..<8 { m.add(time: Double(i) / 30, height: Double(i), handSize: 1) }
        XCTAssertNil(m.direction(at: 5), "old movement doesn't count")
    }

    func testMapNeverOverlapsAndStaysInside() {
        for (w, h) in [(640.0, 200.0), (900, 260), (1300, 380), (420, 160), (300, 90), (2000, 600)] {
            let area = Box(x: 16, y: 40, width: w, height: h)
            let l = MapLayout(area: area, current: (90, 40), next: .init(repeating: (150, 46), count: 6), label: (30, 14))
            let all = [l.current] + l.next
            for (i, a) in all.enumerated() {
                XCTAssertTrue(a.x >= area.x && a.x + a.width <= area.x + w + 0.01 && a.y >= area.y - 0.01 && a.y + a.height <= area.y + h + 0.01, "\(w)x\(h) \(a)")
                for b in all.dropFirst(i + 1) { XCTAssertFalse(a.overlaps(b), "\(w)x\(h)") }
            }
            for (i, t) in l.labels.enumerated() {
                XCTAssertFalse(all.contains { $0.overlaps(t) }, "label on a box at \(w)x\(h)")
                XCTAssertFalse(l.labels.dropFirst(i + 1).contains { $0.overlaps(t) }, "labels touch at \(w)x\(h)")
            }
            if w >= 640 && h >= 200 { XCTAssertEqual(l.next.count, 6, "\(w)x\(h)") }
        }
    }
}

final class LockTests: XCTestCase {
    let start = NeckGeometry(nutLow: Point(110, 120), nutHigh: Point(116, 170), fretLow: Point(400, 172), fretHigh: Point(398, 236))!
    func shifted(_ dx: Double, _ dy: Double) -> NeckGeometry {
        start.moved(by: Homography(m: [1, 0, dx, 0, 1, dy, 0, 0, 1]))!
    }

    func testLocksOnLosesAndFindsAgain() {
        let hand = start.image(along: 0.1, across: 0.5)
        let lock = NeckLock(marked: start, still: drawNeck(start, hand: hand), covers: [.init(at: hand, radius: 42)])!
        let empty = GrayImage(width: 640, height: 360, pixels: (0..<640 * 360).map { Float(120 + 25 * sin(Double($0 % 640) / 23)) })
        for _ in 0..<15 { XCTAssertNil(lock.update(empty)) }

        func settle(_ n: NeckGeometry) -> Int? {
            let img = drawNeck(n, noise: 4)
            for i in 0..<26 {
                if let g = lock.update(img) {
                    XCTAssertLessThan(length(g.image(string: 5, fret: 12) - n.image(string: 5, fret: 12)), 3)
                    return i
                }
            }
            return nil
        }
        let a = settle(shifted(24, -14)); XCTAssertNotNil(a)
        for _ in 0..<6 { _ = lock.update(empty) }
        XCTAssertFalse(lock.isLocked)
        let b = settle(shifted(-28, 18)); XCTAssertNotNil(b)
        // closer to the camera, and tilted
        for _ in 0..<6 { _ = lock.update(empty) }
        let c = Point(250, 180), k = 1.06 * cos(0.05), z = 1.06 * sin(0.05)
        let d = settle(start.moved(by: Homography(m: [k, -z, c.x - k * c.x + z * c.y + 9, z, k, c.y - z * c.x - k * c.y - 7, 0, 0, 1]))!)
        XCTAssertNotNil(d)
        print("locked after pictures:", a ?? -1, b ?? -1, d ?? -1)
    }

    /// Held anywhere near the marked place it must lock on right, or not at all: never a fret off.
    func testNeverAFretOff() {
        var right = 0, none = 0
        for (dx, dy) in [(14.0, 3.0), (-19, 5), (40, 10), (-52, -20), (75, 0), (-90, 15), (5, 60)] {
            let lock = NeckLock(marked: start, still: drawNeck(start))!, n = shifted(dx, dy), img = drawNeck(n, noise: 9)
            var got: NeckGeometry?
            for _ in 0..<11 where got == nil { got = lock.update(img) }
            guard let got else { none += 1; continue }
            XCTAssertLessThan(length(got.image(string: 5, fret: 12) - n.image(string: 5, fret: 12)), 3, "\(dx),\(dy)")
            right += 1
        }
        print("locked after: right", right, "not at all", none)
        XCTAssertGreaterThanOrEqual(right, 4)
    }

    func testDoesNotLockOnSomethingElse() {
        let lock = NeckLock(marked: start, still: drawNeck(start))!
        var rng = Noise(s: 3)
        let busy = GrayImage(width: 640, height: 360, pixels: (0..<640 * 360).map { i in Float(128 + 60 * sin(Double(i % 640) / 5) * cos(Double(i / 640) / 6)) + Float.random(in: -8...8, using: &rng) })
        for _ in 0..<26 { XCTAssertNil(lock.update(busy)) }
        XCTAssertNil(NeckLock(marked: start, still: GrayImage(width: 640, height: 360, pixels: .init(repeating: 90, count: 640 * 360))))
    }
}
