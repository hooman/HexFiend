import HexFiend
import SwiftUI

/// What is in a document window: the bytes in the middle, bars above and below, and the inspector beside them.
struct DocumentView: View {
    @Bindable var session: Session
    private let settings = Settings.shared

    var body: some View {
        HStack(spacing: 0) {
            BytesView(session: session)
            if settings.showsMap {
                Divider()
                MapView(session: session).frame(width: 18)
            }
        }
        .frame(minWidth: 420, minHeight: 240)
        .safeAreaInset(edge: .top, spacing: 0) { bar }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if settings.showsStatus { StatusBar(session: session) }
        }
        .toolbar { editingTools }
        .inspector(isPresented: $session.showsInspector) {
            InspectorView(session: session)
                .inspectorColumnWidth(min: 260, ideal: 320, max: 700)
                // Here rather than with the others, so that it stays above the inspector.
                .toolbar { inspectorTool }
        }
        .animation(.snappy(duration: 0.18), value: session.bar)
        // Another document in this window gets new views, with nothing left of the one before.
        .id(ObjectIdentifier(session))
    }

    @ViewBuilder private var bar: some View {
        switch session.bar {
        case .none: EmptyView()
        case .find, .replace: FindBar(session: session, find: session.find)
        case .jump: JumpBar(session: session)
        }
    }

    @ToolbarContentBuilder private var editingTools: some ToolbarContent {
        ToolbarItem {
            Menu(session.editor.mode.title, systemImage: session.editor.mode.symbol) {
                Picker("Editing", selection: modeSelection) {
                    ForEach(HexEditor.Mode.allCases, id: \.self) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.inline)
            }
            .help("What typing does")
        }
        ToolbarItem {
            Button("Find", systemImage: "magnifyingglass") { session.bar = session.bar == .find ? .none : .find }
                .help("Find bytes or text")
        }
    }

    @ToolbarContentBuilder private var inspectorTool: some ToolbarContent {
        ToolbarSpacer(.flexible)
        ToolbarItem {
            Button("Inspector", systemImage: "sidebar.trailing") { session.showsInspector.toggle() }
                .help("Show what the selected bytes mean")
        }
    }

    private var modeSelection: Binding<HexEditor.Mode> {
        Binding {
            session.editor.mode
        } set: {
            session.editor.mode = $0
        }
    }
}

/// The hex view and its marks. Separate, so that the window around it does not follow every key.
private struct BytesView: View {
    let session: Session

    var body: some View {
        SessionHexView(session: session, style: session.style, highlights: session.highlights)
            .accessibilityIdentifier("bytes")
    }
}

/// The hex view of a session, which also tells the session where it is.
///
/// Not `HexEditorView`, because undo belongs to the document here, and the menu commands need the view.
private struct SessionHexView: NSViewRepresentable {
    let session: Session
    let style: HexStyle
    let highlights: [Highlights]

    func makeNSView(context: Context) -> HexView {
        let view = HexView(editor: session.editor)
        session.view = view
        view.menu = nil
        return view
    }

    func updateNSView(_ view: HexView, context: Context) {
        view.style = style
        view.highlights = highlights
    }
}

extension HexEditor.Mode {
    var title: String {
        switch self {
        case .insert: String(localized: "Insert")
        case .overwrite: String(localized: "Overwrite")
        case .readOnly: String(localized: "Read-Only")
        }
    }

    var symbol: String {
        switch self {
        case .insert: "character.cursor.ibeam"
        case .overwrite: "rectangle.and.pencil.and.ellipsis"
        case .readOnly: "lock"
        }
    }
}
