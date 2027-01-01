import HexFiendDomain
import Testing

/// A real font has a width that no `Double` holds exactly.
private let character = CharacterSize(width: 7.224609375, height: 17)
private let written: [Area] = [.hex, .binary, .text]
private let everything: Set<Area> = [.offsets, .hex, .binary, .text]
private let groups: [Int?] = [nil, 1, 3, 4, 8, 16]

private func picture(
    _ count: Int, _ areas: Set<Area> = everything, group: Int? = 4, columns: Picture.Columns,
    _ character: CharacterSize = character
) -> Picture {
    Picture(
        of: Extent(Length(count)), showing: areas.contains, digits: 8, group: group.map { Length($0) },
        columns: columns, character: character)
}

/// Pictures with awkward sizes: short last lines, groups that do not divide a line, and nothing at all.
private let pictures: [Picture] = groups.flatMap { group in
    [1, 5, 10, 16].flatMap { columns in
        [0, 1, columns, columns * 3 - 1, 40].map { picture($0, group: group, columns: .fixed(Length(columns))) }
    }
}

extension Stretch { fileprivate var numbers: Range<Int64> { start.offset.bytes..<end.offset.bytes } }
extension Picture {
    fileprivate var count: Int64 { extent.length.bytes }
    fileprivate var allLines: Range<Line> { Line(0)..<Line(lineCount) }
    fileprivate func box(_ offset: Int64, in area: Area) -> Box? {
        let offset = Length(offset)
        return box(for: offset..<offset + 1, in: area, on: grid.line(of: offset))
    }
    fileprivate func boxes(for bytes: Range<Length>, in area: Area) -> [Box] {
        (0..<lineCount).compactMap { box(for: bytes, in: area, on: Line($0)) }
    }
}

@Suite struct PictureTests {
    @Test func `lines and columns lead back to the byte`() {
        for grid in [1, 3, 16].map({ Grid(columns: $0) }) {
            for offset in (0..<50).map({ Length($0) }) + [Length(5_000_000_000 as Int64)] {
                #expect(grid.start(of: grid.line(of: offset)) + grid.column(of: offset) == offset)
                #expect(grid.column(of: offset) < grid.columns)
            }
        }
    }

    /// Walks along a line and adds up what is on the way, instead of working out each place by itself.
    @Test func `bytes are where a ruler puts them`() {
        for group in groups {
            let picture = picture(40, group: group, columns: .fixed(17))
            for (area, cell, gap) in [(Area.hex, 2, 0.35), (.binary, 8, 0.6), (.text, 1, 0)] as [(Area, Double, Double)]
            {
                var x = picture.left(of: 0, in: area)
                for offset in (1..<17).map({ Length($0) }) {
                    // Without groups, those of the grid have one byte, but no gap is wide.
                    let isWide =
                        group != nil
                        && picture.grid.unit(.group, at: picture.extent.gap(near: offset)).start.offset == offset
                    x += (cell + (area == .text ? 0 : isWide ? 1.25 : gap)) * character.width
                    #expect(abs(picture.left(of: offset, in: area) - x) < 1e-9)
                }
            }
        }
    }

    @Test func `a byte is found where it is drawn`() throws {
        for picture in pictures {
            for area in written {
                for offset in 0..<picture.count {
                    let box = try #require(picture.box(offset, in: area))
                    let (left, y) = (box.corner.x, box.corner.y + box.height / 2)
                    let middle = Spot(x: left + box.width / 2, y: y)
                    #expect(picture.area(at: middle.x) == area)
                    #expect(picture.byte(at: middle, in: area).numbers == offset..<offset + 1)
                    #expect(picture.gap(at: Spot(x: left + 2, y: y), in: area).offset.bytes == offset)
                    #expect(picture.gap(at: Spot(x: left + box.width - 2, y: y), in: area).offset.bytes == offset + 1)
                    for unit in [GridUnit.byte, .group, .line] {
                        let gap = picture.extent.gap(near: Length(offset))
                        #expect(picture.unit(unit, at: middle, in: area) == picture.grid.unit(unit, at: gap))
                        #expect(picture.unit(unit, at: middle, in: .offsets) == picture.grid.unit(.line, at: gap))
                    }
                }
            }
        }
    }

    @Test func `every point leads into the document`() {
        let far = [-1e300, -1, 0, 3.9, 4, 21, 100, 1e300]
        for picture in pictures {
            for spot in far.flatMap({ x in far.map { Spot(x: x, y: $0) } }) {
                for area in [Area.offsets, .hex, .binary, .text] {
                    let byte = picture.byte(at: spot, in: area)
                    #expect(byte.length == (picture.count == 0 ? 0 : 1))
                    #expect(byte.end <= picture.extent.end && picture.gap(at: spot, in: area) <= picture.extent.end)
                }
            }
        }
    }

