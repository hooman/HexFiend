import BinaryParsing
import HexFiendCore

/// One of the parts that a PNG file consists of after its first 8 bytes.
///
/// [Section 5.3 of the PNG specification](https://www.w3.org/TR/png-3/#5Chunk-layout) describes the layout.
public struct Chunk: Identifiable, Sendable {
    /// Four letters that say what the chunk is for, such as `IHDR`.
    public let type: String
    /// Where the chunk is in the file, with its length, type and checksum.
    public let range: Range<Int>

    public var id: Int { range.lowerBound }

    init(parsing input: inout ParserSpan) throws {
        let start = input.startPosition
        let length = try Int(parsing: &input, storedAsBigEndian: UInt32.self)
        type = try String(parsingUTF8: &input, count: 4)
        // Throws if the length, which can be any number in a damaged file, leads out of the file.
        try input.seek(toRelativeOffset: length)
        _ = try UInt32(parsingBigEndian: &input)
        range = start..<input.startPosition
    }

    /// Finds the chunks of a PNG file.
    ///
    /// Reads the whole file into memory, which is what a parser span works on. That is fine for a picture. For a file that may be
    /// larger than the memory, read the first bytes of each chunk from the rope instead.
    ///
    /// - Throws: If this is no PNG file, if it is damaged, or if it cannot be read.
    public static func all(in file: ByteRope) throws -> [Chunk] {
        try file.read(0..<file.count).withParserSpan { input in
            guard try UInt64(parsingBigEndian: &input) == 0x89_50_4E_47_0D_0A_1A_0A else { throw NotPNG() }
            var chunks: [Chunk] = []
            while !input.isEmpty { chunks.append(try Chunk(parsing: &input)) }
            return chunks
        }
    }

    /// The file starts with something else than a PNG file does.
    public struct NotPNG: Error {}
}
