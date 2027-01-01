import AppKit
import HexFiend
import HexFiendModels
import HexFiendTemplates

/// Everything that one document window shows and remembers besides the bytes.
///
/// The menu commands change it through ``Document``, the panels directly, and SwiftUI and the hex view follow.
@Observable
final class Session {
    let editor: HexEditor
    let find: FindModel
    let template: TemplateModel

    /// The panels of the inspector.
    enum Panel: String, CaseIterable, Identifiable {
        case data, template, bookmarks, results
        var id: Self { self }
    }

    /// What this document has in common with the other tabs of its window.
    var look = WindowLook()
    var panel: Panel {
        get { look.panel }
        set { look.panel = newValue }
    }
    var showsInspector: Bool {
        get { look.showsInspector }
        set {
            guard newValue != look.showsInspector else { return }
            look.showsInspector = newValue
            (view?.window?.windowController as? DocumentWindowController)?.front
                .makeRoom(for: .inspector, opens: newValue)
        }
    }
    /// The bar above the bytes.
    var bar = Bar.none
    enum Bar { case none, find, replace, jump }

    /// The encoding of this window if it is not the one in the settings.
    var encodingID: String?
    /// The number that offsets begin with, for a part of something larger such as a memory dump.
    ///
    /// At most ``highestFirstOffset`` in either direction, so that adding an offset to it cannot overflow.
    var firstOffset = 0
    static let highestFirstOffset: UInt = 1 << 62
    /// The name of the file, for templates.
    @ObservationIgnored var fileName = ""
    /// The hex view, once there is a window.
    @ObservationIgnored weak var view: HexView?

    init(editor: HexEditor) {
        self.editor = editor
        find = FindModel(editor: editor)
        template = TemplateModel(editor: editor)
    }

    /// How this window shows its bytes.
    var style: HexStyle {
        var style = Settings.shared.style
        if let encodingID { style.encodingID = encodingID }
        style.firstOffset = firstOffset
        return style
    }

    /// The marks to draw behind the bytes.
    var highlights: [Highlights] {
        var highlights: [Highlights] = []
        if showsInspector, panel == .template, let node = template.selected {
            highlights.append(Highlights([node.range], color: .systemTeal.withAlphaComponent(0.3)))
        }
        if bar == .find || bar == .replace, !find.matches.isEmpty {
            highlights.append(Highlights(find.matches, color: .findHighlightColor.withAlphaComponent(0.45)))
        }
        return highlights
    }

    // MARK: Going places

    /// Reads an offset as people write it: `300`, `0x1F`, `end-512`, or `+16` from the caret.
    ///
    /// - Parameters:
    ///   - text: What they wrote.
    ///   - isShown: Whether they had the offsets on screen in mind. Plain numbers are then like those, hexadecimal or
    ///     not. Links and scripts always mean decimal numbers, whatever the settings are.
    func offset(_ text: String, asShown isShown: Bool = false) -> Int? {
        let first = isShown ? firstOffset : 0
        let result = OffsetExpression.evaluate(
            text, here: editor.selection.caret + first, end: editor.count + first,
            defaultsToHex: isShown && style.offsetFormat == .hexadecimal)
        return result.flatMap { (0...editor.count).contains($0 - first) ? $0 - first : nil }
    }

    /// Selects some bytes and shows them.
    func go(to range: Range<Int>) {
        editor.select(range)
        view?.revealSelection()
        focusBytes()
    }

    /// Goes to the next bookmark in a direction, starting over at the other end.
    func goToBookmark(_ direction: HexEditor.Direction) {
        let sorted = editor.bookmarks.sorted { $0.range.lowerBound < $1.range.lowerBound }
        let start = editor.selection.bounds.lowerBound
        let next =
            direction == .forward
            ? sorted.first { $0.range.lowerBound > start } ?? sorted.first
            : sorted.last { $0.range.lowerBound < start } ?? sorted.last
        if let next { go(to: next.range) } else { NSSound.beep() }
    }

    // MARK: Panels and bars

    func show(_ panel: Panel) {
        self.panel = panel
        showsInspector = true
    }

    /// Closes the bar above the bytes and gives the keyboard back to them.
    func closeBar() {
        bar = .none
        focusBytes()
    }

    func focusBytes() {
        guard let view else { return }
        view.window?.makeFirstResponder(view)
    }
}
