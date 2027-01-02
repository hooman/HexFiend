import TestSupport
import Testing

@testable import HexFiendCore

struct ShortFloatTests {
    @Test func `every pattern is the number that Swift makes of it`() {
        for bits in UInt16.min...UInt16.max {
            let value = Float(bitPattern: UInt32(bits) << 16)
            #expect(isSame(ShortFloat.bfloat16.value(of: bits), Double(value)), "\(bits)")
            #if !(arch(x86_64) && canImport(Darwin))
                #expect(isSame(ShortFloat.half.value(of: bits), Double(Float16(bitPattern: bits))), "\(bits)")
            #endif
        }
    }

    @Test func `every number has its own pattern`() {
        for (format, width) in [(ShortFloat.half, 16), (.bfloat16, 16), (.e4m3, 8), (.e5m2, 8)] {
            for bits in 0...UInt16(1 << width - 1) {
                let value = format.value(of: bits)
                guard !value.isNaN else { continue }
                #expect(format.bits(for: value) == bits, "\(bits)")
            }
            #expect(format.bits(for: .nan).map(format.value)?.isNaN == true)
        }
    }

    @Test func `as many digits as it takes`() {
        #if !(arch(x86_64) && canImport(Darwin))
            for bits in UInt16.min...UInt16.max where !Float16(bitPattern: bits).isNaN {
                #expect(ShortFloat.half.text(of: bits) == "\(Float16(bitPattern: bits))", "\(bits)")
            }
        #endif
        for (format, bits) in [(ShortFloat.half, 0xFC01), (.bfloat16, 0xFFFF), (.e4m3, 0xFF), (.e5m2, 0xFD)] {
            #expect(format.text(of: UInt16(bits)) == "nan" && format.value(of: UInt16(bits)).sign == .plus)
        }
        #expect(ShortFloat.bfloat16.text(of: 0x3DCD) == "0.1")
        #expect(ShortFloat.bfloat16.text(of: 0x7F7F) == "3.39e+38")
        for bits in UInt16.min...UInt16.max where !ShortFloat.bfloat16.value(of: bits).isNaN {
            #expect(Double(ShortFloat.bfloat16.text(of: bits)).flatMap(ShortFloat.bfloat16.bits) == bits, "\(bits)")
        }
    }

    /// From the tables in the paper that introduced them, arXiv:2209.05433.
    @Test func `the limits of eight bits`() {
        #expect(ShortFloat.e4m3.value(of: 0b0_1111_110) == 448)
        #expect(ShortFloat.e4m3.value(of: 0b0_1111_111).isNaN)
        #expect(ShortFloat.e4m3.value(of: 0b0_0001_000) == 0x1p-6)
        #expect(ShortFloat.e4m3.value(of: 0b0_0000_001) == 0x1p-9)
        #expect(ShortFloat.e5m2.value(of: 0b0_11110_11) == 57344)
        #expect(ShortFloat.e5m2.value(of: 0b0_11111_00) == .infinity)
        #expect(ShortFloat.e5m2.value(of: 0b0_00001_00) == 0x1p-14)
        #expect(ShortFloat.e5m2.value(of: 0b0_00000_01) == 0x1p-16)
    }

    @Test func `the nearest number is written, and the even one in the middle`() {
        #expect(ShortFloat.e4m3.bits(for: 1.0624) == 0x38)
        #expect(ShortFloat.e4m3.bits(for: 1.0625) == 0x38)
        #expect(ShortFloat.e4m3.bits(for: 1.0626) == 0x39)
        #expect(ShortFloat.e4m3.bits(for: 1.1875) == 0x3A)
        #expect(ShortFloat.e4m3.bits(for: 1.99) == 0x40)  // one exponent further
        #expect(ShortFloat.e4m3.bits(for: 0x1p-10) == 0)
        #expect(ShortFloat.e4m3.bits(for: -0x1.8p-10) == 0x81)
        // Too large: without infinity there is nothing to write.
        #expect(ShortFloat.e4m3.bits(for: 463) == 0x7E)
        #expect(ShortFloat.e4m3.bits(for: 465) == nil)
        #expect(ShortFloat.e4m3.bits(for: -.infinity) == nil)
        #expect(ShortFloat.e5m2.bits(for: 61439) == 0x7B)
        #expect(ShortFloat.e5m2.bits(for: 61440) == 0x7C)
    }

    private func isSame(_ one: Double, _ other: Double) -> Bool {
        one.isNaN ? other.isNaN : one.bitPattern == other.bitPattern
    }
}

