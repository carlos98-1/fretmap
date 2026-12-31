import AppKit
import FretmapCore

/// Draws the overlay to a picture file with sample data.
@MainActor
enum Snapshot {
    static func write(to path: String) -> Bool {
        Look.registerFont()
        guard Look.font(11).fontName == "DejaVuSansMono" else { print("font missing"); return false }
        let view = OverlayView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        view.hands = [hand(at: CGPoint(x: 0.3, y: 0.35)), hand(at: CGPoint(x: 0.68, y: 0.3))]
        view.status = "hands 2  30 fps"
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(white: 0.75, alpha: 1).setFill(); view.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }

    private static func hand(at c: CGPoint) -> Hand {
        var h = Hand()
        h.wrist = .init(at: c, certainty: 1)
        for (i, f) in Finger.allCases.enumerated() {
            let angle: CGFloat = .pi * (0.85 - 0.15 * CGFloat(i))
            let reach = CGVector(dx: cos(angle) * 0.045, dy: sin(angle) * 0.08)
            h.fingers[f] = (1...4).map { k in
                .init(at: CGPoint(x: c.x + reach.dx * CGFloat(k), y: c.y + reach.dy * CGFloat(k)), certainty: 1)
            }
        }
        return h
    }
}
