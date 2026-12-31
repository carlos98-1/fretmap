// Guitar chords in standard tuning. Ported from Guitar Coach (js/chords.js), MIT.
import Foundation

public struct GuitarString: Sendable {
    public let name: String
    public let midi: Int
}

/// Low E (6th string) first, high E (1st string) last.
public let guitarStrings: [GuitarString] = [
    .init(name: "E", midi: 40), .init(name: "A", midi: 45), .init(name: "D", midi: 50),
    .init(name: "G", midi: 55), .init(name: "B", midi: 59), .init(name: "e", midi: 64),
]

public let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
let flatNames = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

public func mod12(_ n: Int) -> Int { ((n % 12) + 12) % 12 }

/// "Bb" -> 10. Nil when it is not a note name.
public func pitchClass(named s: String) -> Int? {
    noteNames.firstIndex(of: s) ?? flatNames.firstIndex(of: s)
}

public struct Chord: Hashable, Sendable {
    public let name: String
    /// Fret per string, low E first. 0 = open, -1 = muted.
    public let frets: [Int]

    public init(_ name: String, _ frets: [Int]) { self.name = name; self.frets = frets }

    /// The different note names in the chord (0...11).
    public var pitchClasses: Set<Int> {
        Set(frets.enumerated().filter { $0.element >= 0 }.map { mod12(guitarStrings[$0.offset].midi + $0.element) })
    }
    public var isPower: Bool { pitchClasses.count == 2 }

    /// "Cadd9/G" -> (root 0, "add9").
    public var rootAndQuality: (root: Int, quality: String)? {
        guard let p = ChordName(name) else { return nil }
        return (p.root, p.quality)
    }
}

struct ChordName {
    let root: Int, quality: String, bass: Int?
    init?(_ raw: String) {
        // "6/9" is a quality, not a slash bass
        var body = raw, bassPart: String?
        if let slash = raw.lastIndex(of: "/"), raw[raw.index(after: slash)...].first?.isLetter == true {
            body = String(raw[..<slash]); bassPart = String(raw[raw.index(after: slash)...])
        }
        func split(_ s: String) -> (Int, String)? {
            guard let c = s.first else { return nil }
            var n = 1
            if s.count > 1, "#b".contains(s[s.index(after: s.startIndex)]) { n = 2 }
            guard "ABCDEFG".contains(c), let pc = pitchClass(named: String(s.prefix(n))) else { return nil }
            return (pc, String(s.dropFirst(n)))
        }
        guard let (r, q) = split(body) else { return nil }
        root = r; quality = q
        if let b = bassPart {
            guard let (pc, rest) = split(b), rest.isEmpty else { return nil }
            bass = pc
        } else { bass = nil }
    }
}

public enum ChordBook {
    static let x = -1
    public static let all: [Chord] = [
        // open chords
        Chord("Em", [0, 2, 2, 0, 0, 0]), Chord("Am", [x, 0, 2, 2, 1, 0]), Chord("C", [x, 3, 2, 0, 1, 0]),
        Chord("G", [3, 2, 0, 0, 0, 3]), Chord("D", [x, x, 0, 2, 3, 2]), Chord("E", [0, 2, 2, 1, 0, 0]),
        Chord("A", [x, 0, 2, 2, 2, 0]), Chord("Dm", [x, x, 0, 2, 3, 1]), Chord("Fmaj7", [x, x, 3, 2, 1, 0]),
        Chord("Cadd9", [x, 3, 2, 0, 3, 0]),
        // sevenths and sus
        Chord("E7", [0, 2, 0, 1, 0, 0]), Chord("A7", [x, 0, 2, 0, 2, 0]), Chord("D7", [x, x, 0, 2, 1, 2]),
        Chord("G7", [3, 2, 0, 0, 0, 1]), Chord("C7", [x, 3, 2, 3, 1, 0]), Chord("B7", [x, 2, 1, 2, 0, 2]),
        Chord("Am7", [x, 0, 2, 0, 1, 0]), Chord("Em7", [0, 2, 0, 0, 0, 0]), Chord("Dm7", [x, x, 0, 2, 1, 1]),
        Chord("Cmaj7", [x, 3, 2, 0, 0, 0]), Chord("Asus2", [x, 0, 2, 2, 0, 0]), Chord("Asus4", [x, 0, 2, 2, 3, 0]),
        Chord("Dsus2", [x, x, 0, 2, 3, 0]), Chord("Dsus4", [x, x, 0, 2, 3, 3]), Chord("Esus4", [0, 2, 2, 2, 0, 0]),
        // power chords
        Chord("E5", [0, 2, 2, x, x, x]), Chord("A5", [x, 0, 2, 2, x, x]), Chord("D5", [x, x, 0, 2, 3, x]),
        Chord("G5", [3, 5, 5, x, x, x]), Chord("F5", [1, 3, 3, x, x, x]), Chord("C5", [x, 3, 5, 5, x, x]),
        Chord("B5", [x, 2, 4, 4, x, x]), Chord("F#5", [2, 4, 4, x, x, x]),
        // barre chords
        Chord("F", [1, 3, 3, 2, 1, 1]), Chord("Fm", [1, 3, 3, 1, 1, 1]), Chord("Bm", [x, 2, 4, 4, 3, 2]),
        Chord("B", [x, 2, 4, 4, 4, 2]), Chord("Bb", [x, 1, 3, 3, 3, 1]), Chord("F#m", [2, 4, 4, 2, 2, 2]),
        Chord("F#", [2, 4, 4, 3, 2, 2]), Chord("Gm", [3, 5, 5, 3, 3, 3]), Chord("Cm", [x, 3, 5, 5, 4, 3]),
        Chord("C#m", [x, 4, 6, 6, 5, 4]), Chord("Ab", [4, 6, 6, 5, 4, 4]), Chord("Bm7", [x, 2, 4, 2, 3, 2]),
    ]

