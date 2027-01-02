import HexFiendCore
import TestSupport
import Testing

struct InspectionTests {
    @Test(
        arguments: [
            (Inspection.int8, [0xFF], "-1", false), (.uint8, [0xFF], "255", false),
            (.int16, [0xFE, 0xFF], "-2", false), (.uint16, [0x01, 0x02], "258", true),
            (.int24, [0xFF, 0xFF, 0xFE], "-2", true), (.uint24, [1, 0, 0], "1", false),
            (.uint32, [0x78, 0x56, 0x34, 0x12], "305419896", false),
            (.int64, [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF], "-1", false),
            (.uint128, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0], "256", true),
            (.float32, [0, 0, 0x80, 0x3F], "1.0", false), (.float64, [0xC0, 0, 0, 0, 0, 0, 0, 0], "-2.0", true),
            (.float16, [0x00, 0x3E], "1.5", false), (.bfloat16, [0xBF, 0xC0], "-1.5", true),
            (.float8E4M3, [0x7E], "448.0", false), (.float8E5M2, [0x7B], "57344.0", false),
            (.decimal64BID, [0xD0, 0x03, 0, 0, 0, 0, 0x80, 0xB1], "-9.76", false),
            (.decimal64DPD, [0xA2, 0x30, 0, 0, 0, 0, 0x03, 0xD0], "-7.50", true),
            (.decimal128BID, [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x3E, 0x30], "0.1", false),
            (.decimal128DPD, [0xA2, 0x07, 0xC0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x03, 0xD0], "-75.0", true),
            (.uleb128, [0xE5, 0x8E, 0x26], "624485", false), (.sleb128, [0xC0, 0xBB, 0x78], "-123456", false),
            (.binary, [0x05], "00000101", false),
            (.uuid, Array(0...15), "00010203-0405-0607-0809-0A0B0C0D0E0F", true),
            (.uuid, Array(0...15), "03020100-0504-0706-0809-0A0B0C0D0E0F", false),
        ] as [(Inspection, [UInt8], String, Bool)])
    func `values can be read and written back`(kind: Inspection, bytes: [UInt8], text: String, isBigEndian: Bool) {
        #expect(kind.read(bytes, isBigEndian: isBigEndian) == .init(text: text, length: bytes.count))
        #expect(kind.write(text, isBigEndian: isBigEndian) == bytes)
    }

    @Test func `dates`() {
        func read(_ kind: Inspection, _ bytes: [UInt8], bigEndian: Bool = true) -> String? {
            kind.read(bytes, isBigEndian: bigEndian)?.text
        }
        #expect(read(.unixTime32, [0, 0, 0, 0]) == "1970-01-01 00:00:00")
        #expect(read(.unixTime32, [0xFF, 0xFF, 0xFF, 0xFF]) == "1969-12-31 23:59:59")
        #expect(read(.unixTime64, [0, 0, 0, 0, 0x65, 0xE0, 0x1B, 0x00]) == "2024-02-29 05:49:52")
        #expect(read(.macTime, [0, 0, 0, 0]) == "1904-01-01 00:00:00")
        #expect(read(.cocoaTime, [0, 0, 0, 0, 0, 0, 0, 0]) == "2001-01-01 00:00:00")
        #expect(read(.fileTime, [0x01, 0x9D, 0xB1, 0xDE, 0xD5, 0x3E, 0x80, 0x00]) == "1970-01-01 00:00:00")
        #expect(read(.dosTime, [0x00, 0x60, 0x21, 0x58], bigEndian: false) == "2024-01-01 12:00:00")
        #expect(read(.dosTime, [0, 0, 0, 0]) == nil)
        #expect(read(.unixTime64, [0x7F, 0, 0, 0, 0, 0, 0, 0]) == nil)
    }

    @Test func `too few bytes, and nonsense, read as nothing`() {
        for kind in Inspection.allCases { #expect(kind.read([], isBigEndian: true) == nil) }
        #expect(Inspection.uleb128.read([0x80, 0x80], isBigEndian: false) == nil)
        #expect(Inspection.uleb128.read(Array(repeating: 0xFF, count: 19), isBigEndian: false) == nil)
        #expect(Inspection.uint8.write("256", isBigEndian: false) == nil)
        #expect(Inspection.int24.write("8388608", isBigEndian: false) == nil)
        #expect(Inspection.uint16.write("0xBEEF", isBigEndian: true) == [0xBE, 0xEF])
    }

    @Test(arguments: [
        ("0x10", 16), ("10h", 16), ("end - 1", 99), ("+5", 15), ("-5", 5), ("2 * (3 + 4)", 14),
        ("here/2", 5), ("7 % 4", 3),
    ])
    func `offset expressions`(text: String, expected: Int) {
        #expect(OffsetExpression.evaluate(text, here: 10, end: 100) == expected)
    }

    @Test(arguments: ["", "1 +", "(1", "1/0", "0x", "9999999999999999999", "9223372036854775807 + 1", "12 34", "foo"])
    func `nonsense expressions`(text: String) {
        #expect(OffsetExpression.evaluate(text, here: 10, end: 100) == nil)
    }

    @Test func `parentheses nested without end are refused`() {
        let depth = 100_000
        let text = String(repeating: "(", count: depth) + "1" + String(repeating: ")", count: depth)
        #expect(OffsetExpression.evaluate(text, here: 0, end: 0) == nil)
        #expect(OffsetExpression.evaluate("((((1))))", here: 0, end: 0) == 1)
    }

    @Test func `an overview finds the blank and the busy parts`() async throws {
        var generator = SeededGenerator(seed: 3)
        var rope = ByteRope(repeating: 0, count: 1 << 20)
        rope.append(ByteRope(generator.bytes(1 << 20)))
        let overview = try await ByteOverview(of: rope, blockCount: 4)
        #expect(overview.blocks.map(\.isBlank) == [true, true, false, false])
        #expect(overview.blocks[0].entropy == 0)
        #expect(overview.blocks[3].entropy > 0.9)
    }
}

