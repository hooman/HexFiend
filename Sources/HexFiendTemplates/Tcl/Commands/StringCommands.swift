internal import Foundation
internal import HexFiendCore

/// Commands that work on text: `string(n)`, `regexp(n)`, `regsub(n)` and a few small ones.
extension TclInterpreter {
    func registerStringCommands() {
        register("string") { tcl, words throws(Interruption) in
            guard words.count >= 3 else { throw .usage("string subcommand ?arg ...?") }
            return try tcl.runString(words[1].string, Array(words.dropFirst(2)))
        }
        register("regexp") { tcl, words throws(Interruption) in try tcl.runMatch(words) }
        register("regsub") { tcl, words throws(Interruption) in try tcl.runReplace(words) }
        register("subst") { tcl, words throws(Interruption) in
            guard let text = words.last?.string, words.count > 1 else { throw .usage("subst ?options? string") }
            return .string(try tcl.substitute(TclParser.parts(Array(text.utf8))).string)
        }
        register("puts") { tcl, words throws(Interruption) in
            guard let text = words.last?.string, words.count > 1 else {
                throw .usage("puts ?-nonewline? ?channelId? string")
            }
            tcl.log(text)
            return .empty
        }
        register("encoding") { tcl, words throws(Interruption) in
            guard words.count >= 2 else { throw .usage("encoding subcommand ?arg ...?") }
            switch words[1].string {
            case "names": return .list(TextEncoding.all.map { .string($0.name) })
            case "system": return .string("utf-8")
            case "convertfrom", "convertto":
                try Self.require(words, 3...4, "encoding \(words[1].string) ?encoding? data")
                let name = words.count > 3 ? words[2].string : "utf-8"
                let value = words[words.count - 1]
                if name == "identity" || name == "binary" || name == "iso8859-1" {
                    return .bytes(ByteRope(try tcl.bytes(value)))
                }
                guard let encoding = TextEncoding(named: name) else { throw .failure("unknown encoding \"\(name)\"") }
                if words[1].string == "convertfrom" { return .string(encoding.string(try tcl.bytes(value))) }
                // As in Tcl, a character that the encoding does not have becomes a question mark.
                let unknown = encoding.encode("?") ?? []
                return .bytes(ByteRope(value.string.flatMap { encoding.encode(String($0)) ?? unknown }))
            case let name: throw .failure("unknown or ambiguous subcommand \"\(name)\"")
            }
        }
    }

    // MARK: string

    private func runString(_ name: String, _ words: [TclValue]) throws(Interruption) -> TclValue {
        // Tcl counts code points, not what a reader sees as one character.
        // Worked out only when needed: the length of a gigabyte of raw bytes is known without reading them.
        var text: String { words[0].string }
        let scalars = { Array(words[0].string.unicodeScalars) }
        func require(_ range: some RangeExpression<Int>, _ usage: String) throws(Interruption) {
            guard range.contains(words.count) else { throw .usage("string \(name) \(usage)") }
        }
        switch name {
        case "length", "bytelength":
            if case .bytes(let rope) = words[0] { return TclValue(rope.count) }
            return TclValue(name == "length" ? text.unicodeScalars.count : text.utf8.count)
        case "index":
            try require(2...2, "string charIndex")
            let position = try index(words[1], count: scalars().count)
            return scalars().indices.contains(position) ? .string(String(scalars()[position])) : .empty
        case "range":
            try require(3...3, "string first last")
            if case .bytes(let rope) = words[0] {
                return .bytes(rope[try range(words[1], words[2], count: rope.count)])
            }
            return Self.value(scalars()[try range(words[1], words[2], count: scalars().count)])
        case "replace":
            try require(3...4, "string first last ?string?")
            let range = try range(words[1], words[2], count: scalars().count)
            guard !range.isEmpty else { return words[0] }
            var result = scalars()
            result.replaceSubrange(range, with: words.count > 3 ? Array(words[3].string.unicodeScalars) : [])
            return Self.value(result[...])
        case "toupper", "tolower", "totitle":
            try require(1...3, "string ?first? ?last?")
            guard words.count > 1 else { return .string(Self.changeCase(text, name)) }
            let last = words.count > 2 ? words[2] : words[1]
            let range = try range(words[1], last, count: scalars().count)
            let (before, middle) = (scalars()[..<range.lowerBound], scalars()[range])
            return .string(
                Self.value(before).string + Self.changeCase(Self.value(middle).string, name)
                    + Self.value(scalars()[range.upperBound...]).string)
        case "trim", "trimleft", "trimright":
            try require(1...2, "string ?chars?")
            return Self.trim(text, words.count > 1 ? words[1].string : " \t\n\r\u{B}\u{C}\0", name)
        case "repeat":
            try require(2...2, "string count")
            let count = max(0, try integer(words[1]))
            guard count == 0 || text.utf8.count <= (64 << 20) / count else { throw .failure("the result is too long") }
            return .string(String(repeating: text, count: count))
        case "reverse": return .string(String(String.UnicodeScalarView(text.unicodeScalars.reversed())))
        case "cat": return .string(words.map(\.string).joined())
        case "compare", "equal": return try compareStrings(name, words)
        case "match":
            try require(2...3, "?-nocase? pattern string")
            return TclValue(
                Self.glob(
                    words[words.count - 2].string, matches: words[words.count - 1].string,
                    ignoringCase: words.count > 2))
        case "first", "last":
            try require(2...3, "needleString haystackString ?index?")
            return try find(name, words)
        case "map": return try mapStrings(words)
        case "is": return try classify(words)
        default: throw .failure("unknown or ambiguous subcommand \"\(name)\"")
        }
    }

