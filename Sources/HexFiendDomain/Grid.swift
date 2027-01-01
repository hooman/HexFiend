/// What a click or a key takes as one.
public enum GridUnit: Sendable {
    /// One byte.
    case byte
    /// The bytes that are shown without a wider gap between them.
    case group
    /// One line of the picture.
    case line
}

/// Which way to go.
public enum Direction: Sendable {
    /// Toward the start.
    case backward
    /// Toward the end.
    case forward
}

/// One line of the picture. A number of lines and a number of bytes cannot be confused.
///
/// - Invariant: The greater its number, the further down it is. Test: `a line reaches from its top to the next one`.
public struct Line: Comparable, Sendable {
    /// Counted from zero, at the start of the document.
    public let number: Int64

    /// Takes the number of a line. Whether the document has so many is not checked.
    public init(_ number: Int64) { self.number = number }

    /// Whether `a` is above `b`.
    public static func < (a: Line, b: Line) -> Bool { a.number < b.number }
}

/// How bytes are arranged in lines and groups.
///
/// Nothing outside this type may do this arithmetic, so that the mouse, the keyboard and the picture cannot disagree.
///
/// - Invariant: A line and a group have at least one byte. Test: `a line has at least one byte`.
/// - Invariant: Units follow each other without a hole, and none crosses the end of its line.
///   Test: `units cover everything, line by line`.
/// - Invariant: A line and a column together lead back to the offset. Test: `lines and columns lead back to the byte`.
public struct Grid: Equatable, Sendable {
    /// How long a line is.
    public let columns: Length
    /// How long a group is. The last one in a line is shorter if they do not divide it.
    public let group: Length

    /// Without groups, each byte is its own. Anything below one byte becomes one.
    public init(columns: Length, group: Length = 1) {
        self.columns = max(columns, 1)
        self.group = max(group, 1)
    }

    /// The line that an offset is in, also if no document is that long.
    public func line(of offset: Length) -> Line { Line(offset / columns) }

    /// How far an offset is from the start of its line.
    public func column(of offset: Length) -> Length { offset % columns }

    /// The offset at which a line begins, or would if the document were long enough.
    public func start(of line: Line) -> Length { columns * line.number }

    /// The unit that begins at a gap or goes around it. At the end of the document it is what there is of one, and may be empty.
    public func unit(_ unit: GridUnit, at gap: Gap) -> Stretch {
        let column = column(of: gap.offset)
        let line = gap.moved(by: 0 - column)
        let length =
            switch unit {
            case .byte: 1 as Length
            case .group: group
            case .line: columns
            }
        let start = line.moved(by: column - column % length)
        return Stretch(start, min(start.moved(by: length), line.moved(by: columns)))
    }

    /// The next edge of a unit. From an edge, that is the one after it.
    public func edge(_ direction: Direction, of unit: GridUnit, from gap: Gap) -> Gap {
        switch direction {
        case .backward: self.unit(unit, at: gap.moved(by: -1)).start
        case .forward: self.unit(unit, at: gap).end
        }
    }
}
