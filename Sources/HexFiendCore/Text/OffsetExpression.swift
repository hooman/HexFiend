/// Arithmetic on offsets, for "Jump to Offset" and anywhere else a person types a position.
///
/// Understands decimal, hexadecimal (`0x1F` or `1Fh`), `+ - * / %`, parentheses, and the names `here` and `end`. An
/// expression that starts with a sign is relative: `+0x200` means 0x200 bytes further on, and `-16` means 16 back.
///
/// ```swift
/// OffsetExpression.evaluate("end - 0x10", here: 0, end: 4096)   // 4080
/// OffsetExpression.evaluate("+512", here: 1024, end: 4096)      // 1536
/// ```
public struct OffsetExpression {
    private var text: Substring.UTF8View
    private let here: Int
    private let end: Int
    private let radix: Int
    /// How many parentheses are open. Expressions also arrive in `hexfiend:` links, from anyone, and each one nests a few
    /// calls deeper.
    private var depth = 0

    private init(text: Substring.UTF8View, here: Int, end: Int, radix: Int) {
        self.text = text
        self.here = here
        self.end = end
        self.radix = radix
    }

    /// Works out an expression.
    ///
    /// - Parameters:
    ///   - text: What the person typed.
    ///   - here: The current position.
    ///   - end: The number of bytes.
    ///   - defaultsToHex: Whether a number without a prefix is hexadecimal.
    /// - Returns: The value, which may be out of bounds, or `nil` if the text makes no sense or overflows.
    public static func evaluate(_ text: String, here: Int, end: Int, defaultsToHex: Bool = false) -> Int? {
        var parser = Self(text: text[...].utf8, here: here, end: end, radix: defaultsToHex ? 16 : 10)
        parser.skipSpace()
        let isRelative = parser.text.first.map { $0 == UInt8(ascii: "+") || $0 == UInt8(ascii: "-") } ?? false
        guard let value = parser.sum(startingAt: isRelative ? here : nil), parser.text.isEmpty else { return nil }
        return value
    }

    // Recursive descent, one function per level of precedence.

    private mutating func sum(startingAt start: Int? = nil) -> Int? {
        guard var total = start ?? product() else { return nil }
        while let sign = take(where: { $0 == UInt8(ascii: "+") || $0 == UInt8(ascii: "-") }) {
            guard let term = product() else { return nil }
            let (value, overflow) =
                sign == UInt8(ascii: "+")
                ? total.addingReportingOverflow(term) : total.subtractingReportingOverflow(term)
            guard !overflow else { return nil }
            total = value
        }
        return total
    }

    private mutating func product() -> Int? {
        guard var total = factor() else { return nil }
        while let sign = take(where: { "*/%".utf8.contains($0) }) {
            guard let term = factor() else { return nil }
            let (value, overflow) =
                switch sign {
                case UInt8(ascii: "*"): total.multipliedReportingOverflow(by: term)
                case UInt8(ascii: "/"): total.dividedReportingOverflow(by: term)  // overflows for zero, too
                default: total.remainderReportingOverflow(dividingBy: term)
                }
            guard !overflow else { return nil }
            total = value
        }
        return total
    }

    private mutating func factor() -> Int? {
        if take(where: { $0 == UInt8(ascii: "(") }) != nil {
            guard depth < 100 else { return nil }
            depth += 1
            defer { depth -= 1 }
            guard let value = sum(), take(where: { $0 == UInt8(ascii: ")") }) != nil else { return nil }
            return value
        }
        let word = String(text.prefix { isLetterOrDigit($0) }) ?? ""
        text = text.dropFirst(word.utf8.count)
        skipSpace()
        return switch word.lowercased() {
        case "here": here
        case "end": end
        case let hex where hex.hasPrefix("0x"): Int(hex.dropFirst(2), radix: 16)
        case let hex where hex.hasSuffix("h"): Int(hex.dropLast(), radix: 16)
        case let number: Int(number, radix: radix)
        }
    }

    private mutating func take(where matches: (UInt8) -> Bool) -> UInt8? {
        guard let first = text.first, matches(first) else { return nil }
        text = text.dropFirst()
        skipSpace()
        return first
    }

    private mutating func skipSpace() {
        text = text.drop { $0 == UInt8(ascii: " ") }
    }

    private func isLetterOrDigit(_ character: UInt8) -> Bool {
        switch character {
        case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "a")...UInt8(ascii: "z"),
            UInt8(ascii: "A")...UInt8(ascii: "Z"):
            true
        default: false
        }
    }
}
