/// A regular expression over bytes.
///
/// The syntax is the familiar one: `.`, `[a-z]`, `[^\x00]`, `( )`, `|`, `* + ? {2,4}`, a trailing `?` for "as little as
/// possible", and `\d \w \s \xFF \n \r \t \0`. Two things differ from text tools, because this is for binary data: `.`
/// matches every byte including line ends, and an expression that could match nothing at all is refused. A character
/// outside ASCII stands for its bytes in UTF-8, so it needs parentheses to be repeated, and does not belong in brackets.
///
/// Matching never backtracks, so finding one match takes time in proportion to the bytes, whatever the expression. It runs a deterministic automaton that is built while
/// scanning, as in RE2 and the Rust `regex` crate (docs/decisions/0006-search.md):
///
/// 1. forward, to find where the leftmost match ends;
/// 2. backward from there with the reversed expression, to find where it starts.
struct ByteRegex: Sendable {
    /// The length up to which every match is found whole, so that a file can be searched in overlapping windows. A longer
    /// one may be cut short, depending on where in its window it starts.
    static let longestMatch = 64 << 10

    private let forward: Program
    private let backward: Program

    init(_ pattern: String, ignoringCase: Bool = false) throws(SearchError) {
        guard !pattern.isEmpty else { throw SearchError("There is nothing to look for.") }
        var parser = RegexParser(text: Array(pattern.utf8), ignoringCase: ignoringCase)
        let syntax = try parser.parse()
        guard !syntax.canBeEmpty else { throw SearchError("This expression also matches nothing at all.") }
        forward = try Program(syntax, isAnchored: false, prefersFirst: true)
        backward = try Program(syntax.reversed, isAnchored: true, prefersFirst: false)
    }

    /// The working state for one scan. Not shared: each thread makes its own.
    struct Scanner {
        private let forward: Automaton
        private let backward: Automaton

        init(_ regex: ByteRegex) {
            forward = Automaton(regex.forward)
            backward = Automaton(regex.backward)
        }

        /// The first match that starts at or after `start`.
        func firstMatch(in bytes: Span<UInt8>, from start: Int) -> Range<Int>? {
            guard let end = forward.lastAccept(in: bytes, stride(from: start, to: bytes.count, by: 1)),
                let first = backward.lastAccept(in: bytes, stride(from: end, through: start, by: -1))
            else { return nil }
            return first..<end + 1
        }
    }
}

/// The structure of an expression.
indirect enum RegexSyntax {
    case bytes(ByteSet)
    case sequence([RegexSyntax])
    case choice([RegexSyntax])
    case repetition(RegexSyntax, min: Int, max: Int?, isLazy: Bool)

    var canBeEmpty: Bool {
        switch self {
        case .bytes: false
        case .sequence(let parts): parts.allSatisfy(\.canBeEmpty)
        case .choice(let options): options.contains(where: \.canBeEmpty)
        case .repetition(let body, let min, _, _): min == 0 || body.canBeEmpty
        }
    }

    /// The expression that matches the same bytes read from back to front.
    var reversed: RegexSyntax {
        switch self {
        case .bytes: self
        case .sequence(let parts): .sequence(parts.reversed().map(\.reversed))
        case .choice(let options): .choice(options.map(\.reversed))
        case .repetition(let body, let min, let max, let isLazy):
            .repetition(body.reversed, min: min, max: max, isLazy: isLazy)
        }
    }
}

/// Reads the text of an expression, one method per level of precedence.
///
/// The text may come from a link or a script, so what it can cost is limited: ``depth`` bounds the recursion here and in
/// everything that later walks the result, and `Program` bounds the size.
private struct RegexParser {
    let text: [UInt8]
    let ignoringCase: Bool
    var index = 0
    var depth = 0

    private static let digit = ByteSet(UInt8(ascii: "0")...UInt8(ascii: "9"))
    private static let space = ByteSet(" \t\n\r\u{B}\u{C}".utf8)
    private static let word = ByteSet("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_".utf8)

    mutating func parse() throws(SearchError) -> RegexSyntax {
        let result = try choice()
        guard index == text.count else { throw SearchError("There is a “)” without a “(”.") }
        return result
    }

