import AppKit
import HexFiendCore
import Testing

@testable import HexFiend

@Suite struct CalloutTests {
    private let room = NSRect(x: 80, y: 0, width: 600, height: 400)

    private func callout(x: CGFloat, y: CGFloat, index: Int = 0) -> Callout {
        Callout(for: NSRect(x: x, y: y, width: 14, height: 16), in: room, lineHeight: 16, index: index)
    }

    @Test func `points at its byte from wherever there is room`() {
        for (x, y, isLeft, isAbove) in [
            (200.0, 200.0, true, true), (80, 200, false, true), (200, 4, true, false), (80, 4, false, false),
        ] {
            let callout = callout(x: x, y: y)
            let cell = NSRect(x: x, y: y, width: 14, height: 16)
            #expect(cell.contains(callout.tip), "\(cell)")
            #expect(room.contains(callout.frame), "\(cell)")
            #expect((callout.center.x < callout.tip.x) == isLeft && (callout.center.y < callout.tip.y) == isAbove)
            // The number itself never covers the byte that it is about.
            #expect(!cell.insetBy(dx: 2, dy: 4).contains(callout.center))
        }
    }

    @Test func `puts several flags for one byte side by side`() {
        let callouts = (0..<4).map { callout(x: 300, y: 200, index: $0) }
        #expect(Set(callouts.map(\.tip.x)).count == 1)
        for (one, next) in zip(callouts, callouts.dropFirst()) {
            #expect(one.center.x - next.center.x == one.radius * 2 && one.center.y == next.center.y)
        }
    }

    @Test func `finds the flags on screen`() {
        let (view, _) = makeView(ByteRope(repeating: 7, count: 16_000))
        for start in [3, 3, 40, 8_000] {
            view.editor.select(start..<start + 2)
            view.editor.addBookmark(named: "")
        }
        func numbers() -> [Int] {
            let layout = view.hexLayout
            return view.callouts(layout, rows: layout.rows(from: view.origin.y, height: view.bounds.height))
                .map(\.bookmark.number)
        }
        #expect(numbers() == [1, 2, 3])
        view.scroll(toOffset: 8_000)
        #expect(numbers() == [4])
        // The bytes as text are enough to point at; without any bytes there is nothing.
        (view.style.showsHex, view.style.showsText) = (false, true)
        #expect(numbers() == [4])
        view.style.showsText = false
        #expect(numbers() == [])
    }

    @Test func `says the name where somebody points at a flag or a dot`() throws {
        let (view, _) = makeView(ByteRope(repeating: 7, count: 16_000))
        for (start, name) in [(35, "Header"), (35, ""), (40, "Size"), (8_000, "Far away")] {
            view.editor.select(start..<start + 2)
            view.editor.addBookmark(label: name, named: "")
        }
        func names(at place: NSPoint) -> [String] {
            view.bookmarkNames(view.hexLayout).filter { $0.place.contains(place) }.map(\.names)
        }
        let layout = view.hexLayout
        for (bookmark, callout) in view.callouts(layout, rows: 0..<10) {
            #expect(names(at: callout.center) == [["Header", "Bookmark 2", "Size"][bookmark.number - 1]])
        }
        let dot = view.bookmarkDot(layout, row: 2)
        #expect(names(at: NSPoint(x: dot.midX, y: dot.midY)) == ["Header\nBookmark 2\nSize"])
        // Not on the bytes themselves, and not in lines without a bookmark.
        #expect(names(at: NSPoint(x: layout.x(of: 40, in: .hex) + 5, y: layout.y(ofRow: 2) + 8)) == [])
        #expect(names(at: NSPoint(x: dot.midX, y: dot.midY + 2 * view.metrics.lineHeight)) == [])

        view.style.showsCallouts = false
        #expect(view.bookmarkNames(view.hexLayout).map(\.names) == ["Header\nBookmark 2\nSize"])
        view.scroll(toOffset: 8_000)
        #expect(view.bookmarkNames(view.hexLayout).map(\.names) == ["Far away"])
        view.style.showsOffsets = false
        #expect(view.bookmarkNames(view.hexLayout).isEmpty)
    }

    @Test func `shortens names that somebody made too long`() throws {
        let (view, _) = makeView(ByteRope(repeating: 7, count: 160))
        view.editor.select(20..<22)
        view.editor.addBookmark(label: String(repeating: "x", count: 1_000_000), named: "")
        #expect(view.bookmarkNames(view.hexLayout).allSatisfy { $0.names.count == 201 })
    }

    @Test func `draws the flags unless they are switched off`() throws {
        let (view, _) = makeView(ByteRope(repeating: 7, count: 160))
        func picture() throws -> Data {
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            return try #require(image.tiffRepresentation)
        }
        let empty = try (
            picture(),
            {
                view.style.showsCallouts = false
                return try picture()
            }()
        )
        #expect(empty.0 == empty.1)
        view.editor.select(40..<42)
        view.editor.addBookmark(named: "")
        let without = try picture()
        view.style.showsCallouts = true
        #expect(try picture() != without)
    }

    @Test func `has numbers that can be read on every colour`() throws {
        for name in [
            NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
        ] {
            let appearance = try #require(NSAppearance(named: name))
            for tint in Bookmark.Tint.allCases {
                var (text, color) = (CGFloat(0), CGFloat(0))
                appearance.performAsCurrentDrawingAppearance {
                    text = tint.textColor.usingColorSpace(.sRGB)?.luminance ?? 0
                    color = tint.color.usingColorSpace(.sRGB)?.luminance ?? 0
                }
                let contrast = (max(text, color) + 0.05) / (min(text, color) + 0.05)
                #expect(contrast >= 4.5, "\(tint) in \(name.rawValue): \(contrast)")
            }
        }
    }
}
