/// A fixed-length sequence of bytes to look for, where each position may allow several values.
///
/// One idea covers exact bytes, wildcards (`DE ?? BE`), half-known bytes (`4?`) and case-insensitive text: every position
/// is a set of allowed bytes. The search is Horspool's (1980), whose skip table works for sets just as well: look at the
/// last byte of the window and skip as far as that byte allows, so longer patterns are found faster.
struct BytePattern: Sendable {
    let positions: [ByteSet]
    /// How far the window can move when its last byte is the index.
    private let skips: [Int]
    /// Whether the last position allows the index: the test that fails most often, kept in one flat table.
    private let isLast: [Bool]

    /// - Precondition: `positions` is not empty.
    init(_ positions: [ByteSet]) {
        precondition(!positions.isEmpty)
        self.positions = positions
        var skips = [Int](repeating: positions.count, count: 256)
        for (index, set) in positions.dropLast().enumerated() {
            for byte in set.members { skips[Int(byte)] = positions.count - 1 - index }
        }
        self.skips = skips
        isLast = (0...255).map(positions[positions.count - 1].contains)
    }

    /// The first match that starts at or after `start`.
    func firstMatch(in bytes: Span<UInt8>, from start: Int) -> Range<Int>? {
        let last = positions.count - 1
        let skips = skips.span
        let isLast = isLast.span
        var end = start + last
        while end < bytes.count {
            let byte = Int(bytes[end])
            if isLast[byte], matches(bytes, at: end - last) { return end - last..<end + 1 }
            end += skips[byte]
        }
        return nil
    }

    private func matches(_ bytes: Span<UInt8>, at start: Int) -> Bool {
        for index in positions.indices where !positions[index].contains(bytes[start + index]) { return false }
        return true
    }
}

extension BytePattern {
    /// Reads hexadecimal digits with `?` for a digit that can be anything: `DE ?? BE 4?`.
    init(hex text: String) throws(SearchError) {
        /// A digit and which of its bits are known: all four, or none.
        typealias Digit = (value: UInt8, mask: UInt8)
        var digits: [Digit] = []
        var previous: Character?
        for character in text {
            defer { previous = character }
            if character == "?" {
                digits.append((0, 0))
            } else if character == "x" || character == "X", previous == "0" || previous == "\\" {
                if previous == "0" { digits.removeLast() }  // a prefix, 0x or \x, and not a digit
            } else if let nibble = character.asciiValue.flatMap(HexText.nibble) {
                digits.append((nibble, 15))
            } else if !(character.asciiValue.map(HexText.isSeparator) ?? false) {
                throw SearchError("“\(character)” is not a hexadecimal digit.")
            }
        }
        guard !digits.isEmpty else { throw SearchError("There is nothing to look for.") }
        guard digits.count.isMultiple(of: 2) else { throw SearchError("The last byte has only one digit.") }
        self.init(
            stride(from: 0, to: digits.count, by: 2).map { index in
                let value = digits[index].value << 4 | digits[index + 1].value
                let mask = digits[index].mask << 4 | digits[index + 1].mask
                return ByteSet((0...255).filter { $0 & mask == value })
            })
    }

    /// Encodes text, allowing either case of each letter if asked to.
    init(text: String, encoding: TextEncoding, ignoringCase: Bool) throws(SearchError) {
        guard !text.isEmpty else { throw SearchError("There is nothing to look for.") }
        var positions: [ByteSet] = []
        for character in text {
            guard let bytes = encoding.encode(String(character)) else {
                throw SearchError("“\(character)” does not exist in \(encoding.name).")
            }
            var sets = bytes.map { ByteSet(CollectionOfOne($0)) }
            if ignoringCase {
                for variant in [character.lowercased(), character.uppercased()] {
                    // Only variants that differ in one byte: for two, the sets would also allow a mixture of both.
                    guard let other = encoding.encode(variant), other.count == bytes.count,
                        zip(bytes, other).count(where: { $0 != $1 }) == 1
                    else { continue }
                    for index in sets.indices { sets[index].insert(other[index]) }
                }
            }
            positions += sets
        }
        self.init(positions)
    }
}
