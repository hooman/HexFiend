internal import HexFiendCore

/// A Tcl value.
///
/// To a script everything is text. Converting to and from text at every step would be slow and, for bytes, lossy, so a
/// value keeps the form it was made in and becomes text only when a command looks at it as text (what the reference
/// implementation calls "dual-ported objects").
///
/// Make lists and dictionaries with ``list(_:)`` and ``dictionary(_:)``. They keep the nesting within ``depthLimit``, on
/// which everything that walks a value depends, including Swift when it frees one.
enum TclValue {
    case string(String)
    case integer(Int128)
    case double(Double)
    /// A list, and how deeply lists and dictionaries are nested in it, itself included.
    case nested([TclValue], depth: Int)
    case table(TclDictionary)
    /// Raw bytes. A rope, so that `bytes eof` on a huge file reads nothing until someone looks.
    case bytes(ByteRope)

    static let empty = TclValue.string("")

    /// How deeply lists and dictionaries can be nested before they are written out as text. To a script that makes no
    /// difference, only to how fast it runs.
    static let depthLimit = 500

    static func list(_ items: [TclValue]) -> TclValue {
        let depth = (items.lazy.map(\.depth).max() ?? 0) + 1
        return depth > depthLimit ? .string(TclList.text(items)) : .nested(items, depth: depth)
    }

    static func dictionary(_ dictionary: TclDictionary) -> TclValue {
        dictionary.depth > depthLimit ? .string(TclList.text(dictionary.flattened)) : .table(dictionary)
    }

    var depth: Int {
        switch self {
        case .nested(_, let depth): depth
        case .table(let dictionary): dictionary.depth
        default: 0
        }
    }

    /// Adds items at the end, in constant time for each. (``list(_:)`` looks at all of them.)
    ///
    /// - Parameter items: What this value was a list of. Passed in so that it is not copied.
    static func appending(_ new: ArraySlice<TclValue>, to items: consuming [TclValue], depth: Int) -> TclValue {
        items += new
        let depth = max(depth, (new.lazy.map(\.depth).max() ?? 0) + 1, 1)
        return depth > depthLimit ? .string(TclList.text(items)) : .nested(items, depth: depth)
    }

    init(_ value: Bool) { self = .integer(value ? 1 : 0) }
    init(_ value: some BinaryInteger) { self = .integer(Int128(value)) }

    // MARK: As text

    var string: String {
        switch self {
        case .string(let text): text
        case .integer(let value): String(value)
        case .double(let value): Self.text(value)
        case .nested(let items, _): TclList.text(items)
        case .table(let dictionary): TclList.text(dictionary.flattened)
        // Asking for text cannot fail in Tcl. Commands for which bytes matter use `TclInterpreter.bytes`, which can.
        case .bytes: TextEncoding.latin1Text(bytes ?? [])
        }
    }

    /// The way Tcl writes a number so that it reads back the same: `1.0`, `0.1`, `1e+20`.
    private static func text(_ value: Double) -> String {
        guard value.isFinite else { return value.isNaN ? "NaN" : value < 0 ? "-Inf" : "Inf" }
        let text = "\(value)"  // the shortest digits that identify the number, as in Tcl
        guard let mark = text.firstIndex(of: "e") else {
            return text
        }
        let exponent = Int(text[text.index(after: mark)...]) ?? 0
        var mantissa = text[..<mark]
        if exponent == 16, mantissa.count <= 17 {
            // Swift switches to scientific notation one power of ten before Tcl does.
            let digits = mantissa.filter { $0 != "." && $0 != "-" }
            let whole = digits.padding(to: 17)
            return (value < 0 ? "-" : "") + whole + ".0"
        }
        if mantissa.hasSuffix(".0") { mantissa.removeLast(2) }
        return "\(mantissa)e\(exponent < 0 ? "" : "+")\(exponent)"
    }

    // MARK: As other things

