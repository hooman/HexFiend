internal import Foundation
internal import HexFiendCore

/// The commands that templates add to Tcl, and the state behind them: a place in a document and a tree of entries.
///
/// Scripts and documents both come from strangers. Whatever number they contain, the arithmetic here must not overflow, and
/// no entry may cover bytes that do not exist.
final class TemplateHost {
    private let bytes: ByteRope
    /// Where the template starts. Positions in scripts count from here.
    private let anchor: Int
    private let fileName: String
    private let include: (String) -> String?

    /// Where the next field is read. A script may move it anywhere, also outside the document, where reading fails; it is
    /// only kept from getting so large that adding to it would overflow. No file comes close to 2^62 bytes.
    private var position = 0 {
        didSet { position = min(max(position, -1 << 62), 1 << 62) }
    }
    private var isBigEndian = false
    /// The sections being built, outermost first. The first one is the root and never closes.
    private var open: [TemplateNode]
    private var nextID = 1
    /// Whether a `requires` command has failed.
    private(set) var isNotApplicable = false

    /// The part of the document read last. Most reads are tiny and follow one another.
    private var window: (start: Int, bytes: [UInt8]) = (0, [])
    private static let windowSize = 1 << 14

    /// More entries than this are of no use to anyone, and a broken template can make them endlessly.
    private static let entryLimit = 2_000_000

    init(bytes: ByteRope, anchor: Int, fileName: String, include: @escaping (String) -> String?) {
        self.bytes = bytes
        self.anchor = anchor
        self.fileName = fileName
        self.include = include
        open = [TemplateNode(id: 0, label: "", value: "", range: anchor..<anchor, isSection: true)]
    }

    /// The tree as it is now, with the sections still open closed.
    var root: TemplateNode {
        var open = open
        while open.count > 1 { Self.closeLast(&open) }
        return open[0]
    }

    // MARK: - Reading

    private var offset: Int { anchor + position }
    /// The offset, or the end of the document that it is beyond.
    private var place: Int { min(max(offset, 0), bytes.count) }
    private var remaining: Int { max(0, bytes.count - offset) }

    /// Reads bytes and moves past them, or returns `nil` if there are not that many.
    private func take(_ count: Int) -> [UInt8]? {
        guard let result = peek(count, at: offset) else { return nil }
        position += count
        return result
    }

    /// Reads bytes, or returns `nil` if there are not that many or the disk fails. Scripts are told the same either way.
    private func peek(_ count: Int, at start: Int) -> [UInt8]? {
        guard count >= 0, start >= 0, start <= bytes.count, count <= bytes.count - start else { return nil }
        guard count <= Self.windowSize else { return try? bytes.read(start..<start + count) }
        if start < window.start || start + count > window.start + window.bytes.count {
            let end = min(start + Self.windowSize, bytes.count)
            guard let fresh = try? bytes.read(start..<end) else { return nil }
            window = (start, fresh)
        }
        return Array(window.bytes[(start - window.start)..<(start - window.start + count)])
    }

    // MARK: - Entries

    private func add(_ label: String, _ value: String, range: Range<Int>) throws(Interruption) {
        guard nextID < Self.entryLimit else { throw .stopped("The template made too many entries.") }
        open[open.count - 1].children.append(
            TemplateNode(id: nextID, label: label, value: value, range: range, isSection: false))
        nextID += 1
        Self.widen(&open[open.count - 1], to: range)
    }

    /// Makes a section cover something that was added to it.
    ///
    /// A section that is empty so far has no real place yet, only the position where it began.
    private static func widen(_ section: inout TemplateNode, to range: Range<Int>) {
        guard !range.isEmpty else { return }
        guard !section.range.isEmpty else {
            section.range = range
            return
        }
        section.range =
            min(section.range.lowerBound, range.lowerBound)..<max(section.range.upperBound, range.upperBound)
    }

    private static func closeLast(_ open: inout [TemplateNode]) {
        let section = open.removeLast()
        open[open.count - 1].children.append(section)
        widen(&open[open.count - 1], to: section.range)
    }

    private func requireSection() throws(Interruption) {
        guard open.count > 1 else { throw .failure("No active section.") }
    }

