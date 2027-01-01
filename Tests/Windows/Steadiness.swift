import AppKit
import HexFiend

/// Checks that nothing in a window moves without a reason (docs/decisions/0017-steady-windows.md).
///
/// The checks know no single command. They go through the View menu and try whatever they find there, so a new item is covered as
/// soon as it exists.
final class Steadiness {
    private(set) var passed = 0
    private(set) var failures: [String] = []

    /// What somebody looks at, and what must not change by surprise.
    private struct Scene: Equatable, CustomStringConvertible {
        var window: NSRect
        /// Where the bytes are in the window.
        var bytes: NSRect
        var columns: Int
        var inspector: String
        /// The first byte on screen. Each document has its own.
        var top: Int

        var description: String {
            "window \(window), bytes \(bytes), \(columns) in a line from \(top), inspector \(inspector)"
        }
    }

    func check() async {
        let files = [200_000, 90_000].map(makeFile)
        defer { for file in files { try? FileManager.default.removeItem(at: file) } }
        await open(files[0])
        // Narrow enough for the inspector on a small screen. With more bytes in a line, there is no room for it on any.
        resize(toColumns: 16)
        for document in documents { document.session.view?.scroll(toOffset: 12_992) }

        await checkPanels()
        await checkSwitches("one document")
        await open(files[1])
        session.show(.data)
        await checkSwitches("two tabs with the inspector")
        session.showsInspector = false
        _ = await settledScene()
        front.setFrame(NSRect(x: 100, y: 100, width: front.minSize.width, height: 400), display: true)
        await checkSwitches("two tabs in the smallest window")
        for document in documents { document.close() }
    }

    // MARK: The rules

    /// **What opens beside the bytes doesn't move them,** and closing it puts everything back.
    private func checkPanels() async {
        for panel in Session.Panel.allCases {
            let before = await settledScene()
            session.show(panel)
            let open = await settledScene()
            expect(
                open.bytes == before.bytes && open.columns == before.columns && open.top == before.top,
                "“\(panel)” opens without moving the bytes", before, open)
            session.showsInspector = false
            let after = await settledScene()
            expect(after == before, "“\(panel)” closes and everything is as before", before, after)
        }
    }

