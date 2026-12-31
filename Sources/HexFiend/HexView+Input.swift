public import AppKit
internal import HexFiendCore

// What the user does with the mouse, the keyboard and input methods, turned into calls to the editor.

// MARK: - The mouse

extension HexView {
    /// Where an event is in the document: the only place that knows about both the window and the scroll position.
    private func place(of event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        return CGPoint(x: point.x + origin.x, y: point.y + origin.y)
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let area = hexLayout.area(at: place(of: event).x) else { return }
        if area != .offsets { activeColumn = area == .text ? .text : .hex }

        // One click puts the caret, two take a group, three a line; the offsets stand for whole lines.
        let unit: HexLayout.Unit? =
            switch (area, event.clickCount) {
            case (.offsets, _), (_, 3...): .line
            case (_, 2): area == .text ? .byte : .group
            default: nil
            }
        let isAdding = event.modifierFlags.contains(.command)
        let isExtending = event.modifierFlags.contains(.shift)
        let before = editor.selection
        let anchor = isExtending ? before.anchor..<before.anchor : target(of: event, unit, in: area)

        track(from: event) { [self] event in
            let end = target(of: event, unit, in: area)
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

    /// The unit under the mouse, or the gap that is nearest to it if there is no unit.
    private func target(of event: NSEvent, _ unit: HexLayout.Unit?, in area: HexLayout.Area) -> Range<Int> {
        let (layout, place) = (hexLayout, place(of: event))
        if let unit { return layout.range(of: unit, at: place, in: area) }
        let gap = layout.gap(at: place, in: area)
        return gap..<gap
    }

    /// Follows the mouse until the button comes up, scrolling when it leaves the view.
    private func track(from event: NSEvent, _ update: (NSEvent) -> Void) {
        update(event)
        var last = event
        // Periodic events keep the scrolling going while the mouse rests outside. A second start would raise an exception;
        // this loop does not return to the app until the button is up, so there cannot be one.
        NSEvent.startPeriodicEvents(afterDelay: 0.1, withPeriod: Self.dragScrollPeriod)
        defer { NSEvent.stopPeriodicEvents() }
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .periodic]) {
            switch next.type {
            case .leftMouseUp: return
            case .leftMouseDragged: last = next
            default:
                // Only the clock scrolls. If each movement did as well, a trembling hand would scroll faster than a calm one.
                // Each tick counts the same, because these events do not say when they happened: their time is 0 (macOS 27.4).
                let y = convert(last.locationInWindow, from: nil).y
                let distance = y < 0 ? y : max(y - bounds.height, 0)
                guard isScrollable, distance != 0 else { continue }
                scroll(toY: origin.y + distance * Self.dragScrollRate * Self.dragScrollPeriod)
            }
            update(last)
        }
    }

    /// The further outside of the view the mouse is, the faster it scrolls: by so many times that distance in a second. As in
    /// Hex Fiend 2, which scrolled by the whole distance twenty times a second.
    private static let dragScrollRate: CGFloat = 20

    /// The seconds between two steps of that scrolling.
    static let dragScrollPeriod: TimeInterval = 0.03

    public override func menu(for event: NSEvent) -> NSMenu? {
        let place = place(of: event)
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
        let layout = hexLayout
        let columns = layout.columns
        let caret = editor.selection.caret
        let line = layout.range(of: .line, around: caret)
        // Whole lines of the page, less one to keep the eye oriented.
        let page = max(1, Int(bounds.height / metrics.lineHeight) - 1)
        switch motion {
        case .bytes(let count): editor.moveCaret(by: count, extending: isExtending)
        case .rows(let count): editor.moveCaret(by: count * columns, extending: isExtending)
        case .pages(let count):
            if isScrollable { scroll(toY: origin.y + CGFloat(count * page) * metrics.lineHeight) }
            editor.moveCaret(by: count * page * columns, extending: isExtending)
        case .groups(let count):
            let group = layout.range(of: .group, around: count < 0 ? max(caret - 1, 0) : caret)
            move(to: count < 0 ? group.lowerBound : group.upperBound, isExtending)
        case .lineStart: move(to: line.lowerBound, isExtending)
        // After the last byte of a line is before the first of the next: one place, shown there.
        case .lineEnd: move(to: line.upperBound, isExtending)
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
        let rectangle = NSRect(
            x: layout.x(of: caret, in: area(of: activeColumn)) - origin.x,
            y: layout.y(ofRow: layout.row(of: caret)) - origin.y, width: metrics.characterWidth,
            height: metrics.lineHeight)
        return window?.convertToScreen(convert(rectangle, to: nil)) ?? .zero
    }
}