    /// The bytes this value stands for: raw bytes as they are, and text by the low byte of each character. `nil` if there
    /// are too many, or if they cannot be read.
    var bytes: [UInt8]? {
        switch self {
        case .bytes(let rope):
            // A script has no business turning more than this into a value; refusing keeps a typo from filling memory.
            rope.count <= 256 << 20 ? try? rope.read(0..<rope.count) : nil
        default: string.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }  // what Tcl does, too
        }
    }

    /// The items of a list, or `nil` if this is not well-formed as one.
    var list: [TclValue]? {
        switch self {
        case .nested(let items, _): items
        case .table(let dictionary): dictionary.flattened
        case .integer, .double: [self]
        case .string, .bytes: TclList.items(string)
        }
    }

    /// The dictionary, or `nil` if this is not a list with an even number of items.
    var dictionary: TclDictionary? {
        if case .table(let dictionary) = self { return dictionary }
        guard let items = list, items.count.isMultiple(of: 2) else { return nil }
        var result = TclDictionary()
        for index in stride(from: 0, to: items.count, by: 2) { result[items[index].string] = items[index + 1] }
        return result
    }

    /// The number, as `.integer` or `.double`, or `nil` if this is not one.
    var number: TclValue? {
        switch self {
        case .integer, .double: self
        case .string(let text): Self.number(text)
        case .bytes: Self.number(string)
        case .nested(let items, _): items.count == 1 ? items[0].number : nil
        case .table: nil
        }
    }

    var integer: Int128? {
        guard case .integer(let value)? = number else { return nil }
        return value
    }

    /// The truth value, or `nil` if this is neither a number nor one of Tcl's words for true and false.
    var boolean: Bool? {
        switch number {
        case .integer(let value)?: value != 0
        case .double(let value)?: value != 0
        default:
            switch string.lowercased() {
            case "true", "yes", "on", "tru", "tr", "t", "y", "ye": true
            case "false", "no", "off", "fals", "fal", "fa", "f", "n", "of": false
            default: nil
            }
        }
    }

    /// Reads a number as Tcl writes them: `12`, `0x1F`, `0b101`, `0o17`, `017`, `1.5`, `1e3`, with space around it.
    static func number(_ text: String) -> TclValue? {
        let trimmed = text.utf8.trimmingSpace()
        guard let first = trimmed.first, first < UInt8(ascii: "A") || first > UInt8(ascii: "z") || trimmed.count < 5
        else { return nil }
        let isNegative = first == UInt8(ascii: "-")
        let digits = isNegative || first == UInt8(ascii: "+") ? trimmed.dropFirst() : trimmed
        guard let lead = digits.first else { return nil }
        if lead == UInt8(ascii: "0"), digits.count > 1 {
            let prefix = digits.dropFirst().first.map { $0 | 0x20 }
            let radix = [UInt8(ascii: "x"): 16, UInt8(ascii: "b"): 2, UInt8(ascii: "o"): 8][prefix ?? 0]
            if let radix {
                // Without the first check, Swift would accept a second sign, and negating the smallest number would trap.
                let body = digits.dropFirst(2)
                guard body.first.flatMap(HexText.nibble) != nil, let value = Int128(Substring(body), radix: radix)
                else { return nil }
                return .integer(isNegative ? -value : value)
            }
            // A leading zero means octal in Tcl 8, so `08` is not a number at all.
            if let value = Int128(Substring(digits), radix: 8) { return .integer(isNegative ? -value : value) }
            if digits.allSatisfy((UInt8(ascii: "0")...UInt8(ascii: "9")).contains) { return nil }
        }
        guard (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(lead) || lead == UInt8(ascii: ".") else {
            return ["inf": .infinity, "nan": .nan][String(Substring(digits)).lowercased()]
                .map { TclValue.double(isNegative ? -$0 : $0) }
        }
        if let value = Int128(Substring(trimmed)) { return .integer(value) }
        return Double(Substring(trimmed)).map(TclValue.double)
    }
}

extension Substring.UTF8View {
    func trimmingSpace() -> Self {
        func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }
        var result = drop(while: isSpace)
        while let last = result.last, isSpace(last) { result = result.dropLast() }
        return result
    }
}

extension String.UTF8View {
    fileprivate func trimmingSpace() -> Substring.UTF8View { self[...].trimmingSpace() }
}

extension String {
    fileprivate func padding(to width: Int) -> String { self + String(repeating: "0", count: max(0, width - count)) }
}

extension TextEncoding {
    /// The text whose characters have the values of the bytes, which is how Tcl shows raw bytes.
    static func latin1Text(_ bytes: some Sequence<UInt8>) -> String {
        var text = String.UnicodeScalarView()
        for byte in bytes { text.append(Unicode.Scalar(byte)) }
        return String(text)
    }
}

/// A dictionary that remembers the order in which its keys were added, as Tcl promises.
struct TclDictionary {
    private(set) var keys: [String] = []
    private var values: [String: TclValue] = [:]
    /// How deeply the values are nested, with this dictionary. It is not reduced when one is removed: finding out would
    /// mean looking at all of them, and too high a number does no harm.
    private(set) var depth = 1

