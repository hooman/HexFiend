/// One way to read the bytes at the caret: as a number, a date, an identifier.
///
/// ```swift
/// Inspection.uint32.read([0x78, 0x56, 0x34, 0x12], isBigEndian: false)?.text   // "305419896"
/// Inspection.uint32.write("0x12345678", isBigEndian: true)                      // [0x12, 0x34, 0x56, 0x78]
/// ```
///
/// The raw values are persisted: the app stores which kinds to show under these names.
public enum Inspection: String, CaseIterable, Codable, Identifiable, Sendable {
    /// Whole numbers, signed and not.
    case int8, uint8, int16, uint16, int24, uint24, int32, uint32, int64, uint64, int128, uint128
    /// IEEE 754 floating point.
    case float16, float32, float64
    /// Floating point with fewer bits, as in models for machine learning: the upper half of a `float32`, and two kinds with
    /// eight bits, named after those for the exponent and the fraction.
    case bfloat16, float8E4M3, float8E5M2
    /// IEEE 754 decimal floating point. The digits are one binary number (BID) or packed in threes (DPD); the bytes don't say
    /// which.
    case decimal64BID, decimal64DPD, decimal128BID, decimal128DPD
    /// Variable-length integers, as in DWARF, WebAssembly and Protocol Buffers.
    case uleb128, sleb128
    /// The eight bits of a byte.
    case binary
    /// A 16-byte identifier. Little-endian means Microsoft's mixed order.
    case uuid
    /// Seconds since 1970, in four or eight bytes.
    case unixTime32, unixTime64
    /// Seconds since 1904: HFS+ and classic Mac OS.
    case macTime
    /// Seconds since 2001, in floating point: Core Foundation.
    case cocoaTime
    /// Tenths of microseconds since 1601: Windows.
    case fileTime
    /// The packed date and time of FAT and ZIP.
    case dosTime

    /// What the bytes say.
    public struct Reading: Equatable, Sendable {
        /// The value as text.
        public let text: String
        /// How many bytes it was read from.
        public let length: Int

        package init(text: String, length: Int) {
            self.text = text
            self.length = length
        }
    }

    /// The kind itself, for use in lists.
    public var id: Self { self }

    /// The most bytes any kind looks at.
    public static let longest = 19

    /// Whether ``write(_:isBigEndian:)`` can go the other way.
    public var isEditable: Bool {
        switch self {
        case .unixTime32, .unixTime64, .macTime, .cocoaTime, .fileTime, .dosTime: false
        default: true
        }
    }

    /// Whether the order of the bytes makes a difference.
    public var dependsOnByteOrder: Bool {
        switch self {
        case .int8, .uint8, .binary, .uleb128, .sleb128, .float8E4M3, .float8E5M2: false
        default: true
        }
    }

    // MARK: Reading

