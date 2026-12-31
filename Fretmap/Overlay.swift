import AppKit
import FretmapCore

/// A see-through window that sits on Photo Booth and lets every click pass to it,
/// except while the neck is being marked.
@MainActor
final class OverlayPanel: NSPanel {
    let overlay = OverlayView()
    private(set) var calibration: CalibrationView?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .floating
        hidesOnDeactivate = false
        animationBehavior = .none
        // follow Photo Booth into full screen and other spaces
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        contentView = overlay
    }
    override var canBecomeKey: Bool { calibration != nil }

    func beginMarking(on still: Still, _ done: @escaping (NeckGeometry?) -> Void) {
        endMarking()
        let v = CalibrationView(still: still, frame: overlay.bounds) { [weak self] neck in
            self?.endMarking()
            done(neck)
        }
        calibration = v
        overlay.addSubview(v)
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        makeKeyAndOrderFront(nil)
        makeFirstResponder(v)
    }
    func endMarking() {
        calibration?.removeFromSuperview()
        calibration = nil
        ignoresMouseEvents = true
        if isKeyWindow { resignKey() }
    }
}

@MainActor
final class OverlayView: NSView {
    enum Layer: String, CaseIterable { case hands = "Hands", guitar = "Guitar", map = "Chord Map" }

    var switchedOff: Set<Layer> = [] { didSet { needsDisplay = true } }
    var sight = Sight() { didSet { needsDisplay = true } }
    var music = Session.Music() { didSet { needsDisplay = true } }
    /// Something the player has to do. Replaces the labels while set.
    var message: String? { didSet { if message != oldValue { needsDisplay = true } } }
    /// A smaller remark that leaves the labels in place.
    var remark: String? { didSet { if remark != oldValue { needsDisplay = true } } }

