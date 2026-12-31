// Sound leads; what the camera sees settles close calls.
import Foundation

public enum Finger: String, CaseIterable, Sendable { case thumb, index, middle, ring, little }

public struct FingerOnNeck: Sendable, Equatable {
    public let finger: Finger
    public let position: NeckPosition
    /// 0...1 from the hand tracker.
    public let certainty: Double
    public init(finger: Finger, position: NeckPosition, certainty: Double) {
        self.finger = finger; self.position = position; self.certainty = certainty
    }
}

public enum Fusion {
    /// Most a perfect or hopeless hand position can move a score. Kept near the detector's
    /// margin so the camera can break a tie but never overrule a clear sound.
    static let weight: Float = 0.05

    /// -1...1: how well the visible fingers match a way of playing the chord.
    static func agreement(_ frets: [Int], _ fingers: [FingerOnNeck]) -> Double {
        let used = fingers.filter { $0.finger != .thumb && $0.position.fret > 0 && $0.certainty > 0.3 }
        guard !used.isEmpty else { return 0 }
        let pressed = frets.enumerated().filter { $0.element > 0 }.map { (string: $0.offset, fret: $0.element) }
        guard !pressed.isEmpty else { return -1 }
        func near(_ p: (string: Int, fret: Int), _ f: FingerOnNeck) -> Double {
            let df = abs(p.fret - f.position.fret), ds = abs(p.string - f.position.string)
            if df == 0 { return ds == 0 ? 1 : ds == 1 ? 0.6 : 0.15 } // strings are only a few pixels apart
            return df == 1 && ds == 0 ? 0.35 : 0
        }
        let total = used.reduce(0) { $0 + $1.certainty }
        let explained = used.reduce(0.0) { s, f in s + f.certainty * (pressed.map { near($0, f) }.max() ?? 0) } / total
        // notes nobody is holding count too, unless one finger could be barring them
        let barre = pressed.map(\.fret).min()!
        let held = pressed.map { p in
            max(used.map { near(p, $0) }.max() ?? 0, p.fret == barre && used.contains { $0.position.fret == barre } ? 0.7 : 0)
        }.reduce(0, +) / Double(pressed.count)
        // with few fingers in view, unheld notes prove little
        let trust = min(1, Double(used.count) / 3)
        return (explained * (1 - 0.5 * trust) + held * 0.5 * trust) * 2 - 1
    }

    public static func combine(_ r: ChordReading, fingers: [FingerOnNeck]) -> ChordReading {
        guard !fingers.isEmpty, !r.tooQuiet else { return r }
        var out = r
        out.ranked = r.ranked.map { m in
            let a = ChordBook.shapes(of: m.chord).map { agreement($0, fingers) }.max() ?? 0
            return .init(chord: m.chord, score: m.score + Fusion.weight * Float(a))
        }.sorted { $0.score > $1.score }
        return out
    }
}