    /// Reads a value from the start of some bytes.
    ///
    /// - Parameters:
    ///   - bytes: The bytes at the caret; at least ``longest`` of them, if there are that many.
    ///   - isBigEndian: Whether the most significant byte comes first.
    /// - Returns: The value, or `nil` if there are too few bytes or they do not make sense as this kind.
    public func read(_ bytes: [UInt8], isBigEndian: Bool) -> Reading? {
        func integer<Value: FixedWidthInteger>(_: Value.Type, size: Int = Value.bitWidth / 8) -> Value? {
            guard bytes.count >= size else { return nil }
            return Value(bytes: bytes[..<size], isBigEndian: isBigEndian)
        }
        func number<Value: FixedWidthInteger>(_ type: Value.Type) -> Reading? {
            integer(type).map { Reading(text: "\($0)", length: Value.bitWidth / 8) }
        }
        func date(_ seconds: Int?, since epoch: CivilDate, length: Int) -> Reading? {
            guard let seconds, let text = epoch.adding(seconds: seconds)?.description else { return nil }
            return Reading(text: text, length: length)
        }

        switch self {
        case .int8: return number(Int8.self)
        case .uint8: return number(UInt8.self)
        case .int16: return number(Int16.self)
        case .uint16: return number(UInt16.self)
        case .int24:
            // Move the sign bit to the top and back, so that the shift copies it down.
            return integer(Int32.self, size: 3).map { Reading(text: "\(($0 << 8) >> 8)", length: 3) }
        case .uint24: return integer(UInt32.self, size: 3).map { Reading(text: "\($0)", length: 3) }
        case .int32: return number(Int32.self)
        case .uint32: return number(UInt32.self)
        case .int64: return number(Int64.self)
        case .uint64: return number(UInt64.self)
        case .int128: return number(Int128.self)
        case .uint128: return number(UInt128.self)
        // `Float16` does not exist for Intel Macs.
        case .float16: return integer(UInt16.self).map { Reading(text: ShortFloat.half.text(of: $0), length: 2) }
        case .float32: return integer(UInt32.self).map { Reading(text: "\(Float(bitPattern: $0))", length: 4) }
        case .float64: return integer(UInt64.self).map { Reading(text: "\(Double(bitPattern: $0))", length: 8) }
        case .bfloat16:
            return integer(UInt16.self).map { Reading(text: ShortFloat.bfloat16.text(of: $0), length: 2) }
        // All digits: there are not many, and they show which of the few numbers it is.
        case .float8E4M3:
            return bytes.first.map { Reading(text: "\(ShortFloat.e4m3.value(of: UInt16($0)))", length: 1) }
        case .float8E5M2:
            return bytes.first.map { Reading(text: "\(ShortFloat.e5m2.value(of: UInt16($0)))", length: 1) }
        case .decimal64BID, .decimal64DPD:
            return integer(UInt64.self).map {
                Reading(text: DecimalFloat(bits: UInt128($0), .decimal64, decimalEncoding).text, length: 8)
            }
        case .decimal128BID, .decimal128DPD:
            return integer(UInt128.self).map {
                Reading(text: DecimalFloat(bits: $0, .decimal128, decimalEncoding).text, length: 16)
            }
        case .uleb128: return LEB128.readUnsigned(bytes).map { Reading(text: "\($0.value)", length: $0.length) }
        case .sleb128: return LEB128.readSigned(bytes).map { Reading(text: "\($0.value)", length: $0.length) }
        case .binary:
            return bytes.first.map { Reading(text: String($0, radix: 2).padded(to: 8), length: 1) }
        case .uuid:
            guard bytes.count >= 16 else { return nil }
            let digits = HexText.string(Self.swappingUUID(Array(bytes[..<16]), isBigEndian))
            var text = ""
            for (index, digit) in digits.enumerated() {
                if [8, 12, 16, 20].contains(index) { text.append("-") }
                text.append(digit)
            }
            return Reading(text: text, length: 16)
        case .unixTime32: return date(integer(Int32.self).map(Int.init), since: .unixEpoch, length: 4)
        case .unixTime64: return date(integer(Int64.self).map(Int.init), since: .unixEpoch, length: 8)
        case .macTime: return date(integer(UInt32.self).map(Int.init), since: .macEpoch, length: 4)
        case .cocoaTime:
            let value = integer(UInt64.self).map(Double.init(bitPattern:))
            return date(value.flatMap { Int(exactly: $0.rounded(.down)) }, since: .cocoaEpoch, length: 8)
        case .fileTime:
            return date(integer(UInt64.self).map { Int($0 / 10_000_000) }, since: .windowsEpoch, length: 8)
        case .dosTime:
            guard bytes.count >= 4 else { return nil }
            // The time comes first, then the date, each in the chosen byte order.
            let time = Int(UInt16(bytes: bytes[0..<2], isBigEndian: isBigEndian))
            let day = Int(UInt16(bytes: bytes[2..<4], isBigEndian: isBigEndian))
            let date = CivilDate(
                year: 1980 + day >> 9, month: day >> 5 & 15, day: day & 31, hour: time >> 11, minute: time >> 5 & 63,
                second: (time & 31) * 2)
            return date.isValid ? Reading(text: date.description, length: 4) : nil
        }
    }

    // MARK: Writing

