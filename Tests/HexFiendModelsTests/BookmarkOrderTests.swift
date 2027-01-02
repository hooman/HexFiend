import HexFiendCore
import HexFiendModels
import TestSupport
import Testing

@Suite struct BookmarkOrderTests {
    /// Bookmarks at some offsets, made in this order, so their numbers are 1, 2, 3 …
    private func made(_ bookmarks: [(offset: Int, name: String)]) -> [Bookmark] {
        let editor = HexEditor(ByteRope(repeating: 0, count: 100))
        for (offset, name) in bookmarks {
            editor.select(offset..<offset + 1)
            editor.addBookmark(label: name, named: "")
        }
        return editor.bookmarks
    }

    @Test(arguments: [
        (BookmarkOrder.offset, ["3 at 5", "1 at 20", "2 at 50"]), (.number, ["1 at 20", "2 at 50", "3 at 5"]),
        (.name, ["2 at 50", "3 at 5", "1 at 20"]),
    ])
    func `three orders`(order: BookmarkOrder, expected: [String]) {
        let bookmarks = made([(20, "size"), (50, "Header"), (5, "length")])
        #expect(order.sorted(bookmarks, usual: "Bookmark").map { "\($0.number) at \($0.range.lowerBound)" } == expected)
    }

    @Test func `names are in the order that people expect`() {
        let names = ["Bookmark 10", "zlib", "Bookmark 2", "bookmark 3", "", "Ähre", "Apfel"]
        let bookmarks = made(names.enumerated().map { ($0.offset, $0.element) })
        #expect(
            BookmarkOrder.name.sorted(bookmarks, usual: "Bookmark").map(\.label)
                == ["Ähre", "Apfel", "", "Bookmark 2", "bookmark 3", "Bookmark 10", "zlib"])
    }

    @Test(arguments: BookmarkOrder.allCases)
    func `the same bookmarks always have the same order`(order: BookmarkOrder) {
        let bookmarks = made([(7, "a"), (3, "a"), (7, "a"), (3, ""), (3, "a")])
        let sorted = order.sorted(bookmarks, usual: "a").map(\.number)
        #expect(sorted == (order == .number ? [1, 2, 3, 4, 5] : [2, 4, 5, 1, 3]))
        #expect(order.sorted(bookmarks.reversed(), usual: "a").map(\.number) == sorted)
    }

    /// They are in people's preferences.
    @Test func `the stored names stay`() {
        #expect(BookmarkOrder.allCases.map(\.rawValue) == ["offset", "number", "name"])
    }
}
