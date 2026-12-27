public import AppKit
internal import HexFiendCore

// What the user does with the mouse, the keyboard and input methods, turned into calls to the editor.

// MARK: - The mouse

extension HexView {
    private func gap(at event: NSEvent, in area: HexLayout.Area) -> Int {
        let point = convert(event.locationInWindow, from: nil)
        return hexLayout.gap(at: CGPoint(x: point.x + origin.x, y: point.y + origin.y), in: area)
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        let place = CGPoint(x: point.x + origin.x, y: point.y + origin.y)
        let layout = hexLayout
        guard let area = layout.area(at: place.x) else { return }
        if area != .offsets { activeColumn = area == .text ? .text : .hex }

        // One click puts the caret, two take a group, three a line; the offsets stand for whole lines.
        let unit =
            switch (area, event.clickCount) {
            case (.offsets, _), (_, 3...): layout.columns
            case (_, 2): area == .text ? 1 : max(1, style.bytesPerGroup)
            default: 0
            }
        let isAdding = event.modifierFlags.contains(.command)
        let isExtending = event.modifierFlags.contains(.shift)
        let before = editor.selection
        let anchor: Range<Int>
        if isExtending {
            anchor = before.anchor..<before.anchor
        } else {
            anchor = unitRange(around: layout, place, area, unit)
        }

        track(from: event) { [self] event in
            let point = convert(event.locationInWindow, from: nil)
            let place = CGPoint(x: point.x + origin.x, y: point.y + origin.y)
            let end = unitRange(around: hexLayout, place, area, unit)
            // Dragging back over the start keeps the unit that it started with.
            let isBackward = end.lowerBound < anchor.lowerBound
            let next = Selection(
                anchor: isBackward ? anchor.upperBound : anchor.lowerBound,
                caret: isBackward ? end.lowerBound : max(end.upperBound, anchor.upperBound))
            if isAdding, !next.isCaret {
                var sum = before
                sum.add(next.bounds)
                editor.select(sum)
            } else if !isAdding {
                editor.select(next)
            }
        }
    }

    /// The caret position under the mouse for a unit of 0, and the whole group or line there otherwise.
    private func unitRange(
        around layout: HexLayout, _ place: CGPoint, _ area: HexLayout.Area, _ unit: Int
    ) -> Range<Int> {
        guard unit > 0 else {
            let gap = layout.gap(at: place, in: area)
            return gap..<gap
        }
        let byte =
            area == .offsets
            ? layout.gap(at: CGPoint(x: 0, y: place.y), in: .offsets) : layout.byte(at: place, in: area)
        let lineStart = byte / layout.columns * layout.columns
        let start = lineStart + (byte - lineStart) / unit * unit
        return start..<min(start + unit, lineStart + layout.columns, editor.count)
    }

