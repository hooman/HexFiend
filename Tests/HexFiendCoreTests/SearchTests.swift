import Foundation
import HexFiendCore
import TestSupport
import Testing

struct SearchTests {
    private func all(_ search: ByteSearch, _ rope: ByteRope, range: Range<Int>? = nil) async throws -> [Range<Int>] {
        var result: [Range<Int>] = []
        for try await update in search.matches(in: rope, range: range) { result += update.matches }
        return result
    }

    private func matches(_ regex: String, in text: String, ignoringCase: Bool = false) async throws -> [String] {
        let bytes = Array(text.utf8)
        return try await all(ByteSearch(regex: regex, ignoringCase: ignoringCase), ByteRope(bytes))
            .map { String(decoding: bytes[$0], as: UTF8.self) }
    }

    @Test func `hexadecimal with wildcards`() async throws {
        let rope = ByteRope([0xDE, 0x01, 0xBE, 0x4F, 0xDE, 0x02, 0xBE, 0x5F])
        #expect(try await all(ByteSearch(hex: "DE ?? BE 4?"), rope) == [0..<4])
        #expect(try await all(ByteSearch(hex: "0xDE,??"), rope) == [0..<2, 4..<6])
        #expect(try await all(ByteSearch(hex: "\\xDE\\x02"), rope) == [4..<6])
    }

    @Test(arguments: [("", "nothing"), ("DE A", "only one digit"), ("XY", "“X” is not"), ("é", "“é” is not")])
    func `bad hexadecimal is explained`(text: String, expected: String) {
        let error = #expect(throws: SearchError.self) { try ByteSearch(hex: text) }
        #expect(error?.description.contains(expected) == true)
    }