    private static func value(_ scalars: ArraySlice<Unicode.Scalar>) -> TclValue {
        .string(String(String.UnicodeScalarView(scalars)))
    }

    private static func changeCase(_ text: String, _ name: String) -> String {
        switch name {
        case "toupper": text.uppercased()
        case "tolower": text.lowercased()
        default: text.prefix(1).uppercased() + text.dropFirst().lowercased()
        }
    }

    private static func trim(_ text: String, _ characters: String, _ name: String) -> TclValue {
        let set = Set(characters.unicodeScalars)
        var result = Array(text.unicodeScalars)[...]
        if name != "trimright" { result = result.drop(while: set.contains) }
        if name != "trimleft" { while let last = result.last, set.contains(last) { result.removeLast() } }
        return value(result)
    }

    private func compareStrings(_ name: String, _ words: [TclValue]) throws(Interruption) -> TclValue {
        var (ignoresCase, length, position) = (false, Int?.none, 0)
        while position < words.count - 2 {
            switch words[position].string {
            case "-nocase": ignoresCase = true
            case "-length":
                position += 1
                length = try integer(words[position])
            case let option: throw .failure("bad option \"\(option)\": must be -nocase or -length")
            }
            position += 1
        }
        guard position == words.count - 2 else {
            throw .usage("string \(name) ?-nocase? ?-length int? string1 string2")
        }
        let sides = words.suffix(2).map { word in
            let text = ignoresCase ? word.string.lowercased() : word.string
            return length.map { String(text.prefix(max($0, 0))) } ?? text
        }
        if name == "equal" { return TclValue(sides[0] == sides[1]) }
        return TclValue(sides[0] == sides[1] ? 0 : sides[0] < sides[1] ? -1 : 1)
    }

    private func find(_ name: String, _ words: [TclValue]) throws(Interruption) -> TclValue {
        let (needle, text) = (Array(words[0].string.unicodeScalars), Array(words[1].string.unicodeScalars))
        guard !needle.isEmpty, needle.count <= text.count else { return TclValue(-1) }
        let limit = text.count - needle.count
        func isMatch(_ index: Int) -> Bool { text[index..<index + needle.count].elementsEqual(needle) }
        if name == "first" {
            let start = words.count > 2 ? max(0, try index(words[2], count: text.count)) : 0
            return TclValue(start <= limit ? (start...limit).first(where: isMatch) ?? -1 : -1)
        }
        let last =
            words.count > 2 ? min(max(try index(words[2], count: text.count), -1), text.count - 1) : text.count - 1
        let end = last - needle.count + 1
        return TclValue(end >= 0 ? (0...end).last(where: isMatch) ?? -1 : -1)
    }

    private func mapStrings(_ words: [TclValue]) throws(Interruption) -> TclValue {
        guard (2...3).contains(words.count) else { throw .usage("string map ?-nocase? charMap string") }
        let ignoresCase = words.count > 2
        let pairs = try list(words[words.count - 2])
        guard pairs.count.isMultiple(of: 2) else { throw .failure("char map list unbalanced") }
        let rules = stride(from: 0, to: pairs.count, by: 2).map { (pairs[$0].string, pairs[$0 + 1].string) }
        var rest = words[words.count - 1].string[...]
        var result = ""
        while !rest.isEmpty {
            let rule = rules.first { key, _ in
                !key.isEmpty
                    && (ignoresCase ? rest.prefix(key.count).lowercased() == key.lowercased() : rest.hasPrefix(key))
            }
            if let rule {
                result += rule.1
                rest = rest.dropFirst(rule.0.count)
            } else {
                result.append(rest.removeFirst())
            }
        }
        return .string(result)
    }

