import AppKit
import HexFiend
import HexFiendTemplates
import UniformTypeIdentifiers

/// All templates on this Mac, read once and again when someone asks for it.
@Observable
final class TemplateStore {
    static let shared = TemplateStore()

    private(set) var library = TemplateLibrary(folders: [])
    @ObservationIgnored private var firstReading: Task<Void, Never>?

    /// The person's own folders first, so that a file there can replace one that comes with the app.
    private static let folders =
        TemplateLibrary.userFolders + [Bundle.main.resourceURL?.appending(path: "Templates")].compactMap(\.self)

    /// Waits until the templates have been read for the first time.
    ///
    /// A file that starts the app is there before they are.
    func ready() async {
        let reading = firstReading ?? Task { await reload() }
        firstReading = reading
        await reading.value
    }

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
///
/// Entries are known by their number. A template that runs again after an edit usually makes the same ones in the same order,
/// which is what lets the list stay open where it was.
@Observable
final class TemplateModel {
    /// The ``Template/id`` of the chosen template.
    private(set) var id: String?
    private(set) var result: TemplateResult?
    private(set) var isRunning = false
    /// The entry that is selected in the list.
    var selection: TemplateNode.ID?
    /// The sections that are open in the list.
    var expanded: Set<TemplateNode.ID> = []
    /// Where in the document the template starts.
    var anchor = 0
    /// What the list is filtered by.
    var filter = ""

    private let editor: HexEditor
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var fileName = ""
    /// The template that `result` comes from.
    @ObservationIgnored private var shownID: String?
    /// All entries by number.
    @ObservationIgnored private var nodes: [TemplateNode.ID: TemplateNode] = [:]

    init(editor: HexEditor) { self.editor = editor }

    var selected: TemplateNode? { node(selection) }

    func node(_ id: TemplateNode.ID?) -> TemplateNode? { id.flatMap { nodes[$0] } }

    func choose(_ id: String?) {
        self.id = id
        run()
    }

    /// Picks the best template for the file, unless there is one already.
    func chooseAutomatically(fileName: String, type: UTType?) {
        self.fileName = fileName
        guard id == nil, Settings.shared.choosesTemplates else { return }
        let types = type.map { Set($0.supertypes.map(\.identifier)).union([$0.identifier]) } ?? []
        Task {
            await TemplateStore.shared.ready()
            let best = TemplateStore.shared.library.templates(
                for: editor.contents, fileName: fileName, typeIdentifiers: types)
            // A link may have chosen one in the meantime.
            if id == nil, let first = best.first { choose(first.id) }
        }
    }

    /// Applies the template to the bytes as they are now.
    func run() {
        task?.cancel()
        guard let id else { return clear() }
        isRunning = true
        let contents = editor.contents
        anchor = min(anchor, contents.count)  // edits may have taken away the place where it was to start
        task = Task { [anchor, fileName] in
            // Editing starts it again with every key; wait for a pause.
            try? await Task.sleep(for: .milliseconds(result == nil ? 0 : 150))
            await TemplateStore.shared.ready()
            guard !Task.isCancelled else { return }
            let library = TemplateStore.shared.library
            guard let template = library[id] else { return clear() }
            let result = await template.run(on: contents, at: anchor, fileName: fileName, library: library)
            guard !Task.isCancelled else { return }
            nodes = [:]
            remember(result.root)
            // After an edit, the list stays as it was.
            if self.result == nil || shownID != id { expanded = Set(result.root.children.flatMap(Self.opened)) }
            (self.result, shownID) = (result, id)
            isRunning = false
            if let selection, nodes[selection] == nil { self.selection = nil }
        }
    }

    func stop() {
        task?.cancel()
        isRunning = false
    }

    private func clear() {
        (result, isRunning, selection, nodes, expanded) = (nil, false, nil, [:], [])
    }

    /// Everything is open at first except what the template wants closed, and lists that nobody could read anyway.
    private static func opened(_ node: TemplateNode) -> [TemplateNode.ID] {
        guard node.isSection, !node.isCollapsed, node.children.count <= 200 else { return [] }
        return [node.id] + node.children.flatMap(opened)
    }

    private func remember(_ node: TemplateNode) {
        nodes[node.id] = node
        for child in node.children { remember(child) }
    }
}
