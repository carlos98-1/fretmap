import AppKit
import CoreText

/// The patch-diagram look: white boxes, thin black lines, small monospaced text.
enum Look {
    static let line: CGFloat = 1

    static func registerFont() {
        if let url = Bundle.main.url(forResource: "DejaVuSansMono", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
    static func font(_ size: CGFloat) -> NSFont {
        NSFont(name: "DejaVuSansMono", size: size) ?? NSFont(name: "Menlo", size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// A labelled box with little connector tabs, like the reference. Returns its frame.
    @discardableResult
    static func box(_ text: String, at origin: NSPoint, size: CGFloat = 11, circle: Bool? = nil, maxWidth: CGFloat = 2000) -> NSRect {
        let attributes: [NSAttributedString.Key: Any] = [.font: font(size), .foregroundColor: NSColor.black]
        let label = NSAttributedString(string: text, attributes: attributes)
        let t = label.boundingRect(with: NSSize(width: maxWidth, height: 1000), options: [.usesLineFragmentOrigin])
        let pad: CGFloat = 5, dot: CGFloat = circle == nil ? 0 : size + 5
        let frame = NSRect(x: origin.x, y: origin.y, width: ceil(t.width) + pad * 2 + dot, height: ceil(t.height) + 5).integral
        NSColor.white.setFill(); frame.fill()
        NSColor.black.setStroke()
        let edge = NSBezierPath(rect: frame.insetBy(dx: 0.5, dy: 0.5)); edge.lineWidth = line; edge.stroke()
        NSColor.black.setFill()
        NSRect(x: frame.minX, y: frame.maxY - 2, width: 6, height: 2).fill()
        NSRect(x: frame.minX, y: frame.minY, width: 6, height: 2).fill()
        if let circle {
            let ring = NSBezierPath(ovalIn: NSRect(x: frame.minX + pad, y: frame.midY - size / 2, width: size, height: size).insetBy(dx: 0.5, dy: 0.5))
            ring.lineWidth = line; ring.stroke()
            if circle { ring.fill() }
        }
        label.draw(with: NSRect(x: frame.minX + pad + dot, y: frame.minY + 2.5, width: ceil(t.width) + 1, height: ceil(t.height)), options: [.usesLineFragmentOrigin])
        return frame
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
