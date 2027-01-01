import AppKit
import FretmapCore

/// Draws the screens to picture files with sample data.
@MainActor
enum Snapshot {
    private static let size = NSSize(width: 900, height: 640)
    private static let gray = CGSize(width: 640, height: 455)
    private static let neck = NeckGeometry(nutLow: Point(170, 285), nutHigh: Point(174, 330), fretLow: Point(420, 262), fretHigh: Point(428, 316))!

    static func write(to folder: String) -> Bool {
        Look.registerFont()
        guard Look.font(11).fontName == "DejaVuSansMono" else { print("font missing"); return false }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

        let live = OverlayView(frame: NSRect(origin: .zero, size: size))
        var s = Sight(size: gray)
        s.neck = .found(neck)
        // C major: index on B 1, middle on D 2, ring on A 3
        let places: [(Finger, Int, Int)] = [(.index, 4, 1), (.middle, 2, 2), (.ring, 1, 3)]
        s.fingers = places.map { FingerOnNeck(finger: $0.0, position: NeckPosition(string: $0.1, fret: $0.2, stringCertainty: $0.0 == .ring ? 0.2 : 0.9), certainty: 0.9) }
        var tips = Dictionary(uniqueKeysWithValues: places.map { ($0.0, neck.image(string: $0.1, fret: $0.2)) })
        tips[.little] = Point(262, 270); tips[.thumb] = Point(215, 345)
        s.hands = [hand(wrist: Point(190, 420), tips: tips),
                   hand(wrist: Point(600, 380), tips: [.thumb: Point(530, 300), .index: Point(515, 318), .middle: Point(518, 335), .ring: Point(528, 350), .little: Point(545, 362)])]
        s.frettingHand = 0
        live.sight = s

        var ok = true
        func save(_ v: NSView, _ name: String) { if !render(v, to: folder + "/" + name + ".png") { ok = false } }
        let c = Key(tonic: 0, minor: false)
        func music(_ chord: String) -> Session.Music {
            var m = Session.Music()
            m.chord = ChordBook.find(chord); m.ringing = true; m.key = c; m.strum = .down
            m.next = Theory.suggest(after: m.chord!, in: c)
            return m
        }
        live.music = music("C"); save(live, "playing")
        live.music = music("G7"); live.frame.size = NSSize(width: 1300, height: 760); save(live, "wide")
        live.frame.size = NSSize(width: 520, height: 420); save(live, "small")

        let picture = NSImage(size: size, flipped: false) { r in
            NSColor(white: 0.75, alpha: 1).setFill(); r.fill(); drawNeck(r.size); return true
        }
        if let cg = picture.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let blank = GrayImage(width: 640, height: 455, pixels: .init(repeating: 0, count: 640 * 455))
            let v = CalibrationView(still: Still(picture: cg, gray: blank, covers: []), frame: NSRect(origin: .zero, size: size)) { _ in }
            v.add(at(Point(170, 285), size)); v.add(at(Point(174, 330), size)); v.hover(at(Point(420, 262), size))
            save(v, "marking")
        } else { ok = false }
        if !icons(to: folder + "/icons.png") { ok = false }
        return ok
    }

    private static func at(_ p: Point, _ s: NSSize) -> NSPoint { NSPoint(p, in: gray, on: s) }

    private static func hand(wrist: Point, tips: [Finger: Point]) -> Hand {
        func joint(_ p: Point) -> Hand.Joint { .init(at: NSPoint(p, in: gray, on: CGSize(width: 1, height: 1)), certainty: 1) }
        var h = Hand()
        h.wrist = joint(wrist)
        for (f, t) in tips { h.fingers[f] = [0.45, 0.65, 0.85, 1].map { joint(wrist + (t - wrist) * $0) } }
        return h
    }

    private static func drawNeck(_ s: NSSize) {
        let p = NSBezierPath()
        for (i, q) in neck.outline(toFret: 15).enumerated() { i == 0 ? p.move(to: at(q, s)) : p.line(to: at(q, s)) }
        p.close(); NSColor.brown.setFill(); p.fill()
        NSColor(white: 0.9, alpha: 1).setStroke()
        for f in 0...15 { line(neck.image(along: NeckGeometry.along(fret: f), across: -0.05), neck.image(along: NeckGeometry.along(fret: f), across: 1.05), s, f == 0 ? 3 : 1.5) }
        for i in 0..<6 { line(neck.image(along: 0, across: Double(i) / 5), neck.image(along: 0.58, across: Double(i) / 5), s, 0.8) }
    }
    private static func line(_ a: Point, _ b: Point, _ s: NSSize, _ w: CGFloat) {
        let l = NSBezierPath(); l.lineWidth = w; l.move(to: at(a, s)); l.line(to: at(b, s)); l.stroke()
    }

    /// The icon macOS finds in the built app, and the menu bar one on light and dark, real size and enlarged.
    private static func icons(to path: String) -> Bool {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 760, pixelsHigh: 280, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(white: 0.85, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 760, height: 280).fill()
        let app = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        app.draw(in: NSRect(x: 12, y: 12, width: 256, height: 256))
        app.draw(in: NSRect(x: 290, y: 200, width: 64, height: 64))
        app.draw(in: NSRect(x: 290, y: 140, width: 32, height: 32))
        app.draw(in: NSRect(x: 290, y: 100, width: 16, height: 16))
        for (n, dark) in [false, true].enumerated() {
            let x = CGFloat(380 + n * 190)
            NSColor(white: dark ? 0.15 : 0.97, alpha: 1).setFill(); NSRect(x: x, y: 0, width: 190, height: 280).fill()
            let tinted = NSImage(size: Look.menuIcon.size, flipped: false) { r in
                Look.menuIcon.draw(in: r)
                (dark ? NSColor.white : .black).setFill(); r.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: NSRect(x: x + 23, y: 110, width: 144, height: 144))
            tinted.draw(in: NSRect(x: x + 60, y: 50, width: 36, height: 36))
            tinted.draw(in: NSRect(x: x + 23, y: 59, width: 18, height: 18))
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }

    private static func render(_ v: NSView, to path: String) -> Bool {
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return false }
        rep.size = v.bounds.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(white: 0.75, alpha: 1).setFill(); v.bounds.fill()
        drawNeck(v.bounds.size)
        NSGraphicsContext.restoreGraphicsState()
        v.cacheDisplay(in: v.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}