    private func classify(_ words: [TclValue]) throws(Interruption) -> TclValue {
        guard words.count >= 2 else { throw .usage("string is class ?-strict? ?-failindex var? str") }
        let value = words[words.count - 1]
        let text = value.string
        if text.isEmpty { return TclValue(!words.contains { $0.string == "-strict" }) }
        func every(_ test: (Unicode.Scalar) -> Bool) -> Bool { text.unicodeScalars.allSatisfy(test) }
        let result: Bool
        switch words[0].string {
        case "integer", "wideinteger", "entier": result = value.integer != nil
        case "double": result = value.number != nil
        case "boolean": result = value.boolean != nil
        case "true": result = value.boolean == true
        case "false": result = value.boolean == false
        case "list": result = value.list != nil
        case "ascii": result = every(\.isASCII)
        case "digit": result = every { $0.properties.numericType == .decimal }
        case "xdigit": result = every { $0.isASCII && $0.properties.isASCIIHexDigit }
        case "alpha": result = every(\.properties.isAlphabetic)
        case "alnum": result = every { $0.properties.isAlphabetic || $0.properties.numericType == .decimal }
        case "upper": result = every(\.properties.isUppercase)
        case "lower": result = every(\.properties.isLowercase)
        case "space": result = every(\.properties.isWhitespace)
        case "control": result = every { $0.properties.generalCategory == .control }
        case "print": result = every { $0.properties.generalCategory != .control }
        case "graph": result = every { $0.properties.generalCategory != .control && !$0.properties.isWhitespace }
        case "punct": result = every { $0.properties.isPatternSyntax || $0 == "_" }
        case let name: throw .failure("bad class \"\(name)\"")
        }
        return TclValue(result)
    }

    // MARK: Patterns

    /// Matches a pattern with `*`, `?`, `[a-z]` and `\x`, as file names in a shell.
    ///
    /// On a mismatch it goes back to the last `*` and gives it one more character. Only the last one matters, which
    /// keeps this from ever taking exponential time.
    static func glob(_ pattern: String, matches text: String, ignoringCase: Bool = false) -> Bool {
        let pattern = Array((ignoringCase ? pattern.lowercased() : pattern).unicodeScalars)
        let text = Array((ignoringCase ? text.lowercased() : text).unicodeScalars)
        var (p, t) = (0, 0)
        var retry: (p: Int, t: Int)?
        while t < text.count {
            if p < pattern.count, pattern[p] == "*" {
                retry = (p + 1, t)
                p += 1
            } else if let next = matchOne(pattern, p, text[t]) {
                (p, t) = (next, t + 1)
            } else if let last = retry {
                retry = (last.p, last.t + 1)
                (p, t) = (last.p, last.t + 1)
            } else {
                return false
            }
        }
        return pattern[p...].allSatisfy { $0 == "*" }
    }

    /// Matches one character against the pattern at `index`. Returns where the pattern goes on, or `nil`.
    private static func matchOne(_ pattern: [Unicode.Scalar], _ index: Int, _ character: Unicode.Scalar) -> Int? {
        guard index < pattern.count else { return nil }
        switch pattern[index] {
        case "?": return index + 1
        case "\\" where index + 1 < pattern.count: return pattern[index + 1] == character ? index + 2 : nil
        case "[":
            var (position, isMatch) = (index + 1, false)
            while position < pattern.count, pattern[position] != "]" {
                let low = pattern[position]
                let isRange = position + 2 < pattern.count && pattern[position + 1] == "-"
                let high = isRange ? pattern[position + 2] : low
                isMatch = isMatch || (min(low, high)...max(low, high)).contains(character)
                position += isRange ? 3 : 1
            }
            return isMatch ? min(position + 1, pattern.count) : nil  // the “]” may be missing
        case let other: return other == character ? index + 1 : nil
        }
    }

    private static func whole(_ text: String) -> NSRange { NSRange(text.startIndex..., in: text) }

    /// Tcl's own regular expressions are close enough to these for everything a template is likely to say.
    private static func regex(_ pattern: String, ignoringCase: Bool = false) throws(Interruption) -> NSRegularExpression
    {
        do {
            return try NSRegularExpression(pattern: pattern, options: ignoringCase ? .caseInsensitive : [])
        } catch {
            throw .failure("couldn't compile regular expression pattern \"\(pattern)\"")
        }
    }

    /// Whether a regular expression matches anywhere in a text.
    static func contains(
        _ text: String, _ pattern: String, ignoringCase: Bool
    ) throws(Interruption) -> Bool {
        try !find(regex(pattern, ignoringCase: ignoringCase), in: text, stopsAtFirst: true).isEmpty
    }

