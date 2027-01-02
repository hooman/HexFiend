package import HexFiendDomain
public import Observation

/// The state of one editing session: the bytes, the selection, the bookmarks, and the rules for changing them.
///
/// `HexEditor` knows nothing about windows or drawing. A view observes it, sends it what the user does, and draws what it
/// says; several views can share one editor and will stay in step.
///
/// ```swift
/// let editor = HexEditor(ByteRope("Hello".utf8))
/// editor.select(0..<1)
/// editor.replaceSelection(with: [0x4A], named: "Type")   // "Jello"
/// ```
///
/// To support undo, watch ``onChange`` and call ``restore(_:named:)`` with the state from before the change. That is the
/// whole protocol, because a ``State`` is a value and costs nothing to keep.
@MainActor @Observable
public final class HexEditor {
    /// Everything an edit can change, and so everything undo must bring back.
    public struct State: Sendable {
        /// The bytes.
        public var contents: ByteRope
        /// What is selected.
        public var selection: Selection
        /// The bookmarks, in the order they were made.
        public var bookmarks: [Bookmark]
    }

    /// What typing does.
    public enum Mode: String, CaseIterable, Sendable {
        /// Typing adds bytes and deleting removes them.
        case insert
        /// Typing replaces bytes; the length never changes. The only mode for disks.
        case overwrite
        /// Typing does nothing.
        case readOnly
    }

    /// A finished edit.
    public struct Change {
        /// The edit in the user's words, for the Undo menu: `Paste`.
        public let name: String
        /// The state to restore to undo it.
        public let before: State
        /// Whether this edit carries on from the previous one, so that undo should treat them as one.
        ///
        /// Typing a word is many edits but one thought.
        public let continuesPrevious: Bool
        /// Whether the bytes may be different now, and not just the bookmarks.
        public let affectsBytes: Bool
    }

    /// The bytes, selection and bookmarks. The selection and the bookmarks always lie inside the bytes.
    public private(set) var state: State
    /// Changes with every edit, also when it is undone. Compare it to find out if work on the bytes is out of date.
    public private(set) var revision = 0
    /// What typing does.
    public var mode: Mode {
        didSet { finishTyping() }
    }
    /// Called after every edit.
    @ObservationIgnored public var onChange: ((Change) -> Void)?
    /// The high digit of a byte that is waiting for its low digit, while typing hexadecimal.
    public private(set) var pendingDigit = false

    /// Where the previous typed character left the caret; typing elsewhere starts a new undo step.
    @ObservationIgnored private var typingPosition: Int?

    /// Starts editing.
    ///
    /// - Parameters:
    ///   - contents: The bytes to start with.
    ///   - mode: What typing does.
    public init(_ contents: ByteRope = [], mode: Mode = .insert) {
        state = State(contents: contents, selection: Selection(caret: 0), bookmarks: [])
        self.mode = mode
    }

    /// The bytes.
    public var contents: ByteRope { state.contents }
    /// The number of bytes.
    public var count: Int { state.contents.count }
    /// What is selected.
    public var selection: Selection { state.selection }
    /// The bookmarks.
    public var bookmarks: [Bookmark] { state.bookmarks }
    /// The number that the next new bookmark gets: the first that is free.
    public var nextBookmarkNumber: Int { state.bookmarks.freeNumber }

    // MARK: Selecting

    /// Selects a range, or puts the caret at an offset if the range is empty.
    public func select(_ range: Range<Int>) {
        select(Selection(range.clamped(to: 0..<count)))
    }

    /// Selects everything.
    public func selectAll() { select(0..<count) }

    /// Changes the selection.
    public func select(_ selection: Selection) {
        finishTyping()
        state.selection = selection.clamped(to: count)
    }

    /// Moves the caret, collapsing the selection or, with `extending`, stretching it.
    ///
    /// - Parameters:
    ///   - distance: How many bytes to move; negative is backward. Too many leads to the start or the end.
    ///   - extending: Whether the other end of the selection stays put.
    public func moveCaret(by distance: Int, extending: Bool = false) {
        move { $0.moved(by: Length(distance), isExtending: extending) }
    }

    private var cursor: Cursor { Cursor(selection, in: state.extent) }

    /// Changes the selection by the rules for moving around, which are in ``Cursor``.
    package func move(_ next: (Cursor) -> Cursor) {
        select(Selection(next(cursor)))
    }

    // MARK: Editing

    /// Whether the user can change anything at all.
    public var isEditable: Bool { mode != .readOnly }

    /// Replaces the selection with bytes, as typing or pasting does.
    ///
    /// In ``Mode/overwrite`` the bytes go over what follows the start of the selection instead, up to the end; bytes that
    /// do not fit are dropped. Does nothing in ``Mode/readOnly``.
    ///
    /// - Parameters:
    ///   - bytes: The new bytes.
    ///   - name: The edit in the user's words, for the Undo menu.
    public func replaceSelection(with bytes: ByteRope, named name: String) {
        guard isEditable else { return }
        finishTyping()
        let start = selection.bounds.lowerBound
        switch mode {
        case .insert:
            var next = state
            next.remove(selection.ranges)
            let new = next.replace(start..<start, with: bytes)
            next.selection = Selection(caret: new.upperBound)
            commit(next, named: name)
        case .overwrite:
            overwrite(at: start, with: bytes, named: name)
        case .readOnly:
            break
        }
    }

