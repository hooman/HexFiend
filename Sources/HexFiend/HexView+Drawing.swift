public import AppKit
internal import HexFiendCore

// Everything the view draws, from back to front. `HexLayout` says where things are, counted from the start of the document;
// here the scroll position is taken away from them.

extension HexView {
    public override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let layout = hexLayout
        let rows = layout.rows(from: origin.y + dirtyRect.minY, height: dirtyRect.height)
        let range = layout.bytes(inRows: rows)

        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
        if layout.shows(.offsets) {
            NSColor.labelColor.withAlphaComponent(0.035).setFill()
            NSRect(x: -origin.x, y: dirtyRect.minY, width: layout.gutterWidth, height: dirtyRect.height).fill()
        }

        drawBackgrounds(layout, rows: rows, range: range)
        drawCaret(layout, rows: rows)

        // Text is drawn upside down in a flipped view unless the context is flipped back.
        context.saveGState()
        context.translateBy(x: -origin.x, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        if layout.shows(.offsets) { drawOffsets(layout, rows: rows, in: context) }
        do {
            try drawBytes(layout, rows: rows, range: range, in: context)
        } catch {
            drawMessage("\(error)", in: context)
        }
        context.restoreGState()
        if style.showsCallouts { drawCallouts(layout, rows: rows) }
    }

    // MARK: Behind the bytes

    private func drawBackgrounds(_ layout: HexLayout, rows: Range<Int>, range: Range<Int>) {
        for bookmark in editor.bookmarks where bookmark.range.overlaps(range) {
            mark([bookmark.range], bookmark.tint.color.withAlphaComponent(0.28), layout, rows)
            guard rows.contains(layout.row(of: bookmark.range.lowerBound)), layout.shows(.offsets) else { continue }
            let y = layout.y(ofRow: layout.row(of: bookmark.range.lowerBound)) - origin.y
            let size = metrics.lineHeight * 0.36
            bookmark.tint.color.setFill()
            let place = NSRect(
                x: metrics.characterWidth * 0.35 - origin.x, y: y + (metrics.lineHeight - size) / 2, width: size,
                height: size)
            NSBezierPath(ovalIn: place).fill()
        }
        for highlight in highlights where highlight.look == .background {
            mark(highlight.ranges(touching: range), highlight.color, layout, rows)
        }
        let color = isActive ? NSColor.selectedTextBackgroundColor : .unemphasizedSelectedTextBackgroundColor
        let selected = editor.selection.ranges.ranges.filter { $0.overlaps(range) }
        for area in [HexLayout.Area.hex, .binary, .text] {
            let isFocus = (area == .text) == (activeColumn == .text)
            mark(selected, color.withAlphaComponent(isFocus ? 1 : 0.5), layout, rows, areas: [area])
        }
        // Lines come last: they have to show on selected bytes as well.
        for highlight in highlights where highlight.look != .background {
            mark(highlight.ranges(touching: range), highlight.color, layout, rows, highlight.look)
        }
        // Where every byte is new, there are no others to tell them from.
        if style.showsEdits, !editor.contents.isNew {
            mark(editor.contents.editedRanges(in: range).ranges, .systemRed, layout, rows, .underline)
        }
    }

    /// Marks some bytes. All rectangles are painted in one go, as in a comparison every second byte can be different.
    private func mark(
        _ ranges: some Sequence<Range<Int>>, _ color: NSColor, _ layout: HexLayout, _ rows: Range<Int>,
        _ look: Highlights.Look = .background, areas: [HexLayout.Area] = [.hex, .binary, .text]
    ) {
        color.set()
        var boxes: [NSRect] = []
        for range in ranges {
            // Only the lines that the bytes are in, or each range would look at all of them.
            let first = layout.row(of: range.lowerBound)
            let own = (first..<max(first, layout.row(of: max(range.upperBound - 1, 0))) + 1).clamped(to: rows)
            guard !own.isEmpty else { continue }
            for area in areas where layout.shows(area) {
                guard look != .gap else {
                    fillTriangle(before: range.lowerBound, layout, in: area)
                    continue
                }
                for rectangle in layout.rectangles(for: range, in: area, rows: own) {
                    let box = rectangle.offsetBy(dx: -origin.x, dy: -origin.y)
                    switch look {
                    case .underline: boxes.append(NSRect(x: box.minX, y: box.maxY - 2, width: box.width, height: 2))
                    case .dottedUnderline:
                        // Two dots for each character, always at the same places in it. Nobody sees that they are square.
                        let (step, size) = (metrics.characterWidth / 2, max(1.5, metrics.characterWidth / 4.5))
                        for x in stride(from: box.minX + (step - size) / 2, to: box.maxX - size / 2, by: step) {
                            boxes.append(NSRect(x: x, y: box.maxY - size, width: size, height: size))
                        }
                    case .background, .gap: boxes.append(box)
                    }
                }
            }
        }
        boxes.fill(using: .sourceOver)
    }

