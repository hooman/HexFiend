import AppKit
import HexFiendCore

/// A flag with the number of a bookmark. Its tip points at the first byte.
///
/// Colours alone do not tell bookmarks apart: there are six of them, and not everybody sees the difference. Hex Fiend 2 had such
/// flags as well.
struct Callout: Equatable {
    /// Where the number is.
    var center: CGPoint
    var tip: CGPoint
    var radius: CGFloat

    /// Everything that it covers.
    var frame: NSRect {
        NSRect(x: center.x, y: center.y, width: 0, height: 0).insetBy(dx: -radius, dy: -radius)
            .union(NSRect(origin: tip, size: .zero).insetBy(dx: -1, dy: -1))
    }

    /// The part with the number. Those of several flags for one byte do not overlap, only their tips do.
    var head: NSRect { NSRect(origin: center, size: .zero).insetBy(dx: -radius, dy: -radius) }

    /// Finds a place next to a byte: above and to the left of it, where the bytes before it are. If there is no room, on the other side.
    ///
    /// - Parameters:
    ///   - cell: The byte.
    ///   - room: What can be seen, without the offsets.
    ///   - lineHeight: The size goes with that of the font.
    ///   - index: How many others point at the same byte. They stand in a row.
    init(for cell: NSRect, in room: NSRect, lineHeight: CGFloat, index: Int = 0) {
        radius = (lineHeight * 0.5).rounded()
        let distance = radius * 1.25
        let isAbove = cell.minY + lineHeight * 0.2 - distance - radius >= room.minY
        let isLeft = cell.minX - distance - radius * CGFloat(1 + 2 * index) >= room.minX
        tip = CGPoint(
            x: isLeft ? cell.minX + 1 : cell.minX + cell.width / 2,
            y: isAbove ? cell.minY + lineHeight * 0.2 : cell.maxY - lineHeight * 0.2)
        center = CGPoint(
            x: tip.x + (distance + radius * 2 * CGFloat(index)) * (isLeft ? -1 : 1),
            y: tip.y + distance * (isAbove ? -1 : 1))
    }

    /// The outline: a circle, and the two lines that touch it and meet in the tip.
    var path: NSBezierPath {
        let (x, y) = (tip.x - center.x, tip.y - center.y)
        // Further than the radius, because the distance in each direction alone is.
        let direction = atan2(y, x) * 180 / .pi
        let opening = acos(radius / hypot(x, y)) * 180 / .pi
        let path = NSBezierPath()
        path.move(to: tip)
        path.appendArc(
            withCenter: center, radius: radius, startAngle: direction + opening, endAngle: direction - opening + 360)
        path.close()
        return path
    }

    func draw(_ number: Int, in tint: Bookmark.Tint) {
        let path = path
        tint.color.setFill()
        path.fill()
        // Yellow on white would be hard to see without a line around it.
        NSColor.labelColor.withAlphaComponent(
            NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 1 : 0.45
        ).setStroke()
        path.lineWidth = 0.75
        path.stroke()
        let text = "\(number)"
        func attributes(_ size: CGFloat) -> [NSAttributedString.Key: Any] {
            [.font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: tint.textColor]
        }
        var size = radius * 1.35
        // More digits get smaller, so that they stay inside.
        size *= min(1, radius * 1.6 / text.size(withAttributes: attributes(size)).width)
        let bounds = text.size(withAttributes: attributes(size))
        text.draw(
            at: CGPoint(x: center.x - bounds.width / 2, y: center.y - bounds.height / 2),
            withAttributes: attributes(size)
        )
    }
}

