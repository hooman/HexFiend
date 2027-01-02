import AppKit
import HexFiend

/// Checks that nothing in a window moves without a reason (docs/decisions/0017-steady-windows.md).
///
/// The checks know no single command. They go through the View menu and try whatever they find there, so a new item is covered as
/// soon as it exists.
final class Steadiness {
    /// The checks take a while, mostly with waiting. So each part can run in a process of its own, beside the others.
    enum Part: String, CaseIterable {
        /// One document.
        case one
        /// Two tabs that nobody has made different, with the inspector and in the smallest window.
        case two
        case smallest
        /// Three tabs, of which one becomes a window of its own.
        case tearing
        /// A second tab that somebody changes, beside one with the inspector, beside one without, and in the smallest window.
        case besideOpen = "beside-open"
        case besideClosed = "beside-closed"
        case besideSmallest = "beside-smallest"
    }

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

    func check(_ part: Part) async {
        let files = [200_000, 90_000, 90_000].map(makeFile)
        defer { for file in files { try? FileManager.default.removeItem(at: file) } }
        await open(files[0])
        // Narrow enough for the inspector on a small screen. With more bytes in a line, there is no room for it on any.
        resize(toColumns: 16)
        session.view?.scroll(toOffset: 12_992)
        if part == .one {
            await checkPanels()
            await checkDrag()
            await checkSwitches("one document")
        } else {
            await open(files[1])
            if part == .tearing { await open(files[2]) }
            session.show(.data)
            // Nobody can switch to another tab in the same moment.
            _ = await settledScene()
            await checkTwoTabs(part, second: files[1])
        }
        for document in documents { document.close() }
    }

    private func checkTwoTabs(_ part: Part, second: URL) async {
        switch part {
        case .one: break
        case .tearing: await checkTearingOff()
        case .two:
            await checkHurry(second)
            await checkClickOnTab(second)
            await checkSwitches("two tabs with the inspector")
        case .smallest:
            await makeSmallest()
            await checkClicks()
            await checkSwitches("two tabs in the smallest window")
        // The change above was in the first tab. So those in the second one are for that tab alone.
        case .besideOpen:
            select(second)
            await checkSwitches("a second tab beside one with the inspector", isSecond: true)
            await checkNarrow(second)
        case .besideClosed:
            session.showsInspector = false
            _ = await settledScene()
            select(second)
            await checkSwitches("a second tab beside one without the inspector", isSecond: true)
        case .besideSmallest:
            await makeSmallest()
            select(second)
            await checkSwitches("a second tab in the smallest window", isSecond: true)
        }
    }

    /// Somebody has chosen long lines and made the window narrower than they are. It still has the same size in both tabs, and the
    /// bytes of the second one get the room of its inspector.
    private func checkNarrow(_ second: URL) async {
        front.tabGroup?.selectedWindow = documents[0].session.view?.window
        _ = await settledScene()
        for width in [830.0, 960] {
            // As macOS does it when somebody puts a window beside another one. The bytes don't need all of it.
            front.setFrame(NSRect(x: 100, y: 100, width: width, height: 500), display: true)
            _ = await settledScene()
            select(second)
            _ = await settledScene()
            // The inspector of the first tab becomes wider by that, to fill the margin.
            session.showsInspector = false
            _ = await settledScene()
            let size = front.delegate?.windowWillResize?(front, to: NSSize(width: 500, height: 500)) ?? front.frame.size
            front.setFrame(NSRect(origin: front.frame.origin, size: size), display: true)
            let before = await settledScene()
            front.tabGroup?.selectedWindow = documents[0].session.view?.window
            for after in [scene, await settledScene()] {
                expect(after.window == before.window, "a tab with a wide inspector in a narrow window", before, after)
            }
            select(second)
            session.showsInspector = true
            _ = await settledScene()
            front.tabGroup?.selectedWindow = documents[0].session.view?.window
            _ = await settledScene()
        }
        session.set(\.style.columns, to: .fixed(32))
        _ = await settledScene()
        front.setFrame(NSRect(x: 100, y: 100, width: 800, height: 500), display: true)
        _ = await settledScene()
        select(second)
        let before = await settledScene()
        session.showsInspector = false
        let closed = await settledScene()
        expect(
            closed.window == before.window, "a narrow window stays when a second tab closes its inspector", before,
            closed)
        session.showsInspector = true
        let after = await settledScene()
        expect(after == before, "a narrow window, and back", before, after)
    }

