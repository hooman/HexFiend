import Foundation
import HexFiendCore
import TestSupport
import Testing

@MainActor
struct EditorTests {
    private func editor(_ text: String = "", mode: HexEditor.Mode = .insert) -> HexEditor {
        HexEditor(ByteRope(text.utf8), mode: mode)
    }

    private func text(_ editor: HexEditor) throws -> String {
        String(decoding: try editor.contents.bytes, as: UTF8.self)
    }

    @Test func `two digits make a byte`() throws {
        let editor = editor()
        editor.type(hexDigit: 0xD, named: "Typing")
        #expect(try editor.contents.bytes == [0xD0])
        #expect(editor.pendingDigit)
        editor.type(hexDigit: 0xE, named: "Typing")
        editor.type(hexDigit: 0x1, named: "Typing")
        #expect(try editor.contents.bytes == [0xDE, 0x10])
        #expect(editor.selection.caret == 1)
    }

    @Test func `overwriting never changes the length`() throws {
        let editor = editor("abc", mode: .overwrite)
        editor.select(2..<2)
        editor.type(hexDigit: 4, named: "Typing")
        editor.type(hexDigit: 1, named: "Typing")
        editor.type(hexDigit: 4, named: "Typing")  // past the end: nothing to overwrite
        #expect(try text(editor) == "abA")
        editor.select(1..<1)
        editor.replaceSelection(with: ByteRope("XYZ".utf8), named: "Paste")
        #expect(try text(editor) == "aXY")
        editor.delete(named: "Delete")
        editor.replace(0..<1, with: ByteRope("12".utf8), named: "Replace")
        #expect(try text(editor) == "aXY")
    }

    @Test func `read-only means read-only`() throws {
        let editor = editor("abc", mode: .readOnly)
        editor.selectAll()
        editor.type([65], named: "Typing")
        editor.type(hexDigit: 1, named: "Typing")
        editor.delete(named: "Delete")
        editor.fillSelection(with: [0], named: "Fill")
        editor.replaceSelection(with: [], named: "Cut")
        editor.replaceContents(with: [], named: "Replace All")
        #expect(try text(editor) == "abc")
    }

    @Test func `deleting several ranges at once`() throws {
        let editor = editor("0123456789")
        var selection = Selection(1..<3)
        selection.add(5..<8)
        editor.select(selection)
        #expect(editor.selection.count == 5)
        editor.delete(named: "Delete")
        #expect(try text(editor) == "03489")
        #expect(editor.selection == Selection(caret: 1))
        editor.delete(.forward, named: "Delete")
        editor.delete(.backward, named: "Delete")
        #expect(try text(editor) == "489")
    }

    @Test func `undo is putting the old state back`() throws {
        let editor = editor("abc")
        var changes: [HexEditor.Change] = []
        editor.onChange = { changes.append($0) }
        editor.select(3..<3)
        editor.type([100], named: "Typing")
        editor.type([101], named: "Typing")
        editor.select(0..<1)
        editor.type([65], named: "Typing")
        #expect(changes.map(\.continuesPrevious) == [false, true, false])
        #expect(try text(editor) == "Abcde")
        editor.restore(changes[2].before, named: "Typing")
        editor.restore(changes[0].before, named: "Typing")
        #expect(try text(editor) == "abc")
        #expect(changes.count == 5)
    }

    @Test func `the caret stops at both ends`() {
        let editor = editor("abc")
        editor.moveCaret(by: -5)
        #expect(editor.selection.caret == 0)
        editor.moveCaret(by: .max)
        #expect(editor.selection.caret == 3)
        editor.moveCaret(by: -2, extending: true)
        #expect(editor.selection.bounds == 1..<3)
        editor.moveCaret(by: -1)
        #expect(editor.selection == Selection(caret: 1))
    }

    @Test func `going too far leads to the end, also from a selection`() {
        let editor = editor("Hello")
        for extending in [false, true] {
            editor.select(1..<3)
            editor.moveCaret(by: .max, extending: extending)
            #expect(editor.selection.caret == 5)
            editor.select(1..<3)
            editor.moveCaret(by: .min, extending: extending)
            #expect(editor.selection.caret == 0)
        }
    }

    @Test func `backspace takes back the digit just typed`() throws {
        let editor = editor("AB")
        editor.select(1..<1)
        editor.type(hexDigit: 4, named: "")
        #expect(try editor.contents.bytes == [0x41, 0x40, 0x42])
        editor.delete(named: "")
        #expect(try text(editor) == "AB")
        #expect(editor.selection == Selection(caret: 1))
    }

    @Test func `bookmarks keep their place`() {
        let editor = editor("0123456789")
        editor.select(4..<6)
        editor.addBookmark(label: "middle", tint: .blue, named: "Add Bookmark")
        func replace(_ range: Range<Int>, _ count: Int) -> [Range<Int>] {
            let before = editor.state
            defer { editor.restore(before, named: "") }
            editor.replace(range, with: ByteRope(repeating: 0, count: count), named: "")
            return editor.bookmarks.map(\.range)
        }
        #expect(replace(0..<0, 2) == [6..<8])
        #expect(replace(4..<4, 1) == [5..<7])
        #expect(replace(5..<5, 3) == [4..<9])
        #expect(replace(6..<6, 3) == [4..<6])
        #expect(replace(0..<2, 0) == [2..<4])
        #expect(replace(3..<5, 1) == [4..<5])
        #expect(replace(5..<8, 0) == [4..<5])
        #expect(replace(4..<6, 2) == [4..<6])
        #expect(replace(3..<7, 0) == [])
    }

