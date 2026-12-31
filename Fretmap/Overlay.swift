import AppKit
import FretmapCore

/// A see-through window that sits on Photo Booth and lets every click pass to it.
@MainActor
final class OverlayPanel: NSPanel {
    let overlay = OverlayView()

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
    override var canBecomeKey: Bool { false }
}

@MainActor
final class OverlayView: NSView {
    var hands: [Hand] = [] { didSet { needsDisplay = true } }
    var status = "" { didSet { if status != oldValue { needsDisplay = true } } }
    /// Something the player has to do. Replaces the labels while set.
    var message: String? { didSet { if message != oldValue { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        if let message {
            Look.box(message, at: NSPoint(x: 16, y: bounds.midY), size: 12, maxWidth: max(120, bounds.width - 50))
            return
        }
        for hand in hands { draw(hand) }
        if !status.isEmpty { Look.box(status, at: NSPoint(x: 12, y: bounds.maxY - 58), circle: !hands.isEmpty) }
    }

    private func draw(_ hand: Hand) {
        func place(_ j: Hand.Joint) -> NSPoint { NSPoint(x: j.at.x * bounds.width, y: j.at.y * bounds.height) }
        for finger in Finger.allCases {
            guard let joints = hand.fingers[finger], !joints.isEmpty else { continue }
            Look.wire(((hand.wrist.map { [$0] } ?? []) + joints).map(place))
        }
        for finger in Finger.allCases {
            guard let tip = hand.fingers[finger]?.last else { continue }
            let p = place(tip)
            let dot = NSBezierPath(ovalIn: NSRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
            NSColor.white.setFill(); dot.fill()
            NSColor.black.setStroke(); dot.lineWidth = 1; dot.stroke()
            Look.box(finger.rawValue, at: NSPoint(x: p.x + 7, y: p.y + 4), size: 10)
        }
    }
}
