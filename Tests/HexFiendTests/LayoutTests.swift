import AppKit
import HexFiend
import HexFiendDomain
import Testing

@testable import HexFiend

@Suite struct LayoutTests {
    private let metrics = HexLayout.Metrics(characterWidth: 7, lineHeight: 16, baseline: 12)

    private func layout(count: Int = 1000, width: CGFloat = 700, _ change: (inout HexStyle) -> Void = { _ in })
        -> HexLayout
    {
        var style = HexStyle()
        change(&style)
        return HexLayout(style: style, metrics: metrics, count: count, availableWidth: width)
    }

    @Test(arguments: Array(stride(from: 60.0, to: 3000, by: 37))) func `fills the width without going over it`(
        width: Double
    ) {
        let fitted = layout(width: width)
        let wider = layout { $0.columns = .fixed(fitted.columns + 8) }
        #expect(fitted.width <= width || fitted.columns == 4)
        #expect(wider.width > width)
        #expect(fitted.columns.isMultiple(of: 4))
    }

    @Test(arguments: [0, 1, 2, 4, 8, 16]) func `finds every byte where it draws it`(group: Int) {
        let layout = layout(count: 100) {
            $0.columns = .fixed(16)
            $0.bytesPerGroup = group
            $0.showsBinary = true
        }
        for area in [HexLayout.Area.hex, .binary, .text] {
            for offset in 0..<100 {
                let rectangle = layout.rectangles(for: offset..<offset + 1, in: area, rows: 0..<layout.rows)[0]
                let middle = CGPoint(x: rectangle.midX, y: rectangle.midY)
                #expect(layout.area(at: middle.x) == area)
                #expect(layout.byte(at: middle, in: area) == offset)
                #expect(layout.gap(at: CGPoint(x: rectangle.minX + 1, y: rectangle.midY), in: area) == offset)
                #expect(layout.gap(at: CGPoint(x: rectangle.maxX - 1, y: rectangle.midY), in: area) == offset + 1)
            }
        }
    }

    /// The mouse and the keyboard ask for units, the picture has gaps: they must agree, above all where nothing divides evenly.
    @Test(arguments: [0, 1, 3, 4, 8, 16], [1, 3, 8, 10, 16, 17]) func `takes the groups that it draws`(
        group: Int, columns: Int
    ) {
        for count in [0, 1, columns, columns + 1, columns * 3 - 1] {
            let layout = layout(count: count) {
                $0.columns = .fixed(columns)
                $0.bytesPerGroup = group
            }
            for unit in [HexLayout.Unit.byte, .group, .line] {
                // One after the other, they cover everything.
                var offset = 0
                while offset < count {
                    let range = layout.range(of: unit, around: offset)
                    #expect(range.lowerBound == offset && !range.isEmpty)
                    #expect(range.allSatisfy { layout.range(of: unit, around: $0) == range })
                    #expect(layout.row(of: offset) == layout.row(of: range.upperBound - 1))
                    offset = range.upperBound
                }
                #expect(offset == count && layout.range(of: unit, around: count).upperBound == count)
            }
            guard group > 1 else { continue }
            for offset in 1..<max(count, 1) where layout.column(of: offset) > 0 {
                let gap = layout.x(of: offset, in: .hex) - layout.x(of: offset - 1, in: .hex)
                let isWide = gap > layout.cellWidth(in: .hex) + metrics.characterWidth * 0.8
                #expect(isWide == (layout.range(of: .group, around: offset).lowerBound == offset))
            }
        }
    }

    /// A window that follows its bytes asks for this again and again while somebody drags its edge.
    @Test(arguments: [0, 4, 8, 12]) func `says how wide a view its bytes need`(group: Int) {
        let view = HexView(editor: HexEditor(ByteRope(Array(repeating: 0, count: 5000))))
        view.style.bytesPerGroup = group
        for width in stride(from: 400.0, to: 2500, by: 13) {
            let columns = view.columns(forWidth: width)
            let needed = view.width(forColumns: columns)
            view.setFrameSize(NSSize(width: needed, height: 300))
            #expect(view.columns == columns)
            // A single group stays whole, even if it is too wide.
            guard columns > max(group, 4) else { continue }
            #expect(needed <= width.rounded(.up) && view.columns(forWidth: needed - 1) < columns)
        }
        view.style.columns = .fixed(20)
        #expect(view.columns == 20 && view.columns(forWidth: 100) == 20 && view.width(forColumns: 20) > 100)
    }

    @Test func `covers a selection line by line`() {
        let layout = layout { $0.columns = .fixed(16) }
        let rectangles = layout.rectangles(for: 10..<40, in: .text, rows: 0..<10)
        #expect(rectangles.count == 3)
        #expect(abs(rectangles[1].width - 16 * 7) < 0.001)
        #expect(layout.rectangles(for: 0..<1_000, in: .text, rows: 5..<7).count == 2)
        #expect(layout.rectangles(for: 5..<5, in: .text, rows: 0..<10).isEmpty)
    }

    @Test func `always has a place for the caret at the end`() {
        #expect(layout(count: 0) { $0.columns = .fixed(16) }.rows == 1)
        #expect(layout(count: 16) { $0.columns = .fixed(16) }.rows == 2)
        #expect(layout(count: 17) { $0.columns = .fixed(16) }.rows == 2)
    }

    @Test func `is exact at the end of a huge file`() {
        let count = 1 << 50
        let layout = layout(count: count) { $0.columns = .fixed(16) }
        let row = layout.row(of: count - 1)
        #expect(layout.rows(from: layout.y(ofRow: row) + 1, height: 1) == row..<row + 1)
        #expect(layout.digits == 13)
    }

    @Test func `finds the highlights on screen among many`() {
        let highlights = Highlights((0..<1_000_000).map { $0 * 10..<$0 * 10 + 3 }, color: .red)
        #expect(Array(highlights.ranges(touching: 102..<121)) == [100..<103, 110..<113, 120..<123])
        #expect(highlights.ranges(touching: 103..<110).isEmpty)
    }

    @Test func `finds empty highlights, also at the ends`() {
        let highlights = Highlights([0..<0, 5..<9, 9..<9, 16..<16, 20..<20], color: .red, look: .gap)
        #expect(Array(highlights.ranges(touching: 0..<9)) == [0..<0, 5..<9, 9..<9])
        #expect(Array(highlights.ranges(touching: 9..<16)) == [9..<9, 16..<16])
        #expect(Array(highlights.ranges(touching: 20..<20)) == [20..<20])
        #expect(highlights.ranges(touching: 10..<15).isEmpty)
    }
}