    /// Draws a small triangle under the line, which points at the place between two bytes. Each has a path of its own: one path with
    /// hundreds of them takes several times as long.
    private func fillTriangle(before offset: Int, _ layout: HexLayout, in area: HexLayout.Area) {
        // Digits have some room between them. Characters have none.
        let x = layout.x(of: offset, in: area) - origin.x - (area == .text ? 0 : metrics.characterWidth * 0.25)
        let bottom = layout.y(ofRow: layout.row(of: offset)) - origin.y + metrics.lineHeight
        let size = metrics.characterWidth * 0.5
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x, y: bottom - size * 1.4))
        path.line(to: NSPoint(x: x + size, y: bottom))
        path.line(to: NSPoint(x: x - size, y: bottom))
        path.close()
        path.fill()
    }

    // MARK: The caret

    /// The rectangle of the byte at the caret, from the top left of the view.
    private func caretCell(_ layout: HexLayout, in area: HexLayout.Area) -> NSRect {
        let caret = editor.selection.caret
        return NSRect(
            x: layout.x(of: caret, in: area), y: layout.y(ofRow: layout.row(of: caret)),
            width: layout.cellWidth(in: area), height: metrics.lineHeight
        ).offsetBy(dx: -origin.x, dy: -origin.y)
    }

    /// Where a column is on screen: typing digits also works with only the binary ones there.
    func area(of column: Column) -> HexLayout.Area {
        column == .text ? .text : style.showsHex ? .hex : .binary
    }

    /// Places the blinking caret, which the system draws.
    func placeInsertionIndicator(_ layout: HexLayout) {
        let area = area(of: activeColumn)
        // Overwriting has a frame around the byte instead, as there is nothing to put between two of them.
        let isShown = isActive && editor.selection.isCaret && editor.mode == .insert && layout.shows(area)
        insertionIndicator.displayMode = isShown ? .automatic : .hidden
        guard isShown else { return }
        var cell = caretCell(layout, in: area)
        if editor.pendingDigit { cell.origin.x += metrics.characterWidth } else { cell.origin.x -= 1 }
        insertionIndicator.frame = NSRect(x: cell.minX, y: cell.minY, width: 2, height: cell.height)
    }

    private func drawCaret(_ layout: HexLayout, rows: Range<Int>) {
        let selection = editor.selection
        guard selection.isCaret, rows.contains(layout.row(of: selection.caret)) else { return }
        for area in [HexLayout.Area.hex, .text] where layout.shows(area) {
            let isFocus = area == self.area(of: activeColumn)
            let cell = caretCell(layout, in: area)
            if editor.mode == .insert {
                guard !isFocus || !isActive else { continue }
                NSColor.secondaryLabelColor.setFill()
                NSRect(x: cell.minX - 1, y: cell.minY, width: 1, height: cell.height).fill(using: .sourceOver)
            } else {
                let color = isFocus && isActive ? NSColor.controlAccentColor : .tertiaryLabelColor
                color.setStroke()
                let frame = cell.insetBy(dx: area == .text ? 0.5 : -1, dy: 0.5)
                NSBezierPath(roundedRect: frame, xRadius: 2, yRadius: 2).stroke()
            }
        }
    }

    // MARK: Text

    /// The baseline of a line, from the bottom of the view, where the turned context has its origin.
    private func baseline(ofRow row: Int, _ layout: HexLayout) -> CGFloat {
        bounds.height - (layout.y(ofRow: row) - origin.y + metrics.baseline)
    }

    private func drawOffsets(_ layout: HexLayout, rows: Range<Int>, in context: CGContext) {
        let current = layout.row(of: editor.selection.caret)
        var (normal, emphasized) = (GlyphBatch(), GlyphBatch())
        for row in rows {
            let digits = style.text(forOffset: row * layout.columns, digits: layout.digits)
            let y = baseline(ofRow: row, layout)
            for (index, digit) in digits.utf8.enumerated() {
                let x = CGFloat(index + 1) * metrics.characterWidth
                let glyph = glyphs.digit(digit)
                if row == current {
                    emphasized.add(glyph, at: CGPoint(x: x, y: y))
                } else {
                    normal.add(glyph, at: CGPoint(x: x, y: y))
                }
            }
        }
        normal.draw(font, .secondaryLabelColor, in: context)
        emphasized.draw(font, .labelColor, in: context)
    }

    /// Draws the digits and characters, sorted by colour, so that a full screen takes a handful of calls.
    private func drawBytes(
        _ layout: HexLayout, rows: Range<Int>, range: Range<Int>, in context: CGContext
    ) throws(ByteError) {
        guard !range.isEmpty else { return }
        // Characters may start before the first line. To get the same ones whatever the scroll position, start at a
        // boundary that does not depend on it.
        let start = layout.shows(.text) ? range.lowerBound & ~0xFFF : range.lowerBound
        let bytes = try editor.contents.read(start..<min(range.upperBound + 8, editor.count))
        let palette = style.byteColors.palette
        let (edited, faint) = (palette.count, palette.count + 1)
        var batches = Array(repeating: GlyphBatch(), count: palette.count + 2)

        var colors = bytes[(range.lowerBound - start)...].map { byte in
            // Indices into `batches`, whose last two are for edited and faint bytes.
            byte == 0 && style.zeros == .dimmed ? faint : style.byteColors.index(of: byte)
        }
        if style.showsEdits {
            for part in editor.contents.editedRanges(in: range).ranges {
                for index in part.clamped(to: range) { colors[index - range.lowerBound] = edited }
            }
        }
        for offset in range {
            let byte = bytes[offset - start]
            let color = colors[offset - range.lowerBound]
            // A changed zero shows, or there would be a line under nothing, and nothing to see of what somebody typed.
            guard byte != 0 || style.zeros != .hidden || color == edited else { continue }
            let y = baseline(ofRow: layout.row(of: offset), layout)
            if layout.shows(.hex) {
                let x = layout.x(of: offset, in: .hex)
                batches[color].add(glyphs.digit(byte >> 4), at: CGPoint(x: x, y: y))
                batches[color].add(glyphs.digit(byte & 15), at: CGPoint(x: x + metrics.characterWidth, y: y))
            }
            if layout.shows(.binary) {
                let x = layout.x(of: offset, in: .binary)
                for bit in 0..<8 {
                    let place = CGPoint(x: x + CGFloat(bit) * metrics.characterWidth, y: y)
                    batches[color].add(glyphs.digit(byte >> (7 - UInt8(bit)) & 1), at: place)
                }
            }
        }
        if layout.shows(.text) {
            let encoding = style.encoding
            var index = 0
            while index < bytes.count, start + index < range.upperBound {
                let decoded = encoding.decode(bytes, at: index)
                let offset = start + index
                defer { index += decoded.length }
                guard offset >= range.lowerBound else { continue }
                let color = colors[offset - range.lowerBound]
                guard bytes[index] != 0 || style.zeros != .hidden || color == edited else { continue }
                let place = CGPoint(
                    x: layout.x(of: offset, in: .text), y: baseline(ofRow: layout.row(of: offset), layout))
                switch glyphs.glyph(for: decoded.character) {
                case .glyph(let glyph): batches[color].add(glyph, at: place)
                case .line(let line): batches[color].add(line, at: place)
                case .unprintable(let glyph): batches[faint].add(glyph, at: place)
                }
            }
        }
        for (batch, color) in zip(batches, palette + [.systemRed, .tertiaryLabelColor]) {
            batch.draw(font, color, in: context)
        }
    }

    private func drawMessage(_ text: String, in context: CGContext) {
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(
                string: text, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.systemRed]))
        context.textPosition = CGPoint(x: hexLayout.gutterWidth + 12, y: bounds.height - 40)
        CTLineDraw(line, context)
    }

    // MARK: Drawing attention

    /// Lets the selected bytes jump forward for a moment, like a match in other apps.
    func emphasize(_ range: Range<Int>) {
        guard window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        wantsLayer = true
        let layout = hexLayout
        let rows = layout.rows(from: origin.y, height: bounds.height)
        let area = area(of: activeColumn)
        let shown = range.isEmpty ? range.lowerBound..<range.lowerBound + 1 : range
        for rectangle in layout.rectangles(for: shown, in: area, rows: rows).prefix(20) {
            let mark = CALayer()
            mark.frame = rectangle.offsetBy(dx: -origin.x, dy: -origin.y)
            mark.cornerRadius = 3
            mark.backgroundColor = NSColor.findHighlightColor.withAlphaComponent(0.6).cgColor
            mark.opacity = 0
            layer?.addSublayer(mark)
            let grow = CABasicAnimation(keyPath: "transform.scale")
            (grow.fromValue, grow.toValue) = (1.35, 1)
            let fade = CABasicAnimation(keyPath: "opacity")
            (fade.fromValue, fade.toValue) = (1, 0)
            let both = CAAnimationGroup()
            (both.animations, both.duration) = ([grow, fade], 0.5)
            both.timingFunction = CAMediaTimingFunction(name: .easeOut)
            CATransaction.begin()
            CATransaction.setCompletionBlock { MainActor.assumeIsolated { mark.removeFromSuperlayer() } }
            mark.add(both, forKey: "emphasis")
            CATransaction.commit()
        }
    }
}

