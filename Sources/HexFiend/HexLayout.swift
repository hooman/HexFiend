internal import CoreGraphics

/// Where everything is: the arithmetic between bytes and points, with nothing in it that needs a screen.
///
/// Rows are counted from the start of the document, so their `y` can be enormous; everything that is about to be drawn
/// first has the scroll position taken away. A `CGFloat` counts points exactly up to 2^53, more than any file has lines.
///
/// `docs/images/hexview.svg` shows the parts in a picture.
struct HexLayout: Equatable {
    /// The size of one character, and where its baseline is.
    struct Metrics: Equatable {
        var characterWidth: CGFloat
        var lineHeight: CGFloat
        var baseline: CGFloat
    }

    /// The parts of a line.
    enum Area: CaseIterable, Equatable { case offsets, hex, binary, text }

    /// What a click or a key takes as one. Without groups, a group is a single byte.
    enum Unit { case byte, group, line }

    let metrics: Metrics
    /// The number of bytes in a line.
    let columns: Int
    /// The number of bytes in the document.
    let count: Int
    /// The number of digits in an offset.
    let digits: Int
    /// Where the wider gaps are. Without groups, further apart than any line is long.
    private let bytesPerGroup: Int
    private let hasGroups: Bool
    private let shown: [Area]
    private let starts: [Area: CGFloat]
    /// How wide everything is together.
    let width: CGFloat

    /// Space above the first line.
    static let topMargin: CGFloat = 4
    /// The most bytes in a line.
    static let longestLine = 1024

    /// Lays out a document.
    ///
    /// - Parameters:
    ///   - style: What to show.
    ///   - metrics: The size of the characters.
    ///   - count: The number of bytes in the document.
    ///   - availableWidth: The width to fill if the style leaves the number of columns open.
    init(style: HexStyle, metrics: Metrics, count: Int, availableWidth: CGFloat) {
        // Without groups, a whole line is one, and its length is a multiple of four.
        let hasGroups = style.bytesPerGroup > 0
        let group = hasGroups ? style.bytesPerGroup : Self.longestLine
        let unit = hasGroups ? style.bytesPerGroup : 4
        let digits = Self.digits(for: count, style)
        let shown = Area.allCases.filter {
            switch $0 {
            case .offsets: style.showsOffsets
            case .hex: style.showsHex
            case .binary: style.showsBinary
            case .text: style.showsText
            }
        }
        func arrange(_ columns: Int) -> (starts: [Area: CGFloat], width: CGFloat) {
            var x = shown.first == .offsets ? 0 : metrics.characterWidth
            var starts: [Area: CGFloat] = [:]
            for area in shown {
                starts[area] = x
                x += Self.width(of: area, columns, group, digits, metrics) + metrics.characterWidth * 1.5
            }
            return (starts, x)
        }
        let columns: Int
        switch style.columns {
        case .fixed(let wanted):
            columns = min(max(wanted, 1), Self.longestLine)
        case .automatic:
            // The width grows by the same amount with every step, so two samples give the whole line.
            let step = max(unit, 8)
            let (one, two) = (arrange(step).width, arrange(step * 2).width)
            let steps = Int(max(0, (availableWidth - one) / max(two - one, 1)))
            // If not even one step fits, fall back to single groups rather than cutting bytes off.
            columns =
                one <= availableWidth
                ? min(step * (1 + steps), Self.longestLine)
                : stride(from: step, to: unit, by: -unit).first { arrange($0).width <= availableWidth } ?? unit
        }
        (starts, width) = arrange(columns)
        self.metrics = metrics
        self.columns = columns
        self.count = count
        self.digits = digits
        self.shown = shown
        self.hasGroups = hasGroups
        bytesPerGroup = group
    }

    private static func digits(for count: Int, _ style: HexStyle) -> Int {
        let last = max(0, count &+ style.firstOffset)  // wraps around at worst, and then only the width is off
        return max(8, String(last, radix: style.offsetFormat == .decimal ? 10 : 16).count)
    }

    /// The gap inside a group and the wider one between groups, in characters.
    private static func gaps(in area: Area) -> (inside: CGFloat, between: CGFloat) {
        switch area {
        case .hex: (0.35, 1.25)
        case .binary: (0.6, 1.25)
        case .offsets, .text: (0, 0)
        }
    }

    private static func characters(in area: Area) -> CGFloat {
        switch area {
        case .hex: 2
        case .binary: 8
        case .offsets, .text: 1
        }
    }

    private static func width(
        of area: Area, _ columns: Int, _ group: Int, _ digits: Int, _ metrics: Metrics
    ) -> CGFloat {
        guard area != .offsets else { return CGFloat(digits + 2) * metrics.characterWidth }
        let (inside, between) = gaps(in: area)
        let breaks = CGFloat((columns - 1) / group)
        let characters =
            CGFloat(columns) * characters(in: area) + (CGFloat(columns - 1) - breaks) * inside + breaks * between
        return characters * metrics.characterWidth
    }

    // MARK: Rows

    /// The number of lines. There is always room for a caret after the last byte.
    var rows: Int { count / columns + 1 }

    /// How tall all lines are together.
    var height: CGFloat { CGFloat(rows) * metrics.lineHeight + Self.topMargin * 2 }

    func row(of offset: Int) -> Int { offset / columns }

    /// The top of a line, from the start of the document.
    func y(ofRow row: Int) -> CGFloat { CGFloat(row) * metrics.lineHeight + Self.topMargin }

