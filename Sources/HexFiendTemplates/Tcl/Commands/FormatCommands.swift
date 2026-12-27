internal import Foundation
internal import HexFiendCore

/// Commands that turn values into text or bytes by a pattern, and back: `format(n)`, `scan(n)` and `binary(n)`.
///
/// Widths and counts come from the script and are checked before anything of that size is made.
extension TclInterpreter {
    func registerFormatCommands() {
        register("format") { tcl, words throws(Interruption) in
            guard words.count >= 2 else { throw .usage("format formatString ?arg ...?") }
            return .string(try tcl.format(words[1].string, words[2...]))
        }
        register("scan") { tcl, words throws(Interruption) in try tcl.runScan(words) }
        register("binary") { tcl, words throws(Interruption) in
            guard words.count >= 3 else { throw .usage("binary subcommand ?arg ...?") }
            switch words[1].string {
            case "format": return try tcl.packBytes(words[2].string, words[3...])
            case "scan":
                guard words.count > 3 else { throw .usage("binary scan value formatString ?varName ...?") }
                return try tcl.unpackBytes(words[2], words[3].string, names: words[4...])
            case "encode", "decode": return try tcl.convertBytes(words)
            case let name: throw .failure("unknown or ambiguous subcommand \"\(name)\"")
            }
        }
    }

    // MARK: format

    /// One conversion such as `%-08.3llx`.
    private struct Conversion {
        var flags = Set<Character>()
        var width = 0
        var precision: Int?
        var size = ""
        var kind: Character = "%"
    }

    /// Reads digits. A number too large for an `Int` becomes `Int.max`, which every limit refuses, rather than nothing.
    private static func count(_ digits: Substring) -> Int? { digits.isEmpty ? nil : Int(digits) ?? .max }

    private func format(_ pattern: String, _ values: ArraySlice<TclValue>) throws(Interruption) -> String {
        var result = ""
        var rest = pattern[...]
        var queue = values
        func next() throws(Interruption) -> TclValue {
            guard let value = queue.popFirst() else { throw .failure("not enough arguments for all format specifiers") }
            return value
        }
        while let character = rest.popFirst() {
            guard character == "%" else {
                result.append(character)
                continue
            }
            var conversion = Conversion()
            // `%2$s` picks an argument by number.
            let digits = rest.prefix(while: \.isWholeNumber)
            if rest.dropFirst(digits.count).first == "$", let number = Int(digits), number > 0 {
                guard number <= values.count else {
                    throw .failure("\"%n$\" argument index out of range")
                }
                queue = values.dropFirst(number - 1)
                rest = rest.dropFirst(digits.count + 1)
            }
            while let flag = rest.first, "-+ 0#".contains(flag) { conversion.flags.insert(rest.removeFirst()) }
            if rest.first == "*" {
                rest.removeFirst()
                let width = try integer(next())
                if width < 0 { conversion.flags.insert("-") }
                conversion.width = Int(clamping: width.magnitude)
            } else {
                let digits = rest.prefix(while: \.isWholeNumber)
                conversion.width = Self.count(digits) ?? 0
                rest = rest.dropFirst(digits.count)
            }
            if rest.first == "." {
                rest.removeFirst()
                if rest.first == "*" {
                    rest.removeFirst()
                    let precision = try integer(next())
                    conversion.precision = precision < 0 ? nil : precision  // as in C, negative means none
                } else {
                    let digits = rest.prefix(while: \.isWholeNumber)
                    conversion.precision = Self.count(digits) ?? 0
                    rest = rest.dropFirst(digits.count)
                }
            }
            while let size = rest.first, "hlLq".contains(size) { conversion.size.append(rest.removeFirst()) }
            guard let kind = rest.popFirst() else { throw .failure("format string ended in middle of field specifier") }
            guard conversion.width <= 1 << 20, conversion.precision ?? 0 <= 1 << 20 else {
                throw .failure("the field is too wide")
            }
            conversion.kind = kind
            result += kind == "%" ? "%" : try text(of: next(), conversion)
        }
        return result
    }

