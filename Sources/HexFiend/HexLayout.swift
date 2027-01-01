internal import CoreGraphics
internal import HexFiendDomain

/// Where everything is, in the numbers of AppKit.
///
/// The rules are in ``Picture``. This only translates: a style, offsets, rows and `CGFloat` on the way in, and plain numbers on
/// the way out. A `CGFloat` is a `Double` on every Mac, so nothing is rounded.
///
/// `docs/images/hexview.svg` shows the parts in a picture.
struct HexLayout: Equatable {
    /// The size of one character, and where its baseline is.
    struct Metrics: Equatable {
        var characterWidth: CGFloat
        var lineHeight: CGFloat
        var baseline: CGFloat
    }

    /// The parts of a line. The same as in the domain, so that who draws or tests needs only this module.
    enum Area: CaseIterable, Equatable {
        case offsets, hex, binary, text

        fileprivate init(_ area: HexFiendDomain.Area) {
            self =
                switch area {
                case .offsets: .offsets
                case .hex: .hex
                case .binary: .binary
                case .text: .text
                }
        }

        fileprivate var inDomain: HexFiendDomain.Area {
            switch self {
            case .offsets: .offsets
            case .hex: .hex
            case .binary: .binary
            case .text: .text
            }
        }
    }

    /// What a click or a key takes as one. Without groups, a group is a single byte.
    typealias Unit = GridUnit

    /// The document as it is drawn, with all the rules.
    private let picture: Picture
    /// The number of digits in an offset.
    let digits: Int

    /// Space above the first line.
    static let topMargin = CGFloat(Picture.margin)

    /// Lays out a document.
    ///
    /// - Parameters:
    ///   - style: What to show.
    ///   - metrics: The size of the characters.
    ///   - count: The number of bytes in the document.
    ///   - availableWidth: The width to fill if the style leaves the number of columns open.
    init(style: HexStyle, metrics: Metrics, count: Int, availableWidth: CGFloat) {
        digits = style.offsetDigits(forCount: count)
        func shows(_ area: HexFiendDomain.Area) -> Bool {
            switch area {
            case .offsets: style.showsOffsets
            case .hex: style.showsHex
            case .binary: style.showsBinary
            case .text: style.showsText
            }
        }
        let columns: Picture.Columns =
            switch style.columns {
            case .fixed(let wanted): .fixed(Length(wanted))
            case .automatic: .fitting(Double(availableWidth))
            }
        picture = Picture(
            of: Extent(Length(count)), showing: shows, digits: digits,
            group: style.bytesPerGroup > 0 ? Length(style.bytesPerGroup) : nil, columns: columns,
            character: CharacterSize(width: Double(metrics.characterWidth), height: Double(metrics.lineHeight)))
    }

    /// How the bytes are arranged, for the keyboard.
    var grid: Grid { picture.grid }
    /// The number of bytes in a line.
    var columns: Int { Int(picture.grid.columns.bytes) }
    /// How wide everything is together.
    var width: CGFloat { CGFloat(picture.width) }

    // MARK: Rows

    /// The number of lines. There is always room for a caret after the last byte.
    var rows: Int { Int(picture.lineCount) }

    /// How tall all lines are together.
    var height: CGFloat { CGFloat(picture.height) }

    /// The line of an offset, which may be outside of the document.
    func row(of offset: Int) -> Int { Int(picture.grid.line(of: Length(offset)).number) }

    /// The top of a line, from the start of the document.
    func y(ofRow row: Int) -> CGFloat { CGFloat(picture.top(of: Line(Int64(row)))) }

    /// The lines that show in a part of the document. Both numbers must be finite.
    func rows(from top: CGFloat, height: CGFloat) -> Range<Int> {
        let lines = picture.lines(from: Double(top), height: Double(height))
        return Int(lines.lowerBound.number)..<Int(lines.upperBound.number)
    }

    /// The bytes in some lines.
    func bytes(inRows rows: Range<Int>) -> Range<Int> { Range(picture.bytes(in: lines(rows))) }

    private func lines(_ rows: Range<Int>) -> Range<Line> {
        Line(Int64(rows.lowerBound))..<Line(Int64(rows.upperBound))
    }

    // MARK: Bytes

    /// The byte, group or line around a byte, as the display shows it.
    ///
    /// - Parameter offset: From 0 to the end. The unit at the end is what there is of its group or line, and may be empty.
    func range(of unit: Unit, around offset: Int) -> Range<Int> {
        Range(picture.grid.unit(unit, at: picture.extent.gap(near: Length(offset))))
    }

    /// The place of a byte in its line.
    func column(of offset: Int) -> Int { Int(picture.grid.column(of: Length(offset)).bytes) }

    /// Whether an area is there at all.
    func shows(_ area: Area) -> Bool { picture.shows(area.inDomain) }

    /// Where the offsets end.
    var gutterWidth: CGFloat { CGFloat(picture.gutterWidth) }

    /// The left edge of a byte.
    func x(of offset: Int, in area: Area) -> CGFloat { CGFloat(picture.left(of: Length(offset), in: area.inDomain)) }

    func cellWidth(in area: Area) -> CGFloat { CGFloat(picture.cellWidth(in: area.inDomain)) }

    /// The rectangles, one for each line in `rows`, that cover some bytes; `y` counts from the start of the document.
    func rectangles(for range: Range<Int>, in area: Area, rows: Range<Int>) -> [CGRect] {
        let bytes = Length(range.lowerBound)..<Length(range.upperBound)
        return rows.compactMap { row in
            picture.box(for: bytes, in: area.inDomain, on: Line(Int64(row))).map {
                CGRect(x: $0.corner.x, y: $0.corner.y, width: $0.width, height: $0.height)
            }
        }
    }

    // MARK: Points

    /// The area under a horizontal position; between two areas, the nearer one.
    func area(at x: CGFloat) -> Area? { picture.area(at: Double(x)).map(Area.init) }

    /// The byte under a point, or the nearest one in the line, with `y` counted from the start of the document.
    func byte(at point: CGPoint, in area: Area) -> Int {
        Range(picture.byte(at: Spot(point), in: area.inDomain)).lowerBound
    }

    /// The gap between two bytes that is nearest to a point: where a click puts the caret.
    func gap(at point: CGPoint, in area: Area) -> Int {
        Int(picture.gap(at: Spot(point), in: area.inDomain).offset.bytes)
    }

    /// What a click on a point takes: a unit, or without one the nearest gap, where the caret goes.
    func target(_ unit: Unit?, at point: CGPoint, in area: Area) -> Stretch {
        if let unit { return picture.unit(unit, at: Spot(point), in: area.inDomain) }
        let gap = picture.gap(at: Spot(point), in: area.inDomain)
        return Stretch(gap, gap)
    }
}

extension Spot {
    /// Takes a point that counts from the start of the document, and not from the edge of the view.
    fileprivate init(_ point: CGPoint) { self.init(x: Double(point.x), y: Double(point.y)) }
}
