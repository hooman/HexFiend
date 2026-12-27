internal import HexFiendCore

/// A script, ready to run.
///
/// Parsing is separate from running so that the body of a loop or a procedure is parsed once, however often it runs.
final class TclScript {
    let commands: [Command]

    init(_ commands: [Command]) {
        self.commands = commands
    }

    struct Command {
        let words: [Word]
        /// The text of the command, to quote when it fails.
        let source: String
        /// Its line in the script, starting at 1.
        let line: Int
    }

    struct Word {
        let parts: [Part]
        /// Whether the word is written `{*}$list` and stands for several words.
        let isExpanded: Bool
    }

    /// The pieces of a word that is not simply text.
    indirect enum Part {
        case text(TclValue)
        case variable(name: String, index: [Part]?)
        case command(TclScript)
    }
}

/// Reads scripts according to the twelve rules of the Tcl manual page, `Tcl(n)`.
///
/// Scripts are also parsed while a library is loaded, on a thread with a small stack, so nesting has a limit here that is
/// lower than elsewhere. Braces do not count: what is in them is only text until it runs.
struct TclParser {
    private let text: [UInt8]
    private var index = 0
    private var line = 1
    private var depth = 0

    /// How many brackets and array indices can be inside one another.
    private static let depthLimit = 100

    static func parse(_ text: String) throws(Interruption) -> TclScript {
        var parser = Self(text: Array(text.utf8))
        return try parser.script(endingAt: nil)
    }

    /// Splits text that is subject to substitution, as `subst` and quoted words in expressions are.
    static func parts(_ text: [UInt8]) throws(Interruption) -> [TclScript.Part] {
        var parser = Self(text: text)
        return try parser.parts { _ in false }
    }

    private init(text: [UInt8]) {
        self.text = text
    }

    private var current: UInt8? { index < text.count ? text[index] : nil }

    // MARK: Commands

    private mutating func script(endingAt end: UInt8?) throws(Interruption) -> TclScript {
        var commands: [TclScript.Command] = []
        while true {
            skipBetweenCommands()
            if current == UInt8(ascii: "#") {
                skipComment()
                continue
            }
            guard let next = current else {
                guard end == nil else { throw .failure("missing close-bracket") }
                return TclScript(commands)
            }
            if next == end {
                index += 1
                return TclScript(commands)
            }
            commands.append(try command(endingAt: end))
        }
    }

    private mutating func command(endingAt end: UInt8?) throws(Interruption) -> TclScript.Command {
        let start = (index: index, line: line)
        var words: [TclScript.Word] = []
        while let next = current, next != end, !isTerminator(next) {
            words.append(try word(endingAt: end))
            skipSpaces()
        }
        var source = text[start.index..<index]
        while let last = source.last, last == 0x20 || last == 0x09 { source.removeLast() }
        return .init(words: words, source: String(decoding: source, as: UTF8.self), line: start.line)
    }

    private func isTerminator(_ byte: UInt8) -> Bool { byte == UInt8(ascii: "\n") || byte == UInt8(ascii: ";") }