    /// The lines that show in a part of the document. Both numbers must be finite.
    func rows(from top: CGFloat, height: CGFloat) -> Range<Int> {
        let first = Int(((top - Self.topMargin) / metrics.lineHeight).rounded(.down))
        let end = Int(((top + height - Self.topMargin) / metrics.lineHeight).rounded(.up))
        return max(0, min(first, rows))..<max(0, min(max(end, first), rows))
    }

    /// The bytes in some lines.
    func bytes(inRows rows: Range<Int>) -> Range<Int> {
        min(rows.lowerBound * columns, count)..<min(rows.upperBound * columns, count)
    }

    // MARK: Units

    /// The byte, group or line around a byte, as the display shows it: groups begin anew in each line, and the last one is
    /// shorter if they do not divide it.
    ///
    /// Nothing outside this type may do this arithmetic, so that the mouse, the keyboard and the picture cannot disagree.
    ///
    /// - Parameter offset: From 0 to `count`. The unit at `count` is what there is of its group or line, and may be empty.
    func range(of unit: Unit, around offset: Int) -> Range<Int> {
        let length =
            switch unit {
            case .byte: 1
            case .group: hasGroups ? bytesPerGroup : 1
            case .line: columns
            }
        let lineStart = offset - column(of: offset)
        let start = offset - column(of: offset) % length
        return start..<min(start + length, lineStart + columns, count)
    }

    // MARK: Columns

    /// The place of a byte in its line.
    func column(of offset: Int) -> Int { offset % columns }

    /// Whether an area is there at all.
    func shows(_ area: Area) -> Bool { shown.contains(area) }

    /// Where the offsets end.
    var gutterWidth: CGFloat {
        shows(.offsets) ? Self.width(of: .offsets, columns, bytesPerGroup, digits, metrics) : 0
    }

    /// The left edge of a byte within its line.
    func x(ofColumn column: Int, in area: Area) -> CGFloat {
        let (inside, between) = Self.gaps(in: area)
        let breaks = CGFloat(column / bytesPerGroup)
        let characters =
            CGFloat(column) * Self.characters(in: area) + (CGFloat(column) - breaks) * inside + breaks * between
        return (starts[area] ?? 0) + characters * metrics.characterWidth
    }

    /// The left edge of a byte.
    func x(of offset: Int, in area: Area) -> CGFloat { x(ofColumn: column(of: offset), in: area) }

    func cellWidth(in area: Area) -> CGFloat { Self.characters(in: area) * metrics.characterWidth }

    /// The rectangles, one for each line, that cover some bytes; `y` counts from the start of the document.
    ///
    /// Only `rows` are considered, so a selection of a terabyte costs no more than what is on screen.
    func rectangles(for range: Range<Int>, in area: Area, rows: Range<Int>) -> [CGRect] {
        guard !range.isEmpty, shows(area) else { return [] }
        let first = max(rows.lowerBound, row(of: range.lowerBound))
        let last = min(rows.upperBound - 1, row(of: range.upperBound - 1))
        guard first <= last else { return [] }
        let margin = area == .text ? 0 : metrics.characterWidth * 0.17
        return (first...last).map { row in
            let start = max(range.lowerBound - row * columns, 0)
            let end = min(range.upperBound - row * columns, columns) - 1
            let left = x(ofColumn: start, in: area) - margin
            let right = x(ofColumn: end, in: area) + cellWidth(in: area) + margin
            return CGRect(x: left, y: y(ofRow: row), width: right - left, height: metrics.lineHeight)
        }
    }

    // MARK: Points

    /// The area under a horizontal position; between two areas, the nearer one.
    func area(at x: CGFloat) -> Area? {
        let half = metrics.characterWidth * 0.75
        return shown.last { x >= (starts[$0] ?? 0) - half } ?? shown.first
    }

    /// The byte under a point, or the nearest one in the line, with `y` counted from the start of the document.
    func byte(at point: CGPoint, in area: Area) -> Int {
        min(rowStart(at: point) + column(at: point.x, in: area), max(count - 1, 0))
    }

    /// What a click on a point takes: whole lines among the offsets, even the empty one at the end, and units of bytes elsewhere.
    func range(of unit: Unit, at point: CGPoint, in area: Area) -> Range<Int> {
        area == .offsets
            ? range(of: .line, around: rowStart(at: point)) : range(of: unit, around: byte(at: point, in: area))
    }

    /// The gap between two bytes that is nearest to a point: where a click puts the caret.
    func gap(at point: CGPoint, in area: Area) -> Int {
        let column = column(at: point.x, in: area)
        let middle = x(ofColumn: column, in: area) + cellWidth(in: area) / 2
        return min(rowStart(at: point) + column + (point.x > middle ? 1 : 0), count)
    }

    private func rowStart(at point: CGPoint) -> Int {
        let row = ((point.y - Self.topMargin) / metrics.lineHeight).rounded(.down)
        return Int(min(max(row, 0), CGFloat(rows - 1))) * columns
    }

    private func column(at x: CGFloat, in area: Area) -> Int {
        // The last cell that begins at or before the point. There are few enough to look at half of the halves.
        var (low, high) = (0, columns - 1)
        while low < high {
            let middle = (low + high + 1) / 2
            if self.x(ofColumn: middle, in: area) <= x { low = middle } else { high = middle - 1 }
        }
        return low
    }
}
