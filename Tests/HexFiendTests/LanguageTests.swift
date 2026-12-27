import Foundation
import HexFiend
import Testing

/// The sentences of the engine are in two places, and the names of encodings in a catalog that nobody updates for us. These
/// tests notice when one of them is forgotten. They run in English.
@Suite struct LanguageTests {
    @Test func `explains errors with the words of the engine`() {
        let reasons: [ByteError.Reason] = [
            .system(EACCES), .system(ENOENT), .system(EIO), .zeroInName, .folder, .notAFile, .fileIsShorter,
            .countChanged, .tooManyMoved, .nothingWritten, .other("It is Monday."),
        ]
        for operation in [ByteError.Operation.open, .read, .save] {
            for reason in reasons {
                let error = ByteError(operation, path: "/tmp/a", reason)
                #expect(error.localizedDescription == error.description)
            }
        }
        #expect(ByteError(.save, .tooManyMoved).localizedDescription.hasPrefix("Could not save the bytes: Too many"))
    }

    @Test func `explains patterns with the words of the engine`() {
        let errors: [SearchError] = [
            .empty, .notADigit("g"), .oddDigits, .notInEncoding("日", .latin1), .matchesNothing, .tooLarge, .tooDeep,
            .unopenedParenthesis, .unclosedParenthesis, .unclosedBracket, .reversedRange, .nothingToRepeat("*"),
            .repeatedTwice, .malformedCount, .unfinishedEscape, .malformedByte, .unknownEscape("q"),
        ]
        for error in errors { #expect(error.localizedDescription == error.description) }
    }

    @Test func `has every encoding in the catalog`() throws {
        struct Catalog: Decodable {
            struct Entry: Decodable {}
            let strings: [String: Entry]
        }
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "Sources/HexFiend/Localizable.xcstrings"))
        let words = try JSONDecoder().decode(Catalog.self, from: data).strings
        for encoding in TextEncoding.all {
            #expect(words[encoding.name] != nil, "\(encoding.name) is missing")
            #expect(encoding.localizedName == encoding.name)
        }
    }
}
