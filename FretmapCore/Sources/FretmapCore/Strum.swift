import Foundation

public enum StrumDirection: String, Sendable { case down, up }

/// Remembers where the plucking hand was, so a pluck heard now can be called down or up.
public struct StrumMotion: Sendable {
    private var path: [(time: Double, height: Double)] = []
    public init() {}

    /// `height` grows upwards. `handSize` is in the same units, so distance to the camera doesn't matter.
    public mutating func add(time: Double, height: Double, handSize: Double) {
        guard handSize > 0 else { return }
        // a jump back in time or a long gap means a new take
        if let l = path.last, time <= l.time || time - l.time > 0.3 { path = [] }
        path.append((time, height / handSize))
        path.removeAll { time - $0.time > 0.4 }
    }

    /// Nil when the hand hardly moved, as in finger picking.
    public func direction(at time: Double) -> StrumDirection? {
        let near = path.filter { abs($0.time - time) <= 0.12 }
        guard near.count >= 3, let a = near.first, let b = near.last, b.time > a.time else { return nil }
        let speed = (b.height - a.height) / (b.time - a.time) // hand sizes per second
        return abs(speed) < 0.8 ? nil : speed < 0 ? .down : .up
    }
}
