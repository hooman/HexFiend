import HexFiendCore
import HexFiendModels
import TestSupport
import Testing

@Suite struct DistinctNameTests {
    @Test func `counts from the second on`() {
        var names: [String] = []
        for _ in 1...3 { names.append(distinctName("Bookmark", among: names)) }
        #expect(names == ["Bookmark", "Bookmark 2", "Bookmark 3"])
        #expect(distinctName("Header", among: names) == "Header")
    }

    @Test func `uses the first number that is free`() {
        #expect(distinctName("Bookmark", among: ["Bookmark", "Header", "Bookmark 3"]) == "Bookmark 2")
        #expect(distinctName("Bookmark", among: ["Bookmark 2"]) == "Bookmark")
        #expect(distinctName("Bookmark", among: ["Bookmark", "bookmark 2", "Bookmark 02"]) == "Bookmark 2")
    }

    @Test func `names a bookmark so that the list shows it once`() {
        let editor = HexEditor(ByteRope("0123456789".utf8))
        func add(_ wanted: String = "") {
            editor.addBookmark(label: editor.newBookmarkName(wanted, usual: "Bookmark"), named: "")
        }
        // Without a name, as the app made them until now. The list shows “Bookmark” for it.
        editor.addBookmark(named: "")
        for wanted in ["", "", "size", "size"] { add(wanted) }
        #expect(editor.bookmarks.map(\.label) == ["", "Bookmark 2", "Bookmark 3", "size", "size 2"])
        editor.setBookmarks(editor.bookmarks.filter { $0.label != "Bookmark 2" }, named: "")
        add()
        #expect(editor.bookmarks.last?.label == "Bookmark 2")
    }

    @Test func `names a bookmark after its number`() {
        let editor = HexEditor(ByteRope("0123456789".utf8))
        func add() -> String {
            editor.addBookmark(label: editor.newBookmarkName(usual: "Bookmark"), named: "").label
        }
        func rename(_ index: Int, to name: String) {
            var bookmarks = editor.bookmarks
            bookmarks[index].label = name
            editor.setBookmarks(bookmarks, named: "")
        }
        #expect([add(), add()] == ["Bookmark", "Bookmark 2"])
        rename(0, to: "Header")
        #expect(add() == "Bookmark 3")
        rename(1, to: "Bookmark 4")
        #expect(add() == "Bookmark 5")
        #expect(editor.bookmarks.map(\.number) == [1, 2, 3, 4])
    }

    @Test func `never repeats a name, whatever comes and goes`() {
        var random = SeededGenerator(seed: 17)
        var names: [String] = []
        for _ in 0..<2_000 {
            if names.count > 20, Bool.random(using: &random) {
                names.remove(at: .random(in: names.indices, using: &random))
            } else {
                // Some already end with a number.
                let wanted = ["Bookmark", "Bookmark 2", "size", ""].randomElement(using: &random) ?? ""
                names.append(distinctName(wanted, among: names))
            }
            #expect(Set(names).count == names.count)
        }
    }
}