    private func text(of value: TclValue, _ conversion: Conversion) throws(Interruption) -> String {
        var (sign, digits) = ("", "")
        switch conversion.kind {
        case "s": digits = conversion.precision.map { String(value.string.prefix($0)) } ?? value.string
        case "c":
            digits =
                UInt32(exactly: try wholeNumber(value)).flatMap(Unicode.Scalar.init).map { String($0) } ?? "\u{FFFD}"
        case "d", "i", "u", "x", "X", "o", "b": (sign, digits) = try integerText(value, conversion)
        case "e", "E", "f", "F", "g", "G", "a", "A":
            guard let number = value.number?.doubleValue else {
                throw .failure("expected floating-point number but got \"\(value.string)\"")
            }
            guard conversion.precision ?? 0 <= 1000 else { throw .failure("the field is too wide") }  // see `printf`
            let flags = conversion.flags.contains("#") ? "#" : ""
            let pattern = "%\(flags).\(conversion.precision ?? 6)\(conversion.kind)"
            digits = printf(pattern, abs(number))
            sign = number.sign == .minus ? "-" : positiveSign(conversion)
        case let kind: throw .failure("bad field specifier \"\(kind)\"")
        }
        let padding = conversion.width - (sign + digits).count
        guard padding > 0 else { return sign + digits }
        if conversion.flags.contains("-") { return sign + digits + String(repeating: " ", count: padding) }
        let hasZeros = conversion.flags.contains("0") && conversion.kind != "s"
        return hasZeros
            ? sign + String(repeating: "0", count: padding) + digits
            : String(repeating: " ", count: padding) + sign + digits
    }

    private func positiveSign(_ conversion: Conversion) -> String {
        conversion.flags.contains("+") ? "+" : conversion.flags.contains(" ") ? " " : ""
    }

    private func integerText(
        _ value: TclValue, _ conversion: Conversion
    ) throws(Interruption) -> (sign: String, digits: String) {
        let whole = try wholeNumber(value)
        // Without a size, a number has 64 bits, as `long` does. With `ll` it has as many as it needs, and a sign.
        let bits = ["h": 16, "ll": 128][conversion.size] ?? 64
        let mask = bits == 128 ? UInt128.max : (UInt128(1) << UInt128(bits)) - 1
        let pattern = UInt128(truncatingIfNeeded: whole) & mask  // the higher bits are meant to go
        let isSigned = conversion.kind == "d" || conversion.kind == "i" || bits == 128
        let isNegative = isSigned && pattern >> UInt128(bits - 1) == 1
        let magnitude = isNegative ? (~pattern & mask) + 1 : pattern
        let radix = ["x": 16, "X": 16, "o": 8, "b": 2][conversion.kind] ?? 10
        var digits = String(magnitude, radix: radix, uppercase: conversion.kind == "X")
        if let precision = conversion.precision { digits = digits.padded(to: precision) }
        var sign = isNegative ? "-" : isSigned ? positiveSign(conversion) : ""
        if conversion.flags.contains("#"), magnitude != 0 {
            sign += ["x": "0x", "X": "0X", "o": "0", "b": "0b"][conversion.kind] ?? ""
        }
        return (sign, digits)
    }

    // MARK: scan

