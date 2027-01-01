import HexFiendDomain
import Testing

/// Every document up to a length, with every gap in it.
private let gaps = (0...12).flatMap { count in
    let extent = Extent(Length(count))
    return (0...count).map { extent.gap(near: Length($0)) }
}
private let grids = [(1, 1), (1, 4), (3, 1), (4, 2), (8, 3), (10, 4), (5, 8)].map {
    Grid(columns: Length($0.0), group: Length($0.1))
}

// By hand: `CaseIterable` would need the heap.
private let units: [GridUnit] = [.byte, .group, .line]
private let directions: [Direction] = [.backward, .forward]

extension Gap { fileprivate var number: Int { Int(offset.bytes) } }
extension Stretch { fileprivate var range: Range<Int> { start.number..<end.number } }

@Suite struct PlaceTests {
    @Test func `every gap is in the document`() {
        #expect(Extent(-5).length == 0 && Extent(5).length == 5)
        for gap in gaps {
            let count = Int(Int(gap.extent.length.bytes))
            for distance in [.min, -13, -1, 0, 1, 2, 13, .max] {
                let expected =
                    distance < -count ? 0 : distance > count ? count : min(max(gap.number + distance, 0), count)
                #expect(gap.moved(by: Length(distance)).number == expected)
            }
            #expect(gap.extent.start.number == 0 && gap.extent.end.number == count)
        }
    }

    @Test func `places beyond 4 GB are exact`() {
        let extent = Extent(Length(5_000_000_000 as Int64))
        #expect(extent.start.moved(by: Length(4_999_999_999 as Int64)).moved(by: 9) == extent.end)
        #expect(extent.end.offset.bytes == 5_000_000_000)
    }

    @Test func `distances lead from gap to gap`() {
        for a in gaps {
            for b in gaps where a.extent == b.extent {
                #expect(a.moved(by: b - a) == b)
                #expect((a < b) == (b - a > 0))
            }
        }
        #expect(2 + 3 as Length == 5)
        #expect(17 % 5 as Length == 2)
        #expect((3 as Length) * 4 == 12)
    }

    @Test func `a stretch has its start first`() {
        for a in gaps {
            for b in gaps where a.extent == b.extent {
                #expect(Stretch(a, b).range == min(a.number, b.number)..<max(a.number, b.number))
                #expect(Stretch(a, b).isEmpty == (a == b))
            }
        }
    }
}

@Suite struct GridTests {
    @Test func `a line has at least one byte`() {
        for (length, expected) in [(-3, 1), (0, 1), (1, 1), (2, 2)] as [(Length, Length)] {
            #expect(Grid(columns: length, group: length).columns == expected)
            #expect(Grid(columns: length, group: length).group == expected)
        }
        #expect(Grid(columns: 9).group == 1)
    }

    @Test func `units cover everything, line by line`() {
        for grid in grids {
            for gap in gaps {
                let (columns, count) = (Int(grid.columns.bytes), Int(Int(gap.extent.length.bytes)))
                for (unit, length) in [(GridUnit.byte, 1), (.group, Int(Int(grid.group.bytes))), (.line, columns)] {
                    // The slow way: walk from the start of the line, unit by unit.
                    var range = gap.number / columns * columns..<gap.number / columns * columns
                    let lineEnd = min(range.lowerBound + columns, count)
                    repeat {
                        range = range.upperBound..<min(range.upperBound + length, lineEnd)
                    } while range.upperBound <= gap.number && range.upperBound < lineEnd
                    if gap.number == count, range.upperBound == count, gap.number % columns % length == 0 {
                        range = count..<count
                    }
                    #expect(
                        grid.unit(unit, at: gap).range == range,
                        "\(unit) at \(gap.number) of \(count), \(columns) columns")
                }
            }
        }
    }

    @Test func `forward and then backward leads home`() {
        for grid in grids {
            for gap in gaps {
                for unit in units {
                    let (next, last) = (
                        grid.edge(.forward, of: unit, from: gap), grid.edge(.backward, of: unit, from: gap)
                    )
                    #expect(gap == gap.extent.end ? next == gap : next > gap)
                    #expect(gap == gap.extent.start ? last == gap : last < gap)
                    if grid.unit(unit, at: gap).start == gap, next > gap {
                        #expect(grid.edge(.backward, of: unit, from: next) == gap)
                    }
                }
            }
        }
    }
}

@Suite struct CursorTests {
    private static let motions: [Motion] = directions.flatMap { way in
        units.map { .step(way, $0) } + [.page(way), .lineEdge(way), .documentEdge(way)]
    }