    /// The matches of a regular expression in a text.
    ///
    /// These expressions, unlike `ByteRegex`, can take longer than the age of the universe. So the search reports back now
    /// and then, and `check` gets to stop it.
    private static func find(
        _ regex: NSRegularExpression, in text: String, stopsAtFirst: Bool,
        check: () throws(Interruption) -> Void = {}
    ) throws(Interruption) -> [NSTextCheckingResult] {
        var matches: [NSTextCheckingResult] = []
        var problem: Interruption?
        withoutActuallyEscaping(check) { check in
            unsafe regex.enumerateMatches(in: text, options: .reportProgress, range: whole(text)) {
                match, flags, stop in
                if let match { matches.append(match) }
                // The engine gives up when it runs out of memory. “No match” would be the wrong thing to say then.
                if flags.contains(.internalError) { problem = .failure("the regular expression is too complex") }
                do throws(Interruption) { try check() } catch { problem = error }
                if problem != nil || stopsAtFirst && match != nil { unsafe stop.pointee = true }
            }
        }
        if let problem { throw problem }
        return matches
    }

    /// Splits the words of a command into options and the rest. An unknown option is an error: ignoring `-start` would give
    /// the wrong answer and take the number after it for the pattern.
    private func patternOptions(
        _ words: [TclValue], allowed: Set<String>
    ) throws(Interruption) -> (options: Set<String>, rest: ArraySlice<TclValue>) {
        var (options, rest) = (Set<String>(), words.dropFirst())
        while let option = rest.first?.string, option.hasPrefix("-") {
            rest.removeFirst()
            if option == "--" { break }
            guard allowed.contains(option) else {
                throw .failure("bad option \"\(option)\": must be \(allowed.sorted().joined(separator: ", ")), or --")
            }
            options.insert(option)
        }
        return (options, rest)
    }

    private func runMatch(_ words: [TclValue]) throws(Interruption) -> TclValue {
        let (options, rest) = try patternOptions(words, allowed: ["-all", "-indices", "-inline", "-nocase"])
        guard rest.count >= 2 else { throw .usage("regexp ?-option ...? exp string ?matchVar? ?subMatchVar ...?") }
        let arguments = Array(rest)
        let text = arguments[1].string
        let regex = try Self.regex(arguments[0].string, ignoringCase: options.contains("-nocase"))
        let found = try Self.find(regex, in: text, stopsAtFirst: !options.contains("-all")) {
            () throws(Interruption) in try checkCancellation()
        }
        func group(_ match: NSTextCheckingResult, _ index: Int) -> TclValue {
            let range = index < match.numberOfRanges ? match.range(at: index) : NSRange(location: NSNotFound, length: 0)
            if options.contains("-indices") {
                let isMissing = range.location == NSNotFound
                return .list([
                    TclValue(isMissing ? -1 : range.location), TclValue(isMissing ? -1 : range.upperBound - 1),
                ])
            }
            return .string(Range(range, in: text).map { String(text[$0]) } ?? "")
        }
        if options.contains("-inline") {
            return .list(found.flatMap { match in (0..<match.numberOfRanges).map { group(match, $0) } })
        }
        guard let last = found.last else { return TclValue(0) }
        for (index, name) in arguments.dropFirst(2).enumerated() { try set(name.string, to: group(last, index)) }
        return TclValue(options.contains("-all") ? found.count : 1)
    }

    private func runReplace(_ words: [TclValue]) throws(Interruption) -> TclValue {
        let (options, rest) = try patternOptions(words, allowed: ["-all", "-nocase"])
        guard (3...4).contains(rest.count) else {
            throw .usage("regsub ?-option ...? exp string subSpec ?varName?")
        }
        let arguments = Array(rest)
        let text = arguments[1].string
        let regex = try Self.regex(arguments[0].string, ignoringCase: options.contains("-nocase"))
        // `&` and `\0` are the whole match and `\1` a group; here those are `$0` and `$1`, so `$` needs escaping.
        var template = ""
        var specification = arguments[2].string[...]
        while let next = specification.popFirst() {
            switch next {
            case "&": template += "$0"
            case "$": template += "\\$"
            case "\\":
                guard let escaped = specification.popFirst() else { break }
                template += escaped.isASCII && escaped.isNumber ? "$\(escaped)" : "\\\(escaped)"
            default: template.append(next)
            }
        }
        let found = try Self.find(regex, in: text, stopsAtFirst: !options.contains("-all")) {
            () throws(Interruption) in try checkCancellation()
        }
        guard let first = found.first else {
            if arguments.count > 3 { try set(arguments[3].string, to: arguments[1]) }
            return arguments.count > 3 ? TclValue(0) : arguments[1]
        }
        let range = options.contains("-all") ? Self.whole(text) : NSRange(location: 0, length: first.range.upperBound)
        let result = TclValue.string(regex.stringByReplacingMatches(in: text, range: range, withTemplate: template))
        guard arguments.count > 3 else { return result }
        try set(arguments[3].string, to: result)
        return TclValue(found.count)
    }
}