    // MARK: - Commands

    /// Adds the commands to an interpreter.
    ///
    /// A command uses the interpreter that it is called with. If it held this one, neither would ever be freed, and with them
    /// the document and its open file.
    func install(in interpreter: TclInterpreter) {
        installNumbers(interpreter)
        installTimes(interpreter)
        installText(interpreter)
        installPosition(interpreter)
        installSections(interpreter)
        installFiles(interpreter)
    }

    /// A command whose words are checked against a usage text such as `len ?label?`.
    private func define(
        _ interpreter: TclInterpreter, _ name: String, _ usage: String = "",
        _ body: @escaping (TclInterpreter, [TclValue]) throws(Interruption) -> TclValue
    ) {
        let words = usage.split(separator: " ")
        let limits = (words.count { !$0.hasPrefix("?") })...words.count
        interpreter.register(name) { tcl, arguments throws(Interruption) in
            guard limits.contains(arguments.count - 1) else {
                throw .usage(usage.isEmpty ? name : "\(name) \(usage)")
            }
            return try body(tcl, Array(arguments.dropFirst()))
        }
    }

    // MARK: Fields

    /// What a field command read: its result, and what to show.
    private typealias Field = (result: TclValue, text: String)

    /// Defines a command `name ?-hex? ?-cmd command? ?label?` that reads a field of a fixed size.
    private func defineField(
        _ interpreter: TclInterpreter, _ name: String, size: Int, kind: String? = nil,
        options allowed: Set<String> = [],
        read: @escaping (TclInterpreter, _ bytes: [UInt8], _ options: [String: TclValue]) throws(Interruption) -> Field
    ) {
        interpreter.register(name) { [self] tcl, words throws(Interruption) in
            var (options, label) = ([String: TclValue](), String?.none)
            var rest = words.dropFirst()
            while let word = rest.popFirst() {
                let text = word.string
                if text == "-hex", allowed.contains(text) {
                    options[text] = .empty
                } else if text == "-cmd" || allowed.contains(text) {
                    guard let value = rest.popFirst() else {
                        throw .failure("\"\(text)\" option requires an additional argument")
                    }
                    options[text] = value
                } else if text.hasPrefix("-") {
                    throw .failure("Unknown option \(text)")
                } else if label == nil {
                    label = text
                } else {
                    throw .usage("\(name) \(allowed.sorted().map { "?\($0)? " }.joined())?-cmd command? ?label?")
                }
            }
            guard let data = take(size) else { throw .failure("Failed to read \(kind ?? name) bytes") }
            let range = offset - size..<offset  // before `-cmd` runs, which may move elsewhere
            let (result, shown) = try read(tcl, data, options)
            var text = shown
            if let command = options["-cmd"] {
                text = try tcl.evaluate(.list(try tcl.list(command) + [.string(text)])).string
            }
            if let label { try add(label, text, range: range) }
            return options["-cmd"] == nil ? result : .string(text)
        }
    }

