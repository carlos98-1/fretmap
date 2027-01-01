import AppKit
import CoreText

/// The patch-diagram look: white boxes, thin black lines, small monospaced text.
enum Look {
    static let line: CGFloat = 1

    /// The app icon in one colour: a chord diagram with its dots joined up. macOS tints it to suit the menu bar.
    static let menuIcon: NSImage = {
        let i = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill(); NSColor.black.setStroke()
            NSRect(x: 2, y: 14, width: 14, height: 2).fill()
            NSColor.black.withAlphaComponent(0.4).setFill()
            for x in [2, 6, 11, 15] { NSRect(x: x, y: 2, width: 1, height: 12).fill(using: .sourceOver) }
            NSColor.black.setFill()
            let dots = [NSPoint(x: 2.5, y: 4.5), NSPoint(x: 6.5, y: 7.5), NSPoint(x: 15, y: 11)]
            let path = NSBezierPath(); path.lineWidth = 1.2
            path.move(to: dots[0]); dots.dropFirst().forEach { path.line(to: $0) }; path.stroke()
            for d in dots { NSBezierPath(ovalIn: NSRect(x: d.x - 2, y: d.y - 2, width: 4, height: 4)).fill() }
            return true
        }
        i.isTemplate = true
        i.accessibilityDescription = "Fretmap"
        return i
    }()

    static func registerFont() {
        if let url = Bundle.main.url(forResource: "DejaVuSansMono", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
    static func font(_ size: CGFloat) -> NSFont {
        NSFont(name: "DejaVuSansMono", size: size) ?? NSFont(name: "Menlo", size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    static func size(_ t: String, _ size: CGFloat) -> NSSize {
        (t as NSString).size(withAttributes: [.font: font(size)])
    }
    static func text(_ t: String, _ size: CGFloat, at p: NSPoint) {
        (t as NSString).draw(at: p, withAttributes: [.font: font(size), .foregroundColor: NSColor.black])
    }
    static func text(_ t: String, _ size: CGFloat, in r: NSRect, centred: Bool) {
        let s = self.size(t, size)
        text(t, size, at: NSPoint(x: centred ? r.midX - s.width / 2 : r.minX, y: r.midY - s.height / 2))
    }

    /// White box with a black edge and little connector tabs.
    static func frame(_ r: NSRect) {
        NSColor.white.setFill(); r.fill()
        NSColor.black.setStroke()
        let edge = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)); edge.lineWidth = line; edge.stroke()
        NSColor.black.setFill()
        NSRect(x: r.minX, y: r.maxY - 2, width: 6, height: 2).fill()
        NSRect(x: r.minX, y: r.minY, width: 6, height: 2).fill()
    }
    static func ring(_ r: NSRect, filled: Bool) {
        let p = NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5))
        p.lineWidth = line
        NSColor.black.set(); p.stroke()
        if filled { p.fill() }
    }

    /// A labelled box, like the reference. Returns its frame.
    @discardableResult
    static func box(_ t: String, at origin: NSPoint, size: CGFloat = 11, maxWidth: CGFloat = 2000) -> NSRect {
        let label = NSAttributedString(string: t, attributes: [.font: font(size), .foregroundColor: NSColor.black])
        let s = label.boundingRect(with: NSSize(width: maxWidth, height: 1000), options: [.usesLineFragmentOrigin])
        let r = NSRect(x: origin.x, y: origin.y, width: ceil(s.width) + 10, height: ceil(s.height) + 5).integral
        frame(r)
        label.draw(with: NSRect(x: r.minX + 5, y: r.minY + 2.5, width: ceil(s.width) + 1, height: ceil(s.height)), options: [.usesLineFragmentOrigin])
        return r
    }

    /// Black line with a white edge, so it shows on any picture.
    static func wire(_ points: [NSPoint]) {
        guard let first = points.first, points.count > 1 else { return }
        let p = NSBezierPath(); p.move(to: first); points.dropFirst().forEach { p.line(to: $0) }
        p.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.8).setStroke(); p.lineWidth = 3; p.stroke()
        NSColor.black.setStroke(); p.lineWidth = line; p.stroke()
    }
}
