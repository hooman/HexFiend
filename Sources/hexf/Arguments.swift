internal import HexFiendCore

/// The words of the command line, taken off one by one.
///
/// Parsed by hand: a library for this would be larger than the tool. A command first takes the options it knows, then its
/// values, and then calls ``finish()`` or ``takeRest()``, which report whatever nobody wanted. Nothing is ignored.
struct Arguments {
    private var words: [String]
    /// The words after `--`, which are never options.
    private var literal: [String] = []

    init(_ words: [String]) {
        let end = words.firstIndex(of: "--") ?? words.endIndex
        self.words = Array(words[..<end])
        literal = Array(words[end...].dropFirst())
    }

    /// The first word, left in place.
    var peek: String? { words.first }

    /// Takes an option without a value. Returns whether it was there.
    mutating func takeFlag(_ names: String...) -> Bool {
        guard let index = words.firstIndex(where: names.contains) else { return false }
        words.remove(at: index)
        return true
    }

    /// Takes an option and the value after it.
    mutating func takeOption(_ names: String...) throws(Failure) -> String? {
        guard let index = words.firstIndex(where: names.contains) else { return nil }
        guard index + 1 < words.count else { throw Failure("\(words[index]) needs a value") }
        defer { words.removeSubrange(index...index + 1) }
        return words[index + 1]
    }

    /// Takes an option whose value is a number from 1 to `limit`.
    mutating func takeCount(_ names: String..., limit: Int = .max) throws(Failure) -> Int? {
        for name in names {
            guard let text = try takeOption(name) else { continue }
            guard let count = Int(text), (1...limit).contains(count) else {
                throw Failure("\(name) needs a number above 0" + (limit == .max ? "" : ", up to \(limit)"))
            }
            return count
        }
        return nil
    }

    mutating func takeEncoding() throws(Failure) -> TextEncoding? {
        guard let name = try takeOption("--encoding", "-e") else { return nil }
        guard let encoding = TextEncoding(named: name) else {
            let names = TextEncoding.all.map(\.id).joined(separator: ", ")
            throw Failure("there is no encoding “\(name)”; there are \(names)")
        }
        return encoding
    }

    /// Takes the next word that is not an option.
    mutating func takeValue() -> String? {
        words.isEmpty ? (literal.isEmpty ? nil : literal.removeFirst()) : words.removeFirst()
    }

    /// Takes the next word, or complains that `what` is missing.
    mutating func takeValue(_ what: String) throws(Failure) -> String {
        guard words.first?.hasPrefix("-") != true || words.first == "-" else {
            throw Failure("there is no option \(words[0]) here; see hexf --help")
        }
        guard let value = takeValue() else { throw Failure("\(what) is missing; see hexf --help") }
        return value
    }

    /// Takes everything that is left.
    mutating func takeRest() throws(Failure) -> [String] {
        if let option = words.first(where: { $0.hasPrefix("-") && $0 != "-" }) {
            throw Failure("there is no option \(option) here; see hexf --help")
        }
        defer { (words, literal) = ([], []) }
        return words + literal
    }

    /// Complains about anything that is left.
    func finish() throws(Failure) {
        if let extra = (words + literal).first { throw Failure("“\(extra)” is too much; see hexf --help") }
    }
}
