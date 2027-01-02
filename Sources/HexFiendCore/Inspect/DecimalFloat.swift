/// A decimal floating-point number of IEEE 754, which can be 0.1 exactly.
///
/// There are two ways to encode the same number, and nothing in the bytes says which one it is. BSON and Intel's library have
/// the digits as one binary number (BID). IBM's processors have three digits in every ten bits (DPD).
package struct DecimalFloat: Equatable, Sendable {
    /// How the digits are stored.
    package enum Encoding: Sendable { case binary, denselyPacked }

    /// Decimal64 or Decimal128.
    package struct Format: Sendable {
        /// The number of bits.
        package let width: Int
        /// The most digits.
        let precision: Int
        /// The exponent of the last digit is stored with this added to it.
        let bias: Int
        /// The bits of the exponent that are not mixed with the first digit.
        let exponentBits: Int

        package static let decimal64 = Self(width: 64, precision: 16, bias: 398, exponentBits: 8)
        package static let decimal128 = Self(width: 128, precision: 34, bias: 6176, exponentBits: 12)

        /// The bits for the digits after the first one.
        var trailingBits: Int { width - 6 - exponentBits }
        /// The exponents of the last digit that can be stored.
        var exponents: ClosedRange<Int> { -bias...3 << exponentBits - 1 - bias }
        /// The first number with too many digits.
        var limit: UInt128 { (0..<precision).reduce(1) { power, _ in power * 10 } }
    }

    enum Magnitude: Equatable {
        /// `digits` times ten to the power of `exponent`. 1.20 and 1.2 are equal, but not the same digits.
        case number(digits: UInt128, exponent: Int)
        case infinity, nan
    }

    var isNegative: Bool
    var magnitude: Magnitude

    // MARK: Bits

    /// Reads a number from the lowest bits of an integer.
    package init(bits: UInt128, _ format: Format, _ encoding: Encoding) {
        func field(_ low: Int, _ count: Int) -> Int { Int(bits >> low & (1 << count - 1)) }
        isNegative = field(format.width - 1, 1) == 1
        let combination = field(format.width - 6, 5)
        guard combination < 0b11110 else {
            magnitude = combination == 0b11110 ? .infinity : .nan
            return
        }
        let trailing = bits & (1 << format.trailingBits - 1)
        var digits: UInt128
        let exponent: Int
        switch encoding {
        case .denselyPacked:
            // The first digit needs three bits up to 7, and only one for 8 and 9, which then move the exponent.
            let isLarge = combination >> 3 == 0b11
            let high = isLarge ? combination >> 1 & 3 : combination >> 3
            digits = UInt128(isLarge ? 8 + combination & 1 : combination & 7)
            exponent = high << format.exponentBits | field(format.trailingBits, format.exponentBits)
            for index in (0..<format.trailingBits / 10).reversed() {
                digits = digits * 1000 + UInt128(Self.threeDigits(Int(trailing >> (10 * index) & 0x3FF)))
            }
        case .binary:
            // The exponent is in one piece. If its first two bits would be 11, two more move it, and the digits begin with 100.
            let count = format.exponentBits + 2
            if combination >> 3 == 0b11 {
                exponent = field(format.width - 3 - count, count)
                let low = format.width - 3 - count
                digits = bits & (1 << low - 1) | 0b100 << low
            } else {
                exponent = field(format.width - 1 - count, count)
                digits = bits & (1 << (format.width - 1 - count) - 1)
            }
            // The standard says that these are zero.
            if digits >= format.limit { digits = 0 }
        }
        magnitude = .number(digits: digits, exponent: exponent - format.bias)
    }

    /// The number as bits, or `nil` if it has too many digits or is too large or too small for the format.
    package func bits(_ format: Format, _ encoding: Encoding) -> UInt128? {
        let sign: UInt128 = isNegative ? 1 << (format.width - 1) : 0
        guard case .number(var digits, var exponent) = magnitude else {
            return sign | (magnitude == .nan ? 0b11111 : 0b11110) << (format.width - 6)
        }
        // Zeros at the end can go or come, which changes the exponent and not the number.
        while digits >= format.limit || exponent < format.exponents.lowerBound {
            guard digits % 10 == 0 else { return nil }
            if digits == 0 {
                exponent = max(exponent, format.exponents.lowerBound)
                break
            }
            (digits, exponent) = (digits / 10, exponent + 1)
        }
        while exponent > format.exponents.upperBound {
            if digits == 0 {
                exponent = format.exponents.upperBound
                break
            }
            guard digits * 10 < format.limit else { return nil }
            (digits, exponent) = (digits * 10, exponent - 1)
        }
        let stored = UInt128(exponent + format.bias)
        switch encoding {
        case .denselyPacked:
            var trailing: UInt128 = 0
            for index in 0..<format.trailingBits / 10 {
                trailing |= UInt128(Self.declets[Int(digits % 1000)]) << (10 * index)
                digits /= 1000
            }
            let high = stored >> format.exponentBits
            let combination = digits < 8 ? high << 3 | digits : 0b11000 | high << 1 | digits & 1
            let low = stored & (1 << format.exponentBits - 1)
            return sign | combination << (format.width - 6) | low << format.trailingBits | trailing
        case .binary:
            let low = format.width - 3 - format.exponentBits
            guard digits >> low != 0 else { return sign | stored << low | digits }
            return sign | 0b11 << (format.width - 3) | stored << (low - 2) | digits & (1 << (low - 2) - 1)
        }
    }

    /// The three digits in ten bits. Digits up to 7 take three bits each; the last four say where there is an 8 or a 9.
    private static func threeDigits(_ bits: Int) -> Int {
        let (a, b, c) = (bits >> 7, bits >> 4 & 7, bits & 7)
        // What is left of a digit that is 8 or 9 is its lowest bit. The two others lend their place to another digit.
        let (largeA, largeB, largeC) = (8 + a & 1, 8 + b & 1, 8 + c & 1)
        guard bits & 8 != 0 else { return a * 100 + b * 10 + c }
        switch (c >> 1, b >> 1) {
        case (0, _): return a * 100 + b * 10 + largeC
        case (1, _): return a * 100 + largeB * 10 + (b & 6 | c & 1)
        case (2, _): return largeA * 100 + b * 10 + (a & 6 | c & 1)
        case (_, 0): return largeA * 100 + largeB * 10 + (a & 6 | c & 1)
        case (_, 1): return largeA * 100 + (a & 6 | b & 1) * 10 + largeC
        case (_, 2): return a * 100 + largeB * 10 + largeC
        default: return largeA * 100 + largeB * 10 + largeC
        }
    }

    /// The ten bits for each number up to 999. A few have several; the lowest is the one to write.
    private static let declets: [Int] = {
        var result = Array(repeating: 0, count: 1000)
        for bits in (0..<1024).reversed() { result[threeDigits(bits)] = bits }
        return result
    }()

    // MARK: Text

    /// The number with all its digits, also zeros at the end, and with an exponent if it is far from 1. This is the text that
    /// the standard for decimal arithmetic describes, so other programs show the same.
    package var text: String {
        let sign = isNegative ? "-" : ""
        guard case .number(let value, let exponent) = magnitude else { return magnitude == .nan ? "nan" : sign + "inf" }
        let digits = String(value)
        let first = exponent + digits.count - 1
        if exponent <= 0, first >= -6 {
            guard exponent < 0 else { return sign + digits }
            let padded = String(repeating: "0", count: max(0, 1 - exponent - digits.count)) + digits
            return sign + padded.dropLast(-exponent) + "." + padded.suffix(-exponent)
        }
        let rest = digits.dropFirst()
        return sign + digits.prefix(1) + (rest.isEmpty ? "" : "." + rest) + "E" + (first < 0 ? "-" : "+")
            + "\(first.magnitude)"
    }

    /// Reads a number such as `-1.20` or `5E-3`, or returns `nil` if it is none, or has more digits than any format.
    package init?(_ text: String) {
        var rest = Substring(text.lowercased())
        isNegative = rest.hasPrefix("-")
        if isNegative || rest.hasPrefix("+") { rest.removeFirst() }
        switch rest {
        case "inf", "infinity": magnitude = .infinity
        case "nan": magnitude = .nan
        default:
            let parts = rest.split(separator: "e", maxSplits: 1, omittingEmptySubsequences: false)
            let halves = parts[0].split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
            let written = halves.joined()
            // Counting the digits of a number that fits would do as well, but this also ends with a text of a gigabyte.
            let digits = written.drop { $0 == "0" }
            guard !written.isEmpty, written.utf8.allSatisfy({ (0x30...0x39).contains($0) }), digits.utf8.count <= 38,
                let value = digits.isEmpty ? 0 : UInt128(digits)
            else { return nil }
            var exponent = 0
            if parts.count > 1 {
                // More than any format needs, and far from where adding to it would be a problem.
                guard let number = Int(parts[1]), number.magnitude < 1_000_000 else { return nil }
                exponent = number
            }
            magnitude = .number(digits: value, exponent: exponent - (halves.count > 1 ? halves[1].utf8.count : 0))
        }
    }
}
