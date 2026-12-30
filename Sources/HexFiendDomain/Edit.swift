/// Some bytes that became others, and what this does to everything that was marked.
///
/// Inserting replaces nothing, and deleting replaces with nothing.
///
/// - Invariant: A mark stays on the bytes that it was on, as long as any of them are left.
///   Test: `marks stay on their bytes`.
/// - Invariant: A mark from a document of another length stops the program. One of the same length is not noticed.
///   Test: `marks from another document stop the program`.
public struct Edit: Equatable, Sendable {
    /// The bytes that were replaced, in the document as it was.
    public let old: Stretch
    /// The bytes that replaced them, in the document as it is now.
    public let new: Stretch

    /// Replaces some bytes with so many others.
    public init(_ old: Stretch, becomes length: Length) {
        let before = old.start.extent
        let after = Extent(before.length - old.length + length)
        let start = after.gap(near: old.start.offset)
        self.old = old
        new = Stretch(start, start.moved(by: length))
    }

    /// Where a mark is now, or `nil` if the edit replaced all of it.
    ///
    /// If the length changes, new bytes belong to a mark when they are in the middle of it, or when they replaced its last
    /// bytes and nothing behind them. At its start they never do.
    public func moved(_ mark: Stretch) -> Stretch? {
        precondition(mark.start.extent == old.start.extent, "This mark is not from the document before the edit")
        let growth = new.length - old.length
        // Overwriting moves nothing.
        if growth == 0 { return mark }
        if !old.isEmpty, old.start <= mark.start, mark.end <= old.end { return nil }

        let start = mark.start < old.start ? mark.start.offset : max(mark.start, old.end).offset + growth
        let end =
            mark.end > old.start && mark.end >= old.end
            ? mark.end.offset + growth : min(mark.end, old.start).offset
        let extent = new.start.extent
        // A mark without bytes, where something was inserted, would end before it starts.
        return Stretch(extent.gap(near: start), extent.gap(near: max(start, end)))
    }
}
