import AppKit
import FretmapCore

/// The frozen picture you click four points on.
@MainActor
final class CalibrationView: NSView {
    private static let steps = [
        "1/4  click the NUT at the LOW E string (the thickest)",
        "2/4  click the NUT at the HIGH E string (the thinnest)",
        "3/4  click the 12TH FRET at the LOW E string (the thickest)",
        "4/4  click the 12TH FRET at the HIGH E string (the thinnest)",
    ]
    private let still: Still, picture: NSImage
    private let done: (NeckGeometry?) -> Void
    private var clicks: [NSPoint] = [], mouse: NSPoint?, complaint: String?

    init(still: Still, frame: NSRect, done: @escaping (NeckGeometry?) -> Void) {
        self.still = still; self.done = done
        picture = NSImage(cgImage: still.picture, size: frame.size)
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func mouseMoved(with event: NSEvent) { mouse = convert(event.locationInWindow, from: nil); needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        add(convert(event.locationInWindow, from: nil))
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: done(nil) // Esc
        case 51: if !clicks.isEmpty { clicks.removeLast(); needsDisplay = true } // Delete
        default: super.keyDown(with: event)
        }
    }

    func add(_ p: NSPoint) {
        complaint = nil
        clicks.append(p)
        needsDisplay = true
        guard clicks.count == 4 else { return }
        let size = CGSize(width: still.gray.width, height: still.gray.height)
        let q = clicks.map { CGPoint(x: $0.x / bounds.width, y: $0.y / bounds.height).inPicture(size) }
        if let neck = NeckGeometry(nutLow: q[0], nutHigh: q[1], fretLow: q[2], fretHigh: q[3]) { done(neck) }
        else { clicks = []; complaint = "those points cross over: low E first each time. try again" }
    }

    override func draw(_ dirtyRect: NSRect) {
        picture.draw(in: bounds)
        if clicks.count >= 2 { Look.wire([clicks[0], clicks[1]]) }
        if clicks.count >= 3 { Look.wire([clicks[0], clicks[2]]) }
        for (i, c) in clicks.enumerated() {
            Look.wire([NSPoint(x: c.x - 7, y: c.y), NSPoint(x: c.x + 7, y: c.y)])
            Look.wire([NSPoint(x: c.x, y: c.y - 7), NSPoint(x: c.x, y: c.y + 7)])
            Look.box("\(i + 1)", at: NSPoint(x: c.x + 8, y: c.y + 6), size: 10)
        }
        if let mouse { magnify(mouse) }
        let y = bounds.height - 70
        Look.box(complaint ?? Self.steps[min(clicks.count, 3)], at: NSPoint(x: 16, y: y), size: 13)
        Look.box("delete = undo   esc = cancel", at: NSPoint(x: 16, y: y - 24), size: 10)
    }

    private func magnify(_ p: NSPoint) {
        let r: CGFloat = 60, zoom: CGFloat = 4
        // beside the pointer, never under it and never off the edge
        let c = NSPoint(x: p.x + 95 + r < bounds.width ? p.x + 95 : p.x - 95, y: min(max(p.y, r + 5), bounds.height - r - 5))
        let circle = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        NSGraphicsContext.saveGraphicsState()
        circle.addClip()
        NSColor.white.setFill(); circle.fill()
        picture.draw(in: NSRect(x: c.x - p.x * zoom, y: c.y - p.y * zoom, width: bounds.width * zoom, height: bounds.height * zoom))
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.setStroke(); circle.lineWidth = 1; circle.stroke()
        Look.wire([NSPoint(x: c.x - 8, y: c.y), NSPoint(x: c.x + 8, y: c.y)])
        Look.wire([NSPoint(x: c.x, y: c.y - 8), NSPoint(x: c.x, y: c.y + 8)])
    }

    /// For the test picture.
    func hover(_ p: NSPoint) { mouse = p; needsDisplay = true }
}
