// Which key you are in, and where the music could go next.
import Foundation

public struct Key: Hashable, Sendable {
    public let tonic: Int
    public let minor: Bool
    public init(tonic: Int, minor: Bool) { self.tonic = mod12(tonic); self.minor = minor }

    public static let all: [Key] = (0..<24).map { Key(tonic: $0 % 12, minor: $0 >= 12) }

    var scale: Set<Int> { Set((minor ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11]).map { mod12(tonic + $0) }) }
    var majorTonic: Int { minor ? mod12(tonic + 3) : tonic }
    /// Sharp keys spell F#, flat keys spell Gb.
    var usesSharps: Bool { [7, 2, 9, 4, 11, 6].contains(majorTonic) }
    public func spell(_ pc: Int) -> String {
        // C major / A minor borrow flats (Fm, Ab, Bb) more often than sharps, except the leading notes
        usesSharps ? noteNames[mod12(pc)] : flatNames[mod12(pc)]
    }
    public var name: String { spell(tonic) + (minor ? " minor" : " major") }
}

/// Steps between two roots round the circle of fifths, 0...6.
public func fifthsDistance(_ a: Int, _ b: Int) -> Int {
    let d = mod12((a - b) * 7) // multiplying by 7 turns semitones into fifths
    return min(d, 12 - d)
}

public struct KeyEstimator: Sendable {
    public private(set) var history: [Chord] = []
    public var locked: Key?
    public init() {}

    public mutating func add(_ c: Chord) {
        if history.last?.pitchClasses == c.pitchClasses { return }
        history.append(c)
        if history.count > 12 { history.removeFirst() }
    }
    public mutating func clear() { history = [] }

    public var key: Key? {
        if let locked { return locked }
        guard !history.isEmpty else { return nil }
        return Key.all.map { ($0, score($0)) }.max { $0.1 < $1.1 }?.0
    }

    private func score(_ k: Key) -> Double {
        var total = 0.0, w = 1.0
        let scale = k.scale
        for (i, c) in history.enumerated().reversed() {
            guard let (root, q) = c.rootAndQuality else { continue }
            let pcs = c.pitchClasses, inKey = pcs.filter(scale.contains).count
            var s = Double(inKey) / Double(pcs.count) * 2 - 1
            if inKey == pcs.count { s += 0.5 }
            let minorish = q.hasPrefix("m") && !q.hasPrefix("maj")
            if root == k.tonic, minorish == k.minor || q == "5" || q.hasPrefix("sus") { s += q == "7" ? 0.1 : 0.55 }
            // the dominant names its key: G7 belongs to C, and to C minor
            if q == "7", mod12(root + 5) == k.tonic { s += k.minor ? 0.7 : 0.9 }
            if q == "", root == mod12(k.tonic + 7) { s += 0.12 }
            // a piece usually starts at home, and V -> I confirms it
            if i == 0, root == k.tonic, minorish == k.minor { s += 0.3 }
            if i > 0, root == k.tonic, minorish == k.minor, let p = history[i - 1].rootAndQuality,
               p.root == mod12(root + 7), ["", "7", "7sus4", "sus4"].contains(p.quality) { s += 0.5 }
            total += s * w
            w *= 0.88
        }
        return total
    }
}

public enum Mood: String, CaseIterable, Sendable { case sad, happy, tension, release }

public struct Suggestion: Sendable, Equatable {
    public let chord: Chord
    public let mood: Mood
    /// How well it fits compared with the others shown; they add up to 100.
    public var percent: Int
    /// Plain-words reason, e.g. "lands on the home chord".
    public let why: String
}

public enum Theory {
    private struct Option { let degree: Int, quality: String, role: Double, mood: Mood, feeling: Double, why: String }

    private static let major: [Option] = [
        .init(degree: 0, quality: "", role: 1, mood: .happy, feeling: 0.9, why: "home chord"),
        .init(degree: 5, quality: "", role: 0.95, mood: .happy, feeling: 1, why: "opens up, bright"),
        .init(degree: 7, quality: "", role: 0.95, mood: .happy, feeling: 0.85, why: "bright, wants to move on"),
        .init(degree: 9, quality: "m", role: 0.95, mood: .sad, feeling: 1, why: "relative minor"),
        .init(degree: 2, quality: "m", role: 0.8, mood: .sad, feeling: 0.75, why: "gentle minor"),
        .init(degree: 4, quality: "m", role: 0.6, mood: .sad, feeling: 0.8, why: "wistful minor"),
        .init(degree: 5, quality: "m", role: 0.6, mood: .sad, feeling: 1, why: "borrowed from the minor key"),
        .init(degree: 7, quality: "7", role: 0.9, mood: .tension, feeling: 1, why: "pulls hard towards home"),
        .init(degree: 11, quality: "dim", role: 0.4, mood: .tension, feeling: 0.9, why: "unstable, leans on home"),
        .init(degree: 7, quality: "sus4", role: 0.5, mood: .tension, feeling: 0.7, why: "hangs in the air"),
        .init(degree: 0, quality: "sus4", role: 0.45, mood: .tension, feeling: 0.6, why: "home, but unsettled"),
        .init(degree: 2, quality: "7", role: 0.45, mood: .tension, feeling: 0.75, why: "pulls towards the 5 chord"),
        .init(degree: 4, quality: "7", role: 0.45, mood: .tension, feeling: 0.8, why: "pulls towards the relative minor"),
        .init(degree: 9, quality: "7", role: 0.4, mood: .tension, feeling: 0.7, why: "pulls towards the 2 chord"),
    ]
    private static let minor: [Option] = [
        .init(degree: 0, quality: "m", role: 1, mood: .sad, feeling: 1, why: "home chord"),
        .init(degree: 5, quality: "m", role: 0.9, mood: .sad, feeling: 1, why: "deeper into the minor"),
        .init(degree: 7, quality: "m", role: 0.55, mood: .sad, feeling: 0.75, why: "soft minor"),
        .init(degree: 8, quality: "", role: 0.9, mood: .happy, feeling: 0.9, why: "lifts out of the minor"),
        .init(degree: 3, quality: "", role: 0.85, mood: .happy, feeling: 1, why: "relative major"),
        .init(degree: 10, quality: "", role: 0.85, mood: .happy, feeling: 0.85, why: "open and hopeful"),
        .init(degree: 7, quality: "7", role: 0.9, mood: .tension, feeling: 1, why: "pulls hard towards home"),
        .init(degree: 2, quality: "dim", role: 0.4, mood: .tension, feeling: 0.8, why: "unstable"),
        .init(degree: 7, quality: "sus4", role: 0.45, mood: .tension, feeling: 0.7, why: "hangs in the air"),
        .init(degree: 0, quality: "sus4", role: 0.45, mood: .tension, feeling: 0.65, why: "home, but unsettled"),
    ]