    private func runScan(_ words: [TclValue]) throws(Interruption) -> TclValue {
        guard words.count >= 3 else { throw .usage("scan string format ?varName ...?") }
        var (text, pattern) = (words[1].string[...], words[2].string[...])
        let start = text.startIndex
        var results: [TclValue] = []
        func skipSpace() { while text.first?.isWhitespace == true { text.removeFirst() } }
        matching: while let next = pattern.popFirst() {
            if next.isWhitespace {
                skipSpace()
                continue
            }
            guard next == "%", pattern.first != "%" else {
                if next == "%" { pattern.removeFirst() }
                guard text.first == next else { break }
                text.removeFirst()
                continue
            }
            let isIgnored = pattern.first == "*"
            if isIgnored { pattern.removeFirst() }
            let digits = pattern.prefix(while: \.isWholeNumber)
            let width = Self.count(digits) ?? .max
            pattern = pattern.dropFirst(digits.count).drop { "hlLq".contains($0) }
            guard let kind = pattern.popFirst() else { throw .failure("bad scan conversion character") }
            let value: TclValue
            switch kind {
            case "n":
                results.append(TclValue(words[1].string.distance(from: start, to: text.startIndex)))
                continue
            case "c":
                guard let character = text.unicodeScalars.popFirst() else { break matching }
                value = TclValue(character.value)
            case "s":
                skipSpace()
                let word = text.prefix(width).prefix { !$0.isWhitespace }
                guard !word.isEmpty else { break matching }
                value = .string(String(word))
                text = text.dropFirst(word.count)
            case "[":
                let set = try Self.characterSet(&pattern)
                let word = text.prefix(width).prefix(while: set)
                guard !word.isEmpty else { break matching }
                value = .string(String(word))
                text = text.dropFirst(word.count)
            case "d", "i", "u", "x", "X", "o", "b", "f", "e", "g":
                skipSpace()
                guard let (number, length) = Self.number(text.prefix(width), kind) else { break matching }
                value = number
                text = text.dropFirst(length)
            default: throw .failure("bad scan conversion character \"\(kind)\"")
            }
            if !isIgnored { results.append(value) }
        }
        guard words.count > 3 else { return .list(results) }
        // As in C, fields that did not match leave their variables alone; the number returned says how many did.
        for (name, value) in zip(words.dropFirst(3), results) { try set(name.string, to: value) }
        return TclValue(results.isEmpty && text.isEmpty ? -1 : results.count)
    }

    /// Reads the rest of `[a-z]` or `[^a-z]`.
    private static func characterSet(_ pattern: inout Substring) throws(Interruption) -> (Character) -> Bool {
        let isInverted = pattern.first == "^"
        if isInverted { pattern.removeFirst() }
        var ranges: [ClosedRange<Character>] = []
        while let low = pattern.popFirst(), low != "]" || ranges.isEmpty {
            if pattern.first == "-", let high = pattern.dropFirst().first, high != "]" {
                ranges.append(min(low, high)...max(low, high))
                pattern = pattern.dropFirst(2)
            } else {
                ranges.append(low...low)
            }
        }
        return { character in ranges.contains { $0.contains(character) } != isInverted }
    }

    private static func number(_ text: Substring, _ kind: Character) -> (TclValue, Int)? {
        var length = 0
        let sign = text.first == "-" || text.first == "+" ? 1 : 0
        if "feg".contains(kind) {
            // The longest beginning that is a number. Longer ones than this are noise, and trying each length takes time.
            let candidate = text.prefix(1000).prefix { "+-.0123456789eE".contains($0) }
            length = candidate.count
            while length > 0 {
                if let value = Double(candidate.prefix(length)) { return (.double(value), length) }
                length -= 1
            }
            return nil
        }
        var body = text.dropFirst(sign)
        var radix = ["x": 16, "X": 16, "o": 8, "b": 2][kind] ?? 10
        var prefix = 0
        if kind == "i" || radix == 16, body.lowercased().hasPrefix("0x") { (radix, prefix) = (16, 2) }
        body = body.dropFirst(prefix)
        let digits = body.prefix { $0.isASCII && ($0.hexDigitValue ?? 99) < radix }
        guard let value = Int128(digits, radix: radix) else { return nil }
        return (.integer(text.first == "-" ? -value : value), sign + prefix + digits.count)
    }

    // MARK: binary

    private struct Field {
        let kind: Character
        /// `nil` for none given, `.max` for `*`.
        let count: Int?
        /// Whether a `u` asks for a number without a sign.
        let isUnsigned: Bool
    }

    private static func fields(_ pattern: String) throws(Interruption) -> [Field] {
        var fields: [Field] = []
        var rest = pattern.filter { !$0.isWhitespace }[...]
        while let kind = rest.popFirst() {
            let isUnsigned = rest.first == "u"
            if isUnsigned { rest.removeFirst() }
            if rest.first == "*" {
                rest.removeFirst()
                fields.append(Field(kind: kind, count: .max, isUnsigned: isUnsigned))
                continue
            }
            let digits = rest.prefix(while: \.isWholeNumber)
            rest = rest.dropFirst(digits.count)
            let count = count(digits)
            guard count ?? 0 <= 1 << 24 else { throw .failure("the field is too long") }
            fields.append(Field(kind: kind, count: count, isUnsigned: isUnsigned))
        }
        return fields
    }

