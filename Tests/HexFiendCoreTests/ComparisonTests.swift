import HexFiendCore
import TestSupport
import Testing

struct ComparisonTests {
    /// Checks what every comparison promises: outside the differences, the two sides are equal.
    private func check(_ left: [UInt8], _ right: [UInt8], _ alignment: ByteComparison.Alignment = .shifting)
        async throws
        -> [ByteComparison.Difference]
    {
        let comparison = try await ByteComparison(of: ByteRope(left), and: ByteRope(right), alignment: alignment)
        var (a, b) = (0, 0)
        for difference in comparison.differences {
            #expect(left[a..<difference.left.lowerBound] == right[b..<difference.right.lowerBound])
            #expect(!difference.left.isEmpty || !difference.right.isEmpty)
            (a, b) = (difference.left.upperBound, difference.right.upperBound)
        }
        #expect(left[a...] == right[b...])
        return comparison.differences
    }

    @Test func `equal sides have no differences`() async throws {
        #expect(try await check([1, 2, 3], [1, 2, 3]).isEmpty)
        #expect(try await check([], []).isEmpty)
    }

    @Test func `an insertion is just an insertion`() async throws {
        #expect(try await check([1, 2, 3, 4], [1, 2, 9, 3, 4]) == [.init(left: 2..<2, right: 2..<3)])
        #expect(try await check([], [5]) == [.init(left: 0..<0, right: 0..<1)])
    }

    @Test func `bytes before an equal one are not a change of it`() async throws {
        // The shortest way finds the d of “and”, and then joins what is around it.
        let (dog, more) = (ByteRope("A lazy dog sleeps.".utf8), ByteRope("a lazy cat and dog sleeps!".utf8))
        let added = ByteComparison.Difference(left: 7..<7, right: 7..<15)
        #expect(try await ByteComparison(of: dog, and: more).differences.map(\.left) == [0..<1, 7..<7, 17..<18])
        #expect(try await ByteComparison(of: dog, and: more).differences.dropFirst().first == added)
        #expect(
            try await ByteComparison(of: more, and: dog).differences.dropFirst().first
                == .init(left: added.right, right: added.left))
    }

    @Test func `fixed alignment compares the same offsets`() async throws {
        #expect(
            try await check([1, 2, 3, 4], [1, 0, 3], .fixed)
                == [.init(left: 1..<2, right: 1..<2), .init(left: 3..<4, right: 3..<3)])
    }

    @Test func `edits scattered over a large file are found where they are`() async throws {
        var generator = SeededGenerator(seed: 5)
        let left = generator.bytes(3 << 20)
        var right = left
        right.replaceSubrange(2_500_000..<2_500_100, with: [])
        right.replaceSubrange(1_000_000..<1_000_004, with: [1, 2, 3, 4, 5, 6, 7, 8])
        right.replaceSubrange(100..<100, with: generator.bytes(5000))
        let differences = try await check(left, right)
        #expect(differences.count <= 6)
        #expect(differences.reduce(0) { $0 + $1.left.count + $1.right.count } < 5200)
    }

    @Test(arguments: 1...40)
    func `random edits always give a correct result`(seed: UInt64) async throws {
        var generator = SeededGenerator(seed: seed)
        // A small alphabet makes false matches common.
        let left = generator.bytes(Int.random(in: 0...20_000, using: &generator), below: 4)
        var right = left
        for _ in 0..<Int.random(in: 0...30, using: &generator) {
            let start = Int.random(in: 0...right.count, using: &generator)
            let end = min(right.count, start + Int.random(in: 0...50, using: &generator))
            right.replaceSubrange(
                start..<end, with: generator.bytes(Int.random(in: 0...50, using: &generator), below: 4))
        }
        _ = try await check(left, right)
        _ = try await check(left, right, .fixed)
    }

    @Test func `offsets map across to the other side`() async throws {
        let comparison = try await ByteComparison(of: [1, 2, 3, 4], and: [1, 2, 9, 9, 3, 4])
        #expect(comparison.counterpart(of: 0, on: .left) == 0)
        #expect(comparison.counterpart(of: 3, on: .left) == 5)
        #expect(comparison.counterpart(of: 5, on: .right) == 3)
        #expect(comparison.counterpart(of: 3, on: .right) == 2)
    }
}
