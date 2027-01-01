import AppKit
import HexFiendCore
import Testing

@testable import HexFiend

/// A window that hands out prepared events instead of waiting for real ones.
///
/// Waiting starts the event loop of AppKit. When that ends, it also stops the run loop in which Swift runs the tests, and the
/// process exits as if all had passed. It also moves the place of an event if the window was never shown (macOS 26.7).
private final class ScriptedWindow: NSWindow {
    var script: [NSEvent] = []

    override func nextEvent(matching mask: NSEvent.EventTypeMask) -> NSEvent? {
        script.isEmpty ? nil : script.removeFirst()
    }
}

/// A view in a window that is never shown.
func makeView(_ contents: ByteRope, mode: HexEditor.Mode = .insert) -> (HexView, NSWindow) {
    let view = HexView(editor: HexEditor(contents, mode: mode))
    view.style.columns = .fixed(16)
    let window = ScriptedWindow(
        contentRect: NSRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.titled], backing: .buffered,
        defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    window.makeFirstResponder(view)
    view.layoutSubtreeIfNeeded()
    return (view, window)
}

extension HexView {
    /// Does what the key bindings do for a key, by the name of the command without its colon.
    func press(_ commands: String...) {
        for command in commands { doCommand(by: Selector(command + ":")) }
    }

    func type(_ text: String) {
        insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// A point in the left half of a byte, where a click puts the caret before it.
    func point(at offset: Int, in area: HexLayout.Area = .hex) -> NSPoint {
        let layout = hexLayout
        return NSPoint(
            x: layout.x(of: offset, in: area) + layout.cellWidth(in: area) / 4 - origin.x,
            y: layout.y(ofRow: layout.row(of: offset)) + metrics.lineHeight / 2 - origin.y)
    }

    /// Presses the mouse button at the first point, goes to the others and lets go.
    ///
    /// The view follows the mouse in a loop of its own until the button is up, so everything after the first event has to be
    /// ready before that begins.
    func drag(_ points: NSPoint..., clicks: Int = 1, holding modifiers: NSEvent.ModifierFlags = []) throws {
        let (first, last) = (try #require(points.first), try #require(points.last))
        let script = try points.dropFirst().map { try event(.leftMouseDragged, $0, clicks, modifiers) }
        try drag(script: script, from: first, to: last, clicks: clicks, holding: modifiers)
    }

    /// Presses, plays the events, and lets go.
    func drag(
        script: [NSEvent], from first: NSPoint, to last: NSPoint, clicks: Int = 1,
        holding modifiers: NSEvent.ModifierFlags = []
    ) throws {
        let window = try #require(window as? ScriptedWindow)
        window.script = script + [try event(.leftMouseUp, last, clicks, modifiers)]
        mouseDown(with: try event(.leftMouseDown, first, clicks, modifiers))
        #expect(window.script.isEmpty)
    }

    func event(
        _ type: NSEvent.EventType, _ point: NSPoint, _ clicks: Int = 1, _ modifiers: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
        try #require(
            NSEvent.mouseEvent(
                with: type, location: convert(point, to: nil), modifierFlags: modifiers, timestamp: 0,
                windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
    }
}
