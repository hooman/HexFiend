import AppKit
import HexFiendCore
import TestSupport
import Testing

@testable import HexFiend

/// The mouse, the keyboard, menus and input methods, from the event to the bytes.
@Suite struct InputTests {
    private let counting = ByteRope((0..<200).map { UInt8($0) })

    // MARK: The mouse

    @Test(arguments: [HexLayout.Area.hex, .binary, .text]) func `a click puts the caret under the mouse`(
        area: HexLayout.Area
    ) throws {
        let (view, _) = makeView(counting)
        view.style.showsBinary = true
        view.style.columns = .fixed(8)
        for offset in view.visibleRange {
            try view.drag(view.point(at: offset, in: area))
            #expect(view.editor.selection == Selection(caret: offset))
        }
        #expect(view.activeColumn == (area == .text ? .text : .hex))
    }

    @Test func `a click after the last byte goes to the end`() throws {
        let (view, _) = makeView([1, 2, 3])
        try view.drag(NSPoint(x: view.point(at: 3).x + 40, y: 300))
        #expect(view.editor.selection == Selection(caret: 3))
        view.editor.replaceContents(with: [], named: "")
        try view.drag(view.point(at: 0), clicks: 2)
        #expect(view.editor.selection == Selection(caret: 0))
    }

    @Test func `two clicks take a group and three a line`() throws {
        let (view, _) = makeView(counting)
        try view.drag(view.point(at: 22), clicks: 2)
        #expect(view.editor.selection == Selection(20..<24))
        try view.drag(view.point(at: 22, in: .text), clicks: 2)
        #expect(view.editor.selection == Selection(22..<23))
        try view.drag(view.point(at: 22), clicks: 3)
        #expect(view.editor.selection == Selection(16..<32))
        // The last line is shorter.
        try view.drag(view.point(at: 195), clicks: 3)
        #expect(view.editor.selection == Selection(192..<200))
    }

    @Test func `the offsets stand for whole lines`() throws {
        let (view, _) = makeView(counting)
        try view.drag(view.point(at: 16, in: .offsets))
        #expect(view.editor.selection == Selection(16..<32))
        try view.drag(view.point(at: 48, in: .offsets), view.point(at: 16, in: .offsets))
        #expect(view.editor.selection == Selection(anchor: 64, caret: 16))
    }

    @Test func `a trembling hand scrolls no faster than a calm one`() throws {
        /// How far ten ticks scroll with the mouse this far below the view, and so many movements before each of them.
        func scrolled(_ distance: CGFloat, movements: Int) throws -> CGFloat {
            let (view, _) = makeView(ByteRope(repeating: 0, count: 100_000))
            let outside = NSPoint(x: 200, y: view.bounds.height + distance)
            let movement = try view.event(.leftMouseDragged, outside)
            let step = try Array(repeating: movement, count: movements) + [tick()]
            try view.drag(
                script: [movement] + Array(repeating: step, count: 10).flatMap(\.self), from: view.point(at: 5),
                to: outside)
            return view.origin.y
        }
        let calm = try scrolled(50, movements: 0)
        #expect(calm > 0)
        #expect(try scrolled(50, movements: 9) == calm)
        #expect(try scrolled(100, movements: 1) == 2 * calm)
    }

