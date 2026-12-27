internal import Foundation  // only for `String.Encoding` and its converters

/// A way of storing text as bytes, able to say which character, if any, starts at a given byte.
///
/// That is the question a hex editor asks, and it is why this is not `String.Encoding`: most of what is on screen is not
/// text at all, so decoding has to work from any position and survive nonsense.
public struct TextEncoding: Sendable, Identifiable {
    /// A stable name for preferences and templates, such as `utf-8`.
    public let id: String
    /// The name in English, such as “Unicode (UTF-8)”.
    public let name: String

    private let form: Form

    private enum Form: Sendable {
        case utf8
        case utf16(isBigEndian: Bool)
        case utf32(isBigEndian: Bool)
        /// A legacy encoding of one or two bytes per character, looked up in tables made from the system's converters.
        case table(CharacterTable)
    }

    /// One decoded character.
    public struct Decoded: Equatable, Sendable {
        /// The character, or `nil` if the bytes do not make one.
        public let character: Character?
        /// How many bytes it takes up; at least 1.
        public let length: Int

        package init(character: Character?, length: Int) {
            self.character = character
            self.length = length
        }
    }

    // MARK: Decoding

    /// Decodes the character that starts at `index`.
    ///
    /// - Parameters:
    ///   - bytes: The bytes to look at.
    ///   - index: Where the character starts.
    /// - Precondition: `index` is the position of one of the bytes.
    /// - Returns: The character and its length. Something that is not a character has length 1, or the size of a unit in
    ///   UTF-16 and UTF-32, or what is left of one, so that decoding can go on after it.
    public func decode(_ bytes: [UInt8], at index: Int) -> Decoded {
        switch form {
        case .utf8:
            let length =
                switch bytes[index] {
                case 0x00...0x7F: 1
                case 0xC2...0xDF: 2
                case 0xE0...0xEF: 3
                case 0xF0...0xF4: 4
                default: 0
                }
            guard length > 0, index + length <= bytes.count,
                let text = String(validating: bytes[index..<index + length], as: UTF8.self)
            else { return Decoded(character: nil, length: 1) }
            return Decoded(character: text.first, length: length)
        case .utf16(let isBigEndian):
            guard let unit = Self.unit(UInt16.self, bytes, index, isBigEndian) else {
                return Decoded(character: nil, length: bytes.count - index)
            }
            if let scalar = Unicode.Scalar(unit) { return Decoded(character: Character(scalar), length: 2) }
            // Half of a surrogate pair: only the two together make a character.
            guard UTF16.isLeadSurrogate(unit), let next = Self.unit(UInt16.self, bytes, index + 2, isBigEndian),
                UTF16.isTrailSurrogate(next)
            else { return Decoded(character: nil, length: 2) }
            return Decoded(character: String(decoding: [unit, next], as: UTF16.self).first, length: 4)
        case .utf32(let isBigEndian):
            guard let unit = Self.unit(UInt32.self, bytes, index, isBigEndian) else {
                return Decoded(character: nil, length: bytes.count - index)
            }
            return Decoded(character: Unicode.Scalar(unit).map(Character.init), length: 4)
        case .table(let table):
            return table.decode(bytes, at: index)
        }
    }

    /// Decodes a run of bytes, with `replacement` for anything that is not text.
    public func string(_ bytes: [UInt8], replacement: Character = "\u{FFFD}") -> String {
        characters(bytes).reduce(into: "") { $0.append($1 ?? replacement) }
    }

    /// Decodes a run of bytes for a single line on screen, with a dot for what cannot be seen, as in a hex view.
    ///
    /// That is everything that is not text, and also characters that would break the line or turn its direction around.
    public func visibleString(_ bytes: [UInt8]) -> String {
        // One by one: in a string, a carriage return and a newline are a single character.
        characters(bytes).reduce(into: "") { text, character in
            text.append(character.flatMap { $0.isPrintable ? $0 : nil } ?? "·")
        }
    }

    private func characters(_ bytes: [UInt8]) -> [Character?] {
        var characters: [Character?] = []
        var index = 0
        while index < bytes.count {
            let decoded = decode(bytes, at: index)
            characters.append(decoded.character)
            index += decoded.length
        }
        return characters
    }

    private static func unit<Unit: FixedWidthInteger>(
        _: Unit.Type, _ bytes: [UInt8], _ index: Int, _ isBigEndian: Bool
    ) -> Unit? {
        let size = Unit.bitWidth / 8
        guard index + size <= bytes.count else { return nil }
        return Unit(bytes: bytes[index..<index + size], isBigEndian: isBigEndian)
    }

    // MARK: Encoding

    /// Encodes text, or returns `nil` if some of it does not exist in this encoding.
    public func encode(_ text: String) -> [UInt8]? {
        switch form {
        case .utf8: return Array(text.utf8)
        case .utf16(let isBigEndian): return text.utf16.flatMap { $0.bytes(isBigEndian: isBigEndian) }
        case .utf32(let isBigEndian):
            return text.unicodeScalars.flatMap { $0.value.bytes(isBigEndian: isBigEndian) }
        case .table(let table):
            var bytes: [UInt8] = []
            for character in text {
                guard let code = table.encode(character) else { return nil }
                bytes += code
            }
            return bytes
        }
    }

