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
    @Environment(\.hexStyle) private var style
    @Environment(\.undoManager) private var undoManager

    /// Shows the contents of an editor.
    ///
    /// - Parameters:
    ///   - editor: What to show and edit. Keep it in a `@State` property or in your model.
    ///   - highlights: Marks to draw behind the bytes; later ones go on top.
    public init(_ editor: HexEditor, highlights: [Highlights] = []) {
        self.editor = editor
        self.highlights = highlights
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
        // Someone who watches the edits already has plans for them.
        if editor.onChange == nil { editor.recordUndo(with: undoManager) }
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
