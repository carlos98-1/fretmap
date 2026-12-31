import CoreVideo
import Foundation
import FretmapCore

/// What one picture showed.
struct Sight: Sendable {
    enum Neck: Sendable { case unmarked, searching(NeckGeometry), found(NeckGeometry) }
    var time = 0.0
    var hands: [Hand] = []
    /// Neck places are in points of a picture this big, origin top left.
    var size = CGSize(width: 640, height: 400)
    var neck = Neck.unmarked
    /// Which of `hands` is on the neck, and where its fingertips are.
    var frettingHand: Int?
    var fingers: [FingerOnNeck] = []
}

/// A picture kept for marking the neck on.
struct Still: @unchecked Sendable {
    let picture: CGImage
    let gray: GrayImage
    let covers: [NeckTracker.Cover]
}

/// Works out where the neck is and which finger is where. Use from one queue only.
final class NeckFollower {
    private var lock: NeckLock?
    private var stillHeight = 0
    private var recent: [Finger: [NeckPosition]] = [:]

    func use(_ marked: NeckGeometry, on still: Still) -> Bool {
        lock = NeckLock(marked: marked, still: still.gray, covers: still.covers)
        stillHeight = still.gray.height
        recent = [:]
        return lock != nil
    }
    func forget() { lock = nil }

    func look(at gray: GrayImage, hands: [Hand], time: Double) -> Sight {
        var s = Sight(time: time, hands: hands, size: CGSize(width: gray.width, height: gray.height))
        guard let lock else { return s }
        guard let neck = lock.update(gray.fitted(height: stillHeight), covers: Self.covers(hands, s.size)) else {
            // a frame or two missed while following isn't worth alarming anyone
            s.neck = .searching(lock.marked)
            recent = [:]
            return s
        }
        s.neck = .found(neck)

        let placed = hands.map { hand in
            Finger.allCases.compactMap { f -> FingerOnNeck? in
                guard f != .thumb, let tip = hand.tip(f), let p = neck.position(of: tip.at.inPicture(s.size)) else { return nil }
                return FingerOnNeck(finger: f, position: p, certainty: tip.certainty)
            }
        }
        if let best = placed.indices.max(by: { placed[$0].count < placed[$1].count }), placed[best].count >= 2 {
            s.frettingHand = best
            s.fingers = placed[best].map(steady)
        } else { recent = [:] }
        return s
    }

    /// The place a finger was most often in lately, so labels don't jump between strings.
    private func steady(_ f: FingerOnNeck) -> FingerOnNeck {
        var seen = recent[f.finger] ?? []
        seen.append(f.position); if seen.count > 7 { seen.removeFirst() }
        recent[f.finger] = seen
        func votes(_ p: NeckPosition) -> Int { seen.filter { $0.string == p.string && $0.fret == p.fret }.count }
        let usual = seen.reversed().max { votes($0) < votes($1) } ?? f.position
        let share = Double(votes(usual)) / Double(seen.count)
        let p = NeckPosition(string: usual.string, fret: usual.fret, stringCertainty: min(usual.stringCertainty, share))
        return FingerOnNeck(finger: f.finger, position: p, certainty: f.certainty)
    }

    /// Everything a hand hides, so skin isn't mistaken for the neck.
    static func covers(_ hands: [Hand], _ size: CGSize) -> [NeckTracker.Cover] {
        hands.flatMap { hand -> [NeckTracker.Cover] in
            let joints = hand.fingers.values.flatMap { $0 } + (hand.wrist.map { [$0] } ?? [])
            let palm = hand.palm(in: size)
            return joints.map { .init(at: $0.at.inPicture(size), radius: max(9, palm * 0.28)) }
        }
    }

    /// The brightness part of a video frame, 640 wide.
    static func gray(_ pixels: CVPixelBuffer) -> GrayImage? {
        guard CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixels, 0)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let w = CVPixelBufferGetWidthOfPlane(pixels, 0), h = CVPixelBufferGetHeightOfPlane(pixels, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(pixels, 0)
        let ow = 640, oh = max(2, h * ow / max(w, 1))
        guard w > 2, h > 2 else { return nil }
        var out = [Float](repeating: 0, count: ow * oh)
        for y in 0..<oh {
            let y0 = y * h / oh, y1 = max(y0 + 1, min(h, (y + 1) * h / oh))
            for x in 0..<ow {
                let x0 = x * w / ow, x1 = max(x0 + 1, min(w, (x + 1) * w / ow))
                var sum = 0
                for yy in y0..<y1 { for xx in x0..<x1 { sum += Int(base[yy * stride + xx]) } }
                out[y * ow + x] = Float(sum) / Float((y1 - y0) * (x1 - x0))
            }
        }
        return GrayImage(width: ow, height: oh, pixels: out)
    }
}

extension CGPoint {
    /// From 0...1 with the origin bottom left to picture points with the origin top left.
    func inPicture(_ size: CGSize) -> Point { Point(Double(x * size.width), Double((1 - y) * size.height)) }
}

extension NSPoint {
    /// From picture points with the origin top left to a view of any size.
    init(_ p: Point, in picture: CGSize, on view: CGSize) {
        self.init(x: CGFloat(p.x) / picture.width * view.width, y: (1 - CGFloat(p.y) / picture.height) * view.height)
    }
}

extension Hand {
    /// Only a real fingertip; the last joint seen may be a knuckle.
    func tip(_ f: Finger) -> Joint? { fingers[f].flatMap { $0.count == 4 ? $0.last : nil } }

    /// Wrist to middle knuckle, in picture points.
    func palm(in size: CGSize) -> Double {
        guard let w = wrist?.at.inPicture(size), let m = fingers[.middle]?.first?.at.inPicture(size) else { return 40 }
        return ((w.x - m.x) * (w.x - m.x) + (w.y - m.y) * (w.y - m.y)).squareRoot()
    }
}