    private func installNumbers(_ interpreter: TclInterpreter) {
        for size in [1, 2, 3, 4, 8] {
            let name = "uint\(size * 8)"
            // `-hex` is for the sizes that are a power of two, as it has always been.
            for name in size == 1 ? [name, "byte"] : [name] {
                defineField(interpreter, name, size: size, kind: name, options: size == 3 ? [] : ["-hex"]) {
                    [self] _, bytes, options throws(Interruption) in
                    let value = UInt64(bytes: bytes, isBigEndian: isBigEndian)
                    let hex = "0x" + String(value, radix: 16, uppercase: true).padded(to: size * 2)
                    return (TclValue(value), options["-hex"] == nil ? String(value) : hex)
                }
            }
            guard size != 3 else { continue }
            defineField(interpreter, "int\(size * 8)", size: size) { [self] _, bytes, _ throws(Interruption) in
                // Move the sign to the top bit and back, so that the shift copies it down.
                let unused = UInt64(64 - size * 8)
                let value = Int64(bitPattern: UInt64(bytes: bytes, isBigEndian: isBigEndian) << unused) >> Int64(unused)
                return (TclValue(value), String(value))
            }
            define(interpreter, "\(name)_bits", "bits ?label?") { [self] _, words throws(Interruption) in
                guard let data = take(size) else { throw .failure("Failed to read \(name) bytes") }
                let value = UInt64(bytes: data, isBigEndian: isBigEndian)
                let result = try Self.pick(words[0].string, of: value, width: size * 8)
                if words.count > 1 { try add(words[1].string, String(result), range: offset - size..<offset) }
                return TclValue(result)
            }
        }
        // As many digits as it takes to tell any two numbers apart.
        defineField(interpreter, "float", size: 4) { [self] _, bytes, _ throws(Interruption) in
            let value = Double(Float(bitPattern: UInt32(bytes: bytes, isBigEndian: isBigEndian)))
            return (.double(value), printf("%.9g", value))
        }
        defineField(interpreter, "double", size: 8) { [self] _, bytes, _ throws(Interruption) in
            let value = Double(bitPattern: UInt64(bytes: bytes, isBigEndian: isBigEndian))
            return (.double(value), printf("%.17g", value))
        }
        for (name, format) in [
            ("float16", ShortFloat.half), ("bfloat16", .bfloat16), ("float8_e4m3", .e4m3), ("float8_e5m2", .e5m2),
        ] {
            defineField(interpreter, name, size: format.size) { [self] _, bytes, _ throws(Interruption) in
                let value = format.value(of: UInt16(bytes: bytes, isBigEndian: isBigEndian))
                return (.double(value), printf("%.5g", value))
            }
        }
        for (name, encoding) in [("bid", DecimalFloat.Encoding.binary), ("dpd", .denselyPacked)] {
            for format in [DecimalFloat.Format.decimal64, .decimal128] {
                defineField(interpreter, "decimal\(format.width)_\(name)", size: format.width / 8) {
                    [self] _, bytes, _ throws(Interruption) in
                    let bits = UInt128(bytes: bytes, isBigEndian: isBigEndian)
                    // As text, because a `Double` cannot hold all digits. Scripts can calculate with it all the same.
                    let text = DecimalFloat(bits: bits, format, encoding).text
                    return (.string(text), text)
                }
            }
        }
        defineField(interpreter, "uuid", size: 16) { [self] _, bytes, _ throws(Interruption) in
            let digits = HexText.string(Inspection.swappingUUID(bytes, isBigEndian))
            var text = digits
            for place in [20, 16, 12, 8] { text.insert("-", at: text.index(text.startIndex, offsetBy: place)) }
            return (.string(text), text)
        }
        define(interpreter, "uleb128", "?label?") { [self] _, words throws(Interruption) in
            let found = peek(min(remaining, 19), at: offset).flatMap { LEB128.readUnsigned($0) }
            // Numbers of more than 127 bits do not fit a script's numbers. They are read by accident only.
            guard let (wide, length) = found, let value = Int128(exactly: wide) else {
                throw .failure("Failed to read bytes")
            }
            position += length
            if let label = words.first { try add(label.string, String(value), range: offset - length..<offset) }
            return .integer(value)
        }
        define(interpreter, "sleb128", "?label?") { [self] _, words throws(Interruption) in
            let found = peek(min(remaining, 19), at: offset).flatMap { LEB128.readSigned($0) }
            guard let (value, length) = found else { throw .failure("Failed to read bytes") }
            position += length
            if let label = words.first { try add(label.string, String(value), range: offset - length..<offset) }
            return TclValue(value)
        }
    }

    /// Makes a number from some bits of another: `7,6,5` takes the top three bits of a byte, highest first.
    private static func pick(_ list: String, of value: UInt64, width: Int) throws(Interruption) -> UInt64 {
        var result: UInt64 = 0
        var used = Set<Int>()
        for (index, part) in list.split(separator: ",", omittingEmptySubsequences: false).enumerated() {
            let text = part.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { throw .failure("Invalid empty bit at index \(index).") }
            guard text.allSatisfy(\.isWholeNumber), let bit = Int(text) else {
                throw .failure("Bit is not a valid number: \(text)")
            }
            guard bit < width else { throw .failure("Bit is out of range: \(bit)") }
            guard used.insert(bit).inserted else { throw .failure("Bit already used: \(bit)") }
            result = result << 1 | (value >> UInt64(bit)) & 1
        }
        return result
    }

