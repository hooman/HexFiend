import HexFiendCore
import PNGChunks
import Testing

@Suite struct ChunkTests {
    private static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    private static let end: [UInt8] = [0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]

    @Test func `finds each chunk and its place`() throws {
        let text: [UInt8] = [0, 0, 0, 2, 0x74, 0x45, 0x58, 0x74, 1, 2, 0, 0, 0, 0]
        let chunks = try Chunk.all(in: ByteRope(Self.signature + text + Self.end))
        #expect(chunks.map(\.type) == ["tEXt", "IEND"])
        #expect(chunks.map(\.range) == [8..<22, 22..<34])
    }

    @Test func `throws for anything else`() {
        #expect(throws: Chunk.NotPNG.self) { try Chunk.all(in: ByteRope("Hello, world".utf8)) }
        #expect(throws: (any Error).self) { try Chunk.all(in: []) }
        #expect(throws: (any Error).self) { try Chunk.all(in: ByteRope(Self.signature + Self.end.dropLast())) }
        // A length of 4 GB in a file of 20 bytes.
        #expect(throws: (any Error).self) {
            try Chunk.all(in: ByteRope(Self.signature + [0xFF, 0xFF, 0xFF, 0xFF] + Self.end.dropFirst(4)))
        }
    }
}