    /// What `startPeriodicEvents` sends. Its time is always 0.
    private func tick() throws -> NSEvent {
        try #require(
            NSEvent.otherEvent(
                with: .periodic, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                subtype: 0, data1: 0, data2: 0))
    }

    @Test func `dragging selects in both directions`() throws {
        let (view, _) = makeView(counting)
        try view.drag(view.point(at: 5), view.point(at: 40))
        #expect(view.editor.selection == Selection(anchor: 5, caret: 40))
        try view.drag(view.point(at: 40), view.point(at: 60), view.point(at: 5))
        #expect(view.editor.selection == Selection(anchor: 40, caret: 5))
        // By groups, and back over the one it started with, which stays selected.
        try view.drag(view.point(at: 21), view.point(at: 33), view.point(at: 10), clicks: 2)
        #expect(view.editor.selection == Selection(anchor: 24, caret: 8))
    }

    @Test func `Shift stretches the selection`() throws {
        let (view, _) = makeView(counting)
        view.editor.select(20..<30)
        try view.drag(view.point(at: 50), holding: .shift)
        #expect(view.editor.selection == Selection(anchor: 20, caret: 50))
        try view.drag(view.point(at: 4), holding: .shift)
        #expect(view.editor.selection == Selection(anchor: 20, caret: 4))
    }

    @Test func `Command adds to the selection`() throws {
        let (view, _) = makeView(counting)
        view.editor.select(2..<4)
        try view.drag(view.point(at: 20), view.point(at: 26), holding: .command)
        #expect(view.editor.selection.ranges == RangeSet([2..<4, 20..<26]))
        try view.drag(view.point(at: 50), holding: .command)
        #expect(view.editor.selection.ranges == RangeSet([2..<4, 20..<26]))
        view.copy(nil)
        #expect(NSPasteboard.general.string(forType: .string) == "02 03 14 15 16 17 18 19")
    }

    @Test func `dragging out of the view scrolls`() throws {
        let (view, _) = makeView(ByteRope(repeating: 0, count: 100_000))
        let bottom = view.visibleRange.upperBound
        let outside = NSPoint(x: 200, y: view.bounds.height + 100)
        let ticks = try (0..<5).map { _ in try tick() }
        try view.drag(
            script: [try view.event(.leftMouseDragged, outside)] + ticks, from: view.point(at: 5), to: outside)
        #expect(view.origin.y >= 100)
        #expect(view.editor.selection.anchor == 5 && view.editor.selection.caret > bottom)
    }

    @Test func `scrolling with the wheel comes to an end`() throws {
        // The scroll view hands on what it does not need, and that came back to it for ever.
        let (view, _) = makeView([1, 2, 3])
        let event = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -50, wheel2: 0, wheel3: 0))
        view.scrollWheel(with: try #require(NSEvent(cgEvent: event)))
        #expect(view.origin.y == 0)
    }

    @Test func `the context menu is about what is under the mouse`() throws {
        let (view, _) = makeView(counting)
        view.editor.select(20..<30)
        let menu = try #require(view.menu(for: try view.event(.rightMouseDown, view.point(at: 25))))
        #expect(view.editor.selection == Selection(20..<30))
        #expect(menu.items.contains { $0.action == #selector(HexView.copy(_:)) })
        _ = view.menu(for: try view.event(.rightMouseDown, view.point(at: 40)))
        #expect(view.editor.selection == Selection(40..<41))
        let own = NSMenu()
        view.menu = own
        #expect(view.menu(for: try view.event(.rightMouseDown, view.point(at: 40))) === own)
    }

    // MARK: The keyboard

    @Test func `keys arrive`() throws {
        let (view, window) = makeView([0x11, 0x22])
        func press(_ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) throws {
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
            view.keyDown(with: try #require(event))
        }
        try press("\u{F703}", code: 124, [.function, .numericPad])
        #expect(view.editor.selection == Selection(caret: 1))
        try press("4", code: 21)
        try press("a", code: 0)
        #expect(try view.editor.contents.read(0..<3) == [0x11, 0x4A, 0x22])
    }

    /// Ten bytes in a line do not divide into groups of four, so each line ends with a shorter one.
    @Test func `moves by the groups that are on screen`() {
        let (view, _) = makeView(ByteRope(repeating: 0, count: 25))
        view.style.columns = .fixed(10)
        var places: [Int] = []
        for _ in 0..<9 {
            view.press("moveWordRight")
            places.append(view.editor.selection.caret)
        }
        #expect(places == [4, 8, 10, 14, 18, 20, 24, 25, 25])
        places = []
        for _ in 0..<9 {
            view.press("moveWordLeft")
            places.append(view.editor.selection.caret)
        }
        #expect(places == [24, 20, 18, 14, 10, 8, 4, 0, 0])
    }

    @Test func `moves by lines and pages`() {
        let (view, _) = makeView(ByteRope(repeating: 0, count: 100_000))
        view.editor.select(1605..<1605)
        view.press("moveToBeginningOfLineAndModifySelection")
        #expect(view.editor.selection == Selection(anchor: 1605, caret: 1600))
        view.press("moveToEndOfDocumentAndModifySelection")
        #expect(view.editor.selection == Selection(1605..<100_000))
        view.press("moveToBeginningOfDocument", "pageDown")
        let page = view.editor.selection.caret
        #expect(page > 0 && page.isMultiple(of: 16))
        #expect(view.visibleRange.contains(page) && view.visibleRange.lowerBound > 0)
        view.press("pageDownAndModifySelection", "pageUpAndModifySelection", "pageUp")
        #expect(view.editor.selection == Selection(caret: 0))
    }

    /// Every command, in any order and with every length of line, leaves a selection inside the document and in view.
    @Test func `the caret never gets lost`() throws {
        var random = SeededGenerator(seed: 2026)
        let names = [
            "moveLeft", "moveRight", "moveWordLeft", "moveWordRight", "moveUp", "moveDown", "pageUp", "pageDown",
            "moveToBeginningOfLine", "moveToEndOfLine", "moveToBeginningOfDocument", "moveToEndOfDocument",
        ]
        let (view, _) = makeView(ByteRope(repeating: 0, count: 5000))
        for step in 0..<2000 {
            if step.isMultiple(of: 100) { view.style.columns = .fixed(Int.random(in: 1...40, using: &random)) }
            let name = try #require(names.randomElement(using: &random))
            let anchor = view.editor.selection.anchor
            let isExtending = Bool.random(using: &random)
            view.press(isExtending ? name + "AndModifySelection" : name)
            let selection = view.editor.selection
            #expect(0...5000 ~= selection.caret, "\(name), step \(step)")
            #expect(isExtending ? selection.anchor == anchor : selection.isCaret, "\(name), step \(step)")
            let (visible, caret) = (view.visibleRange, selection.caret)
            #expect(visible.contains(caret) || caret == 5000 && visible.upperBound == 5000, "\(name), step \(step)")
        }
    }

    @Test func `scrolls without moving the caret`() {
        let (view, _) = makeView(ByteRope(repeating: 0, count: 100_000))
        view.press("scrollToEndOfDocument")
        #expect(view.visibleRange.upperBound == 100_000)
        view.press("scrollPageUp")
        #expect(view.visibleRange.upperBound < 100_000)
        view.press("scrollPageDown")
        #expect(view.visibleRange.upperBound == 100_000)
        view.press("scrollToBeginningOfDocument")
        #expect(view.visibleRange.lowerBound == 0 && view.editor.selection == Selection(caret: 0))
    }

    @Test func `Tab goes on when there is no other column`() {
        let (view, window) = makeView([1])
        let (before, after, container) = (HexView(), HexView(), NSView(frame: view.frame))
        window.contentView = container
        for each in [before, view, after] { container.addSubview(each) }
        (before.nextKeyView, view.nextKeyView, after.nextKeyView) = (view, after, before)
        view.style.showsText = false
        window.makeFirstResponder(view)
        view.press("insertTab")
        #expect(window.firstResponder === after)
        window.makeFirstResponder(view)
        view.press("insertBacktab")
        #expect(window.firstResponder === before)
    }

    @Test func `types only what the column can hold`() throws {
        let (view, _) = makeView([])
        view.type("de ad")
        view.type("x")
        view.press("insertNewline")
        #expect(try view.editor.contents.read(0..<view.editor.count) == [0xDE, 0xAD])
        view.press("insertBacktab", "insertNewline")
        view.style.encoding = .ascii
        view.type("é")
        #expect(try view.editor.contents.read(0..<view.editor.count) == [0xDE, 0xAD, 0x0A])
        view.press("moveToBeginningOfDocument", "deleteForward")
        #expect(try view.editor.contents.read(0..<view.editor.count) == [0xAD, 0x0A])
    }

    @Test func `nothing changes what is read-only`() throws {
        let (view, _) = makeView([1, 2, 3], mode: .readOnly)
        view.editor.select(0..<2)
        view.copy(nil)
        for column in [HexView.Column.hex, .text] {
            view.activeColumn = column
            view.type("12")
            view.press("insertNewline", "deleteBackward", "deleteForward")
            view.cut(nil)
            view.paste(nil)
            view.delete(nil)
        }
        let services = NSPasteboard.withUniqueName()
        services.setString("12", forType: .string)
        #expect(!view.readSelection(from: services))
        #expect(try view.editor.contents.read(0..<view.editor.count) == [1, 2, 3])
    }

    // MARK: Menus and services

    @Test func `offers only what is possible`() {
        let (view, _) = makeView([1, 2, 3])
        func allowed() -> [Bool] {
            [
                #selector(HexView.copy(_:)), #selector(HexView.copyAs(_:)), #selector(HexView.cut(_:)),
                #selector(HexView.paste(_:)), #selector(HexView.selectAll(_:)),
            ].map { view.validateUserInterfaceItem(NSMenuItem(title: "", action: $0, keyEquivalent: "")) }
        }
        #expect(allowed() == [false, false, false, true, true])
        view.selectAll(nil)
        #expect(allowed() == [true, true, true, true, true])
        view.editor.mode = .overwrite
        #expect(allowed() == [true, true, false, true, true])
        view.editor.mode = .readOnly
        #expect(allowed() == [true, true, false, false, true])
    }

    @Test func `copies in every format`() {
        let (view, _) = makeView([0xDE, 0xAD, 0xBE])
        view.editor.select(0..<2)
        let items = HexView.copyAsMenu().items
        #expect(items.count == CopyFormat.allCases.count)
        for (item, format) in zip(items, CopyFormat.allCases) {
            view.copyAs(item)
            #expect(NSPasteboard.general.string(forType: .string) == format.text(for: [0xDE, 0xAD]))
        }
    }

    @Test func `works with services`() throws {
        let (view, _) = makeView(ByteRope(Array("Hello".utf8)))
        #expect(view.validRequestor(forSendType: .string, returnType: nil) == nil)
        view.editor.select(0..<2)
        #expect(view.validRequestor(forSendType: .string, returnType: .string) as? HexView === view)
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        #expect(view.writeSelection(to: pasteboard, types: [.string]))
        #expect(pasteboard.string(forType: .string) == "48 65")
        view.activeColumn = .text
        pasteboard.clearContents()
        pasteboard.setString("J", forType: .string)
        #expect(view.readSelection(from: pasteboard))
        #expect(try view.editor.contents.read(0..<4) == Array("Jllo".utf8))
    }

    // MARK: Input methods and VoiceOver

    @Test func `text that is not finished stands for no bytes`() throws {
        let (view, _) = makeView([])
        view.activeColumn = .text
        view.style.encoding = .utf8
        let nowhere = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: nowhere)
        #expect(view.hasMarkedText() && view.markedRange() == NSRange(location: 0, length: 1))
        #expect(view.editor.count == 0)
        view.insertText(NSAttributedString(string: "é"), replacementRange: nowhere)
        #expect(!view.hasMarkedText() && view.markedRange().location == NSNotFound)
        #expect(try view.editor.contents.read(0..<2) == Array("é".utf8))
        #expect(view.selectedRange() == NSRange(location: 2, length: 0))
    }

    @Test func `an input method finds the caret`() {
        let (view, window) = makeView(ByteRope(repeating: 0, count: 100_000))
        view.scroll(toOffset: 50_000)
        view.editor.select(50_020..<50_020)
        let place = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
        #expect(place.contains(window.convertPoint(toScreen: view.convert(view.point(at: 50_020), to: nil))))
    }

    @Test func `VoiceOver reads the selection`() {
        let (view, _) = makeView([0xDE, 0xAD, 0xBE])
        #expect(view.accessibilityValue() as? String == "00000000: DE")
        #expect(view.accessibilitySelectedText() == nil)
        view.editor.select(1..<3)
        #expect(view.accessibilityValue() as? String == "00000001: AD BE")
        #expect(view.accessibilitySelectedText() == "AD BE")
        view.press("moveToEndOfDocument")
        #expect(view.accessibilityValue() as? String == "00000003: ")
        view.editor.select(1..<3)
        view.editor.addBookmark(label: "Header", named: "")
        #expect(view.accessibilityValue() as? String == "00000001: AD BE, bookmark number 1, Header")
        view.editor.select(2..<2)
        view.editor.addBookmark(named: "")
        #expect(
            view.accessibilityValue() as? String
                == "00000002: BE, bookmark number 1, Header, bookmark number 2")
    }
}