    private func installTimes(_ interpreter: TclInterpreter) {
        func defineTime(_ name: String, size: Int, kind: String, since epoch: CivilDate) {
            defineField(interpreter, name, size: size, kind: kind, options: ["-utcOffset"]) {
                [self] tcl, bytes, options throws(Interruption) in
                let raw = UInt64(bytes: bytes, isBigEndian: isBigEndian)
                // The Mac counts without a sign up to 2040; Unix has one.
                let isUnsigned = epoch == .macEpoch
                // Truncating keeps every bit: it only says whether the top one is a sign.
                let seconds =
                    size == 8 || isUnsigned ? Int(truncatingIfNeeded: raw) : Int(Int32(truncatingIfNeeded: raw))
                let shift =
                    try options["-utcOffset"].map { value throws(Interruption) in
                        try tcl.integer(value)
                    } ?? 0
                let text = epoch.adding(seconds: seconds)?.adding(seconds: shift)?.description
                return (
                    .double(Double(seconds) + Double(epoch.secondsSince1970)), text ?? "\(seconds) (out of range)"
                )
            }
        }
        defineTime("macdate", size: 4, kind: "macdate", since: .macEpoch)
        defineTime("unixtime32", size: 4, kind: "int32", since: .unixEpoch)
        defineTime("unixtime64", size: 8, kind: "int64", since: .unixEpoch)
        // Shown as they are, without a check: a template is a good way to find out that they are wrong.
        defineField(interpreter, "fatdate", size: 2, kind: "int16") { [self] _, bytes, _ throws(Interruption) in
            let value = UInt16(bytes: bytes, isBigEndian: isBigEndian)
            let parts = [Int(value >> 5 & 0xF), Int(value & 0x1F)].map { String($0).padded(to: 2) }
            let text = "\(1980 + Int(value >> 9))-\(parts.joined(separator: "-"))"
            return (.string(text), text)
        }
        defineField(interpreter, "fattime", size: 2, kind: "int16") { [self] _, bytes, _ throws(Interruption) in
            let value = UInt16(bytes: bytes, isBigEndian: isBigEndian)
            let parts = [value >> 11, value >> 5 & 0x3F, (value & 0x1F) * 2].map { String($0).padded(to: 2) }
            let text = parts.joined(separator: ":")
            return (.string(text), text)
        }
    }

    // MARK: Bytes and text

    /// Reads a length, which may be `eof` for “everything that is left”.
    private func length(_ word: TclValue, _ tcl: TclInterpreter) throws(Interruption) -> Int {
        if word.string == "eof" { return remaining }
        let length = try tcl.integer(word)
        guard length > 0 else { throw .failure("Length must be greater than 0, but was \(length).") }
        return length
    }

    private func encoding(_ word: TclValue) throws(Interruption) -> TextEncoding {
        guard let encoding = TextEncoding(named: word.string) else {
            throw .failure("Unknown identifier \(word.string)")
        }
        return encoding
    }

    /// Text up to the first NUL, which is where a C string ends and where a list should stop, too.
    private func text(_ bytes: [UInt8], _ encoding: TextEncoding) -> String {
        let text = encoding.string(bytes)
        return text.firstIndex(of: "\0").map { String(text[..<$0]) } ?? text
    }