    private func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) && byte != 0x0A }

    private mutating func skipBetweenCommands() {
        while let next = current {
            if next == UInt8(ascii: "\n") {
                line += 1
                index += 1
            } else if next == UInt8(ascii: ";") {
                index += 1
            } else if !skipSpace() {
                return
            }
        }
    }

    private mutating func skipSpaces() {
        while skipSpace() {}
    }

    /// Skips one space, or a backslash at the end of a line with the indentation after it, which counts as one.
    private mutating func skipSpace() -> Bool {
        guard let next = current else { return false }
        if isSpace(next) {
            index += 1
            return true
        }
        guard next == UInt8(ascii: "\\"), index + 1 < text.count, text[index + 1] == UInt8(ascii: "\n") else {
            return false
        }
        line += 1
        index += 2
        return true
    }

    private mutating func skipComment() {
        while let next = current, next != UInt8(ascii: "\n") {
            // A backslash hides what follows, even the end of the line.
            if next == UInt8(ascii: "\\"), index + 1 < text.count {
                if text[index + 1] == UInt8(ascii: "\n") { line += 1 }
                index += 1
            }
            index += 1
        }
    }

    // MARK: Words

    private mutating func word(endingAt end: UInt8?) throws(Interruption) -> TclScript.Word {
        let expansion = Array("{*}".utf8)
        let isExpanded =
            text[index...].starts(with: expansion) && index + 3 < text.count
            && !isSpace(text[index + 3]) && !isTerminator(text[index + 3])
        if isExpanded { index += 3 }

        switch current {
        case UInt8(ascii: "{"):
            guard let close = Self.endOfBraces(text, from: index) else { throw .failure("missing close-brace") }
            let content = text[index + 1..<close - 1]
            line += content.count { $0 == UInt8(ascii: "\n") }
            index = close
            try requireEndOfWord(end, after: "close-brace")
            return .init(parts: [.text(.string(Self.joiningContinuedLines(content)))], isExpanded: isExpanded)
        case UInt8(ascii: "\""):
            index += 1
            let parts = try parts { $0 == UInt8(ascii: "\"") }
            guard current != nil else { throw .failure("missing \"") }
            index += 1
            try requireEndOfWord(end, after: "close-quote")
            return .init(parts: parts, isExpanded: isExpanded)
        default:
            let parts = try parts { [self] in isSpace($0) || isTerminator($0) || $0 == end }
            return .init(parts: parts, isExpanded: isExpanded)
        }
    }

    private func requireEndOfWord(_ end: UInt8?, after what: String) throws(Interruption) {
        guard let next = current, !isSpace(next), !isTerminator(next), next != end else { return }
        if next == UInt8(ascii: "\\"), index + 1 < text.count, text[index + 1] == UInt8(ascii: "\n") { return }
        throw .failure("extra characters after \(what)")
    }

    /// Reads text and substitutions up to, not including, a byte that ends the word.
    private mutating func parts(until isEnd: (UInt8) -> Bool) throws(Interruption) -> [TclScript.Part] {
        guard depth < Self.depthLimit else { throw .failure("too many nested brackets") }
        depth += 1
        defer { depth -= 1 }
        var parts: [TclScript.Part] = []
        var pending: [UInt8] = []
        func flush() {
            guard !pending.isEmpty else { return }
            parts.append(.text(.string(String(decoding: pending, as: UTF8.self))))
            pending.removeAll()
        }
        while let next = current, !isEnd(next) {
            switch next {
            case UInt8(ascii: "$"):
                if let variable = try variable() {
                    flush()
                    parts.append(variable)
                } else {
                    pending.append(next)  // a dollar sign that names nothing is just that
                    index += 1
                }
            case UInt8(ascii: "["):
                index += 1
                flush()
                parts.append(.command(try script(endingAt: UInt8(ascii: "]"))))
            case UInt8(ascii: "\\")
            where index + 1 < text.count && text[index + 1] == UInt8(ascii: "\n") && isEnd(0x20):
                return Self.finished(parts, pending)  // in a bare word, a continued line ends the word
            default:
                if next == UInt8(ascii: "\n")
                    || next == UInt8(ascii: "\\") && index + 1 < text.count
                        && text[index + 1] == UInt8(ascii: "\n")
                {
                    line += 1
                }
                Self.appendCharacter(text, &index, to: &pending)
            }
        }
        return Self.finished(parts, pending)
    }

    private static func finished(_ parts: [TclScript.Part], _ pending: [UInt8]) -> [TclScript.Part] {
        guard !pending.isEmpty || parts.isEmpty else { return parts }
        return parts + [.text(.string(String(decoding: pending, as: UTF8.self)))]
    }

    /// Reads `$name`, `$name(index)` or `${name}`; returns `nil`, having read nothing, if none of these is here.
    private mutating func variable() throws(Interruption) -> TclScript.Part? {
        if index + 1 < text.count, text[index + 1] == UInt8(ascii: "{") {
            guard let close = text[index...].firstIndex(of: UInt8(ascii: "}")) else {
                throw .failure("missing close-brace for variable name")
            }
            let name = String(decoding: text[index + 2..<close], as: UTF8.self)
            index = close + 1
            let (base, element) = TclVariableName.split(name)
            return .variable(name: base, index: element.map { [.text(.string($0))] })
        }
        var end = index + 1
        while end < text.count {
            if Self.isNameByte(text[end]) {
                end += 1
            } else if text[end...].starts(with: "::".utf8) {
                end += 2
            } else {
                break
            }
        }
        guard end > index + 1 else { return nil }
        let name = String(decoding: text[index + 1..<end], as: UTF8.self)
        index = end
        guard current == UInt8(ascii: "(") else { return .variable(name: name, index: nil) }
        index += 1
        let element = try parts { $0 == UInt8(ascii: ")") }
        guard current != nil else { throw .failure("missing )") }
        index += 1
        return .variable(name: name, index: element)
    }

    static func isNameByte(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
            UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "_"):
            true
        default: false
        }
    }

    // MARK: Shared with lists and expressions

    /// The index just past the brace that closes the one at `start`, or `nil` if it is never closed.
    static func endOfBraces(_ text: [UInt8], from start: Int) -> Int? {
        var depth = 0
        var index = start
        while index < text.count {
            switch text[index] {
            case UInt8(ascii: "\\"): index += 1
            case UInt8(ascii: "{"): depth += 1
            case UInt8(ascii: "}"):
                depth -= 1
                if depth == 0 { return index + 1 }
            default: break
            }
            index += 1
        }
        return nil
    }

    /// The one substitution that happens inside braces: a backslash at the end of a line, with the space after it,
    /// becomes a single space.
    private static func joiningContinuedLines(_ text: ArraySlice<UInt8>) -> String {
        guard text.contains(UInt8(ascii: "\\")) else { return String(decoding: text, as: UTF8.self) }
        var result: [UInt8] = []
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == UInt8(ascii: "\\"), index + 1 < text.endIndex {
                if text[index + 1] == UInt8(ascii: "\n") {
                    result.append(0x20)
                    index += 2
                    while index < text.endIndex, text[index] == 0x20 || text[index] == 0x09 { index += 1 }
                    continue
                }
                result.append(text[index])
                index += 1
            }
            result.append(text[index])
            index += 1
        }
        return String(decoding: result, as: UTF8.self)
    }

    /// Copies one character, or what a backslash sequence stands for.
    static func appendCharacter(_ text: [UInt8], _ index: inout Int, to result: inout [UInt8]) {
        guard text[index] == UInt8(ascii: "\\"), index + 1 < text.count else {
            result.append(text[index])
            index += 1
            return
        }
        let escaped = text[index + 1]
        index += 2
        func number(radix: UInt32, digits: Int) -> UInt32? {
            var value: UInt32 = 0
            var count = 0
            while count < digits, index < text.count, let digit = HexText.nibble(text[index]), digit < radix {
                value = value * radix + UInt32(digit)
                index += 1
                count += 1
            }
            return count > 0 ? value : nil
        }
        func append(_ value: UInt32?) {
            // Half of a surrogate pair is not a character. Like a sequence without digits, it stands for its letter.
            guard let value, let scalar = Unicode.Scalar(value) else { return result.append(escaped) }
            result += String(Character(scalar)).utf8
        }
        switch escaped {
        case UInt8(ascii: "a"): result.append(0x07)
        case UInt8(ascii: "b"): result.append(0x08)
        case UInt8(ascii: "f"): result.append(0x0C)
        case UInt8(ascii: "n"): result.append(0x0A)
        case UInt8(ascii: "r"): result.append(0x0D)
        case UInt8(ascii: "t"): result.append(0x09)
        case UInt8(ascii: "v"): result.append(0x0B)
        case UInt8(ascii: "x"): append(number(radix: 16, digits: 2))
        case UInt8(ascii: "u"): append(number(radix: 16, digits: 4))
        case UInt8(ascii: "U"): append(number(radix: 16, digits: 8))
        case UInt8(ascii: "0")...UInt8(ascii: "7"):
            index -= 1
            append(number(radix: 8, digits: 3))
        case UInt8(ascii: "\n"):
            while index < text.count, text[index] == 0x20 || text[index] == 0x09 { index += 1 }
            result.append(0x20)
        default: result.append(escaped)
        }
    }
}

/// Splits `name(index)` into its two parts.
enum TclVariableName {
    static func split(_ name: String) -> (base: String, element: String?) {
        guard name.utf8.last == UInt8(ascii: ")"), let open = name.utf8.firstIndex(of: UInt8(ascii: "(")) else {
            return (name, nil)
        }
        let start = name.utf8.index(after: open)
        let end = name.utf8.index(before: name.utf8.endIndex)
        return (String(name[..<open]), String(name[start..<end]))
    }
}