    private mutating func choice() throws(SearchError) -> RegexSyntax {
        var options = [try sequence()]
        while take("|") { options.append(try sequence()) }
        return options.count == 1 ? options[0] : .choice(options)
    }

    private mutating func sequence() throws(SearchError) -> RegexSyntax {
        var parts: [RegexSyntax] = []
        while index < text.count, text[index] != UInt8(ascii: "|"), text[index] != UInt8(ascii: ")") {
            parts.append(try repetition())
        }
        return .sequence(parts)
    }

    private mutating func repetition() throws(SearchError) -> RegexSyntax {
        let body = try atom()
        guard let bounds = try bounds() else { return body }
        let isLazy = take("?")
        // One is enough, as in Python: `a**` says nothing that `a*` does not, and a long row of them would nest as deeply.
        guard try self.bounds() == nil else {
            throw SearchError("Put parentheses around what is to be repeated a second time.")
        }
        return .repetition(body, min: bounds.min, max: bounds.max, isLazy: isLazy)
    }

    private mutating func bounds() throws(SearchError) -> (min: Int, max: Int?)? {
        if take("*") { return (0, nil) }
        if take("+") { return (1, nil) }
        if take("?") { return (0, 1) }
        return take("{") ? try counts() : nil
    }

    private mutating func counts() throws(SearchError) -> (min: Int, max: Int?) {
        let malformed = SearchError("Write a count as {3}, {3,} or {3,5}, up to 1000.")
        guard let min = number(), min <= 1000 else { throw malformed }
        var max: Int? = min
        if take(",") { max = number() }
        guard take("}"), max.map({ $0 >= min && $0 <= 1000 }) ?? true else { throw malformed }
        return (min, max)
    }

    /// Reads a number, or returns `nil` if there is none. One too large for an `Int` is `Int.max`, and not “none”, which
    /// would turn an impossible limit into no limit.
    private mutating func number() -> Int? {
        let digits = text[index...].prefix { Self.digit.contains($0) }
        index += digits.count
        return digits.isEmpty ? nil : Int(String(ascii: Array(digits))) ?? .max
    }

    private mutating func atom() throws(SearchError) -> RegexSyntax {
        let character = text[index]
        index += 1
        switch character {
        case UInt8(ascii: "("):
            // Stop long before the stack does: a thread of Swift's pool has 512 KB.
            guard depth < 200 else { throw SearchError("The parentheses are nested too deeply.") }
            depth += 1
            defer { depth -= 1 }
            _ = take("?") && take(":")  // nothing is captured, so (?:…) and (…) are the same
            let inner = try choice()
            guard take(")") else { throw SearchError("A “(” is never closed.") }
            return inner
        case UInt8(ascii: "["): return .bytes(try bracket())
        case UInt8(ascii: "."): return .bytes(.all)
        case UInt8(ascii: "\\"): return .bytes(folded(try escape()))
        case UInt8(ascii: "*"), UInt8(ascii: "+"), UInt8(ascii: "?"), UInt8(ascii: "{"):
            throw SearchError("There is nothing before “\(Character(Unicode.Scalar(character)))” to repeat.")
        default: return .bytes(folded(ByteSet(CollectionOfOne(character))))
        }
    }

    private mutating func bracket() throws(SearchError) -> ByteSet {
        let isInverted = take("^")
        var set = ByteSet()
        var isFirst = true
        // A “]” right at the start is an ordinary member, as in POSIX.
        while index < text.count, isFirst || text[index] != UInt8(ascii: "]") {
            isFirst = false
            let first = try member()
            guard index + 1 < text.count, text[index] == UInt8(ascii: "-"), text[index + 1] != UInt8(ascii: "]"),
                let low = first.members.first, first.members.count == 1
            else {
                set.formUnion(first)
                continue
            }
            index += 1
            guard let high = try member().members.first, low <= high else {
                throw SearchError("A range in brackets runs backward.")
            }
            set.formUnion(ByteSet(low...high))
        }
        guard take("]") else { throw SearchError("A “[” is never closed.") }
        let result = folded(set)
        return isInverted ? result.inverted : result
    }

