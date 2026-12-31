// Chord recognition. Ported from Guitar Coach (js/audio.js), MIT.
//
// A guitar shape is a fixed set of notes WITH their octaves, so the sound is compared with the
// "comb" each shape makes: every string's note plus its harmonics, one value per semitone.
import Foundation

public enum Strictness: String, CaseIterable, Sendable {
    case strict, normal, easy

    /// Readings in a row a chord must last, at about 30 a second.
    public var hold: Int { limits.hold }

    struct Limits { let score, margin, miss, missPenalty, minLevel: Float; let hold: Int; let mono: Float }
    var limits: Limits {
        switch self {
        case .strict: .init(score: 0.68, margin: 0.03, miss: 0.1, missPenalty: 0.06, minLevel: 0.014, hold: 12, mono: 0.94)
        case .normal: .init(score: 0.62, margin: 0.015, miss: 0.1, missPenalty: 0.05, minLevel: 0.012, hold: 9, mono: 0.96)
        case .easy: .init(score: 0.55, margin: 0.008, miss: 0.06, missPenalty: 0.03, minLevel: 0.007, hold: 5, mono: 0.975)
        }
    }
}

public struct ChordReading: Sendable {
    public struct Match: Sendable { public var chord: Chord; public var score: Float }
    public var level: Float
    /// Best first, one entry per distinct set of notes.
    public var ranked: [Match] = []
    /// Near 1 = a single note, low = a real chord.
    public var mono: Float = 0
    public var tooQuiet = false

    /// The chord, if this moment is clear enough to name one.
    public func chord(_ s: Strictness) -> Chord? {
        guard !tooQuiet, let best = ranked.first else { return nil }
        let L = s.limits, power = best.chord.isPower
        if mono > (power ? 0.985 : L.mono) { return nil }
        let lead = best.score - (ranked.count > 1 ? ranked[1].score : 0)
        return power
            ? (best.score > L.score - 0.1 && lead > L.margin * 2 ? best.chord : nil)
            : (best.score > L.score && lead > L.margin ? best.chord : nil)
    }
}

public final class ChordDetector {
    public static let windowSize = 8192
    private static let m0 = 36, m1 = 100 // semitones analysed: C2 ... D#7

    public var strictness: Strictness
    private let spectrum = Spectrum(size: ChordDetector.windowSize)
    private let sampleRate: Double
    private let binSemi: [Int], binPc: [Int]
    private struct Shape { let comb: [Float], strings: [Int], explains: Set<Int> }
    private let candidates: [(chord: Chord, shapes: [Shape], pcs: Set<Int>)]

    public init(sampleRate: Double, strictness: Strictness = .normal, candidates: [Chord] = ChordBook.listening) {
        self.sampleRate = sampleRate; self.strictness = strictness
        let binHz = sampleRate / Double(Self.windowSize)
        var semi: [Int] = [], pc: [Int] = []
        for k in 0..<Self.windowSize / 2 {
            let f = Double(k) * binHz
            let m = k > 0 ? Int((69 + 12 * log2(f / 440)).rounded()) : -1
            semi.append(m >= Self.m0 && m < Self.m1 ? m - Self.m0 : -1)
            pc.append(f >= 150 && f <= 1600 ? mod12(m) : -1)
        }
        binSemi = semi; binPc = pc
        self.candidates = candidates.map { c in (c, ChordBook.shapes(of: c).map(Self.shape), c.pitchClasses) }
    }

    public func reset() { spectrum.reset() }

    private static func shape(_ frets: [Int]) -> Shape {
        let notes = frets.enumerated().filter { $0.element >= 0 }.map { guitarStrings[$0.offset].midi + $0.element }
        var explains = Set<Int>()
        for n in notes { for h in 1...6 { explains.insert(Int((Double(n) + 12 * log2(Double(h))).rounded())) } }
        return Shape(comb: comb(frets), strings: notes, explains: explains)
    }

    private static func comb(_ frets: [Int]) -> [Float] {
        var t = [Double](repeating: 0, count: m1 - m0)
        for (i, f) in frets.enumerated() where f >= 0 {
            for h in 1...6 {
                let mm = Int((Double(guitarStrings[i].midi + f) + 12 * log2(Double(h))).rounded())
                if mm < m1 { t[mm - m0] += 1 / pow(Double(h), 1.5) }
            }
        }
        t = t.map { $0.squareRoot() }
        let n = t.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return t.map { Float($0 / (n > 0 ? n : 1)) }
    }

    /// `samples` is the latest `windowSize` samples, oldest first.
    public func read(_ samples: [Float]) -> ChordReading {
        let level = rms(samples[...])
        spectrum.process(samples)
        let L = strictness.limits
        if level < L.minLevel { return ChordReading(level: level, tooQuiet: true) }

        var semis = [Float](repeating: 0, count: Self.m1 - Self.m0), chroma = [Float](repeating: 0, count: 12)
        var lo = Int.max, hi = 0
        for (k, m) in spectrum.magnitude.enumerated() {
            let e = m * m
            if binSemi[k] >= 0 { semis[binSemi[k]] += e }
            if binPc[k] >= 0 { chroma[binPc[k]] += e; lo = min(lo, k); hi = k }
        }
        // fourth root of the energy: quiet strings still count next to a loud one
        semis = semis.map { $0.squareRoot().squareRoot() }
        let n = semis.reduce(0) { $0 + $1 * $1 }.squareRoot()
        if n > 0 { semis = semis.map { $0 / n } }
        let top = chroma.max() ?? 0
        if top > 0 { chroma = chroma.map { $0 / top } }

        let peaks = peakLevels(), genuine = genuineNotes(peaks)
        var bySet: [Set<Int>: ChordReading.Match] = [:]
        for c in candidates {
            var s = c.shapes.map { shape in
                zip(semis, shape.comb).reduce(Float(0)) { $0 + $1.0 * $1.1 } - misfit(shape, peaks)
            }.max() ?? 0
            // the strings that really sound are exactly this chord's notes
            if genuine == c.pcs { s += c.chord.isPower ? 0.14 : 0.05 }
            // a chord note that is clearly missing costs points (tells Am from Am7)
            s -= L.missPenalty * Float(c.pcs.filter { chroma[$0] < L.miss }.count)
            if s > (bySet[c.pcs]?.score ?? -1) { bySet[c.pcs] = .init(chord: c.chord, score: s) }
        }
        return ChordReading(level: level, ranked: bySet.values.sorted { $0.score > $1.score }, 
                            mono: genuine.count >= 2 ? min(0.9, monoScore(lo, hi)) : monoScore(lo, hi))
    }

