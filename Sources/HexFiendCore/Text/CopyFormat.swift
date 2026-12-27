/// The ways to turn bytes into text for the clipboard.
///
/// The raw values are persisted: the app stores the last choice, and `hexf` takes them as names.
public enum CopyFormat: String, CaseIterable, Sendable, Identifiable {
    /// `DEADBEEF`
    case hex
    /// `DE AD BE EF`
    case spacedHex
    /// `{ 0xDE, 0xAD, 0xBE, 0xEF }`
    case cArray
    /// `[0xDE, 0xAD, 0xBE, 0xEF]`
    case swiftArray
    /// `3q2+7w==`
    case base64

    /// The format itself, for use in lists.
    public var id: Self { self }

    /// Writes bytes in this format.
    public func text(for bytes: [UInt8]) -> String {
        switch self {
        case .hex: HexText.string(bytes)
        case .spacedHex: HexText.string(bytes, separator: " ")
        case .cArray: "{ \(literals(bytes)) }"
        case .swiftArray: "[\(literals(bytes))]"
        case .base64: Base64.encode(bytes)
        }
    }

    private func literals(_ bytes: [UInt8]) -> String {
        bytes.map { "0x" + HexText.string($0) }.joined(separator: ", ")
    }
}

/// Base64 (RFC 4648), here so that the core does not need Foundation for forty lines of code.
public enum Base64 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8)

    /// Encodes bytes, with padding and without line breaks.
    public static func encode(_ bytes: [UInt8]) -> String {
        var text: [UInt8] = []
        text.reserveCapacity((bytes.count + 2) / 3 * 4)
        for start in stride(from: 0, to: bytes.count, by: 3) {
            let group = bytes[start..<min(start + 3, bytes.count)]
            let bits = group.reduce(0) { $0 << 8 | UInt32($1) } << (8 * (3 - group.count))
            for position in 0..<4 {
                let index = Int(bits >> (18 - 6 * position) & 63)
                text.append(position <= group.count ? alphabet[index] : UInt8(ascii: "="))
            }
        }
        return String(ascii: text)
    }

    /// Decodes text, ignoring white space and accepting the URL-safe alphabet and missing padding.
    ///
    /// - Parameter text: The encoded bytes, as ASCII.
    /// - Returns: The decoded bytes, or `nil` if there is a character that does not belong.
    public static func decode(_ text: some Sequence<UInt8>) -> [UInt8]? {
        var bytes: [UInt8] = []
        var bits: UInt32 = 0
        var bitCount = 0
        for character in text where character > 0x20 && character != UInt8(ascii: "=") {
            guard let value = value(of: character) else { return nil }
            bits = bits << 6 | value  // what falls off the top was used long ago
            bitCount += 6
            guard bitCount >= 8 else { continue }
            bitCount -= 8
            bytes.append(UInt8(truncatingIfNeeded: bits >> bitCount))  // the higher bits were already taken
        }
        // A lone trailing character holds only 6 bits: the text was cut short. Two or four bits left over are padding; they
        // should be zero, but many encoders are careless and nothing is lost by accepting them.
        return bitCount == 6 ? nil : bytes
    }

    private static func value(of character: UInt8) -> UInt32? {
        switch character {
        case UInt8(ascii: "-"): 62
        case UInt8(ascii: "_"): 63
        default: alphabet.firstIndex(of: character).map(UInt32.init)
        }
    }
}
