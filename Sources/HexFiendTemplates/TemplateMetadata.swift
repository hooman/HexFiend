internal import Foundation

extension Template {
    /// What the comment at the top of a template says about it, in lines such as `# .types = ( png );`.
    public struct Metadata: Sendable, Equatable {
        /// The kinds of files it is for: extensions, uniform type identifiers, `*` patterns, or `/regular expressions/`
        /// for the whole file name.
        public internal(set) var types: [String] = []
        /// Whether it is only a part for other templates to include.
        public internal(set) var isHidden = false
        /// The oldest version of Hex Fiend that it works with.
        public internal(set) var minimumVersion: String?

        /// Reads the comment lines at the top. The first line that is not a comment ends them.
        init(source: String) {
            for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
                guard line.hasPrefix("#") else { return }
                let text = line.drop { $0 == "#" || $0.isWhitespace }
                guard text.hasPrefix("."), let mark = text.firstIndex(of: "=") else { continue }
                let key = text[..<mark].dropFirst().trimmingCharacters(in: .whitespaces)
                var value = text[text.index(after: mark)...].trimmingCharacters(in: .whitespacesAndNewlines)
                if value.hasSuffix(";") { value.removeLast() }
                switch key {
                case "types": types = Self.items(value)
                case "hidden": isHidden = ["true", "yes", "1"].contains(Self.unquoted(value).lowercased())
                case "min_version_required": minimumVersion = Self.unquoted(value)
                default: break  // from a newer version, perhaps
                }
            }
        }

        /// Whether this version of the template language is new enough.
        var isSupported: Bool {
            minimumVersion.flatMap(TemplateVersion.init).map { $0 <= .current } ?? true
        }

        /// Reads `( a, "b" )`.
        private static func items(_ text: String) -> [String] {
            text.trimmingCharacters(in: CharacterSet(charactersIn: "() \t")).split(separator: ",")
                .map { unquoted(String($0)) }.filter { !$0.isEmpty }
        }

        private static func unquoted(_ text: String) -> String {
            text.trimmingCharacters(in: CharacterSet(charactersIn: "\" \t"))
        }

        /// Whether one of the types fits a file.
        ///
        /// - Parameters:
        ///   - fileName: The name of the file.
        ///   - typeIdentifiers: Its uniform type identifier and those that it conforms to.
        func matches(fileName: String, typeIdentifiers: Set<String>) -> Bool {
            let fileExtension = TemplateLibrary.fileExtension(of: fileName)
            return types.contains { type in
                if type.count > 2, type.hasPrefix("/"), type.hasSuffix("/") {
                    let pattern = String(type.dropFirst().dropLast())
                    // A pattern with a mistake in it fits nothing. There is nobody to tell while a file is being opened.
                    return (try? TclInterpreter.contains(fileName, pattern, ignoringCase: true)) ?? false
                }
                return typeIdentifiers.contains(type)
                    || !fileExtension.isEmpty && TclInterpreter.glob(type, matches: fileExtension, ignoringCase: true)
            }
        }
    }
}
