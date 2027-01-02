/// The differences between two sequences of bytes.
///
/// ```swift
/// let comparison = try await ByteComparison(of: old, and: new)
/// for difference in comparison.differences {
///     print("\(difference.left) became \(difference.right)")
/// }
/// ```
public struct ByteComparison: Sendable {
    /// A place where the two sides disagree: these bytes on the left stand where those are on the right.
    ///
    /// An empty range means that bytes were only added, or only removed.
    public struct Difference: Equatable, Sendable {
        /// The bytes on the left.
        public let left: Range<Int>
        /// The bytes on the right.
        public let right: Range<Int>

        /// Creates a difference.
        public init(left: Range<Int>, right: Range<Int>) {
            self.left = left
            self.right = right
        }
    }

    /// How to line up the two sides.
    public enum Alignment: String, CaseIterable, Sendable {
        /// Follow bytes that were inserted or removed, so that what comes after them still lines up.
        case shifting
        /// Compare each byte with the one at the same offset. Right for disks, memory dumps and fixed records.
        case fixed
    }

    /// One of the two sides.
    public enum Side: CaseIterable, Sendable {
        /// The first rope given.
        case left
        /// The second rope given.
        case right

        /// The other one.
        public var opposite: Side { self == .left ? .right : .left }
    }

    /// The differences, in order.
    public let differences: [Difference]

    /// Compares two ropes.
    ///
    /// - Parameters:
    ///   - left: The first rope.
    ///   - right: The second rope.
    ///   - alignment: How to line them up.
    /// - Throws: A ``ByteError`` if some bytes cannot be read, or `CancellationError`.
    @concurrent
    public init(of left: ByteRope, and right: ByteRope, alignment: Alignment = .shifting) async throws {
        var comparer = Comparer(left: left, right: right)
        switch alignment {
        case .fixed: try comparer.compareInPlace(0..<left.count, 0..<right.count)
        case .shifting: try comparer.compare(0..<left.count, 0..<right.count, blockSizes: [4096, 256, 32][...])
        }
        differences = comparer.differences
    }

    /// The offset on the other side that lines up with one on this side.
    ///
    /// Inside a difference the two sides advance together as far as the shorter one goes.
    ///
    /// - Parameters:
    ///   - offset: An offset on `side`.
    ///   - side: Which side the offset is on.
    /// - Complexity: O(log *n*) in the number of differences.
    public func counterpart(of offset: Int, on side: Side) -> Int {
        func here(_ difference: Difference) -> Range<Int> { side == .left ? difference.left : difference.right }
        func there(_ difference: Difference) -> Range<Int> { side == .left ? difference.right : difference.left }
        // Binary search for the last difference that starts at or before the offset.
        var (low, high) = (0, differences.count)
        while low < high {
            let middle = (low + high) / 2
            if here(differences[middle]).lowerBound <= offset { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return offset }
        let (from, to) = (here(differences[low - 1]), there(differences[low - 1]))
        if offset >= from.upperBound { return to.upperBound + offset - from.upperBound }
        return min(to.lowerBound + offset - from.lowerBound, to.upperBound)
    }
}

/// Finds the differences, coarse to fine.
///
/// The classic algorithm (Myers, 1986) finds the shortest edit script but needs time proportional to the size of the
/// files times the number of differences, which is hopeless for large binaries. So, as rsync and git do with large
/// files, we first look for big blocks that occur on both sides and only then work inward:
///
/// 1. trim what is equal at both ends;
/// 2. cut both sides into blocks *where the content says so*, so that an insertion moves the cuts along with the bytes;
/// 3. pair up blocks that occur exactly once on each side, keep the longest run of pairs that are in order (patience
///    diff), and grow each pair as far as the bytes agree;
/// 4. repeat between the pairs with smaller blocks, and finish small gaps with Myers.
///
/// The result is always correct (what is reported as equal is equal) but not always the shortest possible.
private struct Comparer {
    let left: ByteRope
    let right: ByteRope
    var differences: [ByteComparison.Difference] = []

