internal import Foundation
internal import HexFiendCore
internal import HexFiendTemplates

/// Everything about the app that the tool belongs to: finding it, and asking it to open things.
///
/// The app understands `hexfiend:` links. That is enough to say “open this file at this offset”, it starts the app if
/// need be, and anyone else can use it, too (docs/decisions/0010-command-line-tool.md).
enum AppLink {
    /// The app this tool is inside of, if it is: `Hex Fiend.app/Contents/MacOS/hexf`, perhaps through a link.
    private static let bundle: URL? = {
        guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        let contents = executable.deletingLastPathComponent().deletingLastPathComponent()
        return contents.lastPathComponent == "Contents" ? contents.deletingLastPathComponent() : nil
    }()

    static var templateFolders: [URL] {
        TemplateLibrary.userFolders + [bundle?.appending(path: "Contents/Resources/Templates")].compactMap(\.self)
    }

    static func open(_ arguments: inout Arguments) throws(Failure) {
        let offset = try arguments.takeOption("--offset", "-o")
        // The app has nobody to complain to, so check here what can be checked without the file.
        if let offset, OffsetExpression.evaluate(offset, here: 0, end: 0) == nil {
            throw Failure("“\(offset)” is not an offset")
        }
        var paths = try arguments.takeRest()
        if paths.isEmpty, isatty(STDIN_FILENO) == 0 { paths = ["-"] }
        guard !paths.isEmpty else { return try launch() }
        for path in paths {
            var items = [URLQueryItem(name: "path", value: try file(path))]
            if let offset { items.append(URLQueryItem(name: "offset", value: offset)) }
            try launch(link("open", items))
        }
    }

    static func compare(_ arguments: inout Arguments) async throws(Failure) -> Int32 {
        let left = try file(arguments.takeValue("the first file"))
        let right = try file(arguments.takeValue("the second file"))
        try arguments.finish()
        try launch(
            link("compare", [URLQueryItem(name: "left", value: left), URLQueryItem(name: "right", value: right)]))
        return 0
    }

    /// The full path of a file, after making one from the pipe for `-`.
    ///
    /// That file stays where it is: the app reads from it for as long as it is open. The system clears the folder.
    private static func file(_ path: String) throws(Failure) -> String {
        guard path == "-" else {
            let url = URL(filePath: path).standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else { throw Failure("there is no file “\(path)”") }
            return url.path
        }
        let url = FileManager.default.temporaryDirectory.appending(
            path: "Standard Input \(UUID().uuidString.prefix(8))")
        do {
            try (FileHandle.standardInput.readToEnd() ?? Data()).write(to: url)
        } catch {
            throw Failure(error)
        }
        return url.path
    }

    private static func link(_ action: String, _ items: [URLQueryItem]) throws(Failure) -> URL {
        var components = URLComponents()
        components.scheme = "hexfiend"
        components.host = action
        components.queryItems = items
        guard let url = components.url else { throw Failure("there is no way to write a link to this file") }
        return url
    }

    /// Asks the app to follow a link, or only opens it.
    private static func launch(_ link: URL? = nil) throws(Failure) {
        #if os(macOS)
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/open")
            // Name the app this tool came with, in case there are several.
            process.arguments =
                (bundle.map { ["-a", $0.path] } ?? (link == nil ? ["-b", "io.github.hooman.HexFiend"] : []))
                + [link?.absoluteString].compactMap(\.self)
            do {
                try process.run()
            } catch {
                throw Failure(error)
            }
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw Failure("Hex Fiend could not be opened") }
        #else
            throw Failure("the app is for macOS; the commands in hexf --help work here, too")
        #endif
    }
}
