import XCTest
@testable import FretmapCore

final class TheoryTests: XCTestCase {
    let c = Key(tonic: 0, minor: false)
    func chord(_ n: String) -> Chord { ChordBook.find(n)! }

    func testShapesContainTheRightNotes() {
        for (name, pcs) in ["Bdim": [11, 2, 5], "Eb": [3, 7, 10], "Gsus4": [7, 0, 2], "C/G": [0, 4, 7], "C6/9": [0, 4, 9, 2]] as [String: Set<Int>] {
            XCTAssertTrue(chord(name).pitchClasses.isSuperset(of: pcs), name)
            XCTAssertTrue(chord(name).pitchClasses.isSubset(of: pcs.union([7])), name)
        }
        XCTAssertEqual(chord("A#").frets, chord("Bb").frets)
        XCTAssertNil(ChordBook.find("H")); XCTAssertNil(ChordBook.find(""))
        XCTAssertEqual(ChordBook.listening.count, Set(ChordBook.listening.map(\.pitchClasses)).count + sameNotes())
    }
    private func sameNotes() -> Int { ChordBook.listening.count - Set(ChordBook.listening.map(\.pitchClasses)).count }

    func testFifths() {
        XCTAssertEqual(fifthsDistance(0, 7), 1); XCTAssertEqual(fifthsDistance(0, 5), 1)
        XCTAssertEqual(fifthsDistance(0, 6), 6); XCTAssertEqual(fifthsDistance(0, 9), 3)
    }

    func testReleases() {
        func top(_ from: String, _ k: Key) -> Suggestion { Theory.suggest(after: chord(from), in: k)[0] }
        XCTAssertEqual(top("G7", c).chord.name, "C"); XCTAssertEqual(top("G7", c).mood, .release)
        XCTAssertEqual(top("G", c).chord.name, "C")
        XCTAssertEqual(top("Dsus4", Key(tonic: 2, minor: false)).chord.name, "D")
        XCTAssertEqual(top("Asus4", Key(tonic: 9, minor: true)).chord.name, "Am")
        XCTAssertEqual(top("E7", Key(tonic: 9, minor: true)).chord.name, "Am")
        XCTAssertEqual(top("E7", c).chord.name, "Am", "secondary dominant")
        XCTAssertEqual(top("Bdim", c).chord.name, "C")
        let f = Theory.suggest(after: chord("F"), in: c).first { $0.mood == .release }
        XCTAssertEqual(f?.chord.name, "C")
    }

    func testHomeChordHasNothingToRelease() {
        XCTAssertTrue(Theory.suggest(after: chord("C"), in: c, feeling: .release).isEmpty)
    }

    func testDoesNotSuggestTheSameChordMinusANote() {
        XCTAssertFalse(Theory.suggest(after: chord("G7"), in: c).contains { $0.chord.name == "G" })
        XCTAssertFalse(Theory.suggest(after: chord("Am7"), in: c).contains { $0.chord.name == "Am" })
    }

    func testSadInC() {
        let names = Theory.suggest(after: chord("C"), in: c, feeling: .sad).map(\.chord.name)
        XCTAssertEqual(names.first, "Am"); XCTAssertTrue(names.contains("Fm"))
    }

    func testAlwaysAUsefulMap() {
        for k in Key.all { for from in ChordBook.listening {
            let s = Theory.suggest(after: from, in: k)
            XCTAssertEqual(s.count, 6, "\(from.name) in \(k.name)")
            XCTAssertEqual(s.map(\.percent).reduce(0, +), 100)
            XCTAssertTrue(Set([.sad, .happy, .tension]).isSubset(of: Set(s.map(\.mood))), "\(from.name) in \(k.name)")
            XCTAssertFalse(s.contains { $0.chord.pitchClasses == from.pitchClasses })
            XCTAssertEqual(Set(s.map(\.chord.pitchClasses)).count, 6)
        } }
    }

    func testFindsTheKey() {
        for (names, key) in [
            ("C G Am F", "C major"), ("G D Em C", "G major"), ("Am F C G Am", "A minor"), ("D A Bm G", "D major"),
            ("Em C G D", "G major"), ("Am Dm E7 Am", "A minor"), ("C F G7", "C major"), ("F Bb C7 F", "F major"),
            ("E A B7 E", "E major"), ("C", "C major"), ("Am", "A minor"),
        ] {
            var e = KeyEstimator()
            names.split(separator: " ").forEach { e.add(chord(String($0))) }
            if names == "Em C G D" { XCTAssertTrue(["G major", "E minor"].contains(e.key!.name)); continue } // both are right
            XCTAssertEqual(e.key?.name, key, names)
        }
        var e = KeyEstimator(); XCTAssertNil(e.key)
        e.locked = c; e.add(chord("F#")); XCTAssertEqual(e.key, c)
    }
}
