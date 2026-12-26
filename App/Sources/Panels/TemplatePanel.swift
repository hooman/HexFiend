import HexFiend
import HexFiendTemplates
import SwiftUI

/// Shows what a template found: a tree of fields that follows the selection, and the other way round.
struct TemplatePanel: View {
    let session: Session
    @Bindable var template: TemplateModel
    @State private var expanded: Set<TemplateNode.ID> = []
    @FocusState private var isListFocused: Bool
    private let store = TemplateStore.shared

    var body: some View {
        VStack(spacing: 0) {
            header.padding(8)
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            if let result = template.result, result.problem != nil || !result.log.isEmpty {
                Divider()
                MessagesView(result: result)
            }
        }
        .onChange(of: session.editor.revision) { template.run() }
        .onChange(of: template.result == nil) { expanded = expandedAtFirst }
        .onChange(of: session.editor.selection.caret) { followCaret() }
    }

    // MARK: Choosing

    private var header: some View {
        HStack(spacing: 6) {
            Menu(name) {
                Button("None") { template.choose(nil) }
                ForEach(groups, id: \.name) { group in
                    if group.name.isEmpty {
                        choices(group.templates)
                    } else {
                        Menu(group.name) { choices(group.templates) }
                    }
                }
                Divider()
                Button("Reload Templates") { Task { await reload() } }
                Button("Open Templates Folder") { store.showUserFolder() }
            }
            if template.isRunning {
                ProgressView().controlSize(.small)
                Button("Stop", systemImage: "stop.circle") { template.stop() }.labelStyle(.iconOnly).buttonStyle(.plain)
            }
            Menu("More", systemImage: "ellipsis.circle") {
                Button("Start at Selection") {
                    template.anchor = session.editor.selection.bounds.lowerBound
                    template.run()
                }
                Button("Start at Beginning") {
                    template.anchor = 0
                    template.run()
                }
                .disabled(template.anchor == 0)
                Divider()
                Button("Copy All as Text") { copy(template.result?.text ?? "") }.disabled(template.result == nil)
            }
            .labelStyle(.iconOnly)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private func choices(_ templates: [Template]) -> some View {
        ForEach(templates) { choice in
            Toggle(
                choice.name,
                isOn: Binding {
                    template.id == choice.id
                } set: { _ in
                    template.choose(choice.id)
                })
        }
    }

    private var name: String {
        template.id.flatMap { store.library[$0]?.name } ?? String(localized: "Choose a Template")
    }

    private var groups: [(name: String, templates: [Template])] {
        Dictionary(grouping: store.library.templates) {
            $0.id.split(separator: "/").dropLast().joined(separator: " – ")
        }
        .map { (name: $0.key, templates: $0.value) }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func reload() async {
        await store.reload()
        template.run()
    }

    // MARK: The tree

    @ViewBuilder private var content: some View {
        if let result = template.result {
            ScrollViewReader { proxy in
                List(selection: $template.selection) {
                    if template.filter.isEmpty {
                        TreeRows(nodes: result.root.children, expanded: $expanded)
                    } else {
                        ForEach(matches(in: result.root)) { NodeRow(node: $0) }
                    }
                }
                .listStyle(.inset)
                .environment(\.defaultMinListRowHeight, 20)
                .focused($isListFocused)
                .contextMenu(forSelectionType: TemplateNode.ID.self) { _ in
                    Button("Select Bytes") { goToSelected() }
                    Divider()
                    Button("Copy Value") { copy(template.selected?.value ?? "") }
                    Button("Copy as Text") { copy(template.selected?.text() ?? "") }
                    Button("Add Bookmark") { bookmarkSelected() }
                } primaryAction: { _ in
                    goToSelected()
                }
                .onKeyPress(.space) {
                    goToSelected()
                    return .handled
                }
                .onCopyCommand { [NSItemProvider(object: (template.selected?.value ?? "") as NSString)] }
                .onChange(of: template.selection) {
                    if isListFocused {
                        if let node = template.selected { session.view?.reveal(node.range) }
                    } else if let selection = template.selection {
                        proxy.scrollTo(selection)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { filterField }
        } else if template.id == nil {
            ContentUnavailableView {
                Label("No Template", systemImage: "list.bullet.indent")
            } description: {
                Text("A template explains the bytes of a kind of file, such as PNG or ZIP. Choose one above.")
            }
        }
    }

    private var filterField: some View {
        HStack(spacing: 4) {
            Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary)
            TextField("Filter", text: $template.filter).textFieldStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func matches(in node: TemplateNode) -> [TemplateNode] {
        node.children.flatMap { child in
            let isMatch = "\(child.label) \(child.value)".localizedCaseInsensitiveContains(template.filter)
            return (isMatch ? [child] : []) + matches(in: child)
        }
    }

    /// Everything is open except what the template wants closed, and lists that nobody could read anyway.
    private var expandedAtFirst: Set<TemplateNode.ID> {
        func open(_ node: TemplateNode) -> [TemplateNode.ID] {
            guard node.isSection, !node.isCollapsed, node.children.count <= 200 else { return [] }
            return [node.id] + node.children.flatMap(open)
        }
        return Set((template.result?.root.children ?? []).flatMap(open))
    }

    /// Selects the smallest field around the caret.
    private func followCaret() {
        guard !isListFocused, let path = template.result?.root.path(to: session.editor.selection.caret),
            let last = path.last
        else { return }
        expanded.formUnion(path.dropLast().map(\.id))
        template.selection = last.id
    }

    // MARK: Commands

    private func goToSelected() {
        guard let node = template.selected else { return }
        session.editor.select(node.range)
        session.view?.reveal(node.range, isEmphasized: true)
    }

    private func bookmarkSelected() {
        guard let node = template.selected, !node.range.isEmpty else { return }
        session.editor.select(node.range)
        session.editor.addBookmark(label: node.label, named: String(localized: "Add Bookmark"))
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// The rows of a tree, each section with its own.
private struct TreeRows: View {
    let nodes: [TemplateNode]
    @Binding var expanded: Set<TemplateNode.ID>

    var body: some View {
        ForEach(nodes) { node in
            if node.children.isEmpty {
                NodeRow(node: node)
            } else {
                DisclosureGroup(isExpanded: isExpanded(node)) {
                    TreeRows(nodes: node.children, expanded: $expanded)
                } label: {
                    NodeRow(node: node)
                }
            }
        }
    }

    private func isExpanded(_ node: TemplateNode) -> Binding<Bool> {
        Binding {
            expanded.contains(node.id)
        } set: { isOpen in
            if isOpen { expanded.insert(node.id) } else { expanded.remove(node.id) }
        }
    }
}

private struct NodeRow: View {
    let node: TemplateNode

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(node.label).fontWeight(node.isSection ? .medium : .regular).lineLimit(1)
            Spacer(minLength: 8)
            if !node.value.isEmpty {
                Text(node.value).font(.callout.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(
                    .middle)
            }
        }
        .help(help)
        .listRowBackground(node.tint.map { Color($0.color).opacity(0.18) })
        .tag(node.id)
    }

    private var help: String {
        let end = max(node.range.upperBound - 1, node.range.lowerBound)
        let place = "0x\(String(node.range.lowerBound, radix: 16))–0x\(String(end, radix: 16))"
        return [node.label, node.value, place].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

/// What the template printed, and why it stopped if it did.
private struct MessagesView: View {
    let result: TemplateResult

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if let problem = result.problem {
                    if problem.isNotApplicable {
                        Label("This template is for another kind of file.", systemImage: "info.circle")
                    } else {
                        Label(problem.message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        Text(problem.trace).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                }
                ForEach(Array(result.log.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption.monospaced())
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
        .frame(maxHeight: 110)
    }
}