    /// The rules as they were when they still worked on plain offsets, in the view and in the editor.
    private func before(_ motion: Motion, _ cursor: Cursor, _ grid: Grid, _ page: Int, _ isExtending: Bool) -> (
        Int, Int
    ) {
        let (anchor, caret, count) = (
            cursor.anchor.number, cursor.caret.number, Int(Int(cursor.caret.extent.length.bytes))
        )
        let (columns, bounds) = (Int(grid.columns.bytes), cursor.bounds.range)
        func to(_ offset: Int) -> (Int, Int) {
            let caret = min(max(offset, 0), count)
            return (isExtending ? anchor : caret, caret)
        }
        func by(_ distance: Int) -> (Int, Int) {
            let distance = min(max(distance, -count), count)
            if isExtending || bounds.isEmpty { return to(caret + distance) }
            let edge = distance < 0 ? bounds.lowerBound : bounds.upperBound
            return to(abs(distance) == 1 ? edge : edge + distance)
        }
        func unit(_ length: Int, _ offset: Int) -> Range<Int> {
            let start = offset - offset % columns % length
            return start..<min(start + length, offset - offset % columns + columns, count)
        }
        switch motion {
        case .step(let way, .byte): return by(way == .forward ? 1 : -1)
        case .step(let way, .line): return by(way == .forward ? columns : -columns)
        case .page(let way): return by((way == .forward ? 1 : -1) * page * columns)
        case .step(.backward, .group): return to(unit(Int(grid.group.bytes), max(caret - 1, 0)).lowerBound)
        case .step(.forward, .group): return to(unit(Int(grid.group.bytes), caret).upperBound)
        case .lineEdge(let way):
            return to(way == .forward ? unit(columns, caret).upperBound : unit(columns, caret).lowerBound)
        case .documentEdge(let way): return to(way == .forward ? count : 0)
        }
    }

    @Test func `keys go where they went before`() {
        var (tried, different) = (0, [String]())
        for grid in grids {
            for anchor in gaps {
                for caret in gaps where caret.extent == anchor.extent {
                    let cursor = Cursor(anchor: anchor, caret: caret)
                    for motion in Self.motions {
                        for isExtending in [false, true] {
                            for page in [1, 3] {
                                let new = cursor.moved(motion, on: grid, linesPerPage: page, isExtending: isExtending)
                                let old = before(motion, cursor, grid, page, isExtending)
                                tried += 1
                                if (new.anchor.number, new.caret.number) != old {
                                    different.append(
                                        "\(motion) \(anchor.number)-\(caret.number) of \(Int(caret.extent.length.bytes)), \(Int(grid.columns.bytes)) columns, page \(page): \(new.caret.number), was \(old.1)"
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
        print("KEYS tried", tried, "different", different.count)
        #expect(different.isEmpty, "\(different.prefix(8))")
    }

    @Test func `extending keeps the anchor`() {
        for anchor in gaps {
            for caret in gaps where caret.extent == anchor.extent {
                for motion in Self.motions {
                    let cursor = Cursor(anchor: anchor, caret: caret)
                    #expect(cursor.moved(motion, on: grids[4], linesPerPage: 2, isExtending: true).anchor == anchor)
                    #expect(cursor.moved(motion, on: grids[4], linesPerPage: 2, isExtending: false).bounds.isEmpty)
                }
            }
        }
    }

    @Test func `an arrow key drops several pieces at the edge of all of them`() {
        let extent = Extent(20)
        let all = Stretch(extent.gap(near: 2), extent.gap(near: 15))
        let cursor = Cursor(anchor: extent.gap(near: 5), caret: extent.gap(near: 7), bounds: all)
        #expect(cursor.moved(by: -1, isExtending: false).caret == all.start)
        #expect(cursor.moved(by: 1, isExtending: false).caret == all.end)
        #expect(cursor.moved(by: 0, isExtending: false).caret == all.end)
        #expect(cursor.moved(by: 3, isExtending: false).caret.number == 18)
        #expect(cursor.moved(by: 1, isExtending: true).bounds.range == 5..<8)
    }

    @Test func `dragging keeps the unit it began with`() {
        let extent = Extent(20)
        func stretch(_ range: Range<Int>) -> Stretch {
            Stretch(extent.gap(near: Length(range.lowerBound)), extent.gap(near: Length(range.upperBound)))
        }
        for (last, anchor, caret) in [(8..<12, 4, 12), (4..<8, 4, 8), (0..<4, 8, 0), (5..<6, 4, 8)] {
            let cursor = Cursor(from: stretch(4..<8), to: stretch(last))
            #expect(cursor.anchor.number == anchor && cursor.caret.number == caret)
        }
    }
}