    // MARK: The encodings

    /// Unicode in one to four bytes.
    public static let utf8 = Self(id: "utf-8", name: "Unicode (UTF-8)", form: .utf8)
    /// Seven-bit ASCII.
    public static let ascii = Self(id: "ascii", name: "ASCII", system: .ascii)
    /// ISO 8859-1, where every byte is a character.
    public static let latin1 = Self(id: "iso-8859-1", name: "Western (ISO Latin 1)", system: .isoLatin1)
    /// Unicode in two-byte units, least significant first.
    public static let utf16LittleEndian = Self(
        id: "utf-16le", name: "Unicode (UTF-16 Little-Endian)", form: .utf16(isBigEndian: false))
    /// Unicode in two-byte units, most significant first.
    public static let utf16BigEndian = Self(
        id: "utf-16be", name: "Unicode (UTF-16 Big-Endian)", form: .utf16(isBigEndian: true))
    /// Japanese, as used by classic Windows, DOS and many game consoles.
    public static let shiftJIS = Self(id: "shift_jis", name: "Japanese (Shift JIS)", system: .shiftJIS)

    /// Every encoding on offer, in the order to list them.
    public static let all: [TextEncoding] = [
        .ascii, .utf8, .utf16LittleEndian, .utf16BigEndian,
        Self(id: "utf-32le", name: "Unicode (UTF-32 Little-Endian)", form: .utf32(isBigEndian: false)),
        Self(id: "utf-32be", name: "Unicode (UTF-32 Big-Endian)", form: .utf32(isBigEndian: true)),
        .latin1,
        Self(id: "windows-1252", name: "Western (Windows)", system: .windowsCP1252),
        Self(id: "macintosh", name: "Western (Mac Roman)", system: .macOSRoman),
        Self(id: "cp437", name: "Western (DOS, Code Page 437)", system: .coreFoundation(0x0400)),
        Self(id: "cp037", name: "Western (EBCDIC)", system: .coreFoundation(0x0C02)),
        Self(id: "windows-1250", name: "Central European (Windows)", system: .windowsCP1250),
        Self(id: "windows-1251", name: "Cyrillic (Windows)", system: .windowsCP1251),
        Self(id: "koi8-r", name: "Cyrillic (KOI8-R)", system: .coreFoundation(0x0A02)),
        Self(id: "windows-1253", name: "Greek (Windows)", system: .windowsCP1253),
        .shiftJIS,
        Self(id: "euc-jp", name: "Japanese (EUC)", system: .japaneseEUC),
        Self(id: "gbk", name: "Simplified Chinese (GBK)", system: .coreFoundation(0x0631)),
        Self(id: "big5", name: "Traditional Chinese (Big 5)", system: .coreFoundation(0x0A03)),
        Self(id: "euc-kr", name: "Korean (EUC)", system: .coreFoundation(0x0940)),
    ]

    /// Finds an encoding by its ``id`` or a common alias, forgiving about case and punctuation: `UTF8` finds `utf-8`.
    public init?(named name: String) {
        func simplified(_ name: String) -> String { name.lowercased().filter { $0.isLetter || $0.isNumber } }
        // The names that earlier versions used, which templates still do, come from the constants of Core Foundation.
        let aliases = [
            "latin1": "iso88591", "isolatin1": "iso88591", "macroman": "macintosh", "sjis": "shiftjis",
            "utf16": "utf16le", "unicode": "utf16le", "utf32": "utf32le", "cp1252": "windows1252",
            "windowslatin1": "windows1252", "windowslatin2": "windows1250", "windowscyrillic": "windows1251",
            "windowsgreek": "windows1253", "doslatinus": "cp437", "ebcdicus": "cp037", "gb180302000": "gbk",
        ]
        let wanted = simplified(name)
        guard let match = Self.all.first(where: { simplified($0.id) == aliases[wanted] ?? wanted }) else { return nil }
        self = match
    }

    private init(id: String, name: String, form: Form) {
        self.id = id
        self.name = name
        self.form = form
    }

    private init(id: String, name: String, system: String.Encoding) {
        self.init(id: id, name: name, form: .table(CharacterTable(system)))
    }

    // MARK: Guessing

