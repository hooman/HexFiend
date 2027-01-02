public import HexFiendCore
public import Observation

/// Two sequences of bytes, side by side. Both are copies that nobody edits, so the differences stay true.
///
/// The window for comparing shows it. The model knows which bytes line up and which difference comes next; scrolling the two
/// views to them is up to the app.
///
/// Call ``stop()`` when the window closes: a comparison that is still going on keeps the files open.
@Observable
public final class ComparisonModel {
    /// One of the two.
    public nonisolated struct Side: Sendable {
        /// What to call it, usually the name of the file.
        public let name: String
        /// The bytes to compare.
        public let contents: ByteRope
        /// Where the contents begin in their file, if they are only a part of it.
        public let start: Int

        /// Describes one side.
        public init(name: String, contents: ByteRope, start: Int = 0) {
            self.name = name
            self.contents = contents
            self.start = start
        }
    }

    /// What to show of the differences on one side.
    public nonisolated struct Marks: Equatable, Sendable {
        /// The bytes that stand where the other side has different ones, in order.
        public fileprivate(set) var changed: [Range<Int>] = []
        /// The bytes that the other side does not have, in order.
        public fileprivate(set) var added: [Range<Int>] = []
        /// The places where the other side has bytes that are missing here, in order. All of these ranges are empty.
        public fileprivate(set) var missing: [Range<Int>] = []
    }

    /// How the two are lined up.
    public var alignment = ByteComparison.Alignment.shifting { didSet { if alignment != oldValue { compare() } } }
    /// The result, or `nil` as long as there is none.
    public private(set) var comparison: ByteComparison? {
        didSet { marks = (Marks(comparison, on: .left), Marks(comparison, on: .right)) }
    }
    /// Kept, as there can be millions and the window asks at every step.
    private var marks = (left: Marks(), right: Marks())
    /// Why there will be no result: some bytes could not be read.
    public private(set) var problem: ByteError?
    /// The number of the difference that was visited last, counting from 0.
    public private(set) var current: Int?

    private let left: (side: Side, editor: HexEditor)
    private let right: (side: Side, editor: HexEditor)
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Starts to compare.
    public init(_ left: Side, _ right: Side) {
        self.left = (left, HexEditor(left.contents, mode: .readOnly))
        self.right = (right, HexEditor(right.contents, mode: .readOnly))
        compare()
    }

    /// What was given for one side.
    public func content(_ side: ByteComparison.Side) -> Side { side == .left ? left.side : right.side }

    /// The editor to show for one side. It is read-only.
    public func editor(_ side: ByteComparison.Side) -> HexEditor { side == .left ? left.editor : right.editor }

    private func compare() {
        task?.cancel()
        (comparison, current, problem) = (nil, nil, nil)
        let (left, right) = (left.side.contents, right.side.contents)
        task = Task { [alignment] in
            do {
                let result = try await ByteComparison(of: left, and: right, alignment: alignment)
                if !Task.isCancelled { comparison = result }
            } catch {
                // Anything else only says that it was cancelled.
                if !Task.isCancelled { problem = error as? ByteError }
            }
        }
    }

    /// Stops comparing.
    public func stop() { task?.cancel() }

    /// Waits until there is a result, or none to come.
    package func finish() async { await task?.value }

    // MARK: Going through the differences

    /// Selects the next difference in a direction on both sides, starting over at the other end.
    ///
    /// - Returns: The difference, or `nil` if there is none.
    public func step(_ direction: HexEditor.Direction) -> ByteComparison.Difference? {
        guard let differences = comparison?.differences, !differences.isEmpty else { return nil }
        let count = differences.count
        let next =
            switch (current, direction) {
            case (nil, .forward): 0
            case (nil, .backward): count - 1
            case (let current?, .forward): (current + 1) % count
            case (let current?, .backward): (current + count - 1) % count
            }
        current = next
        left.editor.select(differences[next].left)
        right.editor.select(differences[next].right)
        return differences[next]
    }

    /// The offset on the other side that lines up with one on this side; the same one until that is known.
    public func counterpart(of offset: Int, on side: ByteComparison.Side) -> Int {
        comparison?.counterpart(of: offset, on: side) ?? offset
    }

    /// The bytes that one side has and the other does not, in order.
    public func differences(on side: ByteComparison.Side) -> [Range<Int>] {
        (comparison?.differences ?? []).map { side == .left ? $0.left : $0.right }.filter { !$0.isEmpty }
    }

    /// The same bytes, sorted by what is different about them, and the places where some are missing.
    public func marks(on side: ByteComparison.Side) -> Marks { side == .left ? marks.left : marks.right }
}

extension ComparisonModel.Marks {
    /// Sorts the differences. In each, the two sides go together as far as the shorter one reaches, which is also how the
    /// comparison lines them up; what the longer one has beyond that is missing in the other.
    fileprivate nonisolated init(_ comparison: ByteComparison?, on side: ByteComparison.Side) {
        for difference in comparison?.differences ?? [] {
            let (here, there) =
                side == .left ? (difference.left, difference.right) : (difference.right, difference.left)
            let end = here.lowerBound + min(here.count, there.count)
            if here.lowerBound < end { changed.append(here.lowerBound..<end) }
            if end < here.upperBound { added.append(end..<here.upperBound) }
            if here.count < there.count { missing.append(end..<end) }
        }
    }
}