extension HexView {
    /// The flags that are at least partly in some lines, and the bookmarks that they belong to.
    func callouts(_ layout: HexLayout, rows: Range<Int>) -> [(bookmark: Bookmark, callout: Callout)] {
        guard let area = [HexLayout.Area.hex, .binary, .text].first(where: layout.shows) else { return [] }
        let gutter = layout.shows(.offsets) ? layout.gutterWidth : 0
        let room = NSRect(
            x: gutter - origin.x, y: 0, width: max(0, bounds.width - gutter + origin.x), height: bounds.height)
        // A flag is in the line before or after the one that it points at.
        let near = rows.lowerBound - 1..<rows.upperBound + 1
        var pointingAt: [Int: Int] = [:]
        let bookmarks = editor.bookmarks.filter { near.contains(layout.row(of: $0.range.lowerBound)) }
        return bookmarks.sorted { $0.number < $1.number }.map { bookmark in
            let start = bookmark.range.lowerBound
            defer { pointingAt[start, default: 0] += 1 }
            let cell = NSRect(
                x: layout.x(of: start, in: area) - origin.x, y: layout.y(ofRow: layout.row(of: start)) - origin.y,
                width: layout.cellWidth(in: area), height: metrics.lineHeight)
            return (
                bookmark,
                Callout(for: cell, in: room, lineHeight: metrics.lineHeight, index: pointingAt[start] ?? 0)
            )
        }
    }

    /// The dot before the offset of a line in which a bookmark starts. It is there without the flags, too.
    func bookmarkDot(_ layout: HexLayout, row: Int) -> NSRect {
        let size = metrics.lineHeight * 0.36
        return NSRect(
            x: metrics.characterWidth * 0.35 - origin.x,
            y: layout.y(ofRow: row) - origin.y + (metrics.lineHeight - size) / 2, width: size, height: size)
    }

    /// Where to point at to see what a bookmark is called, with the names: at the flags, and at the dots.
    ///
    /// Not at the bytes. Some bookmarks fill the screen, and then a name would come up wherever the pointer rests.
    func bookmarkNames(_ layout: HexLayout) -> [(place: NSRect, names: String)] {
        let rows = layout.rows(from: origin.y, height: bounds.height)
        var result: [(place: NSRect, names: String)] = []
        if style.showsCallouts {
            result = callouts(layout, rows: rows).map { ($0.callout.head, $0.bookmark.shownName) }
        }
        if layout.shows(.offsets) {
            let starting = editor.bookmarks.filter { rows.contains(layout.row(of: $0.range.lowerBound)) }
            // One dot can be that of several.
            for (row, bookmarks) in Dictionary(grouping: starting, by: { layout.row(of: $0.range.lowerBound) }) {
                let sorted = bookmarks.sorted { ($0.range.lowerBound, $0.number) < ($1.range.lowerBound, $1.number) }
                // The dot is small. Nearly hitting it is enough.
                let place = bookmarkDot(layout, row: row).insetBy(dx: -3, dy: -4)
                result.append((place, sorted.prefix(10).map(\.shownName).joined(separator: "\n")))
            }
        }
        return result.filter { $0.place.intersects(bounds) }.sorted {
            ($0.place.minY, $0.place.minX) < ($1.place.minY, $1.place.minX)
        }
    }

    func drawCallouts(_ layout: HexLayout, rows: Range<Int>) {
        // The first one lies on top.
        for (bookmark, callout) in callouts(layout, rows: rows).reversed() {
            callout.draw(bookmark.number, in: bookmark.tint)
        }
    }
}

extension Bookmark {
    /// The name to show, which is never empty. Names can come from a file that somebody else made, so they may be long.
    fileprivate var shownName: String {
        guard !label.isEmpty else {
            return String(
                localized: "Bookmark \(number)", bundle: .module, comment: "For a bookmark without a name: its number.")
        }
        // Not by counting, which would walk through all of it at every step of scrolling.
        let start = label.prefix(200)
        return start.endIndex == label.endIndex ? label : start + "…"
    }
}

/// The places in a view that show a text when somebody points at them.
struct ToolTips {
    private var tags: [NSView.ToolTipTag] = []
    /// The view does not keep the texts alive.
    private var texts: [NSString] = []
    private var places: [NSRect] = []

    /// Replaces the places, unless they are the same: a text that is on screen would go away.
    mutating func set(_ new: [(place: NSRect, names: String)], in view: NSView) {
        guard new.map(\.place) != places || new.map(\.names) != texts.map({ $0 as String }) else { return }
        for tag in tags { view.removeToolTip(tag) }
        places = new.map(\.place)
        texts = new.map { $0.names as NSString }
        tags = zip(places, texts).map { view.addToolTip($0, owner: $1, userData: nil) }
    }
}