    /// Replaces a range, whatever is selected, and selects the result.
    ///
    /// Does nothing in ``Mode/readOnly``, or when it would change the length in ``Mode/overwrite``.
    ///
    /// - Parameters:
    ///   - range: The bytes to replace.
    ///   - bytes: The new bytes.
    ///   - name: The edit in the user's words, for the Undo menu.
    /// - Precondition: `range` lies within the contents.
    public func replace(_ range: Range<Int>, with bytes: ByteRope, named name: String) {
        guard isEditable, mode == .insert || range.count == bytes.count else { return }
        finishTyping()
        var next = state
        next.selection = Selection(next.replace(range, with: bytes))
        commit(next, named: name)
    }

    /// Replaces the whole contents at once, as Replace All does.
    ///
    /// Bookmarks stay at their offsets, since nothing says which bytes went where; those past the new end are dropped. Does
    /// nothing in ``Mode/readOnly``, or when it would change the length in ``Mode/overwrite``.
    public func replaceContents(with contents: ByteRope, named name: String) {
        guard isEditable, mode == .insert || contents.count == count else { return }
        finishTyping()
        var next = state
        next.contents = contents
        commit(next, named: name)
    }

    /// Fills the selection with some bytes, over and over again. Does nothing if either is empty.
    public func fillSelection(with pattern: [UInt8], named name: String) {
        guard isEditable, !selection.isCaret, !pattern.isEmpty else { return }
        finishTyping()
        var next = state
        for range in selection.ranges.ranges {
            next.replace(range, with: ByteRope(repeating: pattern, count: range.count))
        }
        commit(next, named: name)
    }

    /// Deletes the selection, or one byte beside the caret if nothing is selected. Right after the first digit of a byte was
    /// typed, that is the byte with this digit.
    ///
    /// Does nothing in ``Mode/overwrite``, where the length is fixed.
    ///
    /// - Parameters:
    ///   - direction: Which byte to delete when nothing is selected.
    ///   - name: The edit in the user's words, for the Undo menu.
    public func delete(_ direction: Direction = .backward, named name: String) {
        guard mode == .insert else { return }
        // While a byte waits for its second digit, the caret is still before it.
        let isAhead = direction == .forward || pendingDigit
        let doomed = selection.isCaret ? RangeSet(Range(cursor.byte(isAhead ? .forward : .backward))) : selection.ranges
        guard let start = doomed.ranges.first?.lowerBound else { return }
        finishTyping()
        var next = state
        next.remove(doomed)
        next.selection = Selection(caret: start)
        commit(next, named: name)
    }

    /// Which way to look from the caret.
    public enum Direction: Sendable {
        /// Toward the start.
        case backward
        /// Toward the end.
        case forward
    }

    // MARK: Typing

    /// Types one hexadecimal digit; two make a byte.
    ///
    /// The first digit already shows, as the high half of the byte, so there is never an invisible state.
    ///
    /// - Parameters:
    ///   - digit: The value of the digit.
    ///   - name: The edit in the user's words, for the Undo menu.
    /// - Precondition: `digit` is less than 16.
    public func type(hexDigit digit: UInt8, named name: String) {
        precondition(digit < 16)
        guard isEditable else { return }
        // Setting one half of a byte needs the other. If it cannot be read, from a failing disk, nothing is typed: the view
        // shows the same bytes as unreadable, which says it better than a message for each key.
        if pendingDigit {
            let position = selection.caret
            guard let high = try? contents.read(position..<position + 1)[0] else { return }
            pendingDigit = false
            type([high & 0xF0 | digit], at: position, replacing: 1, named: name)
        } else {
            let start = selection.bounds.lowerBound
            if mode == .overwrite {
                guard start < count, let old = try? contents.read(start..<start + 1)[0] else { return }
                type([digit << 4 | old & 0x0F], at: start, replacing: 1, named: name)
            } else {
                type([digit << 4], at: start, replacing: 0, named: name)
            }
            // After `type`, which moves on: stay on the byte for its second digit.
            state.selection = Selection(caret: start)
            typingPosition = start
            pendingDigit = true
        }
    }

    /// Types bytes, as the text column does.
    ///
    /// Does nothing at the end of the file in ``Mode/overwrite``, where there is nothing to type over.
    ///
    /// - Parameters:
    ///   - bytes: The encoded character.
    ///   - name: The edit in the user's words, for the Undo menu.
    public func type(_ bytes: [UInt8], named name: String) {
        guard isEditable, !bytes.isEmpty else { return }
        let start = selection.bounds.lowerBound
        let replaced = mode == .overwrite ? bytes.count : 0
        guard start + replaced <= count else { return }
        pendingDigit = false
        type(bytes, at: start, replacing: replaced, named: name)
    }

