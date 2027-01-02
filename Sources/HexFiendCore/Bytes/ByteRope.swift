/// A sequence of bytes of any length that can be edited anywhere in logarithmic time.
///
/// A rope is a balanced tree whose nodes point at slices of ``ByteSource``s. Opening a 100 GB file makes a tree with one
/// node; inserting a byte in the middle makes a tree with three. Nothing is copied but the few nodes on the path to the
/// edit, and those are immutable and shared, so:
///
/// - **a copy is free,** and keeping one is all it takes to undo;
/// - **any copy can be read from any thread** while the original goes on being edited.
///
/// ```swift
/// var rope = try ByteRope(contentsOf: "/bin/ls")
/// let original = rope
/// rope.replaceSubrange(0..<4, with: ByteRope([0xCA, 0xFE, 0xBA, 0xBE]))
/// try original.read(0..<4)   // still the original bytes
/// ```
///
/// The technique is a persistent, join-based AVL tree: every operation is written in terms of `join` and `split`
/// (Blelloch, Ferizovic and Sun, "Just Join for Parallel Ordered Sets", 2016).
public struct ByteRope: Sendable {
    private var root: Node?

    /// Creates an empty rope.
    public init() {}

    /// Creates a rope over the whole of a source.
    public init(_ source: some ByteSource) {
        self.init(Piece(source: source, range: 0..<source.count))
    }

    /// Creates a rope holding these bytes in memory.
    public init(_ bytes: some Sequence<UInt8>) {
        self.init(MemorySource(bytes: Array(bytes)))
    }

    /// Creates a rope that repeats one byte, in constant space.
    ///
    /// - Precondition: `count` is not negative.
    public init(repeating byte: UInt8, count: Int) {
        self.init(FillSource(byte: byte, count: count))
    }

    /// Creates a rope that repeats some bytes until there are `count`, in very little space.
    ///
    /// The last repetition is cut off where `count` says so. Repeating no bytes makes an empty rope, whatever `count` is.
    public init(repeating pattern: [UInt8], count: Int) {
        self.init(pattern)
        guard !pattern.isEmpty else { return }
        // Appending a rope to itself doubles it, and both halves are the same tree.
        while self.count < count { append(self) }
        self = self[0..<count]
    }

    /// Opens a file and creates a rope over it, without reading its contents.
    public init(contentsOf path: String) throws(ByteError) {
        self.init(try FileSource(path: path))
    }

    private init(_ piece: Piece) {
        root = piece.range.isEmpty ? nil : Node(nil, piece, nil)
    }

    private init(root: Node?) {
        self.root = root
    }

    /// The number of bytes.
    public var count: Int { root.count }

    /// Whether there are no bytes.
    public var isEmpty: Bool { root == nil }

    // MARK: Editing

    /// A part of the rope, sharing its storage.
    ///
    /// - Precondition: `range` lies within the rope.
    /// - Complexity: O(log *n*) in the number of pieces.
    public subscript(range: Range<Int>) -> ByteRope {
        precondition(range.lowerBound >= 0 && range.upperBound <= count, "The range is outside the rope")
        let (head, _) = Node.split(root, at: range.upperBound)
        return ByteRope(root: Node.split(head, at: range.lowerBound).right)
    }

    /// Replaces a range with other bytes, which may be fewer, more or none.
    ///
    /// - Parameters:
    ///   - range: The bytes to remove; empty to insert.
    ///   - replacement: The bytes to put there.
    /// - Precondition: `range` lies within the rope.
    /// - Complexity: O(log *n*) in the number of pieces.
    public mutating func replaceSubrange(_ range: Range<Int>, with replacement: ByteRope) {
        precondition(range.lowerBound >= 0 && range.upperBound <= count, "The range is outside the rope")
        let (head, rest) = Node.split(root, at: range.lowerBound)
        let (_, tail) = Node.split(rest, at: range.count)
        root = Node.concatenate(Node.concatenate(head, replacement.root), tail)
    }

    /// Adds bytes at the end.
    public mutating func append(_ other: ByteRope) {
        root = Node.concatenate(root, other.root)
    }

    // MARK: Reading