/// Glyphs of one colour, waiting to be drawn together.
struct GlyphBatch {
    private var glyphs: [CGGlyph] = []
    private var places: [CGPoint] = []
    private var lines: [(CTLine, CGPoint)] = []

    mutating func add(_ glyph: CGGlyph, at place: CGPoint) {
        glyphs.append(glyph)
        places.append(place)
    }

    mutating func add(_ line: CTLine, at place: CGPoint) { lines.append((line, place)) }

    func draw(_ font: NSFont, _ color: NSColor, in context: CGContext) {
        guard !glyphs.isEmpty || !lines.isEmpty else { return }
        context.setFillColor(color.cgColor)
        // The places of glyphs count from the text position, and a line of the batch before has moved it.
        context.textPosition = .zero
        CTFontDrawGlyphs(font, glyphs, places, glyphs.count, context)
        for (line, place) in lines {
            context.textPosition = place
            CTLineDraw(line, context)
        }
    }
}

/// Finds the glyph for a character once and remembers it.
struct GlyphCache {
    enum Entry {
        case glyph(CGGlyph)
        /// A character that the font does not have. Core Text finds one that does.
        case line(CTLine)
        case unprintable(CGGlyph)
    }

    private let font: NSFont
    /// The glyphs for 0 to F, found by value or by ASCII code.
    private var digits = Array(repeating: CGGlyph(0), count: 128)
    private var entries: [Character: Entry] = [:]
    private var dot = CGGlyph(0)

