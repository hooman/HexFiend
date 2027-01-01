// The rules for drawing: which lines are visible, which bytes are in them, where each byte is, and what is under a point.
//
// Two directions, with different promises. *Where is this byte?* takes any offset, because the view also marks places behind
// the last byte, and a host can mark bytes that are not there. *What is here?* always answers with a place in the document.
//
// All positions are in points, from the top left of the document. Whoever draws takes the scroll position away.

/// The parts of a line, from left to right.
public enum Area: Sendable {
    /// The offset of the first byte in the line.
    case offsets
    /// Each byte as two digits.
    case hex
    /// Each byte as eight digits.
    case binary
    /// Each byte as a character.
    case text

    /// How wide a byte is, and the gaps between two bytes of one group and between two groups. All in characters.
    fileprivate var cell: (width: Double, gap: Double, groupGap: Double) {
        switch self {
        case .hex: (2, 0.35, 1.25)
        case .binary: (8, 0.6, 1.25)
        // No byte is drawn among the offsets. If somebody asks for one there, it counts as in text.
        case .offsets, .text: (1, 0, 0)
        }
    }
}

/// How much room a character takes.
///
/// - Invariant: It is the same for all characters, because the font is monospaced. Test: `bytes are where a ruler puts them`.
public struct CharacterSize: Equatable, Sendable {
    /// From one character to the next.
    public let width: Double
    /// From one line to the next.
    public let height: Double

    /// Takes the size from a font. Both numbers must be finite and above zero.
    public init(width: Double, height: Double) { (self.width, self.height) = (width, height) }
}

/// A point in the document, not in the window.
///
/// - Invariant: It stays on its byte when somebody scrolls. Test: `a byte is found where it is drawn`.
public struct Spot: Equatable, Sendable {
    /// From the left edge.
    public let x: Double
    /// From the top of the document, not of what is visible.
    public let y: Double

    /// Takes a point from which the scroll position has been added already. Both numbers must be finite.
    public init(x: Double, y: Double) { (self.x, self.y) = (x, y) }
}

/// A rectangle in the document, around bytes that stand side by side.
///
/// - Invariant: It is as tall as a line, and at least as wide as a byte. Test: `a box has the size of its bytes`.
public struct Box: Equatable, Sendable {
    /// The top left corner.
    public let corner: Spot
    /// From left to right.
    public let width: Double
    /// From top to bottom.
    public let height: Double
}

/// A document as it is drawn: the arithmetic between bytes and points.
///
/// Lines are counted from the start of the document, so a position can be enormous. A `Double` counts points exactly up
/// to 2^53, more than any file has lines.
///
/// - Invariant: What is under a point is in the document. Test: `every point leads into the document`.
/// - Invariant: A click on a byte finds the byte that is drawn there. Test: `a byte is found where it is drawn`.
/// - Invariant: The wider gaps are where the groups of the grid begin. Test: `bytes are where a ruler puts them`.
public struct Picture: Equatable, Sendable {
    /// How many bytes to put in a line.
    public enum Columns: Equatable, Sendable {
        /// So many, but at least one and at most `longestLine`.
        case fixed(Length)
        /// As many as fit into a width. At least one group, even if that is too wide.
        case fitting(Double)
    }

    /// Space above the first line, and below the last.
    public static let margin = 4.0
    /// The most bytes in a line. Only a single group that is longer, and too wide for `fitting`, goes beyond it.
    public static let longestLine: Length = 1024

    /// How long the document is.
    public let extent: Extent
    /// How its bytes are arranged, for the mouse and the keyboard as well.
    public let grid: Grid
    /// How wide everything is together.
    public let width: Double
    private let ruler: Ruler
    /// The left edges of the areas; `nil` for those that are not shown.
    private let edges: ByArea<Double?>

    /// Arranges a document.
    ///
    /// - Parameters:
    ///   - extent: How long the document is.
    ///   - isShown: What to show of each line.
    ///   - digits: How many digits an offset has.
    ///   - group: How many bytes stand close together before a wider gap, or `nil` for no wider gaps.
    ///   - columns: How many bytes to put in a line.
    ///   - character: The size of a character.
    public init(
        of extent: Extent, showing isShown: (Area) -> Bool, digits: Int, group: Length?, columns: Columns,
        character: CharacterSize
    ) {
        let ruler = Ruler(
            shows: ByArea(isShown), digits: digits, group: group.map { max($0, 1) }, character: character)
        let length =
            switch columns {
            case .fixed(let wanted): min(max(wanted, 1), Self.longestLine)
            case .fitting(let width): ruler.columns(fitting: width)
            }
        self.extent = extent
        self.ruler = ruler
        grid = Grid(columns: length, group: ruler.group ?? 1)
        (edges, width) = ruler.arrange(length)
    }