    /// Reads a range into an array.
    ///
    /// - Parameter range: The bytes to read. Keep it to what you need: this allocates.
    /// - Precondition: `range` lies within the rope.
    public func read(_ range: Range<Int>) throws(ByteError) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: range.count)
        var span = bytes.mutableSpan
        var buffer = unsafe span.mutableBytes  // safe for UInt8: every bit pattern is a value
        try read(into: &buffer, at: range.lowerBound)
        return bytes
    }

    /// Fills a buffer with the bytes starting at `offset`.
    ///
    /// - Parameters:
    ///   - buffer: The destination, filled completely.
    ///   - offset: Where to start reading.
    /// - Precondition: As many bytes as the buffer holds follow `offset`.
    public func read(into buffer: inout MutableRawSpan, at offset: Int) throws(ByteError) {
        let range = offset..<offset + buffer.byteCount
        precondition(offset >= 0 && range.upperBound <= count, "The range is outside the rope")
        guard let root, !range.isEmpty else { return }
        try root.read(range, into: &buffer, bufferStart: 0)
    }

    // MARK: Structure

    /// One unbroken stretch of a rope that comes from a single source.
    public struct Piece: Sendable {
        /// Where the bytes come from.
        public let source: any ByteSource
        /// Which bytes of the source these are.
        public let range: Range<Int>

        /// Whether these bytes were typed, pasted or filled in rather than read from a file or a custom source.
        public var isEdit: Bool { source is MemorySource || source is FillSource }
    }

    /// The pieces that make up a range, in order, clipped to it, each with its position in the rope.
    ///
    /// Useful to save only what changed, or to show which bytes are edits. Parts of `range` outside the rope are ignored.
    public func pieces(in range: Range<Int>? = nil) -> [(position: Int, piece: Piece)] {
        var result: [(position: Int, piece: Piece)] = []
        root?.visit(range ?? 0..<count, start: 0) { result.append(($0, $1)) }
        return result
    }

    /// Whether all bytes are edits, as in a document that has never been in a file. Takes no time, whatever the number of edits.
    package var isNew: Bool { root?.isNew ?? true }

    /// The parts of a range that are edits rather than bytes of a file.
    public func editedRanges(in range: Range<Int>) -> RangeSet<Int> {
        RangeSet(pieces(in: range).lazy.filter(\.piece.isEdit).map { $0.position..<$0.position + $0.piece.range.count })
    }
}

extension ByteRope: ExpressibleByArrayLiteral {
    /// Creates a rope from literal bytes.
    public init(arrayLiteral elements: UInt8...) {
        self.init(elements)
    }
}

// MARK: - The tree

/// One node: a piece, with everything before it on the left and everything after it on the right.
///
/// - Invariant: No piece is empty, and the heights of siblings differ by at most one.
private final class Node: Sendable {
    typealias Piece = ByteRope.Piece

    let left: Node?
    let piece: Piece
    let right: Node?
    let count: Int
    let height: Int
    /// Whether all pieces are edits.
    let isNew: Bool

    init(_ left: Node?, _ piece: Piece, _ right: Node?) {
        self.left = left
        self.piece = piece
        self.right = right
        count = left.count + piece.range.count + right.count
        height = max(left.height, right.height) + 1
        isNew = piece.isEdit && left?.isNew ?? true && right?.isNew ?? true
    }

    // MARK: Building

    /// Joins two trees around a piece, descending the taller one until the heights match and rebalancing on the way up.
    static func join(_ left: Node?, _ piece: Piece, _ right: Node?) -> Node {
        if let left, left.height > right.height + 1 {
            return balanced(left.left, left.piece, join(left.right, piece, right))
        }
        if let right, right.height > left.height + 1 {
            return balanced(join(left, piece, right.left), right.piece, right.right)
        }
        return Node(left, piece, right)
    }

    /// Makes a node whose children's heights differ by at most two, restoring the invariant with AVL rotations.
    private static func balanced(_ left: Node?, _ piece: Piece, _ right: Node?) -> Node {
        if let left, left.height > right.height + 1 {
            guard let inner = left.right, inner.height > left.left.height else {
                return Node(left.left, left.piece, Node(left.right, piece, right))
            }
            return Node(Node(left.left, left.piece, inner.left), inner.piece, Node(inner.right, piece, right))
        }
        if let right, right.height > left.height + 1 {
            guard let inner = right.left, inner.height > right.right.height else {
                return Node(Node(left, piece, right.left), right.piece, right.right)
            }
            return Node(Node(left, piece, inner.left), inner.piece, Node(inner.right, right.piece, right.right))
        }
        return Node(left, piece, right)
    }