    /// Turns text back into bytes, or returns `nil` if it is not a value of this kind or does not fit.
    ///
    /// - Parameters:
    ///   - text: What the user typed; whole numbers may be hexadecimal, `0x1F`, or binary, `0b101`.
    ///   - isBigEndian: Whether the most significant byte comes first.
    public func write(_ text: String, isBigEndian: Bool) -> [UInt8]? {
        let text = text.filter { $0 != " " && $0 != "_" }
        func integer<Value: FixedWidthInteger>(_: Value.Type) -> Value? {
            let lowercased = text.lowercased()
            for (prefix, radix) in [("0x", 16), ("0b", 2)] where lowercased.hasPrefix(prefix) {
                return Value(lowercased.dropFirst(prefix.count), radix: radix)
            }
            return Value(text)
        }
        func number<Value: FixedWidthInteger>(_ type: Value.Type) -> [UInt8]? {
            integer(type)?.bytes(isBigEndian: isBigEndian)
        }
        /// Three bytes of a four-byte value, leaving out the one that only repeats the sign.
        func threeBytes<Value: FixedWidthInteger>(_ value: Value) -> [UInt8] {
            let bytes = value.bytes(isBigEndian: isBigEndian)
            return Array(isBigEndian ? bytes[1...] : bytes[..<3])
        }

        switch self {
        case .int8: return number(Int8.self)
        case .uint8: return number(UInt8.self)
        case .int16: return number(Int16.self)
        case .uint16: return number(UInt16.self)
        case .int24:
            guard let value = integer(Int32.self), (-0x80_0000..<0x80_0000).contains(value) else { return nil }
            return threeBytes(value)
        case .uint24:
            guard let value = integer(UInt32.self), value < 0x100_0000 else { return nil }
            return threeBytes(value)
        case .int32: return number(Int32.self)
        case .uint32: return number(UInt32.self)
        case .int64: return number(Int64.self)
        case .uint64: return number(UInt64.self)
        case .int128: return number(Int128.self)
        case .uint128: return number(UInt128.self)
        case .float16: return Double(text).flatMap(ShortFloat.half.bits)?.bytes(isBigEndian: isBigEndian)
        case .float32: return Float(text)?.bitPattern.bytes(isBigEndian: isBigEndian)
        case .float64: return Double(text)?.bitPattern.bytes(isBigEndian: isBigEndian)
        case .bfloat16:
            return Double(text).flatMap(ShortFloat.bfloat16.bits)?.bytes(isBigEndian: isBigEndian)
        case .float8E4M3: return Double(text).flatMap(ShortFloat.e4m3.bits).map { [UInt8($0)] }
        case .float8E5M2: return Double(text).flatMap(ShortFloat.e5m2.bits).map { [UInt8($0)] }
        case .decimal64BID, .decimal64DPD:
            return DecimalFloat(text)?.bits(.decimal64, decimalEncoding).map {
                UInt64($0).bytes(isBigEndian: isBigEndian)
            }
        case .decimal128BID, .decimal128DPD:
            return DecimalFloat(text)?.bits(.decimal128, decimalEncoding)?.bytes(isBigEndian: isBigEndian)
        case .uleb128: return integer(UInt64.self).map(LEB128.write)
        case .sleb128: return integer(Int64.self).map(LEB128.write)
        case .binary: return text.count <= 8 ? UInt8(text, radix: 2).map { [$0] } : nil
        case .uuid:
            guard let bytes = HexText.bytes(text), bytes.count == 16 else { return nil }
            return Self.swappingUUID(bytes, isBigEndian)
        case .unixTime32, .unixTime64, .macTime, .cocoaTime, .fileTime, .dosTime: return nil
        }
    }

    private var decimalEncoding: DecimalFloat.Encoding {
        self == .decimal64DPD || self == .decimal128DPD ? .denselyPacked : .binary
    }

    /// Swaps the first three fields of a UUID, which is all that "little-endian" means for one. Its own inverse.
    package static func swappingUUID(_ bytes: [UInt8], _ isBigEndian: Bool) -> [UInt8] {
        isBigEndian ? bytes : bytes[0..<4].reversed() + bytes[4..<6].reversed() + bytes[6..<8].reversed() + bytes[8...]
    }
}

/// Little-endian base 128: seven bits per byte, with the high bit meaning "more follows".
package enum LEB128 {
    /// Enough groups of seven bits for 128 bits; anything longer is not a number but a coincidence.
    private static let longest = 19

    package static func readUnsigned(_ bytes: some Sequence<UInt8>) -> (value: UInt128, length: Int)? {
        var value: UInt128 = 0
        for (index, byte) in bytes.prefix(longest).enumerated() {
            let group = UInt128(byte & 0x7F)
            guard (group << (7 * index)) >> (7 * index) == group else { return nil }  // more than 128 bits
            value |= group << (7 * index)
            if byte < 0x80 { return (value, index + 1) }
        }
        return nil
    }

    package static func readSigned(_ bytes: some Collection<UInt8>) -> (value: Int128, length: Int)? {
        guard let (raw, length) = readUnsigned(bytes) else { return nil }
        // The top bit of the last group is the sign; shifting it to the top and back copies it down. The conversion keeps
        // all 128 bits.
        let unused = max(0, 128 - 7 * length)
        return ((Int128(truncatingIfNeeded: raw) << unused) >> unused, length)
    }

    package static func write<Value: FixedWidthInteger>(_ value: Value) -> [UInt8] {
        var rest = value
        var bytes: [UInt8] = []
        while true {
            let group = UInt8(truncatingIfNeeded: rest & 0x7F)  // seven bits, so nothing is lost
            rest >>= 7
            // Done when what is left is only sign bits, and the sign is already visible in this group.
            let signIsVisible = !Value.isSigned || (group & 0x40 != 0) == (rest < 0)
            if signIsVisible, rest == 0 || (Value.isSigned && rest == -1) { return bytes + [group] }
            bytes.append(group | 0x80)
        }
    }
}