    // MARK: Lines

    /// The number of lines. There is always room for a caret after the last byte.
    public var lineCount: Int64 { grid.line(of: extent.length).number + 1 }

    /// How tall all lines are together.
    public var height: Double { Double(lineCount) * ruler.character.height + Self.margin * 2 }

    /// The top of a line.
    public func top(of line: Line) -> Double { Double(line.number) * ruler.character.height + Self.margin }

    /// The lines that show in a part of the document, also those that show only partly.
    ///
    /// - Precondition: Both numbers are finite, and divided by the height of a line they fit into 64 bits.
    public func lines(from top: Double, height: Double) -> Range<Line> {
        let first = Int64(((top - Self.margin) / ruler.character.height).rounded(.down))
        let end = Int64(((top + height - Self.margin) / ruler.character.height).rounded(.up))
        func inside(_ number: Int64) -> Line { Line(max(0, min(number, lineCount))) }
        return inside(first)..<inside(max(end, first))
    }

    /// The bytes in some lines.
    public func bytes(in lines: Range<Line>) -> Stretch {
        Stretch(
            extent.gap(near: grid.start(of: lines.lowerBound)), extent.gap(near: grid.start(of: lines.upperBound)))
    }

    // MARK: Where is this byte?

    /// Whether an area is there at all.
    public func shows(_ area: Area) -> Bool { ruler.shows[area] }

    /// Where the offsets end; zero without them.
    public var gutterWidth: Double { shows(.offsets) ? ruler.gutterWidth : 0 }

    /// The width of a byte.
    public func cellWidth(in area: Area) -> Double { area.cell.width * ruler.character.width }

    /// The left edge of a byte. If the area is not shown, as if it began at the left edge of the document.
    public func left(of offset: Length, in area: Area) -> Double {
        left(ofColumn: grid.column(of: offset), in: area)
    }

    /// The box that covers the bytes from one offset to another, as far as they are in this line. `nil` if none of them are, or
    /// if the area is not shown.
    ///
    /// It looks at one line only, so a selection of a terabyte costs no more than what is on screen.
    public func box(for bytes: Range<Length>, in area: Area, on line: Line) -> Box? {
        let start = grid.start(of: line)
        let (first, end) = (max(bytes.lowerBound - start, 0), min(bytes.upperBound - start, grid.columns))
        guard first < end, shows(area) else { return nil }
        // Digits get some air at the sides. Characters have no gaps, so theirs would lie on the neighbours.
        let air = area == .text ? 0 : ruler.character.width * 0.17
        let left = left(ofColumn: first, in: area) - air
        let right = self.left(ofColumn: end - 1, in: area) + cellWidth(in: area) + air
        return Box(corner: Spot(x: left, y: top(of: line)), width: right - left, height: ruler.character.height)
    }

    private func left(ofColumn column: Length, in area: Area) -> Double {
        (edges[area] ?? 0) + ruler.distance(cells: column, gaps: column, in: area)
    }

    // MARK: What is here?

    /// The area at a horizontal position; between two areas, the nearer one. `nil` if nothing is shown.
    public func area(at x: Double) -> Area? {
        let half = Ruler.areaGap / 2 * ruler.character.width
        // Whatever is left of everything belongs to the first area.
        let x = max(x, ruler.start)
        return edges.last { edge in edge.map { x >= $0 - half } ?? false }
    }

    /// The byte under a point, or the nearest one in the line. Empty only if the document is.
    public func byte(at spot: Spot, in area: Area) -> Stretch {
        let last = extent.end.moved(by: -1)
        let start = min(extent.gap(near: lineStart(at: spot) + column(at: spot.x, in: area)), last)
        return Stretch(start, start.moved(by: 1))
    }

    /// The gap between two bytes that is nearest to a point: where a click puts the caret.
    public func gap(at spot: Spot, in area: Area) -> Gap {
        let column = column(at: spot.x, in: area)
        let middle = left(ofColumn: column, in: area) + cellWidth(in: area) / 2
        return extent.gap(near: lineStart(at: spot) + column + (spot.x > middle ? 1 : 0))
    }