    init(font: NSFont = .monospacedSystemFont(ofSize: 12, weight: .regular)) {
        self.font = font
        for (value, code) in "0123456789ABCDEF-".utf16.enumerated() {
            let glyph = Self.find([code], in: font) ?? 0
            digits[value] = glyph
            digits[Int(code)] = glyph
        }
        dot = Self.find(Array("·".utf16), in: font) ?? 0
    }

    private static func find(_ units: [UniChar], in font: NSFont) -> CGGlyph? {
        var glyphs = Array(repeating: CGGlyph(0), count: units.count)
        guard CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count) else { return nil }
        return glyphs[0]
    }

    /// The glyph for a value from 0 to 15, or for the ASCII code of a digit. Also for the minus sign
    /// of an offset before the start; for anything else glyph 0, an empty box.
    func digit(_ digit: UInt8) -> CGGlyph { digits[Int(digit & 127)] }

    /// What to draw for a character, or for something that is none.
    mutating func glyph(for character: Character?) -> Entry {
        guard let character else { return .unprintable(dot) }
        if let known = entries[character] { return known }
        let entry = makeEntry(character)
        // Random bytes in UTF-16 are thousands of different characters.
        if entries.count > 10_000 { entries.removeAll() }
        entries[character] = entry
        return entry
    }

    private func makeEntry(_ character: Character) -> Entry {
        guard character.isPrintable else { return .unprintable(dot) }
        let units = Array(String(character).utf16)
        if units.count == 1, let glyph = Self.find(units, in: font) { return .glyph(glyph) }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        return .line(
            CTLineCreateWithAttributedString(NSAttributedString(string: String(character), attributes: attributes)))
    }
}
