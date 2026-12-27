public import Foundation
public import HexFiendCore

/// The templates in one or more folders.
///
/// If two folders have a template at the same path, the one in the earlier folder counts. This is how you replace one
/// that comes with the app: put your own at the same place in your templates folder.
public struct TemplateLibrary: Sendable {
    /// The folders, most important first.
    public let folders: [URL]
    /// The templates, sorted by path, without those that are hidden or need a newer version.
    public let templates: [Template]

    /// Reads all templates in some folders. Folders that do not exist are fine.
    ///
    /// Reading takes a moment, so do it away from the main actor.
    public init(folders: [URL]) {
        self.folders = folders
        var found: [String: Template] = [:]
        for folder in folders {
            for path in Self.scripts(in: folder) where found[path] == nil {
                let url = folder.appending(path: path)
                guard let source = Self.read(url) else { continue }  // one bad file must not hide all the others
                let name = url.deletingPathExtension().lastPathComponent
                found[path] = Template(id: path, name: name, source: source, url: url)
            }
        }
        templates = found.values.filter { !$0.metadata.isHidden && $0.metadata.isSupported }
            .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    private static func scripts(in folder: URL) -> [String] {
        guard let files = FileManager.default.enumerator(atPath: folder.path) else { return [] }
        return files.compactMap { $0 as? String }.filter { $0.lowercased().hasSuffix(".tcl") && !$0.hasPrefix(".") }
    }

    /// The text of a script, or `nil` if it cannot be read. Bytes that are not UTF-8 are replaced: they are usually in
    /// comments, by someone whose name has an accent.
    private static func read(_ url: URL) -> String? {
        (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) }
    }

    /// The template at a path such as `Images/PNG.tcl`.
    public subscript(id: String) -> Template? { templates.first { $0.id == id } }

    /// The script for an `include`, hidden or not.
    func script(at path: String) -> String? {
        folders.lazy.compactMap { Self.read($0.appending(path: path)) }.first
    }

    /// The templates that suit a file, best first.
    ///
    /// A template suits a file if the type in its metadata fits, or if all the bytes it requires are there. If it says
    /// both, the bytes decide: a file may have the wrong name but hardly the wrong contents.
    ///
    /// - Parameters:
    ///   - bytes: The document.
    ///   - fileName: Its name, for the extension.
    ///   - typeIdentifiers: Its uniform type identifier and those that it conforms to, if you know them.
    public func templates(
        for bytes: ByteRope, fileName: String, typeIdentifiers: Set<String> = []
    ) -> [Template] {
        var ranked: [(template: Template, rank: Int)] = []
        for template in templates {
            let accepts = template.accepts(bytes)
            let matchesType = template.metadata.matches(fileName: fileName, typeIdentifiers: typeIdentifiers)
            guard accepts ?? matchesType else { continue }
            // Two matching bytes happen by chance; eight do not.
            let evidence = accepts == true ? template.requirements.map(\.bytes.count).reduce(0, +) : 0
            guard matchesType || evidence >= 2 else { continue }
            ranked.append((template, evidence + (matchesType ? 1000 : 0)))
        }
        return ranked.sorted { $0.rank > $1.rank }.map(\.template)
    }

    /// What follows the last dot, or nothing if there is no dot or only the one that hides the file.
    static func fileExtension(of name: String) -> String {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return "" }
        return String(name[name.index(after: dot)...])
    }
}

extension TemplateLibrary {
    /// Where people keep their own templates: the folder of this app, and the one of the versions before 3.0.
    public static var userFolders: [URL] {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return ["Hex Fiend/Templates", "com.ridiculousfish.HexFiend/Templates"].compactMap {
            support?.appending(path: $0, directoryHint: .isDirectory)
        }
    }
}