    private mutating func member() throws(SearchError) -> ByteSet {
        guard index < text.count else { throw SearchError("A “[” is never closed.") }
        index += 1
        return text[index - 1] == UInt8(ascii: "\\") ? try escape() : ByteSet(CollectionOfOne(text[index - 1]))
    }

    private mutating func escape() throws(SearchError) -> ByteSet {
        guard index < text.count else { throw SearchError("There is nothing after the last “\\”.") }
        let character = text[index]
        index += 1
        switch character {
        case UInt8(ascii: "x"):
            guard index + 1 < text.count, let high = HexText.nibble(text[index]),
                let low = HexText.nibble(text[index + 1])
            else { throw SearchError("Write a byte as \\x and two hexadecimal digits.") }
            index += 2
            return ByteSet(CollectionOfOne(high << 4 | low))
        case UInt8(ascii: "d"): return Self.digit
        case UInt8(ascii: "D"): return Self.digit.inverted
        case UInt8(ascii: "w"): return Self.word
        case UInt8(ascii: "W"): return Self.word.inverted
        case UInt8(ascii: "s"): return Self.space
        case UInt8(ascii: "S"): return Self.space.inverted
        case UInt8(ascii: "n"): return ByteSet(CollectionOfOne(0x0A))
        case UInt8(ascii: "r"): return ByteSet(CollectionOfOne(0x0D))
        case UInt8(ascii: "t"): return ByteSet(CollectionOfOne(0x09))
        case UInt8(ascii: "0"): return ByteSet(CollectionOfOne(0x00))
        case let other where Self.word.contains(other):
            throw SearchError("“\\\(Character(Unicode.Scalar(other)))” has no meaning here.")
        case let punctuation: return ByteSet(CollectionOfOne(punctuation))
        }
    }

    private func folded(_ set: ByteSet) -> ByteSet { ignoringCase ? set.ignoringCase : set }

    private mutating func take(_ character: Unicode.Scalar) -> Bool {
        guard index < text.count, text[index] == UInt8(ascii: character) else { return false }
        index += 1
        return true
    }
}

/// An expression compiled to a nondeterministic automaton (Thompson's construction).
private struct Program: Sendable {
    enum Instruction: Sendable {
        /// Continue at the next instruction if the current byte is in the set.
        case bytes(ByteSet)
        /// Continue at both places, preferring the first.
        case split(Int, Int)
        case jump(Int)
        case match
    }

    private(set) var instructions: [Instruction] = []
    /// Whether the choice the author wrote first wins (`true`), or simply the longest match does.
    let prefersFirst: Bool
    /// How many more parts of the expression may be written out, counting each repetition.
    ///
    /// Counting instructions would not do: `(){1000}` has none, and nested a few times it would take forever to find out.
    private var budget = 20_000

    init(_ syntax: RegexSyntax, isAnchored: Bool, prefersFirst: Bool) throws(SearchError) {
        self.prefersFirst = prefersFirst
        if !isAnchored {
            // A lazy `.*` in front: prefer to start here, or else skip a byte and try again.
            instructions = [.split(3, 1), .bytes(.all), .jump(0)]
        }
        try emit(syntax)
        instructions.append(.match)
    }

    private mutating func emit(_ syntax: RegexSyntax) throws(SearchError) {
        guard budget > 0 else { throw SearchError("This expression is too large.") }
        budget -= 1
        switch syntax {
        case .bytes(let set):
            instructions.append(.bytes(set))
        case .sequence(let parts):
            for part in parts { try emit(part) }
        case .choice(let options):
            var exits: [Int] = []
            for option in options.dropLast() {
                let split = reserve()
                try emit(option)
                exits.append(reserve())
                instructions[split] = .split(split + 1, instructions.count)
            }
            if let last = options.last { try emit(last) }
            for exit in exits { instructions[exit] = .jump(instructions.count) }
        case .repetition(let body, let min, let max, let isLazy):
            for _ in 0..<min { try emit(body) }
            if let max {
                var exits: [Int] = []
                for _ in min..<max {
                    exits.append(reserve())
                    try emit(body)
                }
                for exit in exits { instructions[exit] = fork(exit + 1, instructions.count, isLazy) }
            } else {
                let split = reserve()
                try emit(body)
                instructions.append(.jump(split))
                instructions[split] = fork(split + 1, instructions.count, isLazy)
            }
        }
    }