    // MARK: Coarse

    mutating func compare(_ a: Range<Int>, _ b: Range<Int>, blockSizes: ArraySlice<Int>) throws {
        try Task.checkCancellation()
        let head = try equalCount(from: a.lowerBound, b.lowerBound, limit: min(a.count, b.count))
        var a = a.lowerBound + head..<a.upperBound
        var b = b.lowerBound + head..<b.upperBound
        let tail = try equalCount(before: a.upperBound, b.upperBound, limit: min(a.count, b.count))
        a = a.lowerBound..<a.upperBound - tail
        b = b.lowerBound..<b.upperBound - tail

        if a.isEmpty || b.isEmpty {
            if a.count + b.count > 0 { report(a, b) }
        } else if a.count + b.count <= Self.fineLimit {
            try compareFinely(a, b)
        } else if let size = blockSizes.first {
            var (atA, atB) = (a.lowerBound, b.lowerBound)
            for anchor in try anchors(a, b, blockSize: size) {
                // Grow the pair in both directions, but never back over what an earlier pair has claimed.
                guard anchor.a >= atA, anchor.b >= atB else { continue }
                let before = try equalCount(before: anchor.a, anchor.b, limit: min(anchor.a - atA, anchor.b - atB))
                let after = try equalCount(
                    from: anchor.a, anchor.b, limit: min(a.upperBound - anchor.a, b.upperBound - anchor.b))
                guard after > 0 else { continue }  // the hashes agreed but the bytes do not
                try compare(
                    atA..<anchor.a - before, atB..<anchor.b - before, blockSizes: blockSizes.dropFirst())
                (atA, atB) = (anchor.a + after, anchor.b + after)
            }
            try compare(atA..<a.upperBound, atB..<b.upperBound, blockSizes: blockSizes.dropFirst())
        } else {
            try compareInPlace(a, b)
        }
    }

    /// Past this many blocks the tables would no longer fit comfortably in memory.
    private static let blockLimit = 8 << 20

    private func anchors(_ a: Range<Int>, _ b: Range<Int>, blockSize: Int) throws -> [(a: Int, b: Int)] {
        guard (a.count + b.count) / blockSize < Self.blockLimit else { return [] }
        let blocksA = try uniqueBlocks(of: left, in: a, size: blockSize)
        let blocksB = try uniqueBlocks(of: right, in: b, size: blockSize)
        let pairs = blocksA.compactMap { hash, position in blocksB[hash].map { (a: position, b: $0) } }
        return longestIncreasing(pairs.sorted { $0.a < $1.a })
    }

    /// The start of every block whose content occurs only once, by its hash.
    private func uniqueBlocks(of rope: ByteRope, in range: Range<Int>, size: Int) throws -> [UInt64: Int] {
        var blocks: [UInt64: Int?] = [:]
        var rolling: UInt64 = 0
        var hash = Self.hashSeed
        var start = range.lowerBound
        // A cut is made where the low bits of a rolling hash of the last few bytes are zero: on average every `size`
        // bytes, and at the same content whatever the offset. The "gear" hash of FastCDC (Xia et al., 2016): each
        // step shifts, so that a byte's influence is gone after 64 steps.
        let mask = UInt64(size - 1) << 32
        func close(at end: Int) {
            blocks[hash] = blocks[hash] == nil ? .some(start) : .some(nil)
            start = end
            hash = Self.hashSeed
        }
        for window in stride(from: range.lowerBound, to: range.upperBound, by: 1 << 20) {
            try Task.checkCancellation()
            let bytes = try rope.read(window..<min(window + 1 << 20, range.upperBound))
            // Wrapping and dropping the high bits is what makes these hashes; that two blocks may collide is allowed for
            // in `compare`, which looks at the bytes before it believes a pair.
            for (index, byte) in bytes.enumerated() {
                rolling = rolling &<< 1 &+ Self.gear[Int(byte)]
                hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3  // FNV-1a
                if rolling & mask == 0 { close(at: window + index + 1) }
            }
        }
        close(at: range.upperBound)
        return blocks.compactMapValues { $0 }
    }