    /// Follows the mouse until the button comes up, scrolling when it leaves the view.
    private func track(from event: NSEvent, _ update: (NSEvent) -> Void) {
        update(event)
        var last = event
        // Periodic events keep the scrolling going while the mouse rests outside. A second start would raise an exception;
        // this loop does not return to the app until the button is up, so there cannot be one.
        NSEvent.startPeriodicEvents(afterDelay: 0.1, withPeriod: 0.03)
        defer { NSEvent.stopPeriodicEvents() }
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .periodic]) {
            if next.type == .leftMouseUp { return }
            if next.type == .leftMouseDragged { last = next }
            let point = convert(last.locationInWindow, from: nil)
            let isOutside = isScrollable && (point.y < 0 || point.y > bounds.height)
            guard isOutside || next.type == .leftMouseDragged else { continue }
            if isOutside {
                // The further away, the faster.
                scroll(toY: origin.y + (point.y < 0 ? point.y : point.y - bounds.height))
            }
            update(last)
        }
    }

    public override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let place = CGPoint(x: point.x + origin.x, y: point.y + origin.y)
        if let area = hexLayout.area(at: place.x), area != .offsets, editor.count > 0 {
            // A click outside of the selection is about the byte under it.
            let byte = hexLayout.byte(at: place, in: area)
            if !editor.selection.ranges.contains(byte) { editor.select(byte..<byte + 1) }
        }
        window?.makeFirstResponder(self)
        return menu ?? standardMenu()
    }

    private func standardMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String.LocalizationValue, _ action: Selector) {
            menu.addItem(withTitle: String(localized: title, bundle: .module), action: action, keyEquivalent: "")
        }
        add("Cut", #selector(cut(_:)))
        add("Copy", #selector(copy(_:)))
        let formats = NSMenuItem(title: String(localized: "Copy As", bundle: .module), action: nil, keyEquivalent: "")
        formats.submenu = Self.copyAsMenu()
        menu.addItem(formats)
        add("Paste", #selector(paste(_:)))
        menu.addItem(.separator())
        add("Select All", #selector(selectAll(_:)))
        return menu
    }
}

// MARK: - The keyboard

extension HexView {
    /// Where a movement key goes.
    private enum Motion {
        case bytes(Int)
        case groups(Int)
        case rows(Int)
        case pages(Int)
        case lineStart, lineEnd, start, end
    }

    /// The standard key bindings, which people can change for all apps at once. Each also exists with
    /// `AndModifySelection` at the end.
    private static let motions: [String: Motion] = [
        "moveLeft": .bytes(-1), "moveRight": .bytes(1), "moveBackward": .bytes(-1), "moveForward": .bytes(1),
        "moveWordLeft": .groups(-1), "moveWordRight": .groups(1), "moveWordBackward": .groups(-1),
        "moveWordForward": .groups(1), "moveUp": .rows(-1), "moveDown": .rows(1), "pageUp": .pages(-1),
        "pageDown": .pages(1), "moveToBeginningOfLine": .lineStart, "moveToEndOfLine": .lineEnd,
        "moveToLeftEndOfLine": .lineStart, "moveToRightEndOfLine": .lineEnd,
        "moveToBeginningOfParagraph": .lineStart, "moveToEndOfParagraph": .lineEnd,
        "moveToBeginningOfDocument": .start, "moveToEndOfDocument": .end,
    ]

    public override func keyDown(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(true)
        interpretKeyEvents([event])
    }

    /// Carries out what the key bindings make of a key.
    public override func doCommand(by selector: Selector) {
        var name = NSStringFromSelector(selector).dropLast()
        let suffix = "AndModifySelection"
        let isExtending = name.hasSuffix(suffix)
        if isExtending { name = name.dropLast(suffix.count) }
        guard let motion = Self.motions[String(name)] else { return super.doCommand(by: selector) }
        move(motion, isExtending: isExtending)
    }

    private func move(_ motion: Motion, isExtending: Bool) {
        let columns = hexLayout.columns
        let caret = editor.selection.caret
        let lineStart = caret / columns * columns
        let group = max(1, style.bytesPerGroup)
        // Whole lines of the page, less one to keep the eye oriented.
        let page = max(1, Int(bounds.height / metrics.lineHeight) - 1)
        switch motion {
        case .bytes(let count): editor.moveCaret(by: count, extending: isExtending)
        case .rows(let count): editor.moveCaret(by: count * columns, extending: isExtending)
        case .pages(let count):
            if isScrollable { scroll(toY: origin.y + CGFloat(count * page) * metrics.lineHeight) }
            editor.moveCaret(by: count * page * columns, extending: isExtending)
        case .groups(let count):
            // Groups begin anew in each line, and the last one is shorter if they do not divide it.
            if count < 0 {
                let before = max(caret - 1, 0)
                move(to: before - before % columns % group, isExtending)
            } else {
                let next = ((caret - lineStart) / group + 1) * group
                move(to: lineStart + min(next, columns), isExtending)
            }
        case .lineStart: move(to: lineStart, isExtending)
        // After the last byte of a line is before the first of the next: one place, shown there.
        case .lineEnd: move(to: lineStart + columns, isExtending)
        case .start: move(to: 0, isExtending)
        case .end: move(to: editor.count, isExtending)
        }
        let position = editor.selection.caret
        reveal(position..<position)
    }

    private func move(to offset: Int, _ isExtending: Bool) {
        var selection = editor.selection
        selection.moveCaret(to: min(max(offset, 0), editor.count), extending: isExtending)
        editor.select(selection)
    }

    public override func insertTab(_ sender: Any?) {
        if hasTwoColumns { changeColumn() } else { window?.selectNextKeyView(sender) }
    }

    public override func insertBacktab(_ sender: Any?) {
        if hasTwoColumns { changeColumn() } else { window?.selectPreviousKeyView(sender) }
    }

    private var hasTwoColumns: Bool { style.showsText && (style.showsHex || style.showsBinary) }

    private func changeColumn() { activeColumn = activeColumn == .hex ? .text : .hex }

    public override func insertNewline(_ sender: Any?) {
        guard activeColumn == .text else { return NSSound.beep() }
        insert("\n")
    }

    public override func deleteBackward(_ sender: Any?) { delete(.backward) }
    public override func deleteForward(_ sender: Any?) { delete(.forward) }

    private func delete(_ direction: HexEditor.Direction) {
        guard editor.mode == .insert else { return NSSound.beep() }
        editor.delete(direction, named: String(localized: "Delete", bundle: .module))
        reveal(editor.selection.caret..<editor.selection.caret)
    }

    public override func scrollToBeginningOfDocument(_ sender: Any?) { scroll(toY: 0) }
    public override func scrollToEndOfDocument(_ sender: Any?) { scroll(toY: .greatestFiniteMagnitude) }
    public override func scrollPageUp(_ sender: Any?) { scroll(toY: origin.y - bounds.height + metrics.lineHeight) }
    public override func scrollPageDown(_ sender: Any?) { scroll(toY: origin.y + bounds.height - metrics.lineHeight) }

    /// Types some characters into the active column.
    private func insert(_ text: String) {
        guard editor.isEditable else { return NSSound.beep() }
        let name = String(localized: "Typing", bundle: .module)
        if activeColumn == .text {
            guard let bytes = style.encoding.encode(text) else { return NSSound.beep() }
            editor.type(bytes, named: name)
        } else {
            for character in text.utf8 where character != UInt8(ascii: " ") {
                guard let digit = HexText.nibble(character) else { return NSSound.beep() }
                editor.type(hexDigit: digit, named: name)
            }
        }
        reveal(editor.selection.caret..<editor.selection.caret)
    }
}

// MARK: - Input methods

extension HexView: @MainActor NSTextInputClient {
    public func insertText(_ string: Any, replacementRange: NSRange) {
        markedText = ""
        insert((string as? NSAttributedString)?.string ?? string as? String ?? "")
    }

    public func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        markedText = (string as? NSAttributedString)?.string ?? string as? String ?? ""
    }

    // Marked text is not shown in place: until it is finished, it stands for no bytes. These answers say so. An input
    // method then shows it in its own window, at `firstRect`.

    public func unmarkText() { markedText = "" }
    public func hasMarkedText() -> Bool { !markedText.isEmpty }

    public func markedRange() -> NSRange {
        markedText.isEmpty
            ? NSRange(location: NSNotFound, length: 0)
            : NSRange(location: editor.selection.caret, length: markedText.utf16.count)
    }

    public func selectedRange() -> NSRange { NSRange(editor.selection.bounds) }
    public func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    public func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?)
        -> NSAttributedString?
    { nil }
    public func characterIndex(for point: NSPoint) -> Int { NSNotFound }

    /// Where an input method should show its candidates: at the caret.
    public func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        let layout = hexLayout
        let caret = editor.selection.caret
        let row = layout.row(of: caret)
        let rectangle = NSRect(
            x: layout.x(ofColumn: caret - row * layout.columns, in: area(of: activeColumn)) - origin.x,
            y: layout.y(ofRow: row) - origin.y, width: metrics.characterWidth, height: metrics.lineHeight)
        return window?.convertToScreen(convert(rectangle, to: nil)) ?? .zero
    }
}