    /// Guesses the encoding of some bytes, or returns `nil` if they do not look like text.
    ///
    /// The evidence, from strongest to weakest: a byte order mark; zeros in every other byte, as in UTF-16 text that is
    /// mostly Latin; and multi-byte sequences that are valid throughout, which does not happen by accident. UTF-32 is never
    /// guessed: it is rare, and its byte order mark starts with the one of UTF-16.
    public static func guess(for bytes: [UInt8]) -> TextEncoding? {
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { return .utf8 }
        if bytes.starts(with: [0xFF, 0xFE]) { return .utf16LittleEndian }
        if bytes.starts(with: [0xFE, 0xFF]) { return .utf16BigEndian }
        guard bytes.count >= 4 else { return nil }

        var zeros = [0, 0]
        for (index, byte) in bytes.enumerated() where byte == 0 { zeros[index & 1] += 1 }
        let half = bytes.count / 2
        if zeros[1] * 10 > half * 7, zeros[0] * 20 < half { return .utf16LittleEndian }
        if zeros[0] * 10 > half * 7, zeros[1] * 20 < half { return .utf16BigEndian }

        let controls = bytes.count { $0 < 0x20 && !(0x09...0x0D).contains($0) && $0 != 0x1B }
        guard controls * 100 < bytes.count else { return nil }
        guard bytes.contains(where: { $0 >= 0x80 }) else { return .ascii }
        return [.utf8, .shiftJIS].first { $0.isPlausible(bytes) } ?? .latin1
    }

    /// Whether everything decodes, apart from a character cut off at the end.
    private func isPlausible(_ bytes: [UInt8]) -> Bool {
        var index = 0
        while index < bytes.count {
            let decoded = decode(bytes, at: index)
            // No character has more than 4 bytes, and those after the first are not ASCII in the ones that are cut off here:
            // in Shift JIS there is only one left.
            let isCutOff = index > bytes.count - 4 && bytes[(index + 1)...].allSatisfy { $0 >= 0x80 }
            guard decoded.character != nil || isCutOff else { return false }
            index += decoded.length
        }
        return true
    }
}

extension TextEncoding: Hashable {
    /// Encodings are equal when they have the same ``id``.
    public static func == (left: Self, right: Self) -> Bool { left.id == right.id }

    /// Hashes the ``id``.
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// The characters of a legacy encoding, asked of the system once and then looked up.
///
/// Built on first use, because a two-byte table takes tens of thousands of conversions and most people never need one.
private final class CharacterTable: Sendable {
    private let encoding: String.Encoding
    private let lock = NSLock()
    nonisolated(unsafe) private var loaded: Contents?  // only touched in `contents`, which holds `lock`

    private struct Contents {
        var single = [Character?](repeating: nil, count: 256)
        var double: [UInt16: Character] = [:]
        var codes: [Character: [UInt8]] = [:]
    }

    init(_ encoding: String.Encoding) {
        self.encoding = encoding
    }

    func decode(_ bytes: [UInt8], at index: Int) -> TextEncoding.Decoded {
        let contents = contents
        // Two bytes first: in Shift JIS and its kin, a lead byte can also be a character of its own.
        if index + 1 < bytes.count, bytes[index] >= 0x80,
            let character = contents.double[UInt16(bytes[index]) << 8 | UInt16(bytes[index + 1])]
        {
            return .init(character: character, length: 2)
        }
        return .init(character: contents.single[Int(bytes[index])], length: 1)
    }

    func encode(_ character: Character) -> [UInt8]? { contents.codes[character] }

    private var contents: Contents {
        lock.withLock {
            if let loaded = unsafe loaded { return loaded }
            let contents = load()
            unsafe loaded = contents
            return contents
        }
    }

    private func load() -> Contents {
        var contents = Contents()
        func convert(_ bytes: [UInt8]) -> Character? {
            guard let text = String(bytes: bytes, encoding: encoding), text.count == 1, let character = text.first,
                character != "\u{FFFD}"
            else { return nil }
            return character
        }
        // In a program built with an old SDK, Foundation reads the upper half of ASCII as Latin 1.
        let isASCII = encoding == .ascii
        for byte in 0...(isASCII ? 0x7F : UInt8.max) {
            guard let character = convert([byte]) else { continue }
            contents.single[Int(byte)] = character
            contents.codes[character] = contents.codes[character] ?? [byte]
        }
        if isASCII { return contents }
        for lead in UInt8(0x81)...0xFE where contents.single[Int(lead)] == nil {
            for trail in UInt8(0x40)...0xFE {
                guard let character = convert([lead, trail]) else { continue }
                contents.double[UInt16(lead) << 8 | UInt16(trail)] = character
                contents.codes[character] = contents.codes[character] ?? [lead, trail]
            }
        }
        return contents
    }
}

extension String.Encoding {
    /// An encoding that Foundation has no name for, by its Core Foundation number (`CFStringEncodingExt.h`).
    ///
    /// The high bit is how `CFStringConvertEncodingToNSStringEncoding` maps these.
    fileprivate static func coreFoundation(_ number: UInt) -> Self {
        Self(rawValue: 0x8000_0000 | number)
    }
}

extension Character {
    /// Whether it can be shown between others without doing something to them. A space can.
    package var isPrintable: Bool {
        unicodeScalars.allSatisfy {
            switch $0.properties.generalCategory {
            // Format characters would turn the direction of the text around, or combine with what is next to them.
            case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator: false
            default: true
            }
        }
    }
}