    private static let hashSeed: UInt64 = 0xCBF2_9CE4_8422_2325
    /// 256 fixed random numbers, from SplitMix64.
    private static let gear: [UInt64] = (0..<256).map { index in
        var value = UInt64(index + 1) &* 0x9E37_79B9_7F4A_7C15
        value = (value ^ value >> 30) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ value >> 27) &* 0x94D0_49BB_1331_11EB
        return value ^ value >> 31
    }

    /// The longest subsequence, of pairs sorted by `a`, in which `b` also increases: patience sorting.
    private func longestIncreasing(_ pairs: [(a: Int, b: Int)]) -> [(a: Int, b: Int)] {
        var tops: [Int] = []  // for each length, the index of the pair that ends such a run with the smallest `b`
        var previous = [Int?](repeating: nil, count: pairs.count)
        for (index, pair) in pairs.enumerated() {
            var (low, high) = (0, tops.count)
            while low < high {
                let middle = (low + high) / 2
                if pairs[tops[middle]].b < pair.b { low = middle + 1 } else { high = middle }
            }
            previous[index] = low > 0 ? tops[low - 1] : nil
            if low == tops.count { tops.append(index) } else { tops[low] = index }
        }
        guard let last = tops.last else { return [] }
        return sequence(first: last) { previous[$0] }.map { pairs[$0] }.reversed()
    }

    // MARK: Fine

    /// The most bytes, on both sides together, to give to Myers's algorithm.
    private static let fineLimit = 8192
    /// The most edits to look for before concluding that two gaps have nothing to do with each other.
    private static let editLimit = 512

    /// Myers's greedy algorithm: for ever more edits, how far along each diagonal can we get?
    private mutating func compareFinely(_ a: Range<Int>, _ b: Range<Int>) throws {
        let bytesA = try left.read(a)
        let bytesB = try right.read(b)
        let limit = min(bytesA.count + bytesB.count, Self.editLimit)
        var furthest = [Int](repeating: 0, count: 2 * limit + 3)
        var history: [[Int]] = []
        let middle = limit + 1

        for edits in 0...limit {
            history.append(furthest)
            for diagonal in stride(from: -edits, through: edits, by: 2) {
                let isInsertion =
                    diagonal == -edits
                    || (diagonal != edits && furthest[middle + diagonal - 1] < furthest[middle + diagonal + 1])
                var x = isInsertion ? furthest[middle + diagonal + 1] : furthest[middle + diagonal - 1] + 1
                while x < bytesA.count, x - diagonal < bytesB.count, bytesA[x] == bytesB[x - diagonal] { x += 1 }
                furthest[middle + diagonal] = x
                guard x < bytesA.count || x - diagonal < bytesB.count else {
                    return reportPath(history, middle: middle, a, b, bytesA, bytesB)
                }
            }
        }
        try compareInPlace(a, b)
    }

    /// Walks back along the winning path and reports each stretch of edits, joining those a couple of bytes apart.
    private mutating func reportPath(
        _ history: [[Int]], middle: Int, _ a: Range<Int>, _ b: Range<Int>, _ bytesA: [UInt8], _ bytesB: [UInt8]
    ) {
        var steps: [ByteComparison.Difference] = []
        var (x, y) = (a.count, b.count)
        for (edits, furthest) in history.enumerated().dropFirst().reversed() {
            let diagonal = x - y
            let isInsertion =
                diagonal == -edits
                || (diagonal != edits && furthest[middle + diagonal - 1] < furthest[middle + diagonal + 1])
            let previous = isInsertion ? diagonal + 1 : diagonal - 1
            let startX = furthest[middle + previous]
            let startY = startX - previous
            steps.append(
                .init(
                    left: a.lowerBound + startX..<a.lowerBound + startX + (isInsertion ? 0 : 1),
                    right: b.lowerBound + startY..<b.lowerBound + startY + (isInsertion ? 1 : 0)))
            (x, y) = (startX, startY)
        }
        let first = differences.count
        for step in steps.reversed() { report(step.left, step.right, joiningWithin: 2) }
        // Joining can take in bytes that agree at an end. From “dog” to “cat and dog” nothing changed, something was added.
        for index in first..<differences.count {
            var (left, right) = (differences[index].left, differences[index].right)
            func agree(_ x: Int, _ y: Int) -> Bool { bytesA[x - a.lowerBound] == bytesB[y - b.lowerBound] }
            while !left.isEmpty, !right.isEmpty, agree(left.upperBound - 1, right.upperBound - 1) {
                (left, right) = (left.dropLast(), right.dropLast())
            }
            while !left.isEmpty, !right.isEmpty, agree(left.lowerBound, right.lowerBound) {
                (left, right) = (left.dropFirst(), right.dropFirst())
            }
            differences[index] = .init(left: left, right: right)
        }
    }