    private func makeSmallest() async {
        session.showsInspector = false
        _ = await settledScene()
        front.setFrame(NSRect(x: 100, y: 100, width: front.minSize.width, height: 400), display: true)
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
    ///
    /// - Parameter isSecond: Whether another tab was changed first. Then the other rule holds: **what somebody changes in a second tab
    ///   stays there,** and only the window has the same size in all of them.
    private func checkSwitches(_ situation: String, isSecond: Bool = false) async {
        guard let view = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == "View" }) else {
            return failures.append("There is no View menu.")
        }
        var tried = 0
        for menu in [view] + view.items.compactMap(\.submenu) {
            for item in menu.items where canTry(item) {
                let name = "\(situation): \(menu.title) > \(item.title)"
                // As after a move by hand, which is a new start. Otherwise an item could rely on what the one before it has left.
                front.setFrameOrigin(NSPoint(x: front.frame.minX == 100 ? 101 : 100, y: front.frame.minY))
                let before = isSecond ? await scenesOfAllTabs() : [await settledScene()]
                let wasOn = itemsThatAreOn(in: menu)
                let others = settingsOfOthers
                perform(item, in: menu)
                let changed = await settledScene()
                if isSecond {
                    expect(settingsOfOthers == others, "\(name): only in this tab", before[0], changed)
                    await checkWindow(name)
                } else {
                    await checkTabs(name)
                }
                guard let back = opposite(of: item, in: menu, whenOnBefore: wasOn) else {
                    failures.append("\(name): nothing says how to take it back. Add it to `opposites`.")
                    continue
                }
                perform(back, in: menu)
                let after = isSecond ? await scenesOfAllTabs() : [await settledScene()]
                for (before, after) in zip(before, after) {
                    expect(after == before, "\(name), and back", before, after)
                }
                expect(!session.settings.hasOwn, "\(name), and back: follows the window again", before[0], after[0])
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

    /// A divider that somebody drags stays there, and the next inspector is as wide.
    private func checkDrag() async {
        session.showsInspector = true
        _ = await settledScene()
        guard let split = splitView(of: session), let pane = split.arrangedSubviews.last else {
            return failures.append("There is no inspector to drag.")
        }
        let start = split.convert(NSPoint(x: pane.frame.minX - 1, y: split.bounds.midY), to: nil)
        func post(_ type: NSEvent.EventType, _ distance: CGFloat) {
            let point = NSPoint(x: start.x - distance, y: start.y)
            if let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: front.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
            {
                NSApp.postEvent(event, atStart: false)
            }
        }
        Mouse.isDown = true
        post(.leftMouseDown, 0)
        for distance in stride(from: 10.0, through: 60, by: 10) {
            Mouse.location = front.convertPoint(toScreen: NSPoint(x: start.x - distance, y: start.y))
            post(.leftMouseDragged, distance)
            try? await Task.sleep(for: .milliseconds(30))
        }
        post(.leftMouseUp, 60)
        try? await Task.sleep(for: .milliseconds(50))
        Mouse.isDown = false
        try? await Task.sleep(for: .milliseconds(100))
        let dragged = await settledScene()
        expect(abs(pane.frame.width - 380) < 2, "a divider that somebody drags stays there", dragged, dragged)
        session.showsInspector = false
        _ = await settledScene()
        session.showsInspector = true
        let again = await settledScene()
        expect(again == dragged, "the inspector opens as wide as somebody made it", dragged, again)
        session.showsInspector = false
        _ = await settledScene()
    }

    /// Somebody who holds the button down somewhere else, while the inspector moves, drags nothing.
    private func checkClicks() async {
        Mouse.location = NSPoint(x: front.frame.midX, y: front.frame.midY)
        for release in [60, 120] {
            let before = await settledScene()
            for _ in 1...2 {
                // Down before it begins: that is when AppKit says that the window changes its size.
                Mouse.isDown = true
                session.showsInspector.toggle()
                try? await Task.sleep(for: .milliseconds(30))
                // Where the window ends after it let go is a race, mostly with the right result. So look at the cause as well.
                expect(session.view?.heldColumns != nil, "a click does not stop the inspector", before, scene)
                try? await Task.sleep(for: .milliseconds(release))
                Mouse.isDown = false
                _ = await settledScene()
            }
            let after = await settledScene()
            expect(after == before, "a click of \(release) milliseconds while the inspector moves", before, after)
        }
    }

    /// A tab that somebody drags out of the window looks the same as a window of its own, and so does the one that stays.
    private func checkTearingOff() async {
        for showsInspector in [true, false] {
            guard let group = front.tabGroup, group.windows.count == 3 else {
                return failures.append("There are no three tabs.")
            }
            group.selectedWindow = documents[0].session.view?.window
            session.showsInspector = showsInspector
            let before = await settledScene()
            let torn = front
            if showsInspector {
                // What macOS 26 does now and then: the window of a hidden tab has just enough room for the narrowest inspector.
                for window in group.windows where window !== torn {
                    var frame = window.frame
                    frame.size.width -= DocumentView.usualInspectorWidth - DocumentView.inspectorWidths.lowerBound
                    window.setFrame(frame, display: false)
                    window.layoutIfNeeded()
                    narrowInspector(in: window)
                }
            }
            torn.moveTabToNewWindow(nil)
            torn.setFrameOrigin(NSPoint(x: 300, y: 100))
            // Without looking at it: AppKit makes the tab group of a new window only when somebody asks for it. If that is SwiftUI in the
            // middle of an update, the app ends here.
            try? await Task.sleep(for: .milliseconds(400))
            _ = await settledScene()
            let rest = documents[1].session.view?.window?.tabGroup?.selectedWindow ?? torn
            for window in [torn, rest] {
                guard let session = (window.windowController?.document as? Document)?.session, let view = session.view
                else { continue }
                let isSame =
                    view.columns == before.columns && view.frame.width == before.bytes.width
                    && window.frame.width == before.window.width && session.showsInspector == showsInspector
                let name = window === torn ? "goes" : "stays"
                expect(isSame, "the tab that \(name), with the inspector: \(showsInspector)", before, scene)
            }
            rest.addTabbedWindow(torn, ordered: .above)
            _ = await settledScene()
        }
    }

    /// Who clicks a tab has the button down while it comes to the front.
    private func checkClickOnTab(_ second: URL) async {
        let first = documents[0].session.view?.window
        front.tabGroup?.selectedWindow = first
        let before = await settledScene()
        guard let window = documents[1].session.view?.window else { return failures.append("There is no second tab.") }
        narrowInspector(in: window)
        Mouse.location = NSPoint(x: front.frame.midX, y: front.frame.maxY - 60)
        Mouse.isDown = true
        select(second)
        try? await Task.sleep(for: .milliseconds(90))
        Mouse.isDown = false
        try? await Task.sleep(for: .milliseconds(100))
        var after = await settledScene()
        after.top = before.top
        expect(after == before, "a click on another tab", before, after)
        front.tabGroup?.selectedWindow = first
    }

    /// Somebody who switches to another tab while the inspector still moves finds the window as it will stay.
    private func checkHurry(_ second: URL) async {
        let first = documents[0].session.view?.window
        for name in ["closes", "opens"] {
            _ = await settledScene()
            session.showsInspector.toggle()
            try? await Task.sleep(for: .milliseconds(60))
            select(second)
            let atOnce = scene
            try? await Task.sleep(for: .seconds(1))
            let later = await settledScene()
            expect(later == atOnce, "a switch while the inspector \(name)", atOnce, later)
            front.tabGroup?.selectedWindow = first
        }
    }

    /// Tabs that look different still have the same window.
    private func checkWindow(_ name: String) async {
        guard let group = front.tabGroup else { return failures.append("\(name): there are no tabs.") }
        let selected = group.selectedWindow
        defer { group.selectedWindow = selected }
        let frame = front.frame
        for window in group.windows {
            group.selectedWindow = window
            for scene in [scene, await settledScene()] {
                var expected = scene
                expected.window = frame
                expect(scene == expected, "\(name): the window stays for “\(window.title)”", expected, scene)
                // Nobody can read a line that ends outside of the window. Only a number that somebody has chosen may do that.
                let needed = session.view?.width(forColumns: scene.columns) ?? 0
                let isChosen = session.style.columns != .automatic
                expect(
                    isChosen || needed <= scene.bytes.width, "\(name): lines fit in “\(window.title)”", expected, scene)
            }
        }
    }

    /// What is on screen in each tab, beginning with the one in front.
    private func scenesOfAllTabs() async -> [Scene] {
        var scenes = [await settledScene()]
        guard let group = front.tabGroup, let selected = group.selectedWindow else { return scenes }
        for window in group.windows where window !== selected {
            group.selectedWindow = window
            scenes.append(await settledScene())
        }
        group.selectedWindow = selected
        _ = await settledScene()
        return scenes
    }

    /// What the View menu has changed in the tabs behind this one.
    private var settingsOfOthers: [ViewSettings] {
        documents.filter { $0.session !== session }.map(\.session.settings.values)
    }

    private func select(_ file: URL) {
        let window = documents.first { $0.fileURL?.lastPathComponent == file.lastPathComponent }?.windowControllers
            .first?.window
        front.tabGroup?.selectedWindow = window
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
    ///
    /// On a busy machine, the time can be over before the app has had a turn to do anything. So the turns count as well.
    private func settledScene() async -> Scene {
        var last = scene
        var (quiet, turns) = (ContinuousClock.now, 0)
        let start = quiet
        while turns < 10 || ContinuousClock.now - quiet < .seconds(0.1) || session.view?.heldColumns != nil {
            try? await Task.sleep(for: .milliseconds(10))
            let now = scene
            turns += 1
            if now != last {
                last = now
                (quiet, turns) = (.now, 0)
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
        guard let document = window.windowController?.document as? Document, session.showsInspector,
            let split = splitView(of: document.session)
        else { return }
        split.setPosition(split.bounds.width - DocumentView.inspectorWidths.lowerBound, ofDividerAt: 0)
        window.layoutIfNeeded()
    }

    private func splitView(of session: Session) -> NSSplitView? {
        var next: NSView? = session.view
        while let view = next, !(view is NSSplitView) { next = view.superview }
        return next as? NSSplitView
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