    @Test func `fills with several bytes over and over`() throws {
        let editor = HexEditor(ByteRope(repeating: 0, count: 1 << 40))
        editor.select(1..<(1 << 39))
        editor.fillSelection(with: [1, 2, 3], named: "Fill")
        #expect(editor.count == 1 << 40)
        #expect(try editor.contents.read(0..<6) == [0, 1, 2, 3, 1, 2])
        #expect(try editor.contents.read((1 << 39) - 1..<(1 << 39) + 1) == [UInt8(((1 << 39) - 2) % 3 + 1), 0])
    }

    @Test func `starts a new undo step after saving`() {
        let editor = HexEditor([])
        var steps = 0
        editor.onChange = { steps += $0.continuesPrevious ? 0 : 1 }
        editor.type([1], named: "Typing")
        editor.type([2], named: "Typing")
        #expect(steps == 1)
        editor.rebase(onto: [1, 2])
        editor.type([3], named: "Typing")
        #expect(steps == 2)
    }

    @Test func `undoing a bookmark leaves what was typed after it`() throws {
        let editor = editor()
        var past: [HexEditor.State] = []
        editor.onChange = { if !$0.continuesPrevious { past.append($0.before) } }
        editor.type([65], named: "Typing")
        editor.addBookmark(named: "Add Bookmark")
        editor.type([66], named: "Typing")
        #expect(past.count == 3)
        editor.restore(try #require(past.last), named: "")
        #expect(try text(editor) == "A" && editor.bookmarks.count == 1)
    }

    @Test func `pastes over what is selected`() throws {
        let editor = editor("0123456789")
        editor.select(2..<5)
        editor.replaceSelection(with: ByteRope("ab".utf8), named: "Paste")
        #expect(try text(editor) == "01ab56789")
        #expect(editor.selection == Selection(caret: 4))
        editor.mode = .overwrite
        editor.replaceSelection(with: ByteRope("cdefghij".utf8), named: "Paste")
        #expect(try text(editor) == "01abcdefg")
    }

    @Test func `bookmarks stay inside the document`() {
        let editor = editor("0123456789")
        let marks = [0..<1, 9..<10, 9..<11, -1..<2].map { Bookmark(range: $0, label: "") }
        editor.setBookmarks(marks, named: "")
        #expect(editor.bookmarks.map(\.range) == [0..<1, 9..<10])
        editor.replaceContents(with: [1, 2, 3], named: "")
        #expect(editor.bookmarks.map(\.range) == [0..<1])
        editor.reset(to: [1], bookmarks: marks)
        #expect(editor.bookmarks.map(\.range) == [0..<1])
        #expect(editor.count == 1)
    }

    @Test func `bookmarks keep their number`() {
        let editor = editor("0123456789")
        func numbers() -> [Int] { editor.bookmarks.map(\.number) }
        for _ in 0..<3 { editor.addBookmark(named: "") }
        #expect(numbers() == [1, 2, 3] && editor.nextBookmarkNumber == 4)
        #expect(editor.bookmarks.map(\.tint) == [.yellow, .green, .blue])
        editor.setBookmarks(editor.bookmarks.filter { $0.number != 2 }, named: "")
        editor.replace(0..<0, with: [0], named: "")
        #expect(numbers() == [1, 3])
        // The free number comes back, and its colour with it.
        #expect(editor.addBookmark(named: "").tint == .green)
        #expect(numbers() == [1, 3, 2])
        // Some without a number, and one twice.
        let same = editor.bookmarks[0]
        editor.setBookmarks([Bookmark(range: 0..<1, label: ""), same, same], named: "")
        #expect(numbers() == [2, 1, 3])
    }

    @Test func `bookmarks survive being written down`() throws {
        let bookmark = Bookmark(range: 3..<9, label: "“Größe”", tint: .blue)
        let data = try JSONEncoder().encode([bookmark])
        let read = try #require(try JSONDecoder().decode([Bookmark].self, from: data).first)
        #expect((read.range, read.label, read.tint) == (3..<9, "“Größe”", .blue))
        // From before there were numbers, and from somebody who changed the file.
        for (number, expected) in [
            "": 0, #","number":7"#: 7, #","number":-7"#: 0, #","number":1e300"#: 0, #","number":"a""#: 0,
        ] {
            let text = "{\"start\":1,\"end\":2,\"label\":\"\",\"tint\":\"pink\"\(number)}"
            #expect(try JSONDecoder().decode(Bookmark.self, from: Data(text.utf8)).number == expected, "\(number)")
        }
        let editor = editor("0123456789")
        editor.addBookmark(named: "")
        let stored = try JSONDecoder().decode([Bookmark].self, from: JSONEncoder().encode(editor.bookmarks))
        #expect(stored.map(\.number) == [1])
        for range in [#""start":5,"end":4"#, #""start":-1,"end":4"#] {
            let text = "{\(range),\"label\":\"\",\"tint\":\"blue\"}"
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(Bookmark.self, from: Data(text.utf8)) }
        }
    }
}