    /// Puts typed bytes in place and moves on, as one step with what was typed just before it.
    private func type(_ bytes: [UInt8], at position: Int, replacing replaced: Int, named name: String) {
        var next = state
        let continues = typingPosition == position && selection.isCaret
        if mode == .insert, !selection.isCaret { next.remove(selection.ranges) }
        let new = next.replace(position..<position + replaced, with: ByteRope(bytes))
        next.selection = Selection(caret: new.upperBound)
        commit(next, named: name, continuesPrevious: continues)
        typingPosition = next.selection.caret
    }

    private func finishTyping() {
        typingPosition = nil
        pendingDigit = false
    }

    private func overwrite(at start: Int, with bytes: ByteRope, named name: String) {
        let first = state.extent.gap(near: Length(start))
        let old = Range(Stretch(first, first.moved(by: Length(bytes.count))))
        guard !old.isEmpty else { return }
        var next = state
        next.replace(old, with: bytes[0..<old.count])
        next.selection = Selection(caret: old.upperBound)
        commit(next, named: name)
    }

    // MARK: Bookmarks

    /// Marks the selection, or the byte at the caret, and returns the new bookmark.
    ///
    /// - Parameters:
    ///   - label: What to call it.
    ///   - tint: Its colour, or `nil` for the one that goes with its number.
    ///   - name: The edit in the user's words, for the Undo menu.
    @discardableResult
    public func addBookmark(label: String = "", tint: Bookmark.Tint? = nil, named name: String) -> Bookmark {
        let tints = Bookmark.Tint.allCases
        let range = selection.isCaret ? Range(cursor.byte(.forward)) : selection.bounds
        let number = nextBookmarkNumber
        var bookmark = Bookmark(range: range, label: label, tint: tint ?? tints[(number - 1) % tints.count])
        bookmark.number = number
        setBookmarks(bookmarks + [bookmark], named: name)
        return bookmark
    }

    /// Replaces the bookmarks, which is how one is renamed or removed. Any that are not inside the document are left out.
    public func setBookmarks(_ bookmarks: [Bookmark], named name: String) {
        // Or undoing this would also take back what is typed next.
        finishTyping()
        var next = state
        next.bookmarks = bookmarks
        commit(next, named: name, affectsBytes: false)
    }

    // MARK: State

    /// Brings back an earlier state, reporting it as a change so that it can be undone in turn.
    public func restore(_ earlier: State, named name: String) {
        finishTyping()
        commit(earlier, named: name)
    }

    /// Swaps in equal bytes from a better place, such as the file they were just saved to. Not an edit.
    ///
    /// - Precondition: `contents` holds the same bytes as the current contents. Only their number is checked, because
    ///   comparing them would mean reading the whole file.
    public func rebase(onto contents: ByteRope) {
        precondition(contents.count == count, "Rebasing must not change the bytes")
        // What is typed from here on is a new step: undoing it must lead back to what was saved.
        finishTyping()
        state.contents = contents
    }

    /// Starts again with new contents, such as a file that changed on disk. Not an edit.
    public func reset(to contents: ByteRope, bookmarks: [Bookmark]? = nil) {
        finishTyping()
        revision += 1
        state = State(contents: contents, selection: selection, bookmarks: bookmarks ?? self.bookmarks).trimmed()
    }

    private func commit(
        _ next: State, named name: String, continuesPrevious: Bool = false, affectsBytes: Bool = true
    ) {
        let before = state
        state = next.trimmed()
        revision += 1
        onChange?(
            Change(name: name, before: before, continuesPrevious: continuesPrevious, affectsBytes: affectsBytes))
    }
}

extension HexEditor.State {
    fileprivate var extent: Extent { Extent(Length(contents.count)) }

    /// Replaces bytes, moves the bookmarks along by the rules in ``Edit``, and returns where the new bytes are.
    @discardableResult
    fileprivate mutating func replace(_ range: Range<Int>, with bytes: ByteRope) -> Range<Int> {
        guard let start = extent.gap(at: Length(range.lowerBound)), let end = extent.gap(at: Length(range.upperBound))
        else { preconditionFailure("The range is not in the document") }
        let edit = Edit(Stretch(start, end), becomes: Length(bytes.count))
        contents.replaceSubrange(range, with: bytes)
        bookmarks = bookmarks.compactMap { $0.moved(by: edit) }
        return Range(edit.new)
    }

    /// This state without what lies outside of the bytes, and with a number for each bookmark. Every new state passes through
    /// here, wherever it comes from: a caller may hand in anything, and bookmarks also come from a file on disk, which anyone may
    /// have changed.
    fileprivate func trimmed() -> Self {
        var result = self
        result.selection = selection.clamped(to: contents.count)
        result.bookmarks.removeAll { $0.stretch(in: extent) == nil }
        result.bookmarks = result.bookmarks.numbered()
        return result
    }

    /// Removes ranges back to front, so that removing one does not move the next.
    fileprivate mutating func remove(_ ranges: RangeSet<Int>) {
        for range in ranges.ranges.reversed() { replace(range, with: []) }
    }
}