    // Photo Booth's title bar and buttons
    private let top: CGFloat = 40, bottom: CGFloat = 86
    private var mapOnTop = true

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 100, bounds.height > 100 else { return }
        if let message {
            Look.box(message, at: NSPoint(x: 16, y: bounds.midY), size: 12, maxWidth: max(120, bounds.width - 50))
            return
        }
        if !switchedOff.contains(.guitar) { drawGuitar() }
        if !switchedOff.contains(.hands) { drawHands() }
        if !switchedOff.contains(.map) { NodeMap.draw(music, in: mapArea()) }
        if let remark { Look.box(remark, at: NSPoint(x: 16, y: bottom - 20), size: 11, maxWidth: bounds.width - 50) }
    }

    private func place(_ p: Point) -> NSPoint {
        NSPoint(p, in: sight.size, on: bounds.size)
    }
    private func place(_ j: Hand.Joint) -> NSPoint { NSPoint(x: j.at.x * bounds.width, y: j.at.y * bounds.height) }

    /// The half of the picture further from the neck.
    private func mapArea() -> NSRect {
        if case .found(let n) = sight.neck {
            // only change sides when it is clear, so the map doesn't jump about
            let y = place(n.image(along: 0.25, across: 0.5)).y / bounds.height
            if y > 0.58 { mapOnTop = false } else if y < 0.42 { mapOnTop = true }
        }
        let h = max(60, (bounds.height - top - bottom) * 0.48)
        return NSRect(x: 16, y: mapOnTop ? bounds.height - top - h : bottom, width: bounds.width - 32, height: h)
    }

    private func drawGuitar() {
        switch sight.neck {
        case .unmarked:
            Look.box("neck not marked: guitar icon in the menu bar > Mark Neck", at: NSPoint(x: 16, y: bottom), size: 11, maxWidth: bounds.width - 50)
        case .searching(let n):
            var ring = n.outline().map(place); ring.append(ring[0])
            Look.wire(ring)
            let p = place(n.image(along: 0.25, across: 0.5))
            Look.box("hold the neck here", at: NSPoint(x: p.x - 60, y: p.y - 8))
        case .found(let n):
            var ring = n.outline().map(place); ring.append(ring[0])
            Look.wire(ring)
            for f in 1...12 {
                let u = NeckGeometry.along(fret: f)
                Look.wire([place(n.image(along: u, across: 0)), place(n.image(along: u, across: 1))])
            }
            for f in [1, 3, 5, 7, 9, 12] {
                small("\(f)", at: place(n.image(along: (NeckGeometry.along(fret: f - 1) + NeckGeometry.along(fret: f)) / 2, across: 1.45)))
            }
            for (i, s) in guitarStrings.enumerated() { small(s.name, at: place(n.image(along: -0.035, across: Double(i) / 5))) }
            let nut = place(n.image(along: 0, across: -0.7))
            Look.box("nut", at: NSPoint(x: nut.x - 14, y: nut.y - 8), size: 10)
            let end = place(n.image(along: 0.5, across: -0.7))
            Look.box("12th fret", at: NSPoint(x: end.x - 30, y: end.y - 8), size: 10)
        }
    }
    private func small(_ t: String, at p: NSPoint) {
        let s = Look.size(t, 9), r = NSRect(x: p.x - s.width / 2 - 2, y: p.y - s.height / 2, width: s.width + 4, height: s.height)
        NSColor.white.withAlphaComponent(0.85).setFill(); r.fill()
        Look.text(t, 9, in: r, centred: true)
    }

    private func drawHands() {
        for (i, hand) in sight.hands.enumerated() {
            for f in Finger.allCases {
                guard let joints = hand.fingers[f], !joints.isEmpty else { continue }
                Look.wire(((hand.wrist.map { [$0] } ?? []) + joints).map(place))
            }
            if i == sight.frettingHand { drawFrettingTags(hand) } else { drawTipNames(hand) }
            for f in Finger.allCases {
                guard let tip = hand.fingers[f]?.last else { continue }
                let p = place(tip), r = NSRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)
                NSColor.white.setFill(); NSBezierPath(ovalIn: r).fill()
                Look.ring(r, filled: false)
            }
            if sight.frettingHand != nil, let w = hand.wrist {
                let p = place(w)
                Look.box(i == sight.frettingHand ? "fretting hand" : "plucking hand", at: NSPoint(x: p.x - 45, y: p.y - 24), size: 10)
            }
        }
    }

    private func drawTipNames(_ hand: Hand) {
        for f in Finger.allCases {
            guard let tip = hand.fingers[f]?.last else { continue }
            let p = place(tip)
            Look.box(f.rawValue, at: NSPoint(x: p.x + 7, y: p.y + 4), size: 10)
        }
    }

    /// Fingers on a chord are close together, so their tags stand in a column with a line to each.
    private func drawFrettingTags(_ hand: Hand) {
        var tags = sight.fingers.compactMap { f -> (text: String, tip: NSPoint)? in
            guard f.position.fret > 0, let tip = hand.tip(f.finger) else { return nil }
            let string = guitarStrings[f.position.string].name + (f.position.stringCertainty < 0.35 || f.certainty < 0.5 ? "?" : "")
            return ("\(f.finger.rawValue)  \(string)  fret \(f.position.fret)", place(tip))
        }
        guard !tags.isEmpty else { return }
        tags.sort { $0.tip.y > $1.tip.y }
        let width = tags.map { Look.size($0.text, 10).width + 10 }.max()!, pitch: CGFloat = 20
        let right = tags.map(\.tip.x).max()! + 36, left = tags.map(\.tip.x).min()! - 36 - width
        var toRight = right + width < bounds.width - 8
        var x = toRight ? right : max(8, left)
        // beside the nut if there is room, so the frets stay visible
        if case .found(let n) = sight.neck {
            let nut = place(n.image(along: 0, across: 0.5)).x, away = nut - place(n.image(along: 0.5, across: 0.5)).x
            if away < 0, nut - 48 - width > 8 { x = nut - 48 - width; toRight = false }
            if away > 0, nut + 48 + width < bounds.width - 8 { x = nut + 48; toRight = true }
        }
        let middle = tags.map(\.tip.y).reduce(0, +) / CGFloat(tags.count)
        let start = min(bounds.height - top - 20, max(bottom + pitch * CGFloat(tags.count), middle + pitch * CGFloat(tags.count) / 2))
        for (i, t) in tags.enumerated() {
            let y = start - pitch * CGFloat(i + 1)
            Look.wire([t.tip, NSPoint(x: toRight ? x : x + width, y: y + 8)])
            Look.box(t.text, at: NSPoint(x: x, y: y), size: 10)
        }
    }
}
