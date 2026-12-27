public import HexFiendCore
public import SwiftUI

/// The hex view for SwiftUI.
///
/// ```swift
/// struct ContentView: View {
///     @State private var editor = HexEditor(ByteRope("Hello".utf8))
///
///     var body: some View {
///         HexEditorView(editor)
///             .hexStyle { $0.columns = .fixed(16) }
///     }
/// }
/// ```
///
/// Undo works through the `undoManager` of the environment, without anything to set up.
public struct HexEditorView: NSViewRepresentable {
    private let editor: HexEditor
    private let highlights: [Highlights]
    private let revealed: Range<Int>?
    @Environment(\.hexStyle) private var style
    @Environment(\.undoManager) private var undoManager

    /// Shows the contents of an editor.
    ///
    /// - Parameters:
    ///   - editor: What to show and edit. Keep it in a `@State` property or in your model.
    ///   - highlights: Marks to draw behind the bytes; later ones go on top.
    ///   - revealed: Bytes to scroll to, as far as needed. This happens once, whenever the value changes; afterwards, people
    ///     can scroll away. `nil` leaves the position alone.
    public init(_ editor: HexEditor, highlights: [Highlights] = [], revealing revealed: Range<Int>? = nil) {
        self.editor = editor
        self.highlights = highlights
        self.revealed = revealed
    }

    public func makeNSView(context: Context) -> HexView {
        let view = HexView(editor: editor)
        view.style = style
        return view
    }

    public func updateNSView(_ view: HexView, context: Context) {
        view.editor = editor
        view.style = style
        view.highlights = highlights
        context.coordinator.record(editor, with: undoManager)
        context.coordinator.reveal(revealed, in: view)
    }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public static func dismantleNSView(_ view: HexView, coordinator: Coordinator) { coordinator.stop() }

    /// Remembers what SwiftUI has told the view, for as long as the view exists.
    public final class Coordinator {
        private var editor: HexEditor?
        private weak var undoManager: UndoManager?
        private var revealed: Range<Int>?

        /// Scrolls to some bytes if they are others than last time.
        func reveal(_ range: Range<Int>?, in view: HexView) {
            guard range != revealed else { return }
            revealed = range
            if let range { view.reveal(range) }
        }

        /// Connects the editor to the undo manager of the environment.
        ///
        /// The environment has none before the view is in a window, so this waits for one.
        func record(_ editor: HexEditor, with undoManager: UndoManager?) {
            guard editor !== self.editor || undoManager !== self.undoManager else { return }
            stop()
            // Someone who watches the edits already has plans for them.
            guard let undoManager, editor.onChange == nil else { return }
            (self.editor, self.undoManager) = (editor, undoManager)
            editor.recordUndo(with: undoManager)
        }

        func stop() {
            guard let editor else { return }
            // The undo manager does not keep its targets alive, and it lives as long as the window.
            undoManager?.removeAllActions(withTarget: editor)
            editor.onChange = nil
            (self.editor, undoManager) = (nil, nil)
        }
    }
}

extension EnvironmentValues {
    /// How hex views show their bytes.
    @Entry public var hexStyle = HexStyle()
}

extension View {
    /// Sets how the hex views in this view show their bytes.
    public func hexStyle(_ style: HexStyle) -> some View { environment(\.hexStyle, style) }

    /// Changes how the hex views in this view show their bytes, starting from the style around it.
    public func hexStyle(_ change: @escaping (inout HexStyle) -> Void) -> some View {
        transformEnvironment(\.hexStyle, transform: change)
    }
}