    // MARK: In place

    /// Compares byte by byte at equal offsets; what the longer side has left over is one last difference.
    mutating func compareInPlace(_ a: Range<Int>, _ b: Range<Int>) throws {
        let shared = min(a.count, b.count)
        var position = 0
        while position < shared {
            try Task.checkCancellation()
            position += try equalCount(from: a.lowerBound + position, b.lowerBound + position, limit: shared - position)
            guard position < shared else { break }
            let size = min(4096, shared - position)
            let bytesA = try left.read(a.lowerBound + position..<a.lowerBound + position + size)
            let bytesB = try right.read(b.lowerBound + position..<b.lowerBound + position + size)
            let length = zip(bytesA, bytesB).enumerated().first { $0.element.0 == $0.element.1 }?.offset ?? size
            let start = (a: a.lowerBound + position, b: b.lowerBound + position)
            report(start.a..<start.a + length, start.b..<start.b + length)
            position += length
        }
        if a.count != b.count { report(a.lowerBound + shared..<a.upperBound, b.lowerBound + shared..<b.upperBound) }
    }

    // MARK: Pieces

    /// Adds a difference, or extends the last one if fewer than `gap` equal bytes separate them.
    ///
    /// A stray byte that happens to agree in the middle of a change is noise, not news.
    private mutating func report(_ a: Range<Int>, _ b: Range<Int>, joiningWithin gap: Int = 0) {
        if let last = differences.last, a.lowerBound - last.left.upperBound <= gap,
            a.lowerBound - last.left.upperBound == b.lowerBound - last.right.upperBound
        {
            differences[differences.count - 1] = .init(
                left: last.left.lowerBound..<a.upperBound, right: last.right.lowerBound..<b.upperBound)
        } else {
            differences.append(.init(left: a, right: b))
        }
    }

    /// How many bytes agree going forward. Starts small, because most of the time the answer is "few".
    private func equalCount(from a: Int, _ b: Int, limit: Int) throws -> Int {
        var done = 0
        var size = Self.firstWindow
        while done < limit {
            let length = min(size, limit - done)
            let bytesA = try left.read(a + done..<a + done + length)
            let bytesB = try right.read(b + done..<b + done + length)
            guard bytesA == bytesB else {
                return done + (zip(bytesA, bytesB).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? 0)
            }
            done += length
            size = min(size * 2, Self.largestWindow)
        }
        return done
    }

    /// How many bytes agree going backward.
    private func equalCount(before a: Int, _ b: Int, limit: Int) throws -> Int {
        var done = 0
        var size = Self.firstWindow
        while done < limit {
            let length = min(size, limit - done)
            let bytesA = try left.read(a - done - length..<a - done)
            let bytesB = try right.read(b - done - length..<b - done)
            guard bytesA == bytesB else {
                let pairs = zip(bytesA.reversed(), bytesB.reversed()).enumerated()
                return done + (pairs.first { $0.element.0 != $0.element.1 }?.offset ?? 0)
            }
            done += length
            size = min(size * 2, Self.largestWindow)
        }
        return done
    }

    private static let firstWindow = 256
    private static let largestWindow = 1 << 20
}
