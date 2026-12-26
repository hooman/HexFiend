/// Hexadecimal text, as people write it and as we show it.
public enum HexText {
    /// The digits of a byte: `0x4f` is `"4F"`.
    public static func string(_ byte: UInt8) -> String {
        String(ascii: [digits[Int(byte >> 4)], digits[Int(byte & 15)]])
    }

    /// The digits of several bytes.
    ///
    /// - Parameters:
    ///   - bytes: The bytes.
    ///   - separator: What goes between two bytes.
    public static func string(_ bytes: some Sequence<UInt8>, separator: String = "") -> String {
        var text: [UInt8] = []
        for byte in bytes {
            if !text.isEmpty { text += separator.utf8 }
            text.append(digits[Int(byte >> 4)])
            text.append(digits[Int(byte & 15)])
        }
        return String(ascii: text)
    }

    /// Reads hexadecimal the way people paste it: `DE AD`, `0xDE, 0xAD`, `de:ad`, `\xDE\xAD` and `<dead>` all work.
    ///
    /// - Parameter text: The text to read.
    /// - Returns: The bytes, or `nil` if there is anything that is neither a digit, a prefix nor punctuation, or if
    ///   the number of digits is odd.
    public static func bytes(_ text: String) -> [UInt8]? {
        var nibbles: [UInt8] = []
        let characters = Array(text.utf8)
        var index = 0
        while index < characters.count {
            defer { index += 1 }
            if characters[index] == UInt8(ascii: "0") || characters[index] == UInt8(ascii: "\\"),
                index + 1 < characters.count, characters[index + 1] | 0x20 == UInt8(ascii: "x")
            {
                index += 1
            } else if let nibble = nibble(characters[index]) {
                nibbles.append(nibble)
            } else if !isSeparator(characters[index]) {
                return nil
            }
        }
        guard nibbles.count.isMultiple(of: 2) else { return nil }
        return stride(from: 0, to: nibbles.count, by: 2).map { nibbles[$0] << 4 | nibbles[$0 + 1] }
    }

    /// The value of one hexadecimal digit, or `nil` if it is not one.
    public static func nibble(_ character: UInt8) -> UInt8? {
        switch character {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): character - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): character - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): character - UInt8(ascii: "A") + 10
        default: nil
        }
    }

    static func isSeparator(_ character: UInt8) -> Bool {
        character <= 0x20 || ",:;-_<>{}[]\\".utf8.contains(character)
    }

    static let digits = Array("0123456789ABCDEF".utf8)
}

extension String {
    /// Makes a string from bytes that are ASCII by construction.
    init(ascii: [UInt8]) {
        self.init(decoding: ascii, as: UTF8.self)
    }

    /// This string with `character` added in front until it is `width` long.
    package func padded(to width: Int, with character: Character = "0") -> String {
        String(repeating: character, count: max(0, width - count)) + self
    }
}