    /// Other usual ways to finger the same chord.
    static let alternatives: [String: [[Int]]] = [
        "G": [[3, 2, 0, 0, 3, 3], [3, -1, 0, 0, 0, 3]], "C": [[3, 3, 2, 0, 1, 0]], "Am": [[0, 0, 2, 2, 1, 0]],
        "D": [[-1, 0, 0, 2, 3, 2]], "F": [[-1, -1, 3, 2, 1, 1], [1, 0, 3, 2, 1, 1]], "A": [[-1, 0, 2, 2, 2, -1]],
        "Em": [[0, 2, 2, 0, 3, 0]], "E": [[0, 2, 2, 1, 0, -1]], "Dm": [[-1, 0, 0, 2, 3, 1]],
    ]

    public static func shapes(of c: Chord) -> [[Int]] { [c.frets] + (alternatives[c.name] ?? []) }

    /// What the detector listens for: the book plus the major and minor chords it lacks.
    public static let listening: [Chord] = {
        var list = all
        for pc in 0..<12 {
            for q in ["", "m"] where !all.contains(where: { $0.rootAndQuality.map { $0.root == pc && $0.quality == q } ?? false }) {
                if let c = build(flatNames[pc] + q) { list.append(c) }
            }
        }
        return list
    }()

    static let qualities: [String: [Int]] = [
        "": [0, 4, 7], "maj": [0, 4, 7], "m": [0, 3, 7], "min": [0, 3, 7], "5": [0, 7],
        "7": [0, 4, 7, 10], "m7": [0, 3, 7, 10], "maj7": [0, 4, 7, 11], "mmaj7": [0, 3, 7, 11],
        "6": [0, 4, 7, 9], "m6": [0, 3, 7, 9], "sus2": [0, 2, 7], "sus4": [0, 5, 7], "7sus4": [0, 5, 7, 10],
        "add9": [0, 4, 7, 2], "madd9": [0, 3, 7, 2], "9": [0, 4, 7, 10, 2], "m9": [0, 3, 7, 10, 2],
        "maj9": [0, 4, 7, 11, 2], "dim": [0, 3, 6], "dim7": [0, 3, 6, 9], "m7b5": [0, 3, 6, 10],
        "aug": [0, 4, 8], "6/9": [0, 4, 7, 9, 2],
    ]

    /// Book chord if there is one (any spelling), otherwise a playable shape worked out for it.
    public static func find(_ name: String) -> Chord? {
        guard let p = ChordName(name) else { return nil }
        if p.bass == nil {
            let q = p.quality == "min" ? "m" : p.quality == "maj" ? "" : p.quality
            if let c = all.first(where: { $0.rootAndQuality.map { $0.root == p.root && $0.quality == q } ?? false }) {
                return Chord(name, c.frets)
            }
        }
        return build(name)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var built: [String: Chord?] = [:]

    static func build(_ name: String) -> Chord? {
        lock.lock(); defer { lock.unlock() }
        if let known = built[name] { return known }
        let c = workOut(name)
        built[name] = .some(c)
        return c
    }

    /// The most comfortable shape in the first frets, with the root (or slash bass) lowest.
    private static func workOut(_ name: String) -> Chord? {
        guard let p = ChordName(name), let iv = qualities[p.quality] else { return nil }
        let pcs = iv.map { mod12(p.root + $0) }
        let must = iv.count >= 5 ? zip(pcs, iv).filter { $0.1 != 7 }.map(\.0) : pcs
        let bass = p.bass ?? p.root
        let ok = Set(pcs + [bass])
        let opts = guitarStrings.map { s in [x] + (0...9).filter { ok.contains(mod12(s.midi + $0)) } }
        var best: [Int]?, bestCost = Double.infinity
        var fr = [Int](repeating: x, count: 6)

        func consider() {
            // played strings side by side: mutes only on the bass side (at most 2) or the high E
            guard let first = fr.firstIndex(where: { $0 != x }), let last = fr.lastIndex(where: { $0 != x }),
                  first <= 2, last >= 4, !fr[first...last].contains(x),
                  mod12(guitarStrings[first].midi + fr[first]) == bass else { return }
            let sounding = Set((first...last).map { mod12(guitarStrings[$0].midi + fr[$0]) })
            guard must.allSatisfy(sounding.contains) else { return }
            let pressed = fr.filter { $0 > 0 }
            let lo = pressed.min() ?? 0, span = (pressed.max() ?? 0) - lo
            let atLo = pressed.filter { $0 == lo }.count
            guard span <= 3, pressed.count - max(0, atLo - 1) <= 4 else { return }
            let cost = Double(pressed.reduce(0, +) + span * 2) + Double(first) * 1.5 + Double((5 - last) * 4)
                + (atLo > 1 ? 2 : 0) + (lo > 4 ? 4 : 0)
            if cost < bestCost { bestCost = cost; best = fr }
        }
        func walk(_ i: Int) {
            if i == 6 { return consider() }
            for f in opts[i] { fr[i] = f; walk(i + 1) }
        }
        walk(0)
        return best.map { Chord(name, $0) }
    }
}
