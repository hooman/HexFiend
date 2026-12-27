/// Why a search could not start: what is wrong with what was typed.
///
/// ``description`` is a complete English sentence, for logs and the command line. An app that imports `HexFiend` gets one in
/// the user's language from `localizedDescription`.
public enum SearchError: Error, Equatable, Sendable {
    /// There is nothing to look for.
    case empty
    /// A character is not a hexadecimal digit.
    case notADigit(Character)
    /// The last byte has only one digit.
    case oddDigits
    /// A character does not exist in the encoding.
    ///
    /// Indirect, because every call of the recursive parser reserves room for this type, and a thread has little stack.
    indirect case notInEncoding(Character, TextEncoding)
    /// The expression also matches no bytes at all, and those are everywhere.
    case matchesNothing
    /// The expression would take too much memory.
    case tooLarge
    /// The parentheses are nested too deeply.
    case tooDeep
    /// There is a `)` without a `(`.
    case unopenedParenthesis
    /// A `(` is never closed.
    case unclosedParenthesis
    /// A `[` is never closed.
    case unclosedBracket
    /// A range in brackets ends before it starts, as in `[z-a]`.
    case reversedRange
    /// A `*`, `+`, `?` or `{` has nothing before it.
    case nothingToRepeat(Character)
    /// Something is to be repeated twice, as in `a**`.
    case repeatedTwice
    /// What is in braces is not a count.
    case malformedCount
    /// The expression ends with a backslash.
    case unfinishedEscape
    /// A `\\x` without two hexadecimal digits.
    case malformedByte
    /// A letter that has no meaning after a backslash.
    case unknownEscape(Character)
}

extension SearchError: CustomStringConvertible {
    /// The explanation in English.
    public var description: String {
        switch self {
        case .empty: "There is nothing to look for."
        case .notADigit(let character): "“\(character)” is not a hexadecimal digit."
        case .oddDigits: "The last byte has only one digit."
        case .notInEncoding(let character, let encoding): "“\(character)” does not exist in \(encoding.name)."
        case .matchesNothing: "This expression also matches nothing at all."
        case .tooLarge: "This expression is too large."
        case .tooDeep: "The parentheses are nested too deeply."
        case .unopenedParenthesis: "There is a “)” without a “(”."
        case .unclosedParenthesis: "A “(” is never closed."
        case .unclosedBracket: "A “[” is never closed."
        case .reversedRange: "A range in brackets runs backward."
        case .nothingToRepeat(let character): "There is nothing before “\(character)” to repeat."
        case .repeatedTwice: "Put parentheses around what is to be repeated a second time."
        case .malformedCount: "Write a count as {3}, {3,} or {3,5}, up to 1000."
        case .unfinishedEscape: "There is nothing after the last “\\”."
        case .malformedByte: "Write a byte as \\x and two hexadecimal digits."
        case .unknownEscape(let character): "“\\\(character)” has no meaning here."
        }
    }
}

/// Something to look for in a rope.
///
/// ```swift
/// let search = try ByteSearch(hex: "7F 45 4C 46")
/// if let match = try await search.firstMatch(in: rope) { … }
///
/// for try await update in search.matches(in: rope) {
///     print(update.matches, update.progress)
/// }
/// ```
///
/// A search reads the rope in windows of a few megabytes, several at a time on different cores, and hands back results
/// in order. The rope is a value, so editing can go on meanwhile.
public struct ByteSearch: Sendable {
    private enum Matcher: Sendable {
        case pattern(BytePattern)
        case regex(ByteRegex)
    }

    private let matcher: Matcher

    /// Looks for bytes written in hexadecimal, where `?` stands for any digit: `DE ?? BE 4?`.
    public init(hex: String) throws(SearchError) {
        matcher = .pattern(try BytePattern(hex: hex))
    }

    /// Looks for text.
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - encoding: How the text is stored in the bytes.
    ///   - ignoringCase: Whether `a` also finds `A`. The few letters whose two forms differ in more than one byte, such as
    ///     `ÿ` and `Ÿ` in UTF-8, are found only as given.
    public init(text: String, encoding: TextEncoding = .utf8, ignoringCase: Bool = false) throws(SearchError) {
        matcher = .pattern(try BytePattern(text: text, encoding: encoding, ignoringCase: ignoringCase))
    }

    /// Looks for a regular expression over bytes; the article “Searching” lists the syntax.
    public init(regex: String, ignoringCase: Bool = false) throws(SearchError) {
        matcher = .regex(try ByteRegex(regex, ignoringCase: ignoringCase))
    }

