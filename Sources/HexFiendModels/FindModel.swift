public import HexFiendCore
public import Observation

/// A search in one document: what to look for, what was found, and how far it has come.
///
/// The bar for finding shows it. The model knows no windows and says as a value what is wrong; the app finds the words.
///
/// There are two searches. One collects all matches for the marks and the list, and starts over with every change. The other,
/// ``next(_:)``, looks for a single one from the caret, so that Return works at once in a file of any size.
@Observable
public final class FindModel {
    /// How to read the pattern.
    public nonisolated enum Kind: String, CaseIterable, Identifiable, Sendable {
        /// As characters, in the encoding with ``FindModel/encodingID``.
        case text
        /// As hexadecimal digits, with `?` for any digit.
        case hex
        /// As a regular expression over bytes.
        case regex

        /// The kind itself, for use in lists.
        public var id: Self { self }
    }

    /// Why there is no result, or no replacement.
    public nonisolated enum Problem: Equatable, Sendable {
        /// The pattern cannot be understood. While it is being typed, this is the normal state of affairs.
        case pattern(SearchError)
        /// Some bytes could not be read.
        case reading(ByteError)
        /// The replacement has characters that are not hexadecimal digits, or half a byte.
        case replacementIsNotHex
        /// The replacement has characters that do not exist in the encoding.
        case replacementNotInEncoding(TextEncoding)
        /// While overwriting, the replacement must be as long as the match.
        case lengthMustStay
    }

    /// How to read the pattern.
    public var kind = Kind.text { didSet { if kind != oldValue { restart() } } }
    /// What to look for, as it was typed.
    public var pattern = "" { didSet { if pattern != oldValue { restart() } } }
    /// What to put in its place, as it was typed: digits if the pattern is hexadecimal, and text otherwise.
    public var replacement = ""
    /// Whether `a` also finds `A`.
    public var ignoresCase = true { didSet { if ignoresCase != oldValue { restart() } } }
    /// The part of the document to search, if not all of it.
    public var scope: Range<Int>? { didSet { if scope != oldValue { restart() } } }
    /// The part to search as far as it still exists: edits do not move it, and may leave it past the end.
    private var range: Range<Int> { (scope ?? 0..<editor.count).clamped(to: 0..<editor.count) }
    /// The encoding of the text, by its ``TextEncoding/id``.
    public var encodingID = TextEncoding.utf8.id { didSet { if encodingID != oldValue { restart() } } }

    /// All matches found so far, in order.
    public private(set) var matches: [Range<Int>] = []
    /// How much has been searched, or `nil` if no search is going on.
    public private(set) var progress: Double?
    /// What is wrong, if anything.
    public private(set) var problem: Problem?

    private let editor: HexEditor
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Enough to page through and to count; a search for one zero byte in a disk image would fill the memory.
    public static let limit = 1_000_000

    /// Makes a search that looks for nothing yet.
    public init(editor: HexEditor) { self.editor = editor }

    // MARK: Finding everything

    /// Starts over because the question has changed.
    private func restart() {
        task?.cancel()
        (matches, progress, problem) = ([], nil, nil)
        guard !pattern.isEmpty else { return }
        let (contents, range) = (editor.contents, range)
        let search: ByteSearch
        do throws(SearchError) {
            search = try makeSearch()
        } catch {
            problem = .pattern(error)
            return
        }
        progress = 0
        task = Task {
            // Wait for the next key before starting something large. If that came, the search below stops at once.
            try? await Task.sleep(for: .milliseconds(120))
            do {
                for try await update in search.matches(in: contents, range: range) {
                    guard !Task.isCancelled else { return }
                    matches += update.matches
                    progress = update.progress
                    guard matches.count < Self.limit else { break }
                }
            } catch {
                guard !Task.isCancelled else { return }
                report(error)
            }
            // A search that was cancelled ends like one that is done, but by now `progress` belongs to the next one.
            if !Task.isCancelled { progress = nil }
        }
    }

    /// Searches again after an edit; called by the bar while it is open.
    public func refresh() { restart() }

    /// Stops the search, keeping what it has found.
    public func stop() {
        task?.cancel()
        progress = nil
    }

    /// Waits until everything is found, or the search is stopped.
    package func finish() async { await task?.value }

