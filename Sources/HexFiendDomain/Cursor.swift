/// Where a movement key goes.
public enum Motion: Equatable, Sendable {
    /// To the next byte or group, or to the same place in the next line.
    case step(Direction, GridUnit)
    /// As many lines as a page has.
    case page(Direction)
    /// To the start or the end of the line.
    case lineEdge(Direction)
    /// To the start or the end of the document.
    case documentEdge(Direction)
}

/// The two ends of what is selected: one that stays and one that moves.
///
/// All rules about where the caret goes are here. What comes out is always one piece, also if several were selected before.
///
/// - Invariant: Nothing leads out of the document. Test: `every gap is in the document`.
/// - Invariant: Extending never moves the anchor; without it, a movement leaves nothing selected.
///   Test: `extending keeps the anchor`.
public struct Cursor: Equatable, Sendable {
    /// The end that stays put while the selection is stretched.
    public let anchor: Gap
    /// The end that moves.
    public let caret: Gap
    /// From the first selected byte to the last.
    public let bounds: Stretch

    /// Describes a selection. With several pieces, `bounds` goes around all of them.
    public init(anchor: Gap, caret: Gap, bounds: Stretch? = nil) {
        self.anchor = anchor
        self.caret = caret
        self.bounds = bounds ?? Stretch(anchor, caret)
    }

    /// What a drag of the mouse selects: from the unit where it began to the one where it is now, with both of them.
    public init(from first: Stretch, to last: Stretch) {
        // Dragging back over the start keeps the unit that it started with.
        if last.start < first.start {
            self.init(anchor: first.end, caret: last.start)
        } else {
            self.init(anchor: first.start, caret: max(first.end, last.end))
        }
    }

    /// The byte beside the caret; nothing at the start or the end, if there is none.
    public func byte(_ direction: Direction) -> Stretch {
        Stretch(caret, caret.moved(by: direction == .forward ? 1 : -1))
    }

    /// Moves the caret by a distance.
    ///
    /// As in text, a movement that does not extend first drops the selection at the edge it points to. A single byte does
    /// nothing more than that.
    public func moved(by length: Length, isExtending: Bool) -> Cursor {
        if isExtending || bounds.isEmpty { return moved(to: caret.moved(by: length), isExtending: isExtending) }
        let edge = length < 0 ? bounds.start : bounds.end
        return moved(to: length == 1 || length == -1 ? edge : edge.moved(by: length), isExtending: false)
    }

    /// Moves the caret as a key says.
    public func moved(_ motion: Motion, on grid: Grid, linesPerPage: Int, isExtending: Bool) -> Cursor {
        func moved(_ direction: Direction, _ length: Length) -> Cursor {
            self.moved(by: direction == .forward ? length : 0 - length, isExtending: isExtending)
        }
        switch motion {
        case .step(let direction, .byte): return moved(direction, 1)
        case .step(let direction, .line): return moved(direction, grid.columns)
        case .page(let direction): return moved(direction, grid.columns * linesPerPage)
        case .step(let direction, .group):
            return self.moved(to: grid.edge(direction, of: .group, from: caret), isExtending: isExtending)
        case .lineEdge(let direction):
            // After the last byte of a line is before the first of the next: one place, shown there.
            let line = grid.unit(.line, at: caret)
            return self.moved(to: direction == .forward ? line.end : line.start, isExtending: isExtending)
        case .documentEdge(let direction):
            let extent = caret.extent
            return self.moved(to: direction == .forward ? extent.end : extent.start, isExtending: isExtending)
        }
    }

    private func moved(to gap: Gap, isExtending: Bool) -> Cursor {
        Cursor(anchor: isExtending ? anchor : gap, caret: gap)
    }
}