    /// The number fields: how many bytes, whether the most significant comes first, and whether it is a real number.
    private static let numberFields: [Character: (size: Int, isBigEndian: Bool, isReal: Bool)] = [
        "c": (1, false, false), "s": (2, false, false), "S": (2, true, false), "t": (2, false, false),
        "i": (4, false, false), "I": (4, true, false), "n": (4, false, false), "w": (8, false, false),
        "W": (8, true, false), "m": (8, false, false), "f": (4, false, true), "r": (4, false, true),
        "R": (4, true, true), "d": (8, false, true), "q": (8, false, true), "Q": (8, true, true),
    ]

    private func packBytes(_ pattern: String, _ values: ArraySlice<TclValue>) throws(Interruption) -> TclValue {
        var output: [UInt8] = []
        var queue = values
        for field in try Self.fields(pattern) {
            guard output.count <= 64 << 20 else { throw .failure("the result is too long") }
            if field.kind == "x" {
                output += Array(repeating: 0, count: min(field.count ?? 1, 1 << 24))
                continue
            }
            guard let value = queue.popFirst() else {
                throw .failure("not enough arguments for all format specifiers")
            }
            if let (size, isBigEndian, isReal) = Self.numberFields[field.kind] {
                let items = field.count == nil ? [value] : Array(try list(value).prefix(field.count ?? 0))
                for item in items {
                    let bits: UInt64
                    if isReal {
                        guard let number = item.number?.doubleValue else {
                            throw .failure("expected floating-point number but got \"\(item.string)\"")
                        }
                        bits = size == 4 ? UInt64(Float(number).bitPattern) : number.bitPattern
                    } else {
                        bits = UInt64(truncatingIfNeeded: try wholeNumber(item))  // Tcl keeps the low bytes as well
                    }
                    let bytes = (0..<size).map { UInt8(truncatingIfNeeded: bits >> UInt64($0 * 8)) }
                    output += isBigEndian ? bytes.reversed() : bytes
                }
                continue
            }
            switch field.kind {
            case "a", "A":
                let bytes = try bytes(value)
                let count = field.count == .max ? bytes.count : field.count ?? 1
                output += bytes.prefix(count)
                output += Array(repeating: field.kind == "a" ? 0 : 0x20, count: max(0, count - bytes.count))
            case "H", "h", "B", "b": output += try Self.packDigits(value.string, field)
            case let kind: throw .failure("bad field specifier \"\(kind)\"")
            }
        }
        return .bytes(ByteRope(output))
    }

    private static func packDigits(_ text: String, _ field: Field) throws(Interruption) -> [UInt8] {
        let perByte = field.kind == "H" || field.kind == "h" ? 2 : 8
        let width = 8 / perByte
        var digits: [UInt8] = []
        for character in text.prefix(field.count ?? 1) {
            guard let value = character.hexDigitValue, value < 1 << width else {
                throw .failure("expected \(perByte == 2 ? "hexadecimal" : "binary") string but got \"\(text)\" instead")
            }
            digits.append(UInt8(value))
        }
        while !digits.count.isMultiple(of: perByte) { digits.append(0) }
        return stride(from: 0, to: digits.count, by: perByte).map { start in
            let group = digits[start..<start + perByte]
            return (field.kind.isUppercase ? Array(group) : group.reversed()).reduce(0) { $0 << UInt8(width) | $1 }
        }
    }