    /// Reading is all that can fail once a search runs; whatever else is thrown only says that it was cancelled.
    private func report(_ error: any Error) {
        if let error = error as? ByteError { problem = .reading(error) }
    }

    private func makeSearch() throws(SearchError) -> ByteSearch {
        switch kind {
        case .text: try ByteSearch(text: pattern, encoding: encoding, ignoringCase: ignoresCase)
        case .hex: try ByteSearch(hex: pattern)
        case .regex: try ByteSearch(regex: pattern, ignoringCase: ignoresCase)
        }
    }

    private var encoding: TextEncoding { TextEncoding(named: encodingID) ?? .utf8 }

    // MARK: Going from one to the next

    /// The match that is selected, counting from 0.
    public var current: Int? {
        let selection = editor.selection.bounds
        let index = firstIndex(from: selection.lowerBound)
        return index < matches.count && matches[index] == selection ? index : nil
    }

    /// The place in `matches` of the first one that starts at or after an offset.
    private func firstIndex(from offset: Int) -> Int {
        var (low, high) = (0, matches.count)
        while low < high {
            let middle = (low + high) / 2
            if matches[middle].lowerBound < offset { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// Finds the next match, whether or not the search for all of them has come that far.
    ///
    /// Starts over at the other end when there is none left.
    public func next(_ direction: HexEditor.Direction) async -> Range<Int>? {
        guard !pattern.isEmpty, let search = try? makeSearch() else { return nil }
        let contents = editor.contents
        let whole = range
        // From just inside the selection, so that the match that is selected now is not found again.
        let selection = editor.selection.bounds
        let step = selection.isEmpty ? 0 : 1
        let rest =
            direction == .forward
            ? selection.lowerBound + step..<max(whole.upperBound, selection.lowerBound + step)
            : min(whole.lowerBound, selection.upperBound - step)..<selection.upperBound - step
        let part = rest.clamped(to: whole)
        do {
            if let match = try await search.firstMatch(in: contents, range: part, direction: direction) { return match }
            return try await search.firstMatch(in: contents, range: whole, direction: direction)
        } catch {
            report(error)
            return nil
        }
    }

    // MARK: Replacing

    /// The bytes to put in place of a match, or `nil` after saying in ``problem`` what is wrong with them.
    ///
    /// For a pattern, too, the replacement is plain text: there are no groups to refer to.
    private func replacementBytes() -> [UInt8]? {
        let bytes = kind == .hex ? HexText.bytes(replacement) : encoding.encode(replacement)
        if bytes == nil {
            problem = kind == .hex ? .replacementIsNotHex : .replacementNotInEncoding(encoding)
        }
        return bytes
    }

    /// Whether the length of the document has to stay the same, and says so.
    private func refusesChangeOfLength() -> Bool {
        guard editor.mode == .overwrite else { return false }
        problem = .lengthMustStay
        return true
    }

    /// Replaces the selected match.
    ///
    /// - Parameter name: The edit in the user's words, for the Undo menu.
    /// - Returns: Whether it did. It does not if the selection is no match, or if there is a ``problem``.
    public func replaceCurrent(named name: String) -> Bool {
        guard let bytes = replacementBytes(), let current else { return false }
        if bytes.count != matches[current].count, refusesChangeOfLength() { return false }
        editor.replace(matches[current], with: ByteRope(bytes), named: name)
        restart()
        return true
    }

    /// Replaces every match at once, as a single edit.
    ///
    /// - Parameter name: The edit in the user's words, for the Undo menu.
    /// - Returns: Whether it did. It does not if there is nothing to replace, if there is a ``problem``, or if somebody has
    ///   edited the document in the meantime.
    public func replaceAll(named name: String) async -> Bool {
        guard editor.isEditable, let bytes = replacementBytes(), let search = try? makeSearch() else { return false }
        let (contents, revision) = (editor.contents, editor.revision)
        task?.cancel()  // or it would go on writing to `progress`
        progress = 0
        defer { progress = nil }
        do {
            let (result, count) = try await search.replaceAll(in: contents, range: range, with: bytes)
            if result.count != contents.count, refusesChangeOfLength() { return false }
            // Someone may have typed in the meantime. Their work is worth more than ours.
            guard count > 0, editor.revision == revision else { return false }
            editor.replaceContents(with: result, named: name)
            restart()
            return true
        } catch {
            report(error)
            return false
        }
    }
}
