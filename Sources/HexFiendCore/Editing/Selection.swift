package import HexFiendDomain

/// What is selected: one or more ranges, and the end of the last one that moves.
///
/// A selection knows nothing about how many bytes there are. ``HexEditor/select(_:)-(Selection)`` cuts it to size.
public struct Selection: Equatable, Sendable {
    /// The selected bytes. Empty when there is only a caret.
    public private(set) var ranges: RangeSet<Int>
    /// The end that stays put while the selection is stretched.
    public private(set) var anchor: Int
    /// The end that moves; where typing goes when nothing is selected.
    public private(set) var caret: Int

    /// Puts the caret somewhere, with nothing selected.
    public init(caret: Int) {
        self.init(anchor: caret, caret: caret)
    }

    /// Selects a range, with the caret at its end.
    public init(_ range: Range<Int>) {
        self.init(anchor: range.lowerBound, caret: range.upperBound)
    }

    /// Selects from one position to another, in either direction.
    public init(anchor: Int, caret: Int) {
        self.anchor = anchor
        self.caret = caret
        ranges = RangeSet(min(anchor, caret)..<max(anchor, caret))
    }

    /// Whether nothing is selected.
    public var isCaret: Bool { ranges.isEmpty }

    /// The number of selected bytes.
    public var count: Int { ranges.ranges.reduce(0) { $0 + $1.count } }

    /// The range from the first selected byte to the last; empty, at the caret, when nothing is selected.
    public var bounds: Range<Int> {
        guard let first = ranges.ranges.first, let last = ranges.ranges.last else { return caret..<caret }
        return first.lowerBound..<last.upperBound
    }

    /// Moves the caret, stretching the selection if asked to.
    public mutating func moveCaret(to position: Int, extending: Bool) {
        self = extending ? Selection(anchor: anchor, caret: position) : Selection(caret: position)
    }

    /// Adds a separate range, as Command-dragging does.
    public mutating func add(_ range: Range<Int>) {
        ranges.insert(contentsOf: range)
        anchor = range.lowerBound
        caret = range.upperBound
    }

    /// This selection with everything past `count` cut off.
    func clamped(to count: Int) -> Selection {
        var result = self
        result.anchor = min(max(anchor, 0), count)
        result.caret = min(max(caret, 0), count)
        result.ranges = RangeSet(ranges.ranges.map { $0.clamped(to: 0..<count) })
        return result
    }
}

// MARK: - The domain

extension Cursor {
    /// Describes a selection to the rules for moving around.
    package init(_ selection: Selection, in extent: Extent) {
        func gap(_ offset: Int) -> Gap { extent.gap(near: Length(offset)) }
        let bounds = selection.bounds
        self.init(
            anchor: gap(selection.anchor), caret: gap(selection.caret),
            bounds: Stretch(gap(bounds.lowerBound), gap(bounds.upperBound)))
    }
}

extension Range where Bound == Int {
    /// Turns places back into offsets.
    package init(_ stretch: Stretch) { self = Int(stretch.start.offset.bytes)..<Int(stretch.end.offset.bytes) }
}

extension Selection {
    /// Selects what a movement led to.
    package init(_ cursor: Cursor) {
        self.init(anchor: Int(cursor.anchor.offset.bytes), caret: Int(cursor.caret.offset.bytes))
    }
}