    /// Chords that would release the tension of `from`: (root, quality, strength, why).
    private static func releases(from: (root: Int, quality: String), in key: Key) -> [(Int, String, Double, String)] {
        let (r, q) = from
        let home = key.tonic, homeQ = key.minor ? "m" : ""
        var out: [(Int, String, Double, String)] = []
        if q.contains("sus4") {
            out.append((r, r == home ? homeQ : "", 1, "the held note settles"))
        }
        if r == mod12(home + 7), ["", "7", "7sus4", "9", "5", "sus4"].contains(q) {
            out.append((home, homeQ, q == "7" || q == "9" ? 1 : 0.85, "lands on the home chord"))
        } else if ["7", "9", "7sus4"].contains(q) {
            let to = mod12(r + 5), third = mod12(to + 3)
            out.append((to, key.scale.contains(third) ? "m" : "", 0.9, "resolves down a fifth"))
        }
        if q.hasPrefix("dim") || q == "m7b5" {
            let up = mod12(r + 1)
            if up == home { out.append((home, homeQ, 0.9, "steps up to the home chord")) }
        }
        if r == mod12(home + 5), ["", "m", "maj7", "m7", "6", "add9"].contains(q) {
            out.append((home, homeQ, 0.65, "soft landing, like an amen"))
        }
        if key.minor, r == mod12(home + 10), ["", "7"].contains(q) {
            out.append((home, homeQ, 0.6, "steps up to the home chord"))
        }
        return out
    }

    /// Up to `limit` next chords, best first. Without a filter every feeling that is possible appears.
    public static func suggest(after current: Chord, in key: Key, feeling filter: Mood? = nil, limit: Int = 6) -> [Suggestion] {
        guard let from = current.rootAndQuality else { return [] }
        let here = current.pitchClasses
        var best: [Set<Int>: (Suggestion, Double)] = [:]

        func offer(_ root: Int, _ quality: String, role: Double, mood: Mood, feeling: Double, bonus: Double, why: String) {
            guard let c = ChordBook.find(key.spell(root) + quality) else { return }
            let pcs = c.pitchClasses
            guard pcs != here else { return }
            // G7 to plain G only takes a note away: not a next step
            if mood != .release, root % 12 == from.root, pcs.isSubset(of: here) { return }
            let shared = Double(pcs.intersection(here).count) / Double(min(pcs.count, here.count))
            let near = 1 - Double(fifthsDistance(root, from.root)) / 6
            let s = 0.35 * role + 0.2 * near + 0.15 * shared + 0.3 * feeling + bonus
            if s > (best[pcs]?.1 ?? -1) { best[pcs] = (Suggestion(chord: c, mood: mood, percent: 0, why: why), s) }
        }
        for o in key.minor ? minor : major {
            offer(key.tonic + o.degree, o.quality, role: o.role, mood: o.mood, feeling: o.feeling, bonus: 0, why: o.why)
        }
        for (root, q, strength, why) in releases(from: from, in: key) {
            offer(root, q, role: root == key.tonic ? 1 : 0.7, mood: .release, feeling: strength, bonus: 0.25 * strength, why: why)
        }

        let ranked = best.values.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.chord.name < $1.0.chord.name }
        var chosen: [(Suggestion, Double)] = []
        if let filter {
            chosen = Array(ranked.filter { $0.0.mood == filter }.prefix(limit))
        } else {
            for m in Mood.allCases { if let x = ranked.first(where: { $0.0.mood == m }) { chosen.append(x) } }
            for x in ranked where chosen.count < limit && !chosen.contains(where: { $0.0 == x.0 }) { chosen.append(x) }
            chosen = Array(chosen.sorted { $0.1 > $1.1 }.prefix(limit))
        }
        return withPercents(chosen)
    }

    private static func withPercents(_ list: [(Suggestion, Double)]) -> [Suggestion] {
        guard !list.isEmpty else { return [] }
        let w = list.map { exp($0.1 * 5) }, sum = w.reduce(0, +)
        let exact = w.map { $0 / sum * 100 }
        var p = exact.map { Int($0) }
        // hand out the rounding remainder so the total is exactly 100
        let order = exact.indices.sorted { exact[$0] - Double(p[$0]) > exact[$1] - Double(p[$1]) }
        for i in order.prefix(100 - p.reduce(0, +)) { p[i] += 1 }
        return list.indices.map { var s = list[$0].0; s.percent = p[$0]; return s }
    }
}
