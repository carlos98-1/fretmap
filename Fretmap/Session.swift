import FretmapCore
import Foundation

/// Joins hands and sound: what is being played, and what could come next.
@MainActor
final class Session {
    /// What the overlay shows.
    struct Music {
        var chord: Chord?
        var ringing = false
        var key: Key?
        var next: [Suggestion] = []
        /// Said beside the map, such as why Release shows something else.
        var hint: String?
        var note: String?
        var strum: StrumDirection?
    }

    private(set) var music = Music()
    var onChange: (() -> Void)?

    var feeling: Mood? { didSet { save(); suggest() } }
    var lockedKey: Key? { didSet { keys.locked = lockedKey; save(); suggest() } }
    var strictness: Strictness { didSet { save() } }

    private var keys = KeyEstimator()
    private var hold = ChordHold()
    private var motion = StrumMotion()
    private var fingers: [FingerOnNeck] = [], fingersSeen = 0.0
    private var noteUntil = 0.0, strumUntil = 0.0, noteRun = 0, lastNote: Int?
    private var pluck: Double?
    private let store = UserDefaults.standard

    init() {
        feeling = store.string(forKey: "feeling").flatMap(Mood.init(rawValue:))
        strictness = store.string(forKey: "strictness").flatMap(Strictness.init(rawValue:)) ?? .normal
        if let k = store.object(forKey: "key") as? Int, Key.all.indices.contains(k) { lockedKey = Key.all[k] }
        keys.locked = lockedKey
    }

    func see(_ s: Sight) {
        if !s.fingers.isEmpty { fingers = s.fingers; fingersSeen = s.time }
        // the hand that isn't on the neck does the plucking
        if let f = s.frettingHand, let other = s.hands.indices.first(where: { $0 != f }), let wrist = s.hands[other].wrist {
            motion.add(time: s.time, height: Double(wrist.at.y * s.size.height), handSize: s.hands[other].palm(in: s.size))
        }
        // sound arrives a little before the picture of the same moment, so wait for the hand
        if let p = pluck, s.time - p > 0.1 {
            pluck = nil
            if let d = motion.direction(at: p) { music.strum = d; strumUntil = s.time + 0.35 }
        }
        if s.time > strumUntil { music.strum = nil }
        if s.time > noteUntil { music.note = nil }
    }

    func hear(_ h: Heard) {
        if h.plucked { pluck = h.time }
        // old finger places say nothing about a new sound
        let hand = h.time - fingersSeen < 0.4 ? fingers : []
        let reading = Fusion.combine(h.reading, fingers: hand)
        let heard = reading.chord(strictness)
        if let new = hold.feed(heard, needed: strictness.hold) {
            music.chord = new
            keys.add(new)
            suggest()
        }
        music.ringing = heard != nil && heard?.pitchClasses == music.chord?.pitchClasses

        noteRun = h.note != nil && h.note?.midi == lastNote ? noteRun + 1 : 0
        lastNote = h.note?.midi
        if let n = h.note, noteRun >= 2 { music.note = "\(n.name)\(n.octave)"; noteUntil = h.time + 0.8 }
        if heard != nil { music.note = nil }
        onChange?()
    }

    /// Start a new song: forget the chords so far.
    func startOver() {
        keys.clear(); hold.clear()
        music = Music()
        onChange?()
    }

    private func suggest() {
        music.key = keys.key
        music.hint = nil
        guard let chord = music.chord, let key = keys.key else { music.next = []; onChange?(); return }
        music.next = Theory.suggest(after: chord, in: key, feeling: feeling)
        if feeling == .release, music.next.isEmpty {
            music.next = Theory.suggest(after: chord, in: key, feeling: .tension)
            music.hint = "nothing to release yet: play one of these first"
        }
        onChange?()
    }

    private func save() {
        store.set(feeling?.rawValue, forKey: "feeling")
        store.set(strictness.rawValue, forKey: "strictness")
        if let k = lockedKey, let i = Key.all.firstIndex(of: k) { store.set(i, forKey: "key") } else { store.removeObject(forKey: "key") }
    }
}
