import Foundation

public struct Box: Equatable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) { self.x = x; self.y = y; self.width = width; self.height = height }
    public var center: Point { Point(x + width / 2, y + height / 2) }
    public func overlaps(_ o: Box, gap: Double = 0) -> Bool {
        x < o.x + o.width + gap && o.x < x + width + gap && y < o.y + o.height + gap && o.y < y + height + gap
    }
}

/// Places the current chord on the left and what can follow in two staggered columns.
public struct MapLayout: Sendable {
    public let current: Box
    /// As many as fit, in the order given.
    public let next: [Box]
    /// Where each line's % goes.
    public let labels: [Box]

    /// `area` is the space to use. Sizes are (width, height).
    public init(area: Box, current c: (Double, Double), next sizes: [(Double, Double)], label: (Double, Double)) {
        let gap = 8.0
        let home = Box(x: area.x, y: area.y + (area.height - c.1) / 2, width: c.0, height: c.1)
        let w = sizes.map(\.0).max() ?? 0, h = sizes.map(\.1).max() ?? 0
        let from = home.x + home.width + label.0 + 24
        let room = area.x + area.width - from
        let columns = room >= 2 * w + label.0 + 16 ? 2 : room >= w ? 1 : 0
        let rows = max(0, Int((area.height + gap) / (h + gap)))
        // two columns sit half a row apart, so they need half a row of slack
        let perColumn = columns == 2 ? max(0, Int((area.height + gap - (h + gap) / 2) / (h + gap))) : rows
        let count = min(sizes.count, columns * perColumn)
        let used = columns == 0 ? 0 : (count + columns - 1) / columns
        var boxes: [Box] = []
        if used > 0 {
            let pitch = min((area.height + gap) / (Double(used) + (columns == 2 ? 0.5 : 0)), (h + gap) * 1.6)
            let tall = pitch * (Double(used) + (columns == 2 ? 0.5 : 0)) - gap
            let top = area.y + (area.height + tall) / 2
            for i in 0..<count {
                let col = i % columns, row = i / columns
                boxes.append(Box(x: col == 0 ? from : area.x + area.width - w,
                                 y: top - h - Double(row) * pitch - (col == 1 ? pitch / 2 : 0),
                                 width: sizes[i].0, height: sizes[i].1))
            }
        }
        var tags: [Box] = []
        for b in boxes {
            let a = Point(home.x + home.width, home.center.y), z = Point(b.x, b.center.y)
            func tag(_ t: Double) -> Box {
                let p = a + (z - a) * t
                return Box(x: p.x - label.0 / 2, y: p.y - label.1 / 2, width: label.0, height: label.1)
            }
            // slide along the line to the clearest place
            let tries = stride(from: 0.12, through: 0.92, by: 0.04).map(tag)
            func clashes(_ t: Box) -> Int {
                ([home] + boxes).filter { $0.overlaps(t) }.count * 10 + tags.filter { $0.overlaps(t, gap: 1) }.count
            }
            let mid = tag(0.6)
            tags.append(tries.min { (clashes($0), abs($0.x - mid.x)) < (clashes($1), abs($1.x - mid.x)) } ?? mid)
        }
        current = home; next = boxes; labels = tags
    }
}