    /// **Whatever somebody switches on and off again, everything is as before,** and **switching tabs changes nothing but the bytes.**
    private func checkSwitches(_ situation: String) async {
        guard let view = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == "View" }) else {
            return failures.append("There is no View menu.")
        }
        var tried = 0
        for menu in [view] + view.items.compactMap(\.submenu) {
            for item in menu.items where canTry(item) {
                let name = "\(situation): \(menu.title) > \(item.title)"
                // As after a move by hand, which is a new start. Otherwise an item could rely on what the one before it has left.
                front.setFrameOrigin(NSPoint(x: front.frame.minX == 100 ? 101 : 100, y: front.frame.minY))
                let before = await settledScene()
                let wasOn = itemsThatAreOn(in: menu)
                perform(item, in: menu)
                _ = await settledScene()
                await checkTabs(name)
                guard let back = opposite(of: item, in: menu, whenOnBefore: wasOn) else {
                    failures.append("\(name): nothing says how to take it back. Add it to `opposites`.")
                    continue
                }
                perform(back, in: menu)
                let after = await settledScene()
                expect(after == before, "\(name), and back", before, after)
                tried += 1
            }
        }
        // A check has to prove that it ran.
        if tried < 30 { failures.append("\(situation): only \(tried) items of the View menu were tried.") }
    }

    private func checkTabs(_ name: String) async {
        guard let group = front.tabGroup, group.windows.count > 1 else { return }
        let selected = group.selectedWindow
        defer { group.selectedWindow = selected }
        var expected = await settledScene()
        for window in group.windows {
            if window !== group.selectedWindow { narrowInspector(in: window) }
            group.selectedWindow = window
            // Right away as well: something that jumps back is still a jump.
            for scene in [scene, await settledScene()] {
                expected.top = scene.top
                expect(scene == expected, "\(name): the same in the tab “\(window.title)”", expected, scene)
            }
        }
    }

    // MARK: The menu

    /// Items without a mark, and what takes them back.
    private let opposites = ["Bigger": "Smaller", "Smaller": "Bigger", "Actual Size": "Actual Size"]

    /// Our own commands, without those that ask something first. The system's own, such as full screen, are not for an unseen window.
    private func canTry(_ item: NSMenuItem) -> Bool {
        item.representedObject != nil && !item.title.hasSuffix("…")
    }

    private func itemsThatAreOn(in menu: NSMenu) -> [NSMenuItem] {
        menu.update()
        return menu.items.filter { $0.state == .on }
    }

    private func perform(_ item: NSMenuItem, in menu: NSMenu) {
        menu.update()
        menu.performActionForItem(at: menu.index(of: item))
    }

    /// The item that was on before, if there can be only one, or else the same item again.
    private func opposite(of item: NSMenuItem, in menu: NSMenu, whenOnBefore before: [NSMenuItem]) -> NSMenuItem? {
        if let title = opposites[item.title] { return menu.item(withTitle: title) }
        let now = itemsThatAreOn(in: menu)
        if let replaced = before.first(where: { !now.contains($0) && $0 !== item }) { return replaced }
        return now.contains(item) || before.contains(item) ? item : nil
    }

    // MARK: The window

    private var documents: [Document] { NSDocumentController.shared.documents.compactMap { $0 as? Document } }
    private var front: NSWindow { NSApp.mainWindow ?? NSWindow() }
    private var session: Session { Session.current ?? documents[0].session }

    private var scene: Scene {
        guard let view = session.view else {
            return Scene(window: .zero, bytes: .zero, columns: 0, inspector: "", top: 0)
        }
        return Scene(
            window: front.frame, bytes: view.convert(view.bounds, to: nil), columns: view.columns,
            inspector: session.showsInspector ? "\(session.panel)" : "closed", top: view.visibleRange.lowerBound)
    }

    /// Waits until nothing has moved for a while. An animation takes a moment to begin.
    private func settledScene() async -> Scene {
        var last = scene
        var quiet = ContinuousClock.now
        let start = quiet
        while ContinuousClock.now - quiet < .seconds(0.1) || session.view?.heldColumns != nil {
            try? await Task.sleep(for: .milliseconds(10))
            let now = scene
            if now != last {
                last = now
                quiet = .now
            }
            if ContinuousClock.now - start > .seconds(5) {
                failures.append("The window does not come to rest: \(last)")
                break
            }
        }
        return last
    }

    private func resize(toColumns columns: Int) {
        guard let view = session.view else { return }
        let width = front.frame.width - view.frame.width + view.width(forColumns: columns)
        front.setFrame(NSRect(x: 100, y: 100, width: width, height: 600), display: true)
    }

    /// Makes an open inspector as narrow as possible. In a hidden tab, macOS 26 does that now and then by itself.
    private func narrowInspector(in window: NSWindow) {
        var next: NSView? = (window.windowController?.document as? Document)?.session.view
        while let view = next, !(view is NSSplitView) { next = view.superview }
        guard let split = next as? NSSplitView, session.showsInspector else { return }
        split.setPosition(split.bounds.width - DocumentView.inspectorWidths.lowerBound, ofDividerAt: 0)
        window.layoutIfNeeded()
    }

    private func open(_ file: URL) async {
        let old = front
        _ = try? await NSDocumentController.shared.openDocument(withContentsOf: file, display: true)
        guard let window = documents.last?.windowControllers.first?.window, documents.count > 1 else { return }
        // AppKit makes tabs by itself only for an app that somebody uses.
        if window.tabGroup !== old.tabGroup { old.addTabbedWindow(window, ordered: .above) }
    }

    private func makeFile(_ count: Int) -> URL {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).bin")
        try? Data((0..<count).map { UInt8(truncatingIfNeeded: $0) }).write(to: file)
        return file
    }

    private func expect(_ isTrue: Bool, _ rule: String, _ before: Scene, _ after: Scene) {
        if isTrue {
            passed += 1
        } else {
            failures.append(rule)
            print("✘ \(rule)\n    before: \(before)\n    after:  \(after)")
        }
    }
}
