import HexFiend
import SwiftUI

/// What is in a document window: the bytes in the middle, bars above and below, and the inspector beside them.
struct DocumentView: View {
    @Bindable var session: Session

    /// The bytes and the map, without the inspector.
    static let smallestWidth: CGFloat = 420
    static let inspectorWidths: ClosedRange<CGFloat> = 260...700
    static let usualInspectorWidth: CGFloat = 320
    /// With the line beside it.
    static let mapWidth: CGFloat = 19

    var body: some View {
        HStack(spacing: 0) {
            BytesView(session: session)
            if session.settings.values.showsMap {
                Divider()
                MapView(session: session).frame(width: Self.mapWidth - 1)
            }
        }
        .frame(minWidth: Self.smallestWidth, minHeight: 240)
        .safeAreaInset(edge: .top, spacing: 0) { bar }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if session.settings.values.showsStatus { StatusBar(session: session) }
        }
        .toolbar { editingTools }
        .inspector(isPresented: $session.showsInspector) {
            InspectorView(session: session)
                .inspectorColumnWidth(
                    min: Self.inspectorWidths.lowerBound,
                    ideal: session.look.inspectorWidth,
                    max: Self.inspectorWidths.upperBound
                )
                // Here rather than with the others, so that it stays above the inspector.
                .toolbar { inspectorTool }
        }
        // Nobody sees a tab behind another one. Still on its way, the inspector would hold up the window at a switch.
        .transaction { if session.isBehind { $0.disablesAnimations = true } }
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
        view.style = style
        session.view = view
        view.menu = nil
        return view
    }

    func updateNSView(_ view: HexView, context: Context) {
        view.highlights = highlights
        guard view.style != style else { return }
        // The window follows, so that a line keeps its bytes when the font grows, or gets as many as somebody chose.
        var columns = view.columns
        if case .fixed(let number) = style.columns { columns = number }
        let controller = view.window?.windowController as? DocumentWindowController
        controller?.rememberPlace()
        view.style = style
        // Later, because SwiftUI is still arranging the window.
        Task { controller?.fit(columns: columns) }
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
