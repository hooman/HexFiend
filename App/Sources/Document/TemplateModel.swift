import AppKit
import HexFiend
import HexFiendTemplates
import UniformTypeIdentifiers

/// All templates on this Mac, read once and again when someone asks for it.
@Observable
final class TemplateStore {
    static let shared = TemplateStore()

    private(set) var library = TemplateLibrary(folders: [])

    /// The person's own folders first, so that a file there can replace one that comes with the app.
    private static let folders =
        TemplateLibrary.userFolders + [Bundle.main.resourceURL?.appending(path: "Templates")].compactMap(\.self)

    func reload() async {
        library = await Self.read()
    }

    @concurrent
    private static func read() async -> TemplateLibrary { TemplateLibrary(folders: await folders) }

    func showUserFolder() {
        guard let folder = TemplateLibrary.userFolders.first else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
}

/// The template that is applied to one document, and what it found.
@Observable
final class TemplateModel {
    /// The ``Template/id`` of the chosen template.
    private(set) var id: String?
    private(set) var result: TemplateResult?
    private(set) var isRunning = false
    /// The entry that is selected in the list.
    var selection: TemplateNode.ID?
    /// Where in the document the template starts.
    var anchor = 0
    /// What the list is filtered by.
    var filter = ""

    private let editor: HexEditor
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var fileName = ""
    /// All entries by number.
    @ObservationIgnored private var nodes: [TemplateNode.ID: TemplateNode] = [:]

    init(editor: HexEditor) { self.editor = editor }

    var selected: TemplateNode? { selection.flatMap { nodes[$0] } }

    func choose(_ id: String?) {
        self.id = id
        run()
    }

    /// Picks the best template for the file, unless there is one already.
    func chooseAutomatically(fileName: String, type: UTType?) {
        self.fileName = fileName
        guard id == nil, Settings.shared.choosesTemplates else { return }
        let types = type.map { Set($0.supertypes.map(\.identifier)).union([$0.identifier]) } ?? []
        let best = TemplateStore.shared.library.templates(
            for: editor.contents, fileName: fileName, typeIdentifiers: types)
        if let first = best.first { choose(first.id) }
    }

    /// Applies the template to the bytes as they are now.
    func run() {
        task?.cancel()
        let library = TemplateStore.shared.library
        guard let id, let template = library[id] else {
            (result, isRunning, selection, nodes) = (nil, false, nil, [:])
            return
        }
        isRunning = true
        let contents = editor.contents
        task = Task { [anchor, fileName] in
            // Editing starts it again with every key; wait for a pause.
            try? await Task.sleep(for: .milliseconds(result == nil ? 0 : 150))
            guard !Task.isCancelled else { return }
            let result = await template.run(on: contents, at: anchor, fileName: fileName, library: library)
            guard !Task.isCancelled else { return }
            nodes = [:]
            remember(result.root)
            self.result = result
            isRunning = false
            if let selection, nodes[selection] == nil { self.selection = nil }
        }
    }

    func stop() {
        task?.cancel()
        isRunning = false
    }

    private func remember(_ node: TemplateNode) {
        nodes[node.id] = node
        for child in node.children { remember(child) }
    }
}
