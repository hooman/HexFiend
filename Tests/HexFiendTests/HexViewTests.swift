import AppKit
import HexFiend
import Testing

@testable import HexFiend

@Suite struct HexViewTests {
    @Test func `moves the caret with the standard key bindings`() {
        let (view, _) = makeView(ByteRope(repeating: 0, count: 100))
        view.press("moveRight", "moveDown")
        #expect(view.editor.selection.caret == 17)
        view.press("moveToEndOfLine")
        #expect(view.editor.selection.caret == 32)
        view.press("moveUpAndModifySelection")
        #expect(view.editor.selection.bounds == 16..<32)
        view.press("moveToEndOfDocument", "moveWordLeft")
        #expect(view.editor.selection.caret == 96)
        view.press("moveToBeginningOfDocument", "moveLeft")
        #expect(view.editor.selection.caret == 0)
    }

    @Test func `types in both columns`() throws {
        let (view, _) = makeView([])
        view.type("4a4")
        #expect(try view.editor.contents.read(0..<2) == [0x4A, 0x40])
        view.type("b")
        view.press("insertTab")
        view.type("Hi")
        #expect(try view.editor.contents.read(0..<4) == [0x4A, 0x4B, 0x48, 0x69])
        view.press("deleteBackward")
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
        view.press("deleteBackward")
        view.cut(nil)
        #expect(view.editor.count == 3)
    }

    @Test(arguments: [100_000, 1 << 32, 1 << 42]) func `scrolls to the end of a file of any size`(count: Int) {
        let (view, _) = makeView(ByteRope(repeating: 7, count: count))
        #expect(view.visibleRange.lowerBound == 0)
        view.press("moveToEndOfDocument")
        #expect(view.visibleRange.upperBound == count)
        #expect(view.visibleRange.count > 100)
        view.scroll(toOffset: count / 2)
        #expect(view.visibleRange.lowerBound == count / 2)
    }

    @Test func `returns to the same place when the width does`() {
        let (view, _) = makeView(ByteRope(repeating: 7, count: 100_000))
        view.style.columns = .automatic
        func resize(_ widths: [CGFloat]) -> [Int] {
            widths.map { width in
                view.setFrameSize(NSSize(width: width, height: 400))
                return view.columns
            }
        }
        let usual = resize([700])
        for start in [1003.0, 20_001.5] {
            view.scroll(toY: start)
            let bytes = view.visibleRange
            #expect(Set(resize([500, 1000, 400, 1500]) + usual).count == 4)
            #expect(view.visibleRange.contains(bytes.lowerBound))
            #expect(resize([700]) == usual)
            #expect(view.origin.y == start && view.visibleRange == bytes)
        }
        // Somebody scrolls in between: now that place counts.
        _ = resize([500])
        view.scroll(toY: 3000)
        let top = view.visibleRange.lowerBound
        _ = resize([1000, 400, 700])
        #expect(view.visibleRange.contains(top))
        // A larger font makes lines shorter, and then a window can make room for them again.
        view.style.fontSize = 24
        _ = resize([1400])
        #expect(view.visibleRange.contains(top))
    }

    @Test func `can hold its columns while the width changes`() {
        let (view, _) = makeView(ByteRope(repeating: 7, count: 100_000))
        view.style.columns = .automatic
        view.setFrameSize(NSSize(width: 1500, height: 400))
        let usual = view.columns
        view.scroll(toOffset: usual * 101)
        let bytes = view.visibleRange
        view.heldColumns = usual - 16
        for width in [1400.0, 400, 1500] {
            view.setFrameSize(NSSize(width: width, height: 400))
            #expect(view.columns == usual - 16 && view.visibleRange.contains(bytes.lowerBound))
        }
        #expect(view.columns(forWidth: 1500) == usual)
        view.style.columns = .fixed(usual + 1)
        #expect(view.columns == usual + 1)
        view.style.columns = .automatic
        view.heldColumns = nil
        #expect(view.columns == usual && view.visibleRange.contains(bytes.lowerBound))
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
        view.type("Hi")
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