    @Test func `a line reaches from its top to the next one`() {
        let picture = picture(40, columns: .fixed(16))
        let left = picture.left(of: 0, in: .hex)
        func start(_ y: Double) -> Int64 { picture.gap(at: Spot(x: left, y: y), in: .hex).offset.bytes }
        for line in 0..<picture.lineCount {
            let top = picture.top(of: Line(line))
            #expect(start(top) == line * 16 && start(top + character.height - 0.01) == line * 16)
            #expect(picture.top(of: Line(line + 1)) == top + character.height)
        }
        // Above and below the document are its first and its last line.
        #expect(start(-1000) == 0 && start(1000) == 32)
    }

    /// Looks at every line instead of working out the first and the last.
    @Test func `a line is visible if any of it is`() {
        for picture in pictures {
            for (top, height) in [(0, 400), (4, 17), (21, 17), (20.5, 1), (30, 40.5), (900, 100)] as [(Double, Double)]
            {
                let lines = picture.lines(from: top, height: height)
                let expected = (0..<picture.lineCount).filter {
                    let start = picture.top(of: Line($0))
                    return start < top + height && start + character.height > top
                }
                #expect(Array(lines.lowerBound.number..<lines.upperBound.number) == expected)
                let bytes = picture.bytes(in: lines).numbers
                for offset in 0..<picture.count {
                    #expect(bytes.contains(offset) == lines.contains(picture.grid.line(of: Length(offset))))
                }
            }
            #expect(picture.bytes(in: picture.allLines).numbers == 0..<picture.count)
        }
    }

    @Test func `there is a line for the caret at the end`() {
        #expect([0, 15, 16, 17].map { picture($0, columns: .fixed(16)).lineCount } == [1, 1, 2, 2])
        #expect(picture(16, columns: .fixed(16)).height == 2 * 17 + 8)
    }

    /// A host can mark bytes that are not there, and the view points at the place after the last one.
    @Test func `marks go on behind the end`() {
        let picture = picture(20, columns: .fixed(16))
        let marks = picture.boxes(for: 18..<100, in: .text)
        #expect(marks.count == 1)
        #expect(marks.first?.corner.x == picture.left(of: 18, in: .text))
        #expect(abs((marks.first?.width ?? 0) - 14 * character.width) < 1e-9)
        #expect(picture.grid.line(of: 100) == Line(6))
        #expect(picture.box(for: 18..<100, in: .text, on: Line(6)) != nil)
        #expect(picture.box(for: 18..<100, in: .text, on: Line(7)) == nil)
    }

    /// Joins the boxes of single bytes instead of measuring from the first to the last.
    @Test func `a box has the size of its bytes`() {
        for picture in pictures {
            for area in written {
                for (first, end) in [(0, 0), (0, 1), (3, 3), (3, 12), (0, 40), (16, 40)] as [(Int64, Int64)] {
                    for line in 0..<picture.lineCount {
                        let single = (first..<end).filter { picture.grid.line(of: Length($0)) == Line(line) }
                            .compactMap { picture.box($0, in: area) }
                        let box = picture.box(for: Length(first)..<Length(end), in: area, on: Line(line))
                        #expect(box?.corner == single.first?.corner)
                        guard let box, let last = single.last else { continue }
                        #expect(abs(box.corner.x + box.width - last.corner.x - last.width) < 1e-9)
                        #expect(box.height == character.height && box.width >= picture.cellWidth(in: area))
                    }
                }
            }
        }
    }

