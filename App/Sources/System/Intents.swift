import AppIntents
import HexFiend
import HexFiendTemplates

// What Shortcuts, Spotlight and Siri can do with the app. None of these needs a window except the last one.

/// Finds bytes in a file.
struct FindBytesIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Bytes in File"
    static let description = IntentDescription("Finds text, bytes or a pattern in a file and returns the offsets.")

    enum Kind: String, AppEnum {
        case text, hex, pattern
        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Kind of Search"
        static let caseDisplayRepresentations: [Kind: DisplayRepresentation] = [
            .text: "Text", .hex: "Hexadecimal Bytes", .pattern: "Pattern",
        ]
    }

    @Parameter(title: "File") var file: IntentFile
    @Parameter(title: "Find") var query: String
    @Parameter(title: "Kind", default: .text) var kind: Kind
    @Parameter(title: "Limit", default: 1000, inclusiveRange: (1, 100_000)) var limit: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Find \(\.$kind) \(\.$query) in \(\.$file)") { \.$limit }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[Int]> {
        let search =
            switch kind {
            case .text: try ByteSearch(text: query)
            case .hex: try ByteSearch(hex: query)
            case .pattern: try ByteSearch(regex: query)
            }
        var offsets: [Int] = []
        for try await update in search.matches(in: try file.contents()) {
            offsets += update.matches.map(\.lowerBound)
            guard offsets.count < limit else { break }
        }
        return .result(value: Array(offsets.prefix(limit)))
    }
}

/// Writes some bytes of a file as text.
struct ReadBytesIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Bytes of File"
    static let description = IntentDescription("Returns a part of a file as hexadecimal text.")

    @Parameter(title: "File") var file: IntentFile
    @Parameter(title: "Offset", default: 0, inclusiveRange: (0, 9_007_199_254_740_992)) var offset: Int
    @Parameter(title: "Count", default: 256, inclusiveRange: (1, 16_777_216)) var count: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Get \(\.$count) bytes at \(\.$offset) of \(\.$file)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let contents = try file.contents()
        let start = min(offset, contents.count)
        let bytes = try contents.read(start..<min(start + count, contents.count))
        return .result(value: HexText.string(bytes, separator: " "))
    }
}

/// Explains a file with a template.
struct DescribeFileIntent: AppIntent {
    static let title: LocalizedStringResource = "Describe Binary File"
    static let description = IntentDescription(
        "Reads a file with the template that suits it and returns the fields as text.")

    @Parameter(title: "File") var file: IntentFile

    static var parameterSummary: some ParameterSummary { Summary("Describe \(\.$file)") }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        await TemplateStore.shared.reload()
        let library = await TemplateStore.shared.library
        let contents = try file.contents()
        guard let template = library.templates(for: contents, fileName: file.filename, typeIdentifiers: []).first else {
            throw ByteError(operation: "describe", path: file.filename, reason: "No template suits this file.")
        }
        let result = await template.run(on: contents, fileName: file.filename, library: library)
        return .result(value: result.text)
    }
}

/// Shows a place in a file.
struct OpenFileIntent: AppIntent {
    static let title: LocalizedStringResource = "Open File at Offset"
    static let description = IntentDescription("Opens a file in Hex Fiend and goes to an offset.")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "File") var file: IntentFile
    @Parameter(title: "Offset", default: "0") var offset: String

    static var parameterSummary: some ParameterSummary { Summary("Open \(\.$file) at \(\.$offset)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let url = file.fileURL else {
            Opener.makeDocument(try file.contents(), name: file.filename)
            return .result()
        }
        Opener.open(url) { document in
            if let offset = document.session.offset(offset) { document.session.go(to: offset..<offset) }
        }
        return .result()
    }
}

/// The actions to offer without anyone setting them up.
struct HexFiendShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: DescribeFileIntent(), phrases: ["Describe a file with \(.applicationName)"],
            shortTitle: "Describe File", systemImageName: "list.bullet.indent")
    }
}

extension IntentFile {
    /// The bytes, straight from the file if there is one.
    nonisolated fileprivate func contents() throws -> ByteRope {
        if let fileURL { try ByteRope(contentsOf: fileURL.path) } else { ByteRope(data) }
    }
}
