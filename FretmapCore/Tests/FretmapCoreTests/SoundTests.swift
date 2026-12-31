import XCTest
@testable import FretmapCore

struct Noise: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
}

/// Plucked strings (Karplus-Strong), the same way Guitar Coach plays its chords.
func strum(_ frets: [Int], seconds: Double = 0.8, rate: Double = 48000, gap: Double = 0.03, soft: Int = 6,
           volume: Float = 0.15, noise: Float = 0, seed: UInt64 = 7) -> [Float] {
    var rng = Noise(s: seed)
    var out = [Float](repeating: 0, count: Int(seconds * rate))
    var k = 0
    for (i, f) in frets.enumerated() where f >= 0 {
        let hz = 440 * pow(2, Double(guitarStrings[i].midi + f - 69) / 12)
        // read a fine ring with interpolation so high notes are in tune
        let period = rate / hz - 0.5, n = Int(period), frac = Float(period - Double(n))
        var line = (0...n).map { _ in Float.random(in: -1...1, using: &rng) }
        // a finger or pick excites high harmonics far less than raw noise does
        for _ in 0..<soft * n / 100 { let l = line; for j in line.indices { line[j] = 0.25 * l[(j + n) % (n + 1)] + 0.5 * l[j] + 0.25 * l[(j + 1) % (n + 1)] } }
        let peak = line.map(abs).max()!; for j in line.indices { line[j] /= peak }
        var p = 0, start = Int(Double(k) * gap * rate), prev: Float = 0
        while start < out.count {
            let len = line.count
            let a = line[(p + 1) % len], b = line[p] // delays n and n+1
            let v = a * (1 - frac) + b * frac
            let y = 0.4985 * (v + prev); prev = v
            line[p] = y; p = (p + 1) % len
            out[start] += y * volume; start += 1
        }
        k += 1
    }
    if noise > 0 { for i in out.indices { out[i] += Float.random(in: -noise...noise, using: &rng) } }
    return out
}

func listen(_ audio: [Float], _ d: ChordDetector) -> ChordReading {
    d.reset()
    var r: ChordReading!
    let n = ChordDetector.windowSize
    var end = n + 9000
    while end <= audio.count { r = d.read(Array(audio[end - n..<end])); end += 1600 }
    return r
}

final class SoundTests: XCTestCase {
    /// Every chord in the book, three different plucks each.
    func testEveryBookChord() {
        let d = ChordDetector(sampleRate: 48000)
        var wrong: [String] = [], silent: [String] = []
        for c in ChordBook.all { for seed: UInt64 in [7, 11, 29] {
            let r = listen(strum(c.frets, noise: 0.002, seed: seed), d)
            if let got = r.chord(.normal) { if got.pitchClasses != c.pitchClasses { wrong.append("\(c.name)->\(got.name)") } }
            else { silent.append("\(c.name) (\(r.ranked.prefix(2).map { "\($0.chord.name) \($0.score)" }) \(r.mono))") }
        } }
        print("wrong:", wrong, "no answer:", silent)
        XCTAssertLessThanOrEqual(wrong.count, 1, "\(wrong)")
        XCTAssertLessThanOrEqual(silent.count, 8, "\(silent)")
    }

    func testNeverNamesAWrongChordForTheOpenOnes() {
        let d = ChordDetector(sampleRate: 44100)
        for name in ["Em", "Am", "C", "G", "D", "E", "A", "Dm", "F"] {
            for seed: UInt64 in [3, 11, 29] {
                let c = ChordBook.find(name)!
                let r = listen(strum(c.frets, rate: 44100, noise: 0.004, seed: seed), d)
                if let got = r.chord(.normal) { XCTAssertEqual(got.pitchClasses, c.pitchClasses, "\(name) heard as \(got.name)") }
                XCTAssertEqual(r.ranked[0].chord.pitchClasses, c.pitchClasses, name)
            }
        }
    }

    func testSilenceAndNoiseAreNotChords() {
        let d = ChordDetector(sampleRate: 48000)
        XCTAssertTrue(listen([Float](repeating: 0, count: 40000), d).tooQuiet)
        var rng = Noise(s: 5)
        let hiss = (0..<40000).map { _ in Float.random(in: -0.1...0.1, using: &rng) }
        XCTAssertNil(listen(hiss, d).chord(.normal))
    }

    func testSingleStringIsNotAChord() {
        let d = ChordDetector(sampleRate: 48000)
        for s in 0..<6 {
            var f = [Int](repeating: -1, count: 6); f[s] = 2
            XCTAssertNil(listen(strum(f, volume: 0.4), d).chord(.normal), "string \(s)")
        }
    }

    func testPitchOfEveryOpenString() {
        for (i, s) in guitarStrings.enumerated() {
            var f = [Int](repeating: -1, count: 6); f[i] = 0
            let a = strum(f, volume: 0.4)
            let hz = detectPitch(Array(a[12000..<16096]), sampleRate: 48000)
            XCTAssertEqual(hz.map { Note(frequency: $0).midi }, s.midi, s.name)
        }
        XCTAssertNil(detectPitch([Float](repeating: 0, count: 4096), sampleRate: 48000))
        XCTAssertEqual(Note(frequency: 82.41).octave, 2)
    }

    func testCountsPlucks() {
        var audio = [Float](repeating: 0, count: 9600)
        for i in 0..<5 { audio += strum([-1, 0, -1, -1, -1, -1], seconds: 0.4, volume: 0.4, noise: 0.002, seed: UInt64(i + 2)) }
        let p = PluckDetector(sampleRate: 48000)
        var n = 0, i = 0
        while i < audio.count { n += p.feed(Array(audio[i..<min(i + 1000, audio.count)])); i += 1000 }
        XCTAssertEqual(n, 5)
        XCTAssertEqual(PluckDetector(sampleRate: 48000).feed([Float](repeating: 0, count: 48000)), 0)
    }

    func testHoldNeedsSteadyChord() {
        var h = ChordHold()
        let c = ChordBook.find("C")!, g = ChordBook.find("G")!
        XCTAssertNil(h.feed(c, needed: 3)); XCTAssertNil(h.feed(g, needed: 3))
        XCTAssertNil(h.feed(c, needed: 3)); XCTAssertNil(h.feed(c, needed: 3))
        XCTAssertEqual(h.feed(c, needed: 3)?.name, "C")
        XCTAssertNil(h.feed(c, needed: 3), "only reports changes")
    }

    func testFasterThanRealTime() {
        let d = ChordDetector(sampleRate: 48000), a = Array(strum([0, 2, 2, 0, 0, 0])[0..<8192])
        let t = Date(); for _ in 0..<20 { _ = d.read(a) }
        print("chord read ms (debug build):", Date().timeIntervalSince(t) * 50)
    }
}