    private func unpackBytes(
        _ value: TclValue, _ pattern: String, names: ArraySlice<TclValue>
    ) throws(Interruption) -> TclValue {
        let bytes = try bytes(value)
        var (offset, converted) = (0, 0)
        var names = names
        for field in try Self.fields(pattern) {
            let rest = bytes.count - offset
            if "xX@".contains(field.kind) {
                // `*` means as far as possible, whatever the direction.
                let count = min(field.count ?? 1, bytes.count)
                offset = field.kind == "@" ? count : offset + (field.kind == "x" ? count : -count)
                offset = min(max(offset, 0), bytes.count)
                continue
            }
            guard let name = names.popFirst() else { throw .failure("not enough arguments for all format specifiers") }
            let result: TclValue
            if let (size, isBigEndian, isReal) = Self.numberFields[field.kind] {
                let count = field.count == .max ? rest / size : field.count ?? 1
                guard count * size <= rest else { break }
                let items = (0..<count).map { item -> TclValue in
                    let part = bytes[(offset + item * size)..<(offset + (item + 1) * size)]
                    let bits = (isBigEndian ? Array(part) : part.reversed()).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                    if isReal {
                        return .double(
                            size == 4 ? Double(Float(bitPattern: UInt32(bits))) : Double(bitPattern: bits))
                    }
                    if field.isUnsigned { return TclValue(bits) }
                    let shift = UInt64(64 - size * 8)
                    return TclValue(Int64(bitPattern: bits << shift) >> Int64(shift))
                }
                offset += count * size
                result = field.count == nil ? items[0] : .list(items)
            } else if field.kind == "a" || field.kind == "A" {
                let count = field.count == .max ? rest : field.count ?? 1
                guard count <= rest else { break }
                var part = bytes[offset..<offset + count]
                offset += count
                if field.kind == "A" { while let last = part.last, last == 0 || last == 0x20 { part.removeLast() } }
                result = .bytes(ByteRope(Array(part)))
            } else if "HhBb".contains(field.kind) {
                let perByte = "Hh".contains(field.kind) ? 2 : 8
                let count = field.count == .max ? rest * perByte : field.count ?? 1
                let size = (count + perByte - 1) / perByte
                guard size <= rest else { break }
                let digits = bytes[offset..<offset + size].map { byte in
                    let text = String(byte, radix: perByte == 2 ? 16 : 2).padded(to: perByte)
                    return field.kind.isUppercase ? text : String(text.reversed())
                }
                offset += size
                result = .string(String(digits.joined().prefix(count)))
            } else {
                throw .failure("bad field specifier \"\(field.kind)\"")
            }
            try set(name.string, to: result)
            converted += 1
        }
        return TclValue(converted)
    }

    private func convertBytes(_ words: [TclValue]) throws(Interruption) -> TclValue {
        try Self.require(words, 4...4, "binary \(words[1].string) format data")
        switch (words[1].string, words[2].string) {
        case ("encode", "hex"): return .string(HexText.string(try bytes(words[3])).lowercased())
        case ("encode", "base64"): return .string(Base64.encode(try bytes(words[3])))
        case ("decode", "hex"):
            guard let bytes = HexText.bytes(words[3].string) else { throw .failure("invalid hexadecimal digits") }
            return .bytes(ByteRope(bytes))
        case ("decode", "base64"):
            guard let bytes = Base64.decode(words[3].string.utf8) else { throw .failure("invalid base64 character") }
            return .bytes(ByteRope(bytes))
        case (_, let format): throw .failure("unknown or ambiguous subcommand \"\(format)\"")
        }
    }
}

/// Formats a number as C does, which is what Tcl does.
///
/// Not `String(format:)`, which strict memory safety judges differently on macOS and on Linux (Swift 6.3.3, December 2026).
///
/// - Parameters:
///   - pattern: One conversion for a `double`, such as `%.9g`, and nothing else.
///   - number: What to format.
/// - Precondition: `pattern` takes exactly one `double`; anything else would read memory that is not there. It has at most
///   1000 digits after the point, or the result would be cut off.
func printf(_ pattern: String, _ number: Double) -> String {
    unsafe withVaList([number]) { arguments in
        // 309 digits before the point are the most a `double` can have, and 1000 after it the most we allow.
        var buffer = [CChar](repeating: 0, count: 2048)
        let length = unsafe vsnprintf(&buffer, buffer.count, pattern, arguments)
        let digits = buffer.prefix(min(max(Int(length), 0), buffer.count - 1))
        return String(decoding: digits.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
