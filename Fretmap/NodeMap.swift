import AppKit
import FretmapCore

/// The chord you are on, and lines to where it could go.
@MainActor
enum NodeMap {
    static func draw(_ m: Session.Music, in whole: NSRect) {
        var area = whole
        area.size.width = min(area.width, 880) // lines across a very wide window are hard to follow
        let title = m.chord?.name ?? "play a chord"
        let small = area.width < 620
        let nameSize: CGFloat = 13, home = NSSize(width: max(84, Look.size(title, 16).width + 40), height: 34)

        func card(_ s: Suggestion) -> NSSize {
            let text = max(Look.size(s.chord.name + "  " + s.mood.rawValue, nameSize).width, small ? 0 : Look.size(s.why, 9).width)
            return NSSize(width: text + 48, height: small ? 34 : 40)
        }
        let layout = MapLayout(area: Box(area), current: (Double(home.width), Double(home.height)),
                               next: m.next.map { let c = card($0); return (Double(c.width), Double(c.height)) }, label: (32, 14))
        let current = NSRect(layout.current)

        for (i, b) in layout.next.enumerated() {
            Look.wire([NSPoint(x: current.maxX, y: current.midY), NSPoint(x: b.x, y: b.center.y)])
            NSColor.black.setFill()
            NSRect(x: b.x - 3, y: b.center.y - 2, width: 4, height: 4).fill()
            let t = NSRect(layout.labels[i])
            NSColor.white.setFill(); t.fill()
            Look.text("\(m.next[i].percent)%", 9, in: t, centred: true)
        }
        for (i, b) in layout.next.enumerated() {
            let r = NSRect(b), s = m.next[i]
            Look.frame(r)
            Look.text(s.chord.name + "  " + s.mood.rawValue, nameSize, at: NSPoint(x: r.minX + 6, y: r.maxY - 20))
            if !small { Look.text(s.why, 9, at: NSPoint(x: r.minX + 6, y: r.minY + 5)) }
            diagram(s.chord, in: NSRect(x: r.maxX - 34, y: r.minY + 5, width: 26, height: r.height - 13))
        }
        Look.frame(current)
        Look.ring(NSRect(x: current.minX + 8, y: current.midY - 7, width: 14, height: 14), filled: m.ringing)
        Look.text(title, 16, at: NSPoint(x: current.minX + 29, y: current.midY - 10))

        var notes: [String] = []
        if let k = m.key { notes.append("key  " + k.name) }
        if let n = m.note { notes.append("note  " + n) }
        if let s = m.strum { notes.append(s.rawValue) }
        var y = current.minY - 22
        for n in notes { Look.box(n, at: NSPoint(x: current.minX, y: y), size: 10); y -= 20 }
        if let h = m.hint { Look.box(h, at: NSPoint(x: current.minX, y: current.maxY + 6), size: 10) }
    }

    /// Strings left to right from low E, nut (or first fret shown) at the top.
    static func diagram(_ c: Chord, in r: NSRect) {
        let top = c.frets.max() ?? 0, base = top > 4 ? (c.frets.filter { $0 > 0 }.min() ?? 1) : 1
        let sx = r.width / 5, sy = r.height / 4
        NSColor.black.setStroke(); NSColor.black.setFill()
        let lines = NSBezierPath(); lines.lineWidth = 0.5
        for i in 0..<6 { lines.move(to: NSPoint(x: r.minX + CGFloat(i) * sx, y: r.minY)); lines.line(to: NSPoint(x: r.minX + CGFloat(i) * sx, y: r.maxY)) }
        for i in 0...4 { lines.move(to: NSPoint(x: r.minX, y: r.minY + CGFloat(i) * sy)); lines.line(to: NSPoint(x: r.maxX, y: r.minY + CGFloat(i) * sy)) }
        lines.stroke()
        if base == 1 { NSRect(x: r.minX, y: r.maxY - 0.5, width: r.width, height: 2).fill() }
        else { Look.text("\(base)", 7, at: NSPoint(x: r.minX - 7, y: r.maxY - sy - 1)) }
        for (i, f) in c.frets.enumerated() {
            let x = r.minX + CGFloat(i) * sx
            if f > 0 {
                NSBezierPath(ovalIn: NSRect(x: x - 2, y: r.maxY - (CGFloat(f - base) + 0.5) * sy - 2, width: 4, height: 4)).fill()
            } else if f < 0 {
                let p = NSBezierPath(); p.lineWidth = 0.7
                p.move(to: NSPoint(x: x - 1.5, y: r.maxY + 2.5)); p.line(to: NSPoint(x: x + 1.5, y: r.maxY + 5.5))
                p.move(to: NSPoint(x: x + 1.5, y: r.maxY + 2.5)); p.line(to: NSPoint(x: x - 1.5, y: r.maxY + 5.5))
                p.stroke()
            }
        }
    }
}

extension Box { init(_ r: NSRect) { self.init(x: r.minX, y: r.minY, width: r.width, height: r.height) } }
extension NSRect { init(_ b: Box) { self.init(x: b.x, y: b.y, width: b.width, height: b.height) } }
