/// A binary floating-point format that Swift has no type for. Its values all fit into a `Double`.
///
/// Models for machine learning are full of these: with fewer bits, more numbers fit into memory.
package struct ShortFloat: Sendable {
    let exponentBits: Int
    let fractionBits: Int
    /// Whether the highest exponent is for infinity and NaN, as in IEEE 754. Otherwise it has numbers as well, and only the
    /// pattern with all bits set is NaN.
    let hasInfinity: Bool

    /// The half of a `Float` with the sign, the exponent and the first digits.
    package static let bfloat16 = Self(exponentBits: 8, fractionBits: 7, hasInfinity: true)
    /// Half precision of IEEE 754. `Float16` is the same, but does not exist for Intel Macs.
    package static let half = Self(exponentBits: 5, fractionBits: 10, hasInfinity: true)
    /// Eight bits for more precision: up to 448. The one of the Open Compute Project, which PyTorch calls `float8_e4m3fn`.
    package static let e4m3 = Self(exponentBits: 4, fractionBits: 3, hasInfinity: false)
    /// Eight bits for more range: up to 57344.
    package static let e5m2 = Self(exponentBits: 5, fractionBits: 2, hasInfinity: true)

    /// The number of bytes.
    package var size: Int { (1 + exponentBits + fractionBits) / 8 }
    private var bias: Int { 1 << (exponentBits - 1) - 1 }
    private var signBit: UInt16 { 1 << UInt16(exponentBits + fractionBits) }
    /// The first pattern that is no number any more.
    private var end: UInt16 { hasInfinity ? signBit - 1 << UInt16(fractionBits) : signBit - 1 }

    /// The number that some bits stand for.
    package func value(of bits: UInt16) -> Double {
        let magnitude = bits & (signBit - 1)
        let result: Double
        if magnitude >= end {
            // Always the same NaN: what Swift writes for one with a sign depends on the version of the system.
            guard hasInfinity, magnitude == end else { return .nan }
            result = .infinity
        } else {
            let exponent = Int(magnitude >> UInt16(fractionBits))
            let fraction = Double(magnitude & (1 << UInt16(fractionBits) - 1))
            let one = Double(1 << fractionBits)
            // The lowest exponent is for numbers without the leading one.
            result = Double(
                sign: .plus, exponent: max(exponent, 1) - bias, significand: (exponent == 0 ? 0 : 1) + fraction / one)
        }
        return bits & signBit == 0 ? result : -result
    }

    /// The bits for the nearest number, or `nil` if it is too large for a format without infinity.
    package func bits(for value: Double) -> UInt16? {
        let sign = value.sign == .minus ? signBit : 0
        guard !value.isNaN else { return hasInfinity ? sign | end | 1 << UInt16(fractionBits - 1) : sign | end }
        guard value.isFinite else { return hasInfinity ? sign | end : nil }
        guard value != 0 else { return sign }
        let exponent = max(Int(value.exponent), 1 - bias)
        // Counted in the smallest step at this exponent. Only powers of two are involved, so the rounding here is the only one.
        let steps = (value.magnitude * Double(sign: .plus, exponent: fractionBits - exponent, significand: 1))
            .rounded(.toNearestOrEven)
        // If it was rounded up to the next power of two, the carry makes the exponent one higher, as it should be.
        let magnitude = (exponent + bias - 1) << fractionBits + Int(steps)
        guard magnitude < end else { return hasInfinity ? sign | end : nil }
        return sign | UInt16(magnitude)
    }

    /// The number with as few digits as it takes to tell it from the others of this format, as Swift writes its own types. All
    /// digits would look more precise than the number is.
    package func text(of bits: UInt16) -> String {
        let value = value(of: bits)
        // Whole numbers stay as they are: 65504 and not 65500.
        let isWhole = value == value.rounded() && value.magnitude < 0x1p53
        guard !isWhole, case .number(let all, let exponent)? = DecimalFloat("\(value)")?.magnitude else {
            return "\(value)"
        }
        var unit: UInt128 = 1
        var shortest = value
        // Round away one digit more each time, for as long as the nearest number is still this one.
        for dropped in 1..<40 where unit <= all {
            unit *= 10
            let (low, rest) = all.quotientAndRemainder(dividingBy: unit)
            // In the middle the even digit comes first, as in Swift, and the other one if that is already the next number.
            let nearest =
                rest * 2 < unit ? [low] : rest * 2 > unit ? [low + 1] : low % 2 == 0 ? [low, low + 1] : [low + 1, low]
            let found = nearest.lazy.compactMap { Double("\($0)e\(exponent + dropped)") }
                .first { self.bits(for: $0) == bits & (signBit - 1) }
            guard let short = found else { continue }
            shortest = short
        }
        return "\(bits & signBit == 0 ? shortest.magnitude : -shortest.magnitude)"
    }
}