struct TextTests {
    @Test func `hexadecimal the way people paste it`() {
        for text in ["DEAD", "de ad", "0xDE, 0xAD", "<dead>", "DE:AD\n", "\\xDE\\xAD"] {
            #expect(HexText.bytes(text) == [0xDE, 0xAD], "\(text)")
        }
        #expect(HexText.bytes("DEA") == nil)
        #expect(HexText.bytes("hello") == nil)
    }

    @Test func `copy formats`() {
        let bytes: [UInt8] = [0xDE, 0xAD, 0xBE, 0xEF]
        #expect(
            CopyFormat.allCases.map { $0.text(for: bytes) } == [
                "DEADBEEF", "DE AD BE EF", "{ 0xDE, 0xAD, 0xBE, 0xEF }", "[0xDE, 0xAD, 0xBE, 0xEF]", "3q2+7w==",
            ])
        for count in 0..<10 {
            let bytes = Array(UInt8(0)..<UInt8(count))
            #expect(Base64.decode(Base64.encode(bytes).utf8) == bytes)
        }
    }

    @Test func `decoding from any position`() {
        let bytes = Array("aé日😀".utf8)
        #expect(TextEncoding.utf8.decode(bytes, at: 0) == .init(character: "a", length: 1))
        #expect(TextEncoding.utf8.decode(bytes, at: 1) == .init(character: "é", length: 2))
        #expect(TextEncoding.utf8.decode(bytes, at: 2) == .init(character: nil, length: 1))
        #expect(TextEncoding.utf8.decode(bytes, at: 6) == .init(character: "😀", length: 4))
        #expect(TextEncoding.utf8.decode(bytes, at: 9) == .init(character: nil, length: 1))
        #expect(
            TextEncoding.utf16BigEndian.decode([0xD8, 0x3D, 0xDE, 0x00], at: 0) == .init(character: "😀", length: 4))
        #expect(TextEncoding.utf16BigEndian.decode([0xD8], at: 0) == .init(character: nil, length: 1))
    }

    @Test func `text for a line on screen has a dot for each thing that cannot be seen`() {
        #expect(TextEncoding.utf8.visibleString(Array("a b\r\n\t\0é".utf8) + [0xFF, 0x80]) == "a b····é··")
        // Turns what follows around, and has no width of its own.
        #expect(TextEncoding.utf8.visibleString(Array("a\u{202E}b\u{200B}".utf8)) == "a·b·")
        for byte in UInt8.min...UInt8.max {
            #expect(TextEncoding.latin1.visibleString([byte, byte]).count == 2)
        }
    }

    @Test func `ASCII ends at 7F`() {
        // Fails without a limit of our own if the program that runs the tests was built with an old SDK, as in the
        // toolchains of swift.org for the Mac.
        #expect(TextEncoding.ascii.encode("é") == nil)
        for byte in UInt8.min...UInt8.max {
            #expect((TextEncoding.ascii.decode([byte], at: 0).character != nil) == (byte < 0x80))
        }
    }

    @Test func `Shift JIS mixes one- and two-byte characters`() {
        let bytes: [UInt8] = [0x41, 0x93, 0xFA, 0x96, 0x7B, 0xB1]
        #expect(TextEncoding.shiftJIS.string(bytes) == "A日本ｱ")
        #expect(TextEncoding.shiftJIS.encode("A日本ｱ") == bytes)
    }

    @Test func `every encoding can round-trip plain letters`() {
        #if canImport(Darwin)
            let encodings = TextEncoding.all
        #else
            // The open source Foundation has no converters for some of them, and then nothing decodes.
            let encodings = TextEncoding.all.filter { $0.encode("H") != nil }
        #endif
        for encoding in encodings {
            #expect(encoding.encode("Hex 09").map { encoding.string($0) } == "Hex 09", "\(encoding.id)")
            #expect(TextEncoding(named: encoding.id) == encoding)
        }
        #expect(TextEncoding(named: "UTF8") == .utf8)
        #expect(TextEncoding(named: "nonsense") == nil)
    }

    @Test func `guessing an encoding`() throws {
        #expect(TextEncoding.guess(for: Array("Plain old text".utf8)) == .ascii)
        #expect(TextEncoding.guess(for: Array("Völlig normaler Text".utf8)) == .utf8)
        #expect(
            TextEncoding.guess(for: try #require(TextEncoding.utf16LittleEndian.encode("Windows")))
                == .utf16LittleEndian)
        #expect(TextEncoding.guess(for: try #require(TextEncoding.shiftJIS.encode("これは日本語の文章です。"))) == .shiftJIS)
        #expect(TextEncoding.guess(for: Array(0...255)) == nil)
        #expect(TextEncoding.guess(for: [0xFF, 0xD8, 0x41, 0x42]) == .latin1)  // short, but no less impossible in UTF-8
        #expect(TextEncoding.guess(for: Array("Völlig".utf8.prefix(2)) + [0x6C, 0xC3]) != .utf8)
        #expect(TextEncoding.guess(for: Array("Straße".utf8.prefix(5))) == .utf8)  // cut off in the middle of the ß
    }
}