    private func fork(_ body: Int, _ exit: Int, _ isLazy: Bool) -> Instruction {
        isLazy ? .split(exit, body) : .split(body, exit)
    }

    /// Leaves room for an instruction whose target is not known yet.
    private mutating func reserve() -> Int {
        instructions.append(.match)
        return instructions.count - 1
    }
}

/// The deterministic automaton for a program, whose states are discovered as they are needed.
///
/// A state is the list of places the program could be, most preferred first. When one of them is the end, everything
/// after it is dropped if the program prefers the first match; that is what makes the leftmost match win.
///
/// Not thread-safe: looking something up can add a state. Each `Scanner` has its own.
private final class Automaton {
    private let program: Program
    /// For each state, 256 entries: the next state, or `unknown`.
    private var transitions: [Int32] = []
    private var accepting: [Bool] = []
    private var places: [[Int]] = []
    private var numbers: [[Int]: Int32] = [:]

    private static let unknown: Int32 = -1
    /// The state with no places left: nothing further can match.
    private static let dead: Int32 = 0
    private static let start: Int32 = 1
    /// Past this many states (a megabyte or so) we start over, which bounds memory for any expression and any data.
    private static let stateLimit = 1024

    init(_ program: Program) {
        self.program = program
        reset()
    }

    private func reset() {
        transitions.removeAll(keepingCapacity: true)
        accepting.removeAll(keepingCapacity: true)
        places.removeAll(keepingCapacity: true)
        numbers.removeAll(keepingCapacity: true)
        _ = number(for: [])
        var start: [Int] = []
        var seen: Set<Int> = []
        _ = follow(0, into: &start, &seen)
        _ = number(for: start)
    }

    /// Runs over the bytes at `indices` until nothing can match any more, and returns the last index at which the bytes
    /// so far were a match.
    func lastAccept(in bytes: Span<UInt8>, _ indices: some Sequence<Int>) -> Int? {
        var state = Self.start
        var result: Int?
        for index in indices {
            let byte = bytes[index]
            var next = transitions[Int(state) << 8 | Int(byte)]
            if next == Self.unknown { next = step(state, byte) }
            if next == Self.dead { break }
            state = next
            if accepting[Int(state)] { result = index }
        }
        return result
    }

    private func step(_ state: Int32, _ byte: UInt8) -> Int32 {
        var next: [Int] = []
        var seen: Set<Int> = []
        for place in places[Int(state)] {
            guard case .bytes(let set) = program.instructions[place], set.contains(byte) else { continue }
            guard follow(place + 1, into: &next, &seen) else { break }
        }
        if places.count >= Self.stateLimit, numbers[next] == nil {
            // Every number changes, so the transition being computed belongs to a state that is gone; don't record it.
            reset()
            return number(for: next)
        }
        let result = number(for: next)
        transitions[Int(state) << 8 | Int(byte)] = result
        return result
    }

    /// Adds every place reachable from `place` without consuming a byte. Returns `false` when the rest should be dropped.
    private func follow(_ place: Int, into list: inout [Int], _ seen: inout Set<Int>) -> Bool {
        var stack = [place]
        while let place = stack.popLast() {
            guard seen.insert(place).inserted else { continue }
            switch program.instructions[place] {
            case .jump(let target): stack.append(target)
            case .split(let preferred, let other): stack += [other, preferred]
            case .bytes: list.append(place)
            case .match:
                list.append(place)
                if program.prefersFirst { return false }
            }
        }
        return true
    }

    /// The number of the state with these places, which is added if it is new.
    private func number(for list: [Int]) -> Int32 {
        if let known = numbers[list] { return known }
        let number = Int32(places.count)  // at most `stateLimit`
        numbers[list] = number
        places.append(list)
        accepting.append(
            list.contains {
                if case .match = program.instructions[$0] { true } else { false }
            })
        transitions += repeatElement(Self.unknown, count: 256)
        return number
    }
}