    /// Looks for exactly these bytes.
    ///
    /// - Precondition: `bytes` is not empty.
    public init(bytes: [UInt8]) {
        matcher = .pattern(BytePattern(bytes.map { ByteSet(CollectionOfOne($0)) }))
    }

    /// The most bytes one match can have, which is how far windows must overlap.
    private var longestMatch: Int {
        switch matcher {
        case .pattern(let pattern): pattern.positions.count
        case .regex: ByteRegex.longestMatch
        }
    }

    // MARK: Searching

    /// Part of the results of a search.
    public struct Update: Sendable {
        /// The next matches, in order. They never overlap.
        public let matches: [Range<Int>]
        /// How many bytes have been searched so far.
        public let searched: Int
        /// How much of the whole has been searched, from 0 to 1.
        public let progress: Double
    }

    /// Finds the nearest match.
    ///
    /// - Parameters:
    ///   - rope: The bytes to search.
    ///   - range: Where to look, or `nil` for everywhere. The whole match must be inside, and the range inside the rope.
    ///   - direction: ``HexEditor/Direction/forward`` for the first match in the range, or
    ///     ``HexEditor/Direction/backward`` for the last.
    /// - Returns: The match, or `nil` if there is none.
    /// - Throws: A ``ByteError`` if some bytes cannot be read, or `CancellationError`.
    @concurrent
    public func firstMatch(
        in rope: ByteRope, range: Range<Int>? = nil, direction: HexEditor.Direction = .forward
    ) async throws -> Range<Int>? {
        var result: Range<Int>?
        try await scan(rope, range ?? 0..<rope.count, direction, stopsAtFirst: true) { matches, _ in
            result = direction == .forward ? matches.first : matches.last
            return result == nil
        }
        return result
    }

