public import Foundation

// The engine says what is wrong as a value and in English, because it also runs where there are no catalogs. This file has the
// same sentences in the language of the user. The compiler finds a case that is missing here, but not a sentence that says
// something else than the one in the engine: change both.

nonisolated extension ByteError: LocalizedError {
    /// The whole story in one sentence, in the user's language. `localizedDescription` returns it as well.
    public var errorDescription: String? {
        let reason = reason.localizedDescription
        // A sentence for each, because the parts of a sentence do not fit together in every language.
        return switch (operation, path) {
        case (.open, let path?): String(localized: "Could not open “\(path)”: \(reason)", bundle: .module)
        case (.read, let path?): String(localized: "Could not read “\(path)”: \(reason)", bundle: .module)
        case (.save, let path?): String(localized: "Could not save “\(path)”: \(reason)", bundle: .module)
        case (.open, nil): String(localized: "Could not open the bytes: \(reason)", bundle: .module)
        case (.read, nil): String(localized: "Could not read the bytes: \(reason)", bundle: .module)
        case (.save, nil): String(localized: "Could not save the bytes: \(reason)", bundle: .module)
        }
    }
}

nonisolated extension ByteError.Reason {
    /// The reason as a sentence in the user's language.
    public var localizedDescription: String {
        switch self {
        case .system(let code):
            // Foundation has these in every language of macOS; `strerror` only knows English.
            NSError(domain: NSPOSIXErrorDomain, code: Int(code)).localizedFailureReason ?? description
        case .zeroInName: String(localized: "The name contains a zero byte.", bundle: .module)
        case .folder: String(localized: "It is a folder.", bundle: .module)
        case .notAFile: String(localized: "It is a pipe or socket, not a file.", bundle: .module)
        case .fileIsShorter: String(localized: "The file is shorter than when it was opened.", bundle: .module)
        case .countChanged: String(localized: "The number of bytes cannot change.", bundle: .module)
        case .tooManyMoved:
            String(localized: "Too many bytes have moved to rearrange them in place.", bundle: .module)
        case .nothingWritten: String(localized: "Nothing was written.", bundle: .module)
        case .other(let sentence): sentence
        }
    }
}

nonisolated extension SearchError: LocalizedError {
    /// The explanation in the user's language. `localizedDescription` returns it as well.
    public var errorDescription: String? {
        switch self {
        case .empty: String(localized: "There is nothing to look for.", bundle: .module)
        case .notADigit(let character):
            String(localized: "“\(String(character))” is not a hexadecimal digit.", bundle: .module)
        case .oddDigits: String(localized: "The last byte has only one digit.", bundle: .module)
        case .notInEncoding(let character, let encoding):
            String(
                localized: "“\(String(character))” does not exist in \(encoding.localizedName).", bundle: .module)
        case .matchesNothing: String(localized: "This expression also matches nothing at all.", bundle: .module)
        case .tooLarge: String(localized: "This expression is too large.", bundle: .module)
        case .tooDeep: String(localized: "The parentheses are nested too deeply.", bundle: .module)
        case .unopenedParenthesis: String(localized: "There is a “)” without a “(”.", bundle: .module)
        case .unclosedParenthesis: String(localized: "A “(” is never closed.", bundle: .module)
        case .unclosedBracket: String(localized: "A “[” is never closed.", bundle: .module)
        case .reversedRange: String(localized: "A range in brackets runs backward.", bundle: .module)
        case .nothingToRepeat(let character):
            String(localized: "There is nothing before “\(String(character))” to repeat.", bundle: .module)
        case .repeatedTwice:
            String(localized: "Put parentheses around what is to be repeated a second time.", bundle: .module)
        case .malformedCount:
            String(localized: "Write a count as {3}, {3,} or {3,5}, up to 1000.", bundle: .module)
        case .unfinishedEscape: String(localized: "There is nothing after the last “\\”.", bundle: .module)
        case .malformedByte:
            String(localized: "Write a byte as \\x and two hexadecimal digits.", bundle: .module)
        case .unknownEscape(let character):
            String(localized: "“\\\(String(character))” has no meaning here.", bundle: .module)
        }
    }
}

nonisolated extension TextEncoding {
    /// The name in the user's language.
    ///
    /// Xcode cannot find these keys by itself. The catalog has them by hand, and a test compares the two.
    public var localizedName: String { String(localized: String.LocalizationValue(name), bundle: .module) }
}