struct DecimalFloatTests {
    /// From the tests of IBM (General Decimal Arithmetic, `ddEncode` and `dqEncode`), MongoDB (the BSON corpus) and Intel (the
    /// Decimal Floating-Point Math Library).
    @Test(
        arguments: [
            ("-7.50", 0xA230_0000_0000_03D0, .decimal64, .denselyPacked),
            ("-7.50E+3", 0xA23C_0000_0000_03D0, .decimal64, .denselyPacked),
            ("-0.00000750", 0xA218_0000_0000_03D0, .decimal64, .denselyPacked),
            ("-7.50E-7", 0xA214_0000_0000_03D0, .decimal64, .denselyPacked),
            ("1234567890123456", 0x2639_34B9_C1E2_8E56, .decimal64, .denselyPacked),
            ("1111111111111111", 0x2638_9124_4912_4491, .decimal64, .denselyPacked),
            ("-1234567890123456789012345678901234", 0xB040_3CDE_6FFF_9732_DE82_5CD0_7E96_AFF2, .decimal128, .binary),
            ("nan", 0x7C00_0000_0000_0000_0000_0000_0000_0000, .decimal128, .binary),
            ("-inf", 0xF800_0000_0000_0000_0000_0000_0000_0000, .decimal128, .binary),
            ("0E-6176", 0, .decimal128, .binary), ("0E-398", 0, .decimal64, .denselyPacked),
        ] as [(String, UInt128, DecimalFloat.Format, DecimalFloat.Encoding)])
    func `numbers of other programs`(
        text: String, bits: UInt128, format: DecimalFloat.Format, encoding: DecimalFloat.Encoding
    ) throws {
        #expect(DecimalFloat(bits: bits, format, encoding).text == text)
        #expect(try #require(DecimalFloat(text)).bits(format, encoding) == bits)
    }

    /// Intel's tests for the way from one encoding to the other.
    @Test(
        arguments: [
            (0x80, 0x64), (0x0100_0800, 0x989E50), (0x2000_9A45_09D4, 0x1231_276E_5FB2),
            (0x8D81_36C8_C4B0_62F9, 0x8C0B_7FB1_0941_1DD3),
        ] as [(UInt128, UInt128)])
    func `both encodings have the same numbers`(packed: UInt128, binary: UInt128) {
        #expect(DecimalFloat(bits: packed, .decimal64, .denselyPacked).bits(.decimal64, .binary) == binary)
        #expect(DecimalFloat(bits: binary, .decimal64, .binary).bits(.decimal64, .denselyPacked) == packed)
    }

    @Test func `any digits and exponents come back`() throws {
        var generator = SeededGenerator(seed: 7)
        for format in [DecimalFloat.Format.decimal64, .decimal128] {
            for encoding in [DecimalFloat.Encoding.binary, .denselyPacked] {
                for round in 0..<3000 {
                    // All lengths, and often the most digits that there are, where the first one is a 9.
                    let length = Int.random(in: 0..<format.width, using: &generator)
                    let digits =
                        round % 3 == 0
                        ? format.limit - 1 - UInt128(round)
                        : UInt128.random(in: 0..<format.limit, using: &generator) >> length
                    var number = try #require(DecimalFloat("0"))
                    number.isNegative = Bool.random(using: &generator)
                    number.magnitude = .number(
                        digits: digits, exponent: Int.random(in: format.exponents, using: &generator))
                    let bits = number.bits(format, encoding)
                    #expect(bits.map { DecimalFloat(bits: $0, format, encoding) } == number)
                    #expect(DecimalFloat(number.text) == number)
                }
            }
        }
    }

    @Test func `digits that are not allowed count as zero`() {
        #expect(DecimalFloat(bits: 0x6C7F_FFFF_FFFF_FFFF, .decimal64, .binary).text.hasPrefix("0E"))
        #expect(DecimalFloat(bits: .max >> 1 ^ 0x1F << 122, .decimal128, .binary).text.hasPrefix("0E"))
    }

    @Test func `zeros at the end make room`() {
        func bits(_ text: String) -> UInt128? { DecimalFloat(text)?.bits(.decimal64, .binary) }
        #expect(bits("12345678901234560") == bits("1234567890123456E1"))
        #expect(bits("1E384") == bits("1.000000000000000E384"))
        #expect(bits("10E-399") == bits("1E-398"))
        #expect(bits("0E9999") == bits("0E369"))
        for text in ["12345678901234567", "1E385", "1E-399"] { #expect(bits(text) == nil, "\(text)") }
    }

    @Test(arguments: [
        "", "-", ".", "1e", "e5", "1.2.3", "1,5", "0x10", "1e9999999", "--1", "१", String(repeating: "9", count: 39),
    ])
    func `nonsense is no number`(text: String) { #expect(DecimalFloat(text) == nil) }

    @Test(arguments: [("+.5", "0.5"), ("5.", "5"), ("-0", "-0"), ("007", "7"), ("1E3", "1E+3"), ("Infinity", "inf")])
    func `numbers as people type them`(text: String, shown: String) { #expect(DecimalFloat(text)?.text == shown) }
}