    @Test func `text ignoring case, in several encodings`() async throws {
        #expect(
            try await all(ByteSearch(text: "höhe", ignoringCase: true), ByteRope("HÖHE höhe".utf8)) == [0..<5, 6..<11])
        #expect(try await all(ByteSearch(text: "höhe"), ByteRope("HÖHE höhe".utf8)) == [6..<11])
        let utf16 = ByteRope([0, 72, 0, 105])
        #expect(try await all(ByteSearch(text: "hi", encoding: .utf16BigEndian, ignoringCase: true), utf16) == [0..<4])
        #expect(throws: SearchError.self) { try ByteSearch(text: "日本", encoding: .latin1) }
    }

    @Test(
        .timeLimit(.minutes(5)),
        arguments: [
            "a{3,99999999999999999999}", "a(){1000}{1000}{1000}", "a((((){1000}){1000}){1000}){1000}", "a**",
            "a" + String(repeating: "*", count: 100_000), String(repeating: "(", count: 100_000),
        ])
    func `expressions made to overwhelm are refused`(regex: String) {
        #expect(throws: SearchError.self) { try ByteSearch(regex: regex) }
    }

    @Test func `both directions find the nearest match`() async throws {
        let rope = ByteRope("abc abc abc".utf8)
        let search = ByteSearch(bytes: Array("abc".utf8))
        #expect(try await search.firstMatch(in: rope) == 0..<3)
        #expect(try await search.firstMatch(in: rope, range: 1..<11) == 4..<7)
        #expect(try await search.firstMatch(in: rope, range: 0..<10, direction: .backward) == 4..<7)
        #expect(try await search.firstMatch(in: rope, range: 5..<7) == nil)
    }

    @Test(arguments: [1, 2, 3, 5])
    func `matches across windows are the same as in one sweep`(length: Int) async throws {
        // A long run of one byte is the worst case: a match starts at every position and must be counted once.
        let count = (4 << 20) * 2 + 1234
        let rope = ByteRope(repeating: 7, count: count)
        let found = try await all(ByteSearch(bytes: Array(repeating: 7, count: length)), rope)
        #expect(found.count == count / length)
        #expect(found.enumerated().allSatisfy { $0.element.lowerBound == $0.offset * length })
    }

    @Test func `a match on a window's edge is found from either side`() async throws {
        let edge = 4 << 20
        var rope = ByteRope(repeating: 0, count: 3 * edge)
        rope.replaceSubrange(edge - 2..<edge + 2, with: [1, 2, 3, 4])
        for search in try [ByteSearch(bytes: [1, 2, 3, 4]), ByteSearch(regex: #"\x01.*\x04"#)] {
            #expect(try await search.firstMatch(in: rope) == edge - 2..<edge + 2)
            #expect(try await search.firstMatch(in: rope, direction: .backward) == edge - 2..<edge + 2)
        }
    }

    @Test func `regular expressions`() async throws {
        #expect(try await matches("abcde|cd", in: "abcde abcd") == ["abcde", "cd"])
        #expect(try await matches(#"\d+"#, in: "a1b22c333") == ["1", "22", "333"])
        #expect(try await matches("<.*>", in: "<a><b>") == ["<a><b>"])
        #expect(try await matches("<.*?>", in: "<a><b>") == ["<a>", "<b>"])
        #expect(try await matches("a{2,3}", in: "a aa aaa aaaa") == ["aa", "aaa", "aaa"])
        #expect(try await matches("[^a-c ]+", in: "abc def") == ["def"])
        #expect(try await matches("(?:ab)+c?", in: "ababc ab") == ["ababc", "ab"])
        #expect(try await matches("HeL+o", in: "hello", ignoringCase: true) == ["hello"])
        #expect(try await matches("é", in: "café") == ["é"])
        #expect(try await matches("[]x]+", in: "a]x]b") == ["]x]"])
    }

    @Test(arguments: ["(", ")", "[a", "*a", "a{", "a{3,1}", "a*", "", #"\"#, #"\q"#, #"\x1"#, "[z-a]", "a|"])
    func `a bad regular expression is refused`(pattern: String) {
        #expect(throws: SearchError.self) { try ByteSearch(regex: pattern) }
    }

    /// Checks our matcher against Foundation's on random expressions from a small alphabet, where collisions are likely.
    @Test func `regular expressions agree with Foundation`() async throws {
        var generator = SeededGenerator(seed: 99)
        func expression(_ depth: Int) -> String {
            switch Int.random(in: 0..<(depth > 0 ? 8 : 3), using: &generator) {
            case 0: "a"
            case 1: "b"
            case 2: "[bc]"
            case 3: expression(depth - 1) + expression(depth - 1)
            case 4: "(?:\(expression(depth - 1))|\(expression(depth - 1)))"
            case 5: "(?:\(expression(depth - 1)))+"
            case 6: "(?:\(expression(depth - 1)))?" + expression(depth - 1)
            default: "(?:\(expression(depth - 1))){1,2}?"
            }
        }
        for _ in 0..<300 {
            let pattern = expression(4)
            let text = String(decoding: generator.bytes(60, below: 3).map { $0 + 97 }, as: UTF8.self)
            let expected = try NSRegularExpression(pattern: pattern)
                .matches(in: text, range: NSRange(text.startIndex..., in: text))
                .map { $0.range.lowerBound..<$0.range.upperBound }
            let found = try await all(ByteSearch(regex: pattern), ByteRope(text.utf8))
            #expect(found == expected, "\(pattern) in \(text)")
        }
    }

    @Test func `replacing every line end of a large text keeps the rope small`() async throws {
        let line = Array("0123456789\r".utf8)
        let text = Array(repeatElement(line, count: 336_000).joined())
        let (result, count) = try await ByteSearch(bytes: [0x0D]).replaceAll(in: ByteRope(text), with: [0x0D, 0x0A])
        #expect(count == 336_000)
        #expect(result.count == text.count + count)
        #expect(result.pieces().count < 100)
        #expect(try result.read(result.count - 3..<result.count) == [0x39, 0x0D, 0x0A])
    }

    @Test func `replacing within a range leaves the rest`() async throws {
        let (result, count) = try await ByteSearch(bytes: [1])
            .replaceAll(in: [1, 1, 1, 1], range: 1..<3, with: [2, 2])
        #expect(count == 2)
        #expect(try result.bytes == [1, 2, 2, 2, 2, 1])
    }
}
