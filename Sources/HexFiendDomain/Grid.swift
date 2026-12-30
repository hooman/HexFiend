/// What a click or a key takes as one.
public enum GridUnit: Sendable, CaseIterable {
    /// One byte.
    case byte
    /// The bytes that are shown without a wider gap between them.
    case group
    /// One line of the picture.
    case line
}

/// Which way to go.
public enum Direction: Sendable, CaseIterable {
    /// Toward the start.
    case backward
    /// Toward the end.
    case forward
}

/// How bytes are arranged in lines and groups.
///
/// Nothing outside this type may do this arithmetic, so that the mouse, the keyboard and the picture cannot disagree.
///
/// - Invariant: A line and a group have at least one byte. Test: `a line has at least one byte`.
/// - Invariant: Units follow each other without a hole, and none crosses the end of its line.
///   Test: `units cover everything, line by line`.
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

    /// The unit that begins at a gap or goes around it. At the end of the document it is what there is of one, and may be empty.
    public func unit(_ unit: GridUnit, at gap: Gap) -> Stretch {
        let column = gap.offset % columns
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
