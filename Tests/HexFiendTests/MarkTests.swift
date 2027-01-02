import AppKit
import HexFiendCore
import TestSupport
import Testing

@testable import HexFiend

/// The marks that say without a colour what a colour says.
@Suite struct MarkTests {
    /// How much is drawn in the lowest two points of some bytes, where no digit reaches: 0 for nothing, 1 for a line without gaps.
    /// The background doesn't count, whatever its colour: no digit reaches the highest point either.
    private func ink(under range: Range<Int>, in view: HexView, area: HexLayout.Area = .hex) throws -> Double {
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        let scale = Double(image.pixelsWide) / view.bounds.width
        let layout = view.hexLayout
        let row = layout.row(of: range.lowerBound)
        let box = try #require(layout.rectangles(for: range, in: area, rows: row..<row + 1).first)
        func color(_ x: Double, _ y: Double) -> NSColor? {
            image.colorAt(x: Int(x * scale), y: Int((y - view.origin.y) * scale))
        }
        let places = Array(stride(from: box.minX + 0.5, to: box.maxX - 0.5, by: 0.5))
        return Double(places.count { color($0, box.maxY - 1) != color($0, box.minY + 0.5) }) / Double(places.count)
    }

    private func picture(of view: HexView) throws -> Data {
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        return try #require(image.tiffRepresentation)
    }

    private func withFile(_ body: (HexView) throws -> Void) async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "file")
            try Data(repeating: 0x11, count: 64).write(to: file)
            let (view, window) = makeView(try ByteRope(contentsOf: file.path))
            try withExtendedLifetime(window) { try body(view) }
        }
    }

    @Test func `underlines changed bytes, also selected ones`() async throws {
        try await withFile { view in
            let before = try ink(under: 4..<8, in: view)
            #expect(before == 0)
            view.editor.replace(4..<8, with: [1, 2, 3, 4], named: "")
            view.editor.select(20..<20)
            for area in [HexLayout.Area.hex, .text] {
                let (changed, next) = try (
                    ink(under: 4..<8, in: view, area: area), ink(under: 8..<12, in: view, area: area)
                )
                #expect(changed == 1 && next == 0)
            }
            view.style.showsEdits = false
            let off = try ink(under: 4..<8, in: view)
            view.editor.select(0..<12)
            let selected = try ink(under: 4..<8, in: view)
            view.style.showsEdits = true
            let marked = try ink(under: 4..<8, in: view)
            #expect(off == 0 && selected == 0 && marked == 1)
        }
    }

    @Test func `a new document has no lines`() throws {
        let (view, _) = makeView([])
        view.editor.type([1, 2, 3, 4], named: "")
        view.editor.select(0..<0)
        #expect(view.style.showsEdits)
        #expect(try ink(under: 1..<4, in: view) == 0)
    }

    @Test func `a line, dots and a triangle look different`() async throws {
        try await withFile { view in
            @MainActor func ink(_ look: Highlights.Look, _ range: Range<Int>) throws -> Double {
                view.highlights = [Highlights([range], color: .labelColor, look: look)]
                return try self.ink(under: 20..<24, in: view)
            }
            view.editor.select(0..<0)
            let (line, dots) = try (ink(.underline, 20..<24), ink(.dottedUnderline, 20..<24))
            #expect(line == 1 && (0.2...0.8).contains(dots), "\(line), \(dots)")
            let (gap, elsewhere) = try (ink(.gap, 22..<22), ink(.gap, 40..<40))
            #expect((0.02...0.3).contains(gap) && elsewhere == 0, "\(gap), \(elsewhere)")
        }
    }

    @Test func `shows that something is missing at either end`() async throws {
        try await withFile { view in
            @MainActor func picture(_ gaps: [Range<Int>]) throws -> Data {
                view.highlights = [Highlights(gaps, color: .labelColor, look: .gap)]
                return try self.picture(of: view)
            }
            // The end of 64 bytes is at the start of a line that has none.
            let (none, start, end) = try (picture([]), picture([0..<0]), picture([64..<64]))
            #expect(start != none && end != none && start != end)
        }
    }
}
