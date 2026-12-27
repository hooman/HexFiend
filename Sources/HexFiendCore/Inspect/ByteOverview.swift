#if canImport(Darwin)
    internal import Darwin
#else
    internal import Glibc
#endif

/// A bird's-eye view: what kind of bytes are where in a file of any size.
///
/// The file is divided into equal blocks and a sample of each is measured, so a terabyte takes no longer than a
/// megabyte. Structure that is invisible in hexadecimal (padding, text, compressed data) shows up as bands.
public struct ByteOverview: Sendable {
    /// What one block looks like.
    public struct Block: Sendable, Equatable {
        /// How unpredictable the bytes are: 0 when they are all the same, 1 when they look random or compressed.
        public let entropy: Double
        /// The average value, from 0 to 1.
        public let brightness: Double
        /// How much of it is printable ASCII, from 0 to 1.
        public let text: Double
        /// Whether every sampled byte is zero.
        public let isBlank: Bool

        init(_ bytes: [UInt8]) {
            var counts = [Int](repeating: 0, count: 256)
            for byte in bytes { counts[Int(byte)] += 1 }
            let total = Double(max(bytes.count, 1))
            // Shannon entropy, relative to the most this many bytes could show: 100 bytes cannot have 8 bits each.
            let bits = counts.reduce(0.0) { sum, count in
                guard count > 0 else { return sum }
                let share = Double(count) / total
                return sum - share * log2(share)
            }
            entropy = bytes.count < 2 ? 0 : bits / min(8, log2(total))
            brightness = bytes.reduce(0.0) { $0 + Double($1) } / total / 255
            text = Double(bytes.count { (0x20..<0x7F).contains($0) || (0x09...0x0D).contains($0) }) / total
            isBlank = counts[0] == bytes.count
        }
    }

    /// The blocks, in order.
    public let blocks: [Block]
    /// The number of bytes each block stands for; the last may be shorter.
    public let bytesPerBlock: Int

    /// Measures a rope.
    ///
    /// - Parameters:
    ///   - rope: The bytes.
    ///   - blockCount: How many blocks to divide them into at most.
    ///   - sampleSize: How many bytes of each block to look at.
    /// - Precondition: `blockCount` is positive.
    /// - Throws: A ``ByteError`` if some bytes cannot be read, or `CancellationError`.
    @concurrent
    public init(of rope: ByteRope, blockCount: Int, sampleSize: Int = 1024) async throws {
        let size = max(1, (rope.count + blockCount - 1) / blockCount)
        bytesPerBlock = size
        var blocks: [Block] = []
        for start in stride(from: 0, to: rope.count, by: size) {
            try Task.checkCancellation()
            blocks.append(Block(try rope.read(start..<min(start + min(size, sampleSize), rope.count))))
        }
        self.blocks = blocks
    }
}