    private func installText(_ interpreter: TclInterpreter) {
        func defineText(
            _ name: String, _ usage: String, _ convert: @escaping ([UInt8], [TclValue]) throws(Interruption) -> String
        ) {
            define(interpreter, name, usage) { [self] tcl, words throws(Interruption) in
                let count = try length(words[0], tcl)
                guard count <= 256 << 20, let data = take(count) else {
                    throw .failure("Failed to read \(count) bytes")
                }
                let text = try convert(data, words)
                let labelIndex = usage.split(separator: " ").count - 1
                if words.count > labelIndex {
                    try add(words[labelIndex].string, text, range: offset - count..<offset)
                }
                return .string(text)
            }
        }
        defineText("hex", "len ?label?") { bytes, _ throws(Interruption) in "0x" + HexText.string(bytes) }
        defineText("ascii", "len ?label?") { [self] bytes, _ throws(Interruption) in text(bytes, .ascii) }
        defineText("utf16", "len ?label?") { [self] bytes, _ throws(Interruption) in
            text(bytes, isBigEndian ? .utf16BigEndian : .utf16LittleEndian)
        }
        defineText("str", "len encoding ?label?") { [self] bytes, words throws(Interruption) in
            text(bytes, try encoding(words[1]))
        }
        define(interpreter, "bytes", "len ?label?") { [self] tcl, words throws(Interruption) in
            let count = try length(words[0], tcl)
            guard offset >= 0, count <= remaining else { throw .failure("Failed to read \(count) bytes") }
            position += count
            let range = offset - count..<offset
            if words.count > 1 { try add(words[1].string, "", range: range) }
            return .bytes(bytes[range])
        }
        define(interpreter, "cstr", "encoding ?label?") { [self] _, words throws(Interruption) in
            let encoding = try encoding(words[0])
            var data: [UInt8] = []
            while true {
                guard data.count < 1 << 24, let byte = take(1)?.first else { throw .failure("Failed to read cstr") }
                if byte == 0 { break }
                data.append(byte)
            }
            let text = encoding.string(data)
            if words.count > 1 { try add(words[1].string, text, range: offset - data.count - 1..<offset) }
            return .string(text)
        }
        define(interpreter, "zlib_uncompress", "data") { _, words throws(Interruption) in
            guard let data = words[0].bytes, let result = Inflate.decompress(data) else {
                throw .failure("Failed to decompress the data")
            }
            return .bytes(ByteRope(result))
        }
    }

    // MARK: Position

    private func installPosition(_ interpreter: TclInterpreter) {
        define(interpreter, "big_endian") { [self] _, _ throws(Interruption) in
            isBigEndian = true
            return .empty
        }
        define(interpreter, "little_endian") { [self] _, _ throws(Interruption) in
            isBigEndian = false
            return .empty
        }
        define(interpreter, "move", "len") { [self] tcl, words throws(Interruption) in
            let (sum, overflow) = position.addingReportingOverflow(try tcl.integer(words[0]))
            position = overflow ? bytes.count : sum
            return .empty
        }
        define(interpreter, "goto", "offset") { [self] tcl, words throws(Interruption) in
            let target = try tcl.integer(words[0])
            position = target < 0 ? bytes.count - anchor + target : target
            return .empty
        }
        define(interpreter, "pos") { [self] _, _ throws(Interruption) in TclValue(position) }
        define(interpreter, "len") { [self] _, _ throws(Interruption) in TclValue(bytes.count - anchor) }
        define(interpreter, "end") { [self] _, _ throws(Interruption) in TclValue(offset >= bytes.count) }
        define(interpreter, "requires", "offset hex") { [self] tcl, words throws(Interruption) in
            let start = try tcl.integer(words[0])
            guard start >= 0 else { throw .failure("Offset must be >= 0, but was \(start)") }
            let wanted = HexText.bytes(words[1].string)
            guard let wanted, peek(wanted.count, at: anchor + min(start, bytes.count)) == wanted else {
                isNotApplicable = true
                throw .failure("Bytes at offset \(start) do not match \"\(words[1].string)\"")
            }
            return .empty
        }
    }

    // MARK: Sections