    /// Splits a tree in two at an offset, cutting a piece in half if it straddles the offset.
    static func split(_ node: Node?, at offset: Int) -> (left: Node?, right: Node?) {
        guard let node else { return (nil, nil) }
        let start = node.left.count
        let end = start + node.piece.range.count
        if offset <= start {
            let (head, tail) = split(node.left, at: offset)
            return (head, join(tail, node.piece, node.right))
        }
        if offset >= end {
            let (head, tail) = split(node.right, at: offset - end)
            return (join(node.left, node.piece, head), tail)
        }
        let cut = node.piece.range.lowerBound + offset - start
        let head = Piece(source: node.piece.source, range: node.piece.range.lowerBound..<cut)
        let tail = Piece(source: node.piece.source, range: cut..<node.piece.range.upperBound)
        return (join(node.left, head, nil), join(nil, tail, node.right))
    }

    /// Joins two trees end to end, merging the pieces that meet when they can be one.
    static func concatenate(_ left: Node?, _ right: Node?) -> Node? {
        guard let left else { return right }
        guard let right else { return left }
        let (head, last) = left.removingLast()
        let (first, tail) = right.removingFirst()
        guard let merged = last.merged(with: first) else { return join(left, first, tail) }
        return join(head, merged, tail)
    }

    private func removingLast() -> (rest: Node?, last: Piece) {
        guard let right else { return (left, piece) }
        let (rest, last) = right.removingLast()
        return (Node.join(left, piece, rest), last)
    }

    private func removingFirst() -> (first: Piece, rest: Node?) {
        guard let left else { return (piece, right) }
        let (first, rest) = left.removingFirst()
        return (first, Node.join(rest, piece, right))
    }

    // MARK: Reading

    /// Calls `body` with each piece that overlaps `range`, clipped to it. `start` is where this subtree begins.
    func visit(_ range: Range<Int>, start: Int, _ body: (Int, Piece) -> Void) {
        let pieceStart = start + left.count
        let pieceEnd = pieceStart + piece.range.count
        if range.lowerBound < pieceStart { left?.visit(range, start: start, body) }
        let overlap = range.clamped(to: pieceStart..<pieceEnd)
        if !overlap.isEmpty { body(overlap.lowerBound, piece.slice(overlap, startingAt: pieceStart)) }
        if range.upperBound > pieceEnd { right?.visit(range, start: pieceEnd, body) }
    }

    /// Reads a range of this subtree. Not built on `visit`, so that a buffer can be passed down without a closure
    /// capturing it, and an error can stop the walk.
    func read(_ range: Range<Int>, into buffer: inout MutableRawSpan, bufferStart: Int) throws(ByteError) {
        let pieceStart = left.count
        let pieceEnd = pieceStart + piece.range.count
        if let left, range.lowerBound < pieceStart {
            try left.read(range.clamped(to: 0..<pieceStart), into: &buffer, bufferStart: bufferStart)
        }
        let overlap = range.clamped(to: pieceStart..<pieceEnd)
        if !overlap.isEmpty {
            let target = bufferStart + overlap.lowerBound - range.lowerBound
            let source = piece.slice(overlap, startingAt: pieceStart)
            try source.source.read(source.range, into: &buffer, at: target)
        }
        if let right, range.upperBound > pieceEnd {
            let rest = max(range.lowerBound, pieceEnd)..<range.upperBound
            try right.read(
                rest.lowerBound - pieceEnd..<rest.upperBound - pieceEnd, into: &buffer,
                bufferStart: bufferStart + rest.lowerBound - range.lowerBound)
        }
    }
}

/// An empty tree has no bytes and no height, so callers need not unwrap to ask.
extension Node? {
    fileprivate var count: Int { self?.count ?? 0 }
    fileprivate var height: Int { self?.height ?? 0 }
}

extension ByteRope.Piece {
    /// Small edits next to each other are copied together up to this size. Typing a paragraph then makes one piece
    /// rather than hundreds, and each keystroke copies at most this much.
    private static let mergeLimit = 4096

    fileprivate func slice(_ overlap: Range<Int>, startingAt start: Int) -> Self {
        let offset = range.lowerBound - start
        return Self(source: source, range: overlap.lowerBound + offset..<overlap.upperBound + offset)
    }

    /// One piece equal to this one followed by `next`, or `nil` when they are best left apart.
    fileprivate func merged(with next: Self) -> Self? {
        switch (source, next.source) {
        case (let file as FileSource, let other as FileSource)
        where file === other && range.upperBound == next.range.lowerBound:
            // The two halves of a file rejoin when what was inserted between them is removed again.
            return Self(source: file, range: range.lowerBound..<next.range.upperBound)
        case (let memory as MemorySource, let other as MemorySource)
        where range.count + next.range.count <= Self.mergeLimit:
            let bytes = Array(memory.bytes[range]) + other.bytes[next.range]
            return Self(source: MemorySource(bytes: bytes), range: 0..<bytes.count)
        default:
            return nil
        }
    }
}