    /// Finds every match, reporting progress along the way.
    ///
    /// The stream ends after the last update, or throws a ``ByteError`` if some bytes cannot be read. Stop iterating, or
    /// cancel the task, to stop the search.
    ///
    /// - Important: Cancelling the task that iterates makes the stream *end*, as if everything had been searched; that is
    ///   how `AsyncThrowingStream` works. Check `Task.isCancelled` before you call the result complete.
    public func matches(in rope: ByteRope, range: Range<Int>? = nil) -> AsyncThrowingStream<Update, any Error> {
        let range = range ?? 0..<rope.count
        // Updates that are not read yet are kept, however many: each holds matches that would be missed otherwise.
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await scan(rope, range, .forward, stopsAtFirst: false) { matches, searched in
                        let progress = range.isEmpty ? 1 : Double(searched) / Double(range.count)
                        continuation.yield(Update(matches: matches, searched: searched, progress: progress))
                        return true
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Windows

    private static let windowSize = 4 << 20
    /// More windows in flight than this no longer makes a search faster; the disk or the memory bus is busy by then.
    private static let parallelism = 8

    /// One window's worth of results.
    private struct Found: Sendable {
        let window: Range<Int>
        let matches: [Range<Int>]
    }

    /// Searches window by window, in parallel, and calls `body` with the results in order until it returns `false`.
    @concurrent
    private func scan(
        _ rope: ByteRope, _ range: Range<Int>, _ direction: HexEditor.Direction, stopsAtFirst: Bool,
        _ body: ([Range<Int>], _ searched: Int) throws -> Bool
    ) async throws {
        var starts = Array(stride(from: range.lowerBound, to: range.upperBound, by: Self.windowSize))[...]
        if direction == .backward { starts.reverse() }
        let stopsAtFirst = stopsAtFirst && direction == .forward  // backward, the last one in a window is wanted

        try await withThrowingTaskGroup(of: (Int, Found).self) { group in
            defer { group.cancelAll() }
            var waiting: [Int: Found] = [:]
            var issued = 0
            var delivered = 0
            var searched = 0
            var previousEnd = range.lowerBound

            func issue() {
                guard let start = starts.popFirst() else { return }
                let window = start..<min(start + Self.windowSize, range.upperBound)
                let number = issued
                issued += 1
                group.addTask {
                    try Task.checkCancellation()
                    let matches = try find(
                        in: rope, startingIn: window, endingBy: range.upperBound, stopsAtFirst: stopsAtFirst)
                    return (number, Found(window: window, matches: matches))
                }
            }

            for _ in 0..<Self.parallelism { issue() }
            while let (number, found) = try await group.next() {
                waiting[number] = found
                while var found = waiting.removeValue(forKey: delivered) {
                    if direction == .forward, let first = found.matches.first, first.lowerBound < previousEnd {
                        // The last match of the previous window reached into this one, so this window started counting
                        // in the wrong place. Rare enough to simply do it again.
                        let rest = min(previousEnd, found.window.upperBound)..<found.window.upperBound
                        found = Found(
                            window: found.window,
                            matches: try find(
                                in: rope, startingIn: rest, endingBy: range.upperBound, stopsAtFirst: stopsAtFirst))
                    }
                    if let last = found.matches.last { previousEnd = last.upperBound }
                    delivered += 1
                    searched += found.window.count
                    guard try body(found.matches, searched) else { return }
                    issue()
                }
            }
        }
    }

    /// Finds the matches that start in `window`, reading as far past it as the longest match could reach.
    private func find(
        in rope: ByteRope, startingIn window: Range<Int>, endingBy limit: Int, stopsAtFirst: Bool
    ) throws -> [Range<Int>] {
        guard !window.isEmpty else { return [] }
        let bytes = try rope.read(window.lowerBound..<min(window.upperBound + longestMatch - 1, limit))
        return switch matcher {
        case .pattern(let pattern):
            try collect(window, stopsAtFirst) { pattern.firstMatch(in: bytes.span, from: $0) }
        case .regex(let regex):
            try collect(window, stopsAtFirst) { [scanner = ByteRegex.Scanner(regex)] in
                scanner.firstMatch(in: bytes.span, from: $0)
            }
        }
    }

    private func collect(
        _ window: Range<Int>, _ stopsAtFirst: Bool, _ next: (Int) -> Range<Int>?
    ) throws -> [Range<Int>] {
        var matches: [Range<Int>] = []
        var position = 0
        while let match = next(position), match.lowerBound < window.count {
            matches.append(match.lowerBound + window.lowerBound..<match.upperBound + window.lowerBound)
            guard !stopsAtFirst else { break }
            position = match.upperBound
            // An expression such as `a(.*b)?` looks at the whole window before it settles for each “a”. That is slow in
            // the worst case, like in every engine of this kind, so it must at least be possible to stop it.
            try Task.checkCancellation()
        }
        return matches
    }

    // MARK: Replacing

    /// Replaces every match, and returns the new bytes and the number of replacements.
    ///
    /// - Parameters:
    ///   - rope: The bytes to search.
    ///   - range: Where to look, or `nil` for everywhere.
    ///   - replacement: What to put in place of each match.
    ///   - progress: Called with a value from 0 to 1 as the search goes on.
    /// - Throws: A ``ByteError`` if some bytes cannot be read, or `CancellationError`.
    @concurrent
    public func replaceAll(
        in rope: ByteRope, range: Range<Int>? = nil, with replacement: [UInt8],
        progress: @Sendable (Double) -> Void = { _ in }
    ) async throws -> (contents: ByteRope, count: Int) {
        let range = range ?? 0..<rope.count
        var builder = RopeBuilder(source: rope)
        var count = 0
        try await scan(rope, range, .forward, stopsAtFirst: false) { matches, searched in
            for match in matches { try builder.replace(match, with: replacement) }
            count += matches.count
            progress(Double(searched) / Double(max(range.count, 1)))
            return true
        }
        return (try builder.finish(), count)
    }
}

/// Builds the result of many replacements in one pass.
///
/// Splitting the rope once per match would leave a tree node for every match and every gap between two: replacing each
/// line end of a text file would take more memory than the file. Short gaps are copied instead.
private struct RopeBuilder {
    let source: ByteRope
    private var result = ByteRope()
    private var pending: [UInt8] = []
    private var position = 0

    private static let shortestSharedGap = 1024
    private static let chunkSize = 256 << 10

    init(source: ByteRope) {
        self.source = source
    }

    mutating func replace(_ range: Range<Int>, with bytes: [UInt8]) throws(ByteError) {
        try keep(upTo: range.lowerBound)
        pending += bytes
        position = range.upperBound
        if pending.count >= Self.chunkSize { flush() }
    }

    mutating func finish() throws(ByteError) -> ByteRope {
        try keep(upTo: source.count)
        flush()
        return result
    }

    private mutating func keep(upTo end: Int) throws(ByteError) {
        let gap = position..<end
        if gap.count < Self.shortestSharedGap {
            pending += try source.read(gap)
        } else {
            flush()
            result.append(source[gap])
        }
    }

    private mutating func flush() {
        result.append(ByteRope(pending))
        pending.removeAll(keepingCapacity: true)
    }
}