    // Added to Guitar Coach's method, which mixes up E5 with E, or Em7 with Em: overtones of a
    // power chord imitate the third, but the third string's own note isn't there.

    /// Loudness in dB below the loudest peak for each semitone that has a clear peak.
    private func peakLevels() -> [Int: Float] {
        let mag = spectrum.magnitude, binHz = sampleRate / Double(Self.windowSize)
        let from = Int(70 / binHz), to = min(mag.count - 2, Int(1400 / binHz))
        var out: [Int: Float] = [:], top: Float = 1e-9
        for k in from...to where mag[k] > mag[k - 1] && mag[k] >= mag[k + 1] {
            let a = log(max(mag[k - 1], 1e-9)), b = log(max(mag[k], 1e-9)), c = log(max(mag[k + 1], 1e-9))
            let den = 2 * (a - 2 * b + c), d = den == 0 ? 0 : (a - c) / den
            let m = Int((69 + 12 * log2((Double(k) + Double(d)) * binHz / 440)).rounded())
            out[m] = max(out[m] ?? 0, mag[k]); top = max(top, mag[k])
        }
        return out.mapValues { 20 * log10($0 / top) }
    }

    /// Note names that must come from a string of their own, not from a lower string's overtones.
    private func genuineNotes(_ peaks: [Int: Float]) -> Set<Int> {
        var found: [Int] = []
        for m in peaks.keys.sorted() where m >= 39 && m <= 72 && peaks[m]! > -25 {
            let overtone = found.contains { low in [12, 19, 24, 28, 31, 34, 36].contains(m - low) }
            if !overtone { found.append(m) }
        }
        return Set(found.map(mod12))
    }

    private func misfit(_ s: Shape, _ peaks: [Int: Float]) -> Float {
        func level(_ m: Int) -> Float { peaks[m] ?? -90 }
        var cost: Float = 0
        for m in s.strings {
            // small microphones barely hear the lowest notes, so their octave counts instead
            let v = m < 48 ? max(level(m), level(m + 12)) : level(m)
            if v < -28 { cost += 0.04 * min(1, (-28 - v) / 10) }
        }
        for (m, v) in peaks where m < 64 && v > -22 && !s.explains.contains(m) { cost += 0.05 * min(1, (v + 22) / 8) }
        return min(cost, 0.2)
    }

    /// How much of the sound one note and its harmonics explain.
    private func monoScore(_ lo: Int, _ hi: Int) -> Float {
        let mag = spectrum.magnitude
        guard lo > 0, hi > lo + 1 else { return 1 }
        let binHz = Float(sampleRate) / Float(Self.windowSize)
        let db = (0..<mag.count).map { 20 * log10(max(mag[$0], 1e-9)) }
        let top = db[lo...hi].max() ?? 0
        var peaks: [(f: Float, e: Float)] = []
        for k in lo + 1..<hi where db[k] >= top - 30 && db[k] >= db[k - 1] && db[k] >= db[k + 1] {
            let den = 2 * (db[k - 1] - 2 * db[k] + db[k + 1])
            let d = den == 0 ? 0 : (db[k - 1] - db[k + 1]) / den
            let f = (Float(k) + max(-0.5, min(0.5, d))) * binHz, e = pow(10, db[k] / 10)
            if let i = peaks.firstIndex(where: { abs($0.f - f) / f < 0.02 }) {
                if e > peaks[i].e { peaks[i] = (f, e) }
            } else { peaks.append((f, e)) }
        }
        guard peaks.count >= 2 else { return 1 }
        let P = peaks.sorted { $0.e > $1.e }.prefix(10)
        let total = P.reduce(0) { $0 + $1.e }
        let low = P.filter { $0.e > P[0].e * 0.1 }.map(\.f).min()!
        var best: Float = 0
        for div: Float in [1, 2, 3] {
            let f0 = low / div
            if f0 < 78 { continue }
            var ex: Float = 0
            for p in P {
                let n = (p.f / f0).rounded()
                if n >= 1, abs(p.f - n * f0) / p.f < 0.025 { ex += p.e }
            }
            best = max(best, ex / total)
        }
        return best
    }
}

/// Only lets a chord through once it has held, so the label doesn't flicker.
public struct ChordHold: Sendable {
    public private(set) var current: Chord?
    private var candidate: Set<Int>?, run = 0
    public init() {}

    /// Returns a chord only at the moment it changes.
    public mutating func feed(_ c: Chord?, needed: Int) -> Chord? {
        guard let c else { run = max(0, run - 1); return nil }
        if c.pitchClasses == candidate { run += 1 } else { candidate = c.pitchClasses; run = 1 }
        guard run >= needed, current?.pitchClasses != c.pitchClasses else { return nil }
        current = c
        return c
    }
    public mutating func clear() { self = .init() }
}