    /// Measures how far it is to each area. In the middle between two, it is the right one.
    @Test func `between two areas the nearer one counts`() {
        for areas in [everything, [.hex, .text], [.offsets, .text], [.binary]] {
            let picture = picture(40, areas, columns: .fixed(16))
            let shown = [Area.offsets, .hex, .binary, .text].filter(areas.contains)
            let edges = shown.map { area in
                let left = picture.left(of: 0, in: area)
                let end = picture.left(of: 15, in: area) + picture.cellWidth(in: area)
                return (area, left, area == .offsets ? picture.gutterWidth : end)
            }
            for x in stride(from: -20, to: picture.width + 20, by: 0.37) {
                let nearest = edges.min { max($0.1 - x, x - $0.2) < max($1.1 - x, x - $1.2) }
                #expect(picture.area(at: x) == nearest?.0, "\(x)")
            }
            for (area, left, _) in edges { #expect(picture.area(at: left - 0.75 * character.width) == area) }
        }
    }

    /// Counts the bytes that begin before a point, and those whose middle is before it.
    @Test func `a click goes to the nearest place in its line`() {
        for picture in pictures where picture.count == 40 {
            let columns = picture.grid.columns.bytes
            for area in written {
                let lefts = (0..<columns).map { picture.left(of: Length($0), in: area) }
                let half = picture.cellWidth(in: area) / 2
                let between = stride(from: -10, to: picture.width + 50, by: 1.7)
                for x in lefts + lefts.map({ $0 + half }) + between {
                    let spot = Spot(x: x, y: picture.top(of: Line(1)) + 1)
                    let byte = columns + max(0, Int64(lefts.count { $0 <= x }) - 1)
                    #expect(picture.byte(at: spot, in: area).start.offset.bytes == min(byte, 39))
                    let gap = columns + Int64(lefts.count { $0 + half < x })
                    #expect(picture.gap(at: spot, in: area).offset.bytes == min(gap, 40))
                }
            }
        }
    }

    @Test func `without groups, a group is a single byte`() {
        let picture = picture(20, group: nil, columns: .fixed(16))
        #expect(picture.grid.unit(.group, at: picture.extent.gap(near: 5)).numbers == 5..<6)
    }

    @Test func `what is not shown has no boxes`() {
        let empty = picture(20, [], columns: .fixed(16))
        #expect(empty.area(at: 50) == nil && empty.gutterWidth == 0)
        let text = picture(20, [.text], columns: .fixed(16))
        #expect(text.box(0, in: .hex) == nil && text.box(0, in: .text) != nil)
        #expect(text.area(at: 0) == .text && text.left(of: 0, in: .hex) == 0)
        #expect(picture(20, columns: .fixed(16)).gutterWidth == 10 * character.width)
    }

    /// Tries every length instead of working it out from two. Only groups that divide a step promise the best one.
    @Test func `a line is as long as fits`() {
        // Even a step of the tiny characters is wider than a point.
        for size in [character, CharacterSize(width: 0.0625, height: 1)] {
            for group in [nil, 1, 2, 4, 8, 12, 16] as [Int?] {
                func width(_ columns: Int) -> Double {
                    picture(0, [.offsets, .hex], group: group, columns: .fixed(Length(columns)), size).width
                }
                let unit = group ?? 4
                let step = max(unit, 8)
                let long = stride(from: step, through: 1024, by: step).map { ($0, width($0)) }
                let short = stride(from: step, to: unit, by: -unit).map { ($0, width($0)) }
                // Some widths below the limit of a line, and those that are filled completely.
                let some = (0..<80).map { Double($0) / 80 * width(1000) }
                for available in some + (short + long.prefix(1)).map(\.1) {
                    let best = long.last { $0.1 <= available } ?? short.first { $0.1 <= available }
                    let fitted = picture(0, [.offsets, .hex], group: group, columns: .fitting(available), size)
                    #expect(fitted.grid.columns == Length(best?.0 ?? unit), "\(available) points, groups of \(unit)")
                }
            }
        }
        #expect(picture(0, columns: .fitting(1e6)).grid.columns == 1024)
        #expect(picture(0, columns: .fixed(5000)).grid.columns == 1024)
        #expect(picture(0, columns: .fixed(-5)).grid.columns == 1)
    }

    /// 2,000 characters of one point, one before them and one and a half behind.
    @Test(arguments: [(2002.5, 1024), (2002, 2000)] as [(Double, Length)])
    func `only a group that is too wide goes beyond the limit`(width: Double, columns: Length) {
        let size = CharacterSize(width: 1, height: 1)
        #expect(picture(0, [.text], group: 2000, columns: .fitting(width), size).grid.columns == columns)
    }

    /// The arithmetic as it was in the view, in the same order. Anything else moves pixels.
    @Test func `positions are the same to the last bit`() {
        var (tried, different) = (0, 0)
        func compare(_ new: Double, _ old: Double) {
            tried += 1
            if new.bitPattern != old.bitPattern { different += 1 }
        }
        for size in [CharacterSize(width: 7.224609375, height: 17), CharacterSize(width: 8.4287109375, height: 19.3)] {
            for group in groups {
                for columns in [1, 7, 16, 33, 1024] {
                    let picture = picture(9000, group: group, columns: .fixed(Length(columns)), size)
                    let every = group ?? 1024
                    var x = 0.0
                    for area in [Area.offsets, .hex, .binary, .text] {
                        let (cell, inside, between) =
                            switch area {
                            case .hex: (2, 0.35, 1.25)
                            case .binary: (8, 0.6, 1.25)
                            case .offsets, .text: (1, 0, 0)
                            } as (Double, Double, Double)
                        for column in 0..<columns {
                            let breaks = Double(column / every)
                            let characters =
                                Double(column) * cell + (Double(column) - breaks) * inside + breaks * between
                            let left = x + characters * size.width
                            compare(picture.left(of: Length(column), in: area), left)
                            let margin = area == .text ? 0 : size.width * 0.17
                            guard let box = picture.box(Int64(column), in: area) else { continue }
                            compare(box.corner.x, left - margin)
                            compare(box.width, left + cell * size.width + margin - (left - margin))
                        }
                        let breaks = Double((columns - 1) / every)
                        let characters =
                            Double(columns) * cell + (Double(columns - 1) - breaks) * inside + breaks * between
                        x += (area == .offsets ? 10 : characters) * size.width + size.width * 1.5
                    }
                    compare(picture.width, x)
                    for line in [0, 1, 77, 1 << 45] as [Int64] {
                        compare(picture.top(of: Line(line)), Double(line) * size.height + 4)
                    }
                }
            }
        }
        #expect(tried > 100_000)
        #expect(different == 0)
    }
}
