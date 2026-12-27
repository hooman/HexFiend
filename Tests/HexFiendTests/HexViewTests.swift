import AppKit
import HexFiend
import Testing

@testable import HexFiend

@Suite struct HexViewTests {
    /// A view in a window that is never shown.
    private func makeView(_ contents: ByteRope, mode: HexEditor.Mode = .insert) -> (HexView, NSWindow) {
        let view = HexView(editor: HexEditor(contents, mode: mode))
        view.style.columns = .fixed(16)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.makeFirstResponder(view)
        view.layoutSubtreeIfNeeded()
        return (view, window)
    }

    private func press(_ view: HexView, _ commands: String...) {
        for command in commands { view.doCommand(by: Selector(command + ":")) }
    }

    @Test func `moves the caret with the standard key bindings`() {
        let (view, _) = makeView(ByteRope(repeating: 0, count: 100))
        press(view, "moveRight", "moveDown")
        #expect(view.editor.selection.caret == 17)
        press(view, "moveToEndOfLine")
        #expect(view.editor.selection.caret == 32)
        press(view, "moveUpAndModifySelection")
        #expect(view.editor.selection.bounds == 16..<32)
        press(view, "moveToEndOfDocument", "moveWordLeft")
        #expect(view.editor.selection.caret == 96)
        press(view, "moveToBeginningOfDocument", "moveLeft")
        #expect(view.editor.selection.caret == 0)
    }

    @Test func `types in both columns`() throws {
        let (view, _) = makeView([])
        view.insertText("4a4", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(try view.editor.contents.read(0..<2) == [0x4A, 0x40])
        view.insertText("b", replacementRange: NSRange(location: NSNotFound, length: 0))
        press(view, "insertTab")
        view.insertText("Hi", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(try view.editor.contents.read(0..<4) == [0x4A, 0x4B, 0x48, 0x69])
        press(view, "deleteBackward")
        #expect(view.editor.count == 3)
    }

    @Test func `undoes and redoes`() throws {
        let (view, _) = makeView([1, 2, 3])
        let undo = UndoManager()
        undo.groupsByEvent = false
        view.editor.recordUndo(with: undo)
        view.editor.select(0..<3)
        undo.beginUndoGrouping()
        view.editor.type([9], named: "Typing")
        view.editor.type([8], named: "Typing")
        undo.endUndoGrouping()
        #expect(undo.undoActionName == "Typing")
        undo.undo()
        #expect(try view.editor.contents.read(0..<3) == [1, 2, 3])
        #expect(view.editor.selection.bounds == 0..<3)
        undo.redo()
        #expect(try view.editor.contents.read(0..<2) == [9, 8])
    }

    @Test func `scrolls when SwiftUI asks for other bytes`() {
        let (view, _) = makeView(ByteRope(repeating: 0, count: 100_000))
        let coordinator = HexEditorView.Coordinator()
        coordinator.reveal(50_000..<50_010, in: view)
        #expect(view.visibleRange.contains(50_000))
        view.scroll(toOffset: 0)
        coordinator.reveal(50_000..<50_010, in: view)
        #expect(view.visibleRange.contains(0))
        coordinator.reveal(nil, in: view)
        coordinator.reveal(50_000..<50_010, in: view)
        #expect(view.visibleRange.contains(50_000))
    }

    @Test func `copies and pastes`() throws {
        let (view, _) = makeView([0xDE, 0xAD, 0xBE, 0xEF])
        view.editor.select(0..<2)
        view.copy(nil)
        #expect(NSPasteboard.general.string(forType: .string) == "DE AD")
        view.editor.select(4..<4)
        view.paste(nil)
        #expect(try view.editor.contents.read(0..<6) == [0xDE, 0xAD, 0xBE, 0xEF, 0xDE, 0xAD])
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("0x01, 0x02", forType: .string)
        view.paste(nil)
        #expect(try view.editor.contents.read(6..<8) == [1, 2])
    }

    @Test func `leaves a disk its length`() {
        let (view, _) = makeView([1, 2, 3], mode: .overwrite)
        view.editor.select(0..<1)
        press(view, "deleteBackward")
        view.cut(nil)
        #expect(view.editor.count == 3)
    }

    @Test(arguments: [100_000, 1 << 32, 1 << 42]) func `scrolls to the end of a file of any size`(count: Int) {
        let (view, _) = makeView(ByteRope(repeating: 7, count: count))
        #expect(view.visibleRange.lowerBound == 0)
        press(view, "moveToEndOfDocument")
        #expect(view.visibleRange.upperBound == count)
        #expect(view.visibleRange.count > 100)
        view.scroll(toOffset: count / 2)
        #expect(view.visibleRange.lowerBound == count / 2)
    }

    @Test func `keeps its place when the number of columns changes`() {
        let (view, _) = makeView(ByteRope(repeating: 7, count: 100_000))
        view.scroll(toOffset: 50_000)
        view.style.columns = .fixed(32)
        #expect(view.visibleRange.lowerBound / 32 == 50_000 / 32)
    }

    @Test func `asks for its full height when something else scrolls`() {
        let (view, _) = makeView(ByteRope(repeating: 7, count: 1600))
        view.isScrollable = false
        #expect(view.intrinsicContentSize.height >= 101 * view.metrics.lineHeight)
    }

    @Test func `draws again when the bytes change`() throws {
        let (view, _) = makeView(ByteRope(repeating: 0x11, count: 160))
        let before = try picture(of: view)
        #expect(before == (try picture(of: view)))
        view.editor.replace(0..<1, with: [0x88], named: "")
        #expect(before != (try picture(of: view)))
    }

    private func picture(of view: NSView) throws -> Data {
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        return try #require(image.tiffRepresentation)
    }

    @Test func `types into the text when no digits are shown`() throws {
        let (view, _) = makeView([])
        view.style.showsHex = false
        view.insertText("Hi", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(try view.editor.contents.read(0..<2) == Array("Hi".utf8))
        view.style.showsHex = true
        view.style.showsText = false
        #expect(view.activeColumn == .hex)
    }

    @Test func `reads a style that another version has stored`() throws {
        var style = HexStyle()
        (style.columns, style.byteColors, style.fontName) = (.fixed(24), .kind, "Menlo")
        #expect(try JSONDecoder().decode(HexStyle.self, from: JSONEncoder().encode(style)) == style)
        let other = Data(#"{"fontSize": 15, "byteColors": "plaid", "somethingNew": true}"#.utf8)
        let read = try JSONDecoder().decode(HexStyle.self, from: other)
        #expect(read.fontSize == 15 && read.byteColors == .none && read.showsHex)
    }

    @Test func `undoes in SwiftUI although the undo manager comes late`() {
        let (editor, undoManager) = (HexEditor(ByteRope([1])), UndoManager())
        let coordinator = HexEditorView.Coordinator()
        coordinator.record(editor, with: nil)
        coordinator.record(editor, with: undoManager)
        editor.type([8], named: "Typing")
        undoManager.undo()
        #expect(editor.count == 1)
        editor.type([8], named: "Typing")
        coordinator.stop()
        undoManager.undo()
        #expect(editor.count == 2 && editor.onChange == nil)
    }
}