    /// What a click takes: whole lines among the offsets, even the empty one at the end, and units of bytes elsewhere.
    public func unit(_ unit: GridUnit, at spot: Spot, in area: Area) -> Stretch {
        area == .offsets
            ? grid.unit(.line, at: extent.gap(near: lineStart(at: spot)))
            : grid.unit(unit, at: byte(at: spot, in: area).start)
    }

    /// The offset at which the line under a point begins; above and below the document, the first and the last line.
    private func lineStart(at spot: Spot) -> Length {
        let number = ((spot.y - Self.margin) / ruler.character.height).rounded(.down)
        // Compared before it is converted: a point can be further away than an integer reaches.
        return grid.start(of: Line(Int64(min(max(number, 0), Double(lineCount - 1)))))
    }

    /// The last column that begins at or before a horizontal position, or the first one.
    private func column(at x: Double, in area: Area) -> Length {
        // There are few enough to look at half of the halves. Any column after `low` will do as the middle, up to `high`.
        var (low, high) = (0 as Int64, grid.columns.bytes - 1)
        while low < high {
            let middle = (low + high + 1) / 2
            if left(ofColumn: Length(middle), in: area) <= x { low = middle } else { high = middle - 1 }
        }
        return Length(low)
    }
}

/// Measures along a line. It knows what is shown, but not yet how many bytes are in a line.
///
/// The order of the operations is part of the result: another order may change the last bit of a position.
/// Test: `positions are the same to the last bit`.
private struct Ruler: Equatable {
    /// Which areas are there.
    let shows: ByArea<Bool>
    let digits: Int
    /// `nil` if there are no wider gaps.
    let group: Length?
    let character: CharacterSize

    /// The space after each area, in characters.
    static let areaGap = 1.5

    /// How far it is over some cells and the gaps between them, beginning at the first cell of a line.
    func distance(cells: Length, gaps: Length, in area: Area) -> Double {
        let (width, gap, groupGap) = area.cell
        let wide = Double(group.map { gaps / $0 } ?? 0)
        let characters = Double(cells.bytes) * width + (Double(gaps.bytes) - wide) * gap + wide * groupGap
        return characters * character.width
    }

    /// The width of the offsets, with one empty character on each side.
    var gutterWidth: Double { Double(digits + 2) * character.width }

    /// Where the first area begins. The offsets bring their own space; anything else gets a character of it at the left.
    var start: Double { shows[.offsets] ? 0 : character.width }

    /// Puts the areas side by side.
    func arrange(_ columns: Length) -> (edges: ByArea<Double?>, width: Double) {
        var x = start
        let edges = ByArea<Double?> { area in
            guard shows[area] else { return nil }
            let width = area == .offsets ? gutterWidth : distance(cells: columns, gaps: columns - 1, in: area)
            defer { x += width + character.width * Self.areaGap }
            return x
        }
        return (edges, x)
    }

    /// The most bytes that fit into a width: in steps of eight or of a longer group.
    func columns(fitting width: Double) -> Length {
        // Without groups, the length of a line is still a multiple of four.
        let unit = group ?? 4
        let step = max(unit, 8)
        // The width grows by the same amount with every step, so two samples give the whole line. Not quite if the groups do
        // not divide a step, as with six bytes: then a line can be a little too wide, or one step shorter than it could be.
        let (one, two) = (arrange(step).width, arrange(step * 2).width)
        if one <= width {
            let more = Int64(max(0, (width - one) / max(two - one, 1)))
            return min(Length(step.bytes * (1 + more)), Picture.longestLine)
        }
        // If not even one step fits, fall back to single groups rather than cutting bytes off. Where groups do not divide a step,
        // the last round leads below a single one, and `max` back to it.
        var columns = step
        while columns > unit, arrange(columns).width > width { columns = columns - unit }
        return max(columns, unit)
    }
}

/// One value for each area. An array or a dictionary would need the heap, which the rules do without.
private struct ByArea<Value: Equatable & Sendable>: Equatable, Sendable {
    private let offsets, hex, binary, text: Value

    /// Asks for the values from left to right.
    init(_ value: (Area) -> Value) {
        offsets = value(.offsets)
        hex = value(.hex)
        binary = value(.binary)
        text = value(.text)
    }

    subscript(area: Area) -> Value {
        switch area {
        case .offsets: offsets
        case .hex: hex
        case .binary: binary
        case .text: text
        }
    }

    /// The area furthest to the right with such a value.
    func last(where isSuch: (Value) -> Bool) -> Area? {
        if isSuch(text) { return .text }
        if isSuch(binary) { return .binary }
        if isSuch(hex) { return .hex }
        return isSuch(offsets) ? .offsets : nil
    }
}