    var count: Int { keys.count }
    var flattened: [TclValue] { keys.flatMap { [.string($0), values[$0] ?? .empty] } }

    subscript(key: String) -> TclValue? {
        get { values[key] }
        set {
            depth = max(depth, (newValue?.depth ?? 0) + 1)
            let old = newValue.map { values.updateValue($0, forKey: key) } ?? values.removeValue(forKey: key)
            if old == nil, newValue != nil { keys.append(key) }
            if old != nil, newValue == nil { keys.removeAll { $0 == key } }
        }
    }

    /// Changes a value deep inside nested dictionaries, making the ones on the way as needed.
    ///
    /// Returns `false` if something on the way is not a dictionary, or if the path is longer than ``TclValue/depthLimit``.
    mutating func set(_ value: TclValue?, at path: ArraySlice<TclValue>) -> Bool {
        guard let first = path.first?.string else { return true }
        guard path.count <= TclValue.depthLimit else { return false }
        guard path.count > 1 else {
            self[first] = value
            return true
        }
        guard var inner = (self[first] ?? .empty).dictionary, inner.set(value, at: path.dropFirst()) else {
            return false
        }
        self[first] = .dictionary(inner)
        return true
    }
}

/// Lists as text: items separated by spaces, with braces or backslashes around anything that needs it.
enum TclList {
    static func text(_ items: [TclValue]) -> String {
        // A “#” at the very beginning would make a comment of the list if it ran as a script.
        items.enumerated().map { quoted($1.string, isFirst: $0 == 0) }.joined(separator: " ")
    }

    private static let special = Set(" \t\n\r\u{B}\u{C};\"$[]{}\\".unicodeScalars)
    /// These are special only at the beginning, or have a backslash rather than braces around them all.
    private static let mild = Set("]\"{}".unicodeScalars)

    private static func quoted(_ text: String, isFirst: Bool) -> String {
        guard let first = text.unicodeScalars.first else { return "{}" }
        let scalars = text.unicodeScalars
        let found = scalars.filter(special.contains)
        let startsSpecially = isFirst && first == "#" || first == "{" || first == "\""
        let isBalanced = isBalanced(text)
        guard startsSpecially || !found.isEmpty else { return text }
        let isMild = !startsSpecially && found.allSatisfy(mild.contains)
        if isMild, isBalanced, found.allSatisfy({ $0 == "{" || $0 == "}" }) { return text }
        if isBalanced, !isMild { return "{\(text)}" }
        var result = ""
        for scalar in scalars {
            switch scalar {
            case "\n": result += "\\n"
            case "\t": result += "\\t"
            case "\r": result += "\\r"
            case let scalar where special.contains(scalar): result += "\\\(scalar)"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// Whether braces can go around this text without changing what it means.
    private static func isBalanced(_ text: String) -> Bool {
        var depth = 0
        var isEscaped = false
        for byte in text.utf8 {
            if isEscaped {
                isEscaped = false
                if byte == UInt8(ascii: "\n") { return false }
                continue
            }
            switch byte {
            case UInt8(ascii: "\\"): isEscaped = true
            case UInt8(ascii: "{"): depth += 1
            case UInt8(ascii: "}"):
                depth -= 1
                if depth < 0 { return false }
            default: break
            }
        }
        return depth == 0 && !isEscaped
    }

    static func items(_ text: String) -> [TclValue]? {
        let bytes = Array(text.utf8)
        var items: [TclValue] = []
        var index = 0
        func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }
        while true {
            while index < bytes.count, isSpace(bytes[index]) { index += 1 }
            guard index < bytes.count else { return items }
            switch bytes[index] {
            case UInt8(ascii: "{"):
                guard let end = TclParser.endOfBraces(bytes, from: index),
                    end == bytes.count || isSpace(bytes[end])
                else { return nil }
                items.append(.string(String(decoding: bytes[index + 1..<end - 1], as: UTF8.self)))
                index = end
            case UInt8(ascii: "\""):
                index += 1
                var word: [UInt8] = []
                while index < bytes.count, bytes[index] != UInt8(ascii: "\"") {
                    TclParser.appendCharacter(bytes, &index, to: &word)
                }
                guard index < bytes.count else { return nil }
                index += 1
                items.append(.string(String(decoding: word, as: UTF8.self)))
            default:
                var word: [UInt8] = []
                while index < bytes.count, !isSpace(bytes[index]) {
                    TclParser.appendCharacter(bytes, &index, to: &word)
                }
                items.append(.string(String(decoding: word, as: UTF8.self)))
            }
        }
    }
}