    private func installSections(_ interpreter: TclInterpreter) {
        interpreter.register("section") { [self] tcl, words throws(Interruption) in
            let isCollapsed = words.count > 1 && words[1].string == "-collapsed"
            let arguments = Array(words.dropFirst(isCollapsed ? 2 : 1))
            guard (1...2).contains(arguments.count) else { throw .usage("section ?-collapsed? label ?body?") }
            guard open.count < 1000 else { throw .failure("sections are nested too deeply") }
            guard nextID < Self.entryLimit else { throw .stopped("The template made too many entries.") }
            var section = TemplateNode(
                id: nextID, label: arguments[0].string, value: "", range: place..<place, isSection: true)
            section.isCollapsed = isCollapsed
            nextID += 1
            open.append(section)
            guard arguments.count > 1 else { return .empty }
            let depth = open.count
            // However the body ends, the section ends with it.
            defer { while open.count >= max(depth, 2) { Self.closeLast(&open) } }
            try tcl.evaluate(arguments[1])
            guard open.count >= depth else { throw .failure("No active section.") }
            return .empty
        }
        define(interpreter, "endsection") { [self] _, _ throws(Interruption) in
            try requireSection()
            Self.closeLast(&open)
            return .empty
        }
        define(interpreter, "sectionname", "name") { [self] _, words throws(Interruption) in
            try requireSection()
            open[open.count - 1].label = words[0].string
            return .empty
        }
        define(interpreter, "sectionvalue", "value") { [self] _, words throws(Interruption) in
            try requireSection()
            open[open.count - 1].value = words[0].string
            return .empty
        }
        define(interpreter, "sectioncollapse") { [self] _, _ throws(Interruption) in
            try requireSection()
            open[open.count - 1].isCollapsed = true
            return .empty
        }
        define(interpreter, "sectiondepth") { [self] _, _ throws(Interruption) in TclValue(open.count - 1) }
        define(interpreter, "color", "name") { [self] _, words throws(Interruption) in
            guard let tint = Bookmark.Tint(rawValue: words[0].string) else {
                let names = Bookmark.Tint.allCases.map(\.rawValue).joined(separator: ", ")
                throw .failure("Unknown color \"\(words[0].string)\": must be one of \(names)")
            }
            // Colours what was just added, or the section itself if nothing was.
            let children = open[open.count - 1].children.count
            if children > 0 {
                open[open.count - 1].children[children - 1].tint = tint
            } else {
                open[open.count - 1].tint = tint
            }
            return .empty
        }
        define(interpreter, "entry", "label value ?length? ?offset?") { [self] tcl, words throws(Interruption) in
            var range = place..<place
            if words.count > 2 {
                let count = try tcl.integer(words[2])
                guard count > 0 else { throw .failure("Length must be greater than 0, but was \(count).") }
                let start = words.count > 3 ? try tcl.integer(words[3]) : max(place - anchor, 0)
                guard start >= 0 else { throw .failure("Offset must be >= 0, but was \(start)") }
                // An entry may claim to go past the end, if that is what the file says; the view shows what exists.
                let first = min(anchor + min(start, bytes.count), bytes.count)
                range = first..<first + min(count, bytes.count - first)
            }
            try add(words[0].string, words[1].string, range: range)
            return .empty
        }
    }

    // MARK: Files

    private func installFiles(_ interpreter: TclInterpreter) {
        define(interpreter, "include", "path") { [self] tcl, words throws(Interruption) in
            // Only within the folders of the library, however the path is written.
            let path = words[0].string
            guard !path.split(separator: "/").contains(".."), let script = include(path) else {
                throw .failure("Include file not found: \"\(path)\"")
            }
            return try tcl.evaluate(.string(script))
        }
        define(interpreter, "hf_min_version_required", "version") { _, words throws(Interruption) in
            guard let version = TemplateVersion(words[0].string) else {
                throw .failure("\"\(words[0].string)\" is not a version")
            }
            guard version <= .current else {
                throw .failure("This template needs Hex Fiend \(words[0].string) or later.")
            }
            return .empty
        }
        define(interpreter, "filename") { [self] _, _ throws(Interruption) in .string(fileName) }
        define(interpreter, "fileextension") { [self] _, _ throws(Interruption) in
            .string(TemplateLibrary.fileExtension(of: fileName))
        }
    }
}

/// A version such as `2.17` or `3.0.1`.
struct TemplateVersion: Comparable, Sendable {
    let parts: [Int]

    /// The version of the template language. Bump it when a command is added.
    static let current = Self(parts: [3, 0, 0])

    init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard (1...3).contains(parts.count), !parts.contains(nil) else { return nil }
        self.parts = parts.compactMap(\.self)
    }

    private init(parts: [Int]) { self.parts = parts }

    static func < (left: Self, right: Self) -> Bool {
        // Missing parts are zero: 2.17 is 2.17.0.
        let pad = { (version: Self) in version.parts + Array(repeating: 0, count: 3 - version.parts.count) }
        return pad(left).lexicographicallyPrecedes(pad(right))
    }
}
