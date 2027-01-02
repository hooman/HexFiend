import HexFiend
import HexFiendModels
import SwiftUI

/// Lists the bookmarks. They have a number, a name, a colour and an extent, and edits move them along.
struct BookmarksPanel: View {
    let session: Session
    @Bindable private var settings = Settings.shared
    @State private var selected: Bookmark.ID?

    var body: some View {
        let bookmarks = settings.bookmarkOrder.sorted(
            session.editor.bookmarks, usual: String(localized: "Bookmark"))
        VStack(spacing: 0) {
            if bookmarks.isEmpty {
                ContentUnavailableView {
                    Label("No Bookmarks", systemImage: "bookmark")
                } description: {
                    Text("Select some bytes and press ⌘D to mark them.")
                }
            } else {
                ScrollViewReader { list in
                    List(bookmarks, selection: $selected) { bookmark in
                        BookmarkRow(session: session, bookmark: bookmark)
                            .contextMenu { menu(for: bookmark) }
                    }
                    .listStyle(.inset)
                    .onDeleteCommand { if selected != nil { remove(selected) } }
                    .onChange(of: selected) {
                        guard let bookmark = bookmarks.first(where: { $0.id == selected }) else { return }
                        session.editor.select(bookmark.range)
                        session.view?.reveal(bookmark.range, isEmphasized: true)
                    }
                    // The selected one may be far away now.
                    .onChange(of: settings.bookmarkOrder) { if let selected { list.scrollTo(selected) } }
                }
            }
            Divider()
            HStack {
                Button("Add", systemImage: "plus") { session.addBookmark() }
                Button("Remove", systemImage: "minus") { remove(selected) }.disabled(selected == nil)
                Spacer()
                Menu("Sort By", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort By", selection: $settings.bookmarkOrder) {
                        ForEach(BookmarkOrder.allCases, id: \.self) { Text(String(localized: $0.title)).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                .fixedSize()
                .help("Choose the order of the list")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .padding(8)
        }
    }

    @ViewBuilder private func menu(for bookmark: Bookmark) -> some View {
        Picker("Color", selection: session.binding(bookmark, \.tint)) {
            ForEach(Bookmark.Tint.allCases, id: \.self) { tint in
                Label(tint.title, systemImage: "circle.fill").tint(Color(tint.color)).tag(tint)
            }
        }
        Button("Remove") { remove(bookmark.id) }
    }

    private func remove(_ id: Bookmark.ID?) {
        session.editor.setBookmarks(
            session.editor.bookmarks.filter { $0.id != id }, named: String(localized: "Remove Bookmark"))
        selected = nil
    }
}

private struct BookmarkRow: View {
    let session: Session
    let bookmark: Bookmark
    @State private var label = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack {
            Text(bookmark.number, format: .number.grouping(.never))
                .font(.caption.bold()).monospacedDigit()
                .foregroundStyle(Color(bookmark.tint.textColor))
                .padding(.horizontal, 5)
                .frame(minWidth: 18, minHeight: 18)
                .background(Color(bookmark.tint.color), in: .capsule)
            TextField("Name", text: $label, prompt: Text("Bookmark")).textFieldStyle(.plain)
                .focused($isEditing)
                .onSubmit(commit)
            Spacer()
            Text(session.style.text(forOffset: bookmark.range.lowerBound))
                .font(.callout.monospaced()).foregroundStyle(.secondary)
        }
        .onChange(of: bookmark.label, initial: true) { label = bookmark.label }
        // Clicking somewhere else keeps the name, too. The field shows it, so it had better be true.
        .onChange(of: isEditing) { if !isEditing { commit() } }
    }

    private func commit() {
        if label != bookmark.label { session.binding(bookmark, \.label).wrappedValue = label }
    }
}

extension Session {
    /// Marks the selected bytes, or the one after the caret.
    func addBookmark() {
        guard editor.count > 0 else { return NSSound.beep() }
        if editor.selection.isCaret {
            let start = min(editor.selection.caret, editor.count - 1)
            editor.select(start..<start + 1)
        }
        editor.addBookmark(label: bookmarkName(), named: String(localized: "Add Bookmark"))
        show(.bookmarks)
    }

    /// What to call a new bookmark, so that it can be told from the others.
    func bookmarkName(_ wanted: String = "") -> String {
        editor.newBookmarkName(wanted, usual: String(localized: "Bookmark"))
    }

    /// A property of a bookmark, to change it in a control.
    func binding<Value>(_ bookmark: Bookmark, _ property: WritableKeyPath<Bookmark, Value>) -> Binding<Value> {
        Binding {
            bookmark[keyPath: property]
        } set: { [editor] value in
            var bookmarks = editor.bookmarks
            guard let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) else { return }
            bookmarks[index][keyPath: property] = value
            editor.setBookmarks(bookmarks, named: String(localized: "Change Bookmark"))
        }
    }
}

extension BookmarkOrder {
    var title: String.LocalizationValue {
        switch self {
        case .offset: "Offset"
        case .number: "Number"
        case .name: "Name"
        }
    }
}

extension Bookmark.Tint {
    fileprivate var title: LocalizedStringKey {
        switch self {
        case .yellow: "Yellow"
        case .green: "Green"
        case .blue: "Blue"
        case .purple: "Purple"
        case .pink: "Pink"
        case .orange: "Orange"
        }
    }
}
