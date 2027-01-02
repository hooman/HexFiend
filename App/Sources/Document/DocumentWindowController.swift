import AppKit
import HexFiend
import HexFiendModels
import SwiftUI

/// The window of a document.
final class DocumentWindowController: NSWindowController, NSWindowDelegate {
    init(session: Session) {
        // The window will become a tab of the one in front. If it doesn't, it gets its own look later.
        look = Self.inFront?.look ?? session.look
        settings = TabSettings(following: Self.inFront?.settings.window ?? WindowSettings(Settings.shared.latest))
        (session.look, session.settings) = (look, settings)
        let content = NSHostingController(rootView: DocumentView(session: session))
        // Lets the SwiftUI view fill in the toolbar.
        content.sceneBridgingOptions = [.toolbars]
        content.sizingOptions = [.minSize]
        let window = NSWindow(contentViewController: content)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        // Enough for 32 bytes in a line with the usual font, and still for 16 beside the inspector. `fit` takes away the rest.
        window.setContentSize(NSSize(width: 980, height: 620))
        window.center()
        window.toolbarStyle = .unified
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "document"
        super.init(window: window)
        shouldCascadeWindows = true
        windowFrameAutosaveName = "Document"
        window.layoutIfNeeded()
        let width = UserDefaults.standard.double(forKey: Self.widthKey)
        if width > 0, let view = session.view {
            setWidth(min(window.frame.width - view.frame.width + width, screen.width))
        }
        window.delegate = self
        NotificationCenter.default.addObserver(
            self, selector: #selector(dividerDidMove), name: NSSplitView.didResizeSubviewsNotification, object: nil)
        tabObservers = [
            window.observe(\.tabGroup?.windows) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.shareLook() }
            },
            window.observe(\.tabGroup?.selectedWindow, options: .old) { [weak self] _, change in
                MainActor.assumeIsolated { self?.tabDidChange(from: change.oldValue ?? nil) }
            },
        ]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Windows are made in code.") }

    /// Shows another document from now on.
    func show(_ session: Session) {
        (contentViewController as? NSHostingController<DocumentView>)?.rootView = DocumentView(session: session)
        // Whoever opened the document may want to scroll right away, and that needs the new hex view.
        window?.layoutIfNeeded()
        // The window may be the main one already, and then it does not become that again.
        Task { focusIfNew() }
    }

    func windowDidBecomeMain(_ notification: Notification) {
        // SwiftUI makes the views of a new window a moment later.
        Task {
            focusIfNew()
            shareLook()
        }
    }

    /// The first time, the keyboard belongs to the bytes.
    private func focusIfNew() {
        guard let window, let session = (document as? Document)?.session, window.firstResponder === window else {
            return
        }
        session.focusBytes()
    }

    // MARK: Width

    // A window is as wide as its bytes, as in Hex Fiend 2. Anything more would be an empty margin beside them, because a line gets
    // longer in steps. Only the smallest window can have one, which is wider than eight bytes for the sake of the bars, and a
    // window that fills the screen.

    override var document: AnyObject? {
        didSet {
            (document as? Document)?.session.look = look
            (document as? Document)?.session.settings = settings
            // The hex view has to exist before it can say how much room it needs.
            window?.layoutIfNeeded()
            if let view { resize(forBytes: view.frame.width) }
        }
    }

    private var view: HexView? { (document as? Document)?.session.view }

    /// Whether the window is not a tab behind another one. Those get the frame of the one in front when it's their turn.
    private var isInFront: Bool { window != nil && front === self }

    /// Whether the window may choose its width.
    private var canResize: Bool { isInFront && !isFullScreen }

    private var screen: NSRect { (window?.screen ?? .main)?.visibleFrame ?? .infinite }

    func windowWillResize(_ window: NSWindow, to size: NSSize) -> NSSize {
        // If only the height changes, the width must not jump. And in full screen AppKit asks as well, but a window that isn't as
        // wide as the screen has black bars beside it.
        guard size.width != window.frame.width, !isFullScreen else { return size }
        return NSSize(width: width(upTo: size.width), height: size.height)
    }

    /// What the zoom button does: as tall as the screen, but only as wide as the bytes, and moved no further than necessary.
    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame screen: NSRect) -> NSRect {
        var frame = frame(width: width(upTo: screen.width), x: window.frame.minX, on: screen)
        frame.origin.y = screen.minY
        frame.size.height = screen.height
        return frame
    }

    /// Gives the window the width for so many bytes in a line, but not more than the screen has.
    func fit(columns: Int) {
        guard isInFront else {
            // Its offsets may need more room than those of the tab in front.
            if let view = front.view { front.fit(columns: view.columns) }
            return
        }
        guard let window, view != nil else { return }
        guard change == nil else {
            change?.columns = columns
            return
        }
        if canResize {
            var place = currentPlace
            // Not as many as there are: the screen may have had no room for more, or the smallest window too much.
            if isAutomatic, place.columns == 0 { place.columns = columns }
            place.cut = nil
            setInspector(look.chosenInspectorWidth)
            let wanted = self.width(for: place) + widthOfTheRest
            let width = wanted > screen.width ? self.width(upTo: screen.width) : max(wanted, smallestWidth)
            window.setFrame(frame(width: width, x: place.x, on: screen), display: true)
            look.last = (place, window.frame)
        }
        fillMargin()
    }

    /// Remembers how the bytes are, for when somebody takes a change back. Call it just before the change.
    func rememberPlace() {
        guard canResize, change == nil, let window else { return }
        look.last = (currentPlace, window.frame)
    }

    /// The place that still counts, or else what is there.
    private var currentPlace: WindowLook.Place {
        guard let window, let view else { return .init(columns: 0, x: 0) }
        if let last = look.last, last.frame == window.frame { return last.place }
        let columns = columnsForAll
        let isCut = view.frame.width < self.width(forColumns: columns)
        return .init(columns: columns, cut: isCut ? view.frame.width - spare : nil, x: window.frame.minX)
    }

    /// How much room a place gives to the bytes of this tab.
    private func width(for place: WindowLook.Place) -> CGFloat {
        place.cut.map { $0 + spare } ?? width(forColumns: place.columns)
    }

    /// Gives the bytes this much room, or a little less if there would be an empty margin.
    private func resize(forBytes width: CGFloat) {
        guard canResize else { return }
        setWidth(self.width(upTo: min(width + widthOfTheRest, screen.width)))
    }

    private func setWidth(_ width: CGFloat) {
        guard let window, width != window.frame.width else { return }
        window.setFrame(frame(width: width, x: window.frame.minX, on: screen), display: true)
    }

    /// The map and the inspector. They keep their width when the window changes.
    private var widthOfTheRest: CGFloat {
        guard let window, let view else { return 0 }
        return window.frame.width - view.frame.width
    }

    /// The width of a window without an empty margin. At most this much, unless the smallest window is wider.
    private func width(upTo width: CGFloat) -> CGFloat {
        guard window != nil, view != nil else { return width }
        let columns = columns(forWidth: width - widthOfTheRest)
        return max(min(self.width(forColumns: columns) + widthOfTheRest, width), smallestWidth)
    }

    /// The window with another width, as near to a place as the screen allows.
    private func frame(width: CGFloat, x: CGFloat, on screen: NSRect) -> NSRect {
        guard let old = window?.frame else { return screen }
        return NSRect(x: max(min(x, screen.maxX - width), screen.minX), y: old.minY, width: width, height: old.height)
    }

    // MARK: Tabs that need more room

    // All tabs have the same window, and switching between them must not change its size. So it fits the one that needs the most, and
    // the others get more room than that. They need the same unless a tab has a very large file, with longer offsets, or somebody has
    // made one look different, for example without the inspector. Widths are those of the bytes in this tab.

    /// What a tab has beside its bytes when nothing is moving.
    private var widthBesideBytes: CGFloat {
        let values = settings.values
        return (values.showsMap ? DocumentView.mapWidth : 0)
            + (values.inspector != nil ? look.chosenInspectorWidth : 0)
    }

    /// How much more another tab has beside its bytes than this one.
    private func excess(of tab: DocumentWindowController) -> CGFloat { tab.widthBesideBytes - widthBesideBytes }

    /// How much more the one with the most has. Never less than nothing, because this tab is one of them.
    private var spare: CGFloat { tabs.map(excess).max() ?? 0 }

    private var isAutomatic: Bool { settings.values.style.columns == .automatic }

    /// How many bytes fit into a line in each tab. A tab with a fixed number has nothing to say about that, unless all have one.
    private func columns(forWidth width: CGFloat) -> Int {
        let automatic = tabs.filter(\.isAutomatic)
        return (automatic.isEmpty ? tabs : automatic)
            .compactMap { $0.view?.columns(forWidth: width - excess(of: $0)) }.min() ?? 0
    }

    /// The width with which each tab has room for so many bytes in a line, or for its fixed number.
    private func width(forColumns columns: Int) -> CGFloat {
        tabs.compactMap { tab in
            guard let view = tab.view else { return nil }
            let needed =
                if case .fixed(let number) = tab.settings.values.style.columns { number } else {
                    // With no room at all there is still one group of bytes. It may be longer than the line was before.
                    max(columns, view.columns(forWidth: 0))
                }
            return view.width(forColumns: needed) + excess(of: tab)
        }.max() ?? 0
    }

    /// How many bytes a line has in the tab that needs the most, or 0 if all tabs have a fixed number.
    ///
    /// Of those that look the same, this one counts: a file that has just come may be larger and need a wider window.
    private var columnsForAll: Int {
        guard let view else { return 0 }
        let style = settings.values.style
        let different = tabs.filter { excess(of: $0) != 0 || $0.settings.values.style != style }
        return
            ((isAutomatic ? [view.columns(forWidth: view.frame.width)] : [])
            + different.filter(\.isAutomatic).compactMap {
                $0.view?.columns(forWidth: view.frame.width - excess(of: $0))
            }).min() ?? 0
    }

    /// The smallest width of the window in which every tab can still be. Otherwise AppKit would make it wider at a switch.
    private var smallestWidth: CGFloat { max(window?.minSize.width ?? 0, smallestElsewhere) }

    /// The smallest width for another tab, if that one has the inspector and this one does not.
    private var smallestElsewhere: CGFloat {
        guard settings.values.inspector == nil, tabs.contains(where: { $0.settings.values.inspector != nil }) else {
            return 0
        }
        return DocumentView.smallestWidth + look.chosenInspectorWidth
    }

    // MARK: The inspector

    /// SwiftUI has no way to change the width of an open inspector, but the split view behind it does.
    private var split: NSSplitView? {
        var next: NSView? = view
        while let view = next, !(view is NSSplitView) { next = view.superview }
        return next as? NSSplitView
    }

    /// How much of the inspector there is at the moment.
    private var visibleInspector: CGFloat {
        guard let split, split.arrangedSubviews.count > 1, let pane = split.arrangedSubviews.last, !pane.isHidden else {
            return 0
        }
        return split.bounds.maxX - pane.frame.minX
    }

    /// Changes the width of the open inspector, in all tabs.
    private func setInspector(_ width: CGFloat) {
        look.inspectorWidth = width
        for tab in tabs { tab.moveDivider(to: width) }
    }

    private func moveDivider(to width: CGFloat) {
        guard let split, visibleInspector > 0, width != visibleInspector else { return }
        isArranging = true
        split.setPosition(split.bounds.width - width, ofDividerAt: 0)
        window?.layoutIfNeeded()
        isArranging = false
    }

    /// Divides a width between the bytes and the inspector.
    ///
    /// As many bytes as possible fit beside the inspector that somebody wanted. What would be an empty margin then makes the
    /// inspector wider, within reason.
    private func divide(_ width: CGFloat) -> (columns: Int, inspector: CGFloat) {
        let chosen = look.chosenInspectorWidth
        let columns = columns(forWidth: width - chosen)
        let map = widthOfTheRest - visibleInspector
        let most = min(DocumentView.inspectorWidths.upperBound, width - (DocumentView.smallestWidth - map))
        return (columns, max(chosen, min(width - self.width(forColumns: columns), most)))
    }

    private func fillMargin() {
        guard change == nil, isInFront, let view, visibleInspector > 0 else { return }
        setInspector(divide(view.frame.width + visibleInspector).inspector)
    }

    /// Whether the pointer holds the divider. That the button is down alone says nothing: a click on another tab moves it as well.
    private var isDraggingDivider: Bool {
        guard NSEvent.pressedMouseButtons & 1 != 0, let window, let split else { return false }
        let pointer = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let divider = split.convert(NSPoint(x: split.bounds.maxX - visibleInspector, y: 0), to: nil).x
        // The inspector reaches up behind the toolbar and the tabs.
        return abs(pointer.x - divider) < 12 && window.contentLayoutRect.contains(pointer)
    }

    private var isArranging = false
    private var settling: Task<Void, Never>?

    /// Somebody drags the divider. Afterwards, the window gives up what the bytes cannot use, or else the inspector takes it.
    @objc private func dividerDidMove(_ notification: Notification) {
        guard !isArranging, isDraggingDivider, isInFront, change == nil,
            notification.object as? NSSplitView === split, DocumentView.inspectorWidths.contains(visibleInspector)
        else { return }
        look.chosenInspectorWidth = visibleInspector
        settling?.cancel()
        settling = Task { [weak self] in
            while !Task.isCancelled, NSEvent.pressedMouseButtons & 1 != 0 { try? await Task.sleep(for: .seconds(0.05)) }
            guard !Task.isCancelled, let self, let view else { return }
            setInspector(look.chosenInspectorWidth)
            resize(forBytes: view.frame.width)
            fillMargin()
        }
    }

    // MARK: Things that come and go beside the bytes

    // When the inspector or the map opens or closes, the bytes stay as they are, and the window makes the room. If the screen has
    // no more, and in full screen, the empty margin goes first. Only then do lines get shorter, and only once.

    enum Part { case inspector, map }

    private struct Change {
        /// Nothing in full screen, where the window stays as it is.
        var place: WindowLook.Place?
        /// How wide the things beside the bytes will be in the end, and the window.
        var rest: CGFloat = 0
        var frame: NSRect = .zero
        /// What somebody chose in the meantime.
        var columns: Int?
    }
    private var change: Change?
    private var release: Task<Void, Never>?

    /// Changes settings, and makes the room for what opens or closes by that in the tab in front.
    func makeRoom(during change: () -> Void) {
        let front = front
        let before = front.settings.values
        front.rememberPlace()
        change()
        let after = front.settings.values
        if after.showsMap != before.showsMap { front.makeRoom(for: .map, opens: after.showsMap) }
        if (after.inspector == nil) != (before.inspector == nil) {
            front.makeRoom(for: .inspector, opens: after.inspector != nil)
        }
        // A tab behind it may need more room now.
        if after == before, front !== self, let view = front.view { front.fit(columns: view.columns) }
    }

    /// Changes a setting in all windows and tabs, also in those where somebody has chosen something else.
    static func setEverywhere<Value: Equatable>(_ setting: WritableKeyPath<ViewSettings, Value>, to value: Value) {
        for controller in NSApp.windows.compactMap({ $0.windowController as? DocumentWindowController })
        where controller.front === controller {
            controller.makeRoom {
                for tab in controller.tabs { tab.settings.setForWindow(setting, to: value) }
            }
        }
    }

    /// Keeps the bytes still while something beside them opens or closes. Call it just before that begins.
    ///
    /// The window moves at the same time and in the same way as SwiftUI moves the inspector. It must not follow the inspector step by
    /// step: those steps happen while AppKit arranges the window, and if that changes its size then, AppKit stops the app.
    private func makeRoom(for part: Part, opens: Bool) {
        guard let window, let view, isInFront else { return }
        if change == nil {
            change = Change(place: isFullScreen ? nil : currentPlace)
            NotificationCenter.default.addObserver(
                self, selector: #selector(viewDidChange), name: NSView.frameDidChangeNotification, object: view)
        }
        let widest = isFullScreen ? window.frame.width : max(screen.width, window.frame.width)
        let map = widthOfTheRest - visibleInspector
        var rest = widthOfTheRest
        var smallest = DocumentView.smallestWidth
        switch part {
        case .map:
            rest += opens ? DocumentView.mapWidth : -DocumentView.mapWidth
            smallest += visibleInspector
        case .inspector where opens:
            let width = isFullScreen ? divide(widest - map).inspector : look.chosenInspectorWidth
            look.inspectorWidth = width
            rest = map + width
            smallest += width
        case .inspector: rest = map
        }
        // What the bytes get in the end, without a margin in a window.
        let room = widest - rest
        let wanted = min(change?.place.map(width) ?? room, room)
        let fitting = self.columns(forWidth: wanted)
        let bytes = min(wanted, self.width(forColumns: fitting))
        let width = max(bytes + rest, smallest, smallestElsewhere)
        // Fewer at once, and more when there is room for them.
        view.heldColumns = min(view.columns, view.columns(forWidth: change?.place == nil ? room : width - rest))
        change?.rest = rest
        change?.frame = window.frame
        if let place = change?.place {
            let frame = frame(width: width, x: place.x, on: screen)
            change?.frame = frame
            if part == .map {
                window.setFrame(frame, display: false)
            } else {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.25
                    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    window.animator().setFrame(frame, display: true)
                }
            }
        }
        releaseLater()
    }

    @objc private func viewDidChange() {
        guard change != nil else { return }
        if hasArrived {
            // Not now: the views are still being arranged.
            Task { if hasArrived { arrive() } }
        } else {
            releaseLater()
        }
    }

    private var hasArrived: Bool {
        guard let change else { return false }
        return abs(widthOfTheRest - change.rest) < 0.5 && window?.frame == change.frame
    }

    /// In case that it never arrives exactly. Then it has if nothing moves for a while.
    private func releaseLater() {
        release?.cancel()
        release = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.4))
            guard !Task.isCancelled, let self else { return }
            arrive()
        }
    }

    private func arrive() {
        // While the inspector closes, the window cannot get narrower than both need. If it was faster, it is still too wide. Or
        // somebody has switched to another tab in the meantime, and that one stopped halfway.
        if let change, change.place != nil, let window = front.window, window.frame.size != change.frame.size {
            window.setFrame(change.frame, display: true)
        }
        releaseBytes()
    }

    private func releaseBytes() {
        guard let change, let window else { return }
        release?.cancel()
        NotificationCenter.default.removeObserver(self, name: NSView.frameDidChangeNotification, object: nil)
        look.last = change.place.map { ($0, front.window?.frame ?? window.frame) }
        self.change = nil
        view?.heldColumns = nil
        if let columns = change.columns { fit(columns: columns) } else { front.fillMargin() }
    }

    /// Whether a point is where people take hold of a window to change its size. At the corners there is more room for that.
    private func isAtEdge(_ point: NSPoint, of frame: NSRect) -> Bool {
        frame.insetBy(dx: -8, dy: -8).contains(point)
            && !frame.insetBy(dx: 8, dy: 20).contains(point) && !frame.insetBy(dx: 20, dy: 8).contains(point)
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        // AppKit says this about our own animation as well, and somebody may click anything meanwhile.
        guard change != nil, let window, NSEvent.pressedMouseButtons & 1 != 0,
            isAtEdge(NSEvent.mouseLocation, of: window.frame)
        else { return }
        stopMoving(at: window.frame)
        releaseBytes()
    }

    /// Goes to the end of a movement at once, because this tab is not in front any more. Otherwise the window would jump after the
    /// switch.
    ///
    /// - Returns: The frame at the end, or `nil` if nothing moves.
    private func finishMoving() -> NSRect? {
        guard let change, change.place != nil else { return nil }
        stopMoving(at: change.frame)
        releaseBytes()
        return change.frame
    }

    /// Ends an animation of the window. Only another one can do that.
    private func stopMoving(at frame: NSRect) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            window?.animator().setFrame(frame, display: true)
        }
    }

    // MARK: Remembering

    // The frame that AppKit remembers includes the inspector, but a new window begins without one. So the width of the bytes counts.
    // Otherwise each window would be wider than the one before.

    private static let widthKey = "DocumentBytesWidth"

    func windowDidResize(_ notification: Notification) {
        // Later, when the views have their new sizes.
        Task {
            guard change == nil, isInFront, let view else { return }
            if isFullScreen {
                fillMargin()
            } else {
                UserDefaults.standard.set(view.frame.width - spare, forKey: Self.widthKey)
            }
        }
    }

    // MARK: Full screen

    /// Whether the window is in full screen, or on the way there or back. AppKit tells only one of several tabs about that.
    private var isFullScreen: Bool {
        look.beforeFullScreen != nil || tabs.contains { $0.window?.styleMask.contains(.fullScreen) == true }
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        let front = front
        if let view = front.view {
            // If something is opening or closing, what is there now is only a step on the way.
            look.beforeFullScreen = (front.change?.place ?? front.currentPlace, view.columns, view.style)
        }
        // Otherwise the window goes on to the size that it was going to have, and is no longer as large as the screen.
        if let change = front.change, change.place != nil { front.stopMoving(at: change.frame) }
        front.releaseBytes()
    }

    func windowDidEnterFullScreen(_ notification: Notification) { front.fillMargin() }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) { look.beforeFullScreen = nil }

    func windowWillExitFullScreen(_ notification: Notification) { releaseBytes() }

    func windowDidExitFullScreen(_ notification: Notification) { front.leaveFullScreen() }

    /// The window has its old frame again, but in the meantime the inspector may have come or gone, or the font may have changed.
    private func leaveFullScreen() {
        guard let window, let view else { return }
        let before = look.beforeFullScreen ?? (currentPlace, view.columns, view.style)
        look.beforeFullScreen = nil
        window.layoutIfNeeded()
        setInspector(look.chosenInspectorWidth)
        if view.style == before.style, canResize {
            let width = self.width(upTo: min(self.width(for: before.place) + widthOfTheRest, screen.width))
            window.setFrame(frame(width: width, x: before.place.x, on: screen), display: true)
            look.last = (before.place, window.frame)
        } else if case .fixed(let columns) = view.style.columns {
            fit(columns: columns)
        } else {
            fit(columns: before.columns)
        }
    }

    // MARK: Tabs

    /// The sizes that all tabs of the window share.
    private(set) var look: WindowLook {
        didSet { (document as? Document)?.session.look = look }
    }
    /// What the View menu changes. Shared with the other tabs as well, as long as nobody has changed a second one.
    let settings: TabSettings<ViewSettings>
    private var tabObservers: [NSKeyValueObservation] = []
    /// The group that this tab is in, and how many tabs had joined any group before it.
    private var membership: (group: ObjectIdentifier?, number: Int) = (nil, 0)
    private static var joined = 0

    private static var inFront: DocumentWindowController? {
        let controllers = NSApp.orderedWindows.compactMap { $0.windowController as? DocumentWindowController }
        return (NSApp.mainWindow?.windowController as? DocumentWindowController) ?? controllers.first
    }

    /// All tabs of this window, with this one.
    private var tabs: [DocumentWindowController] {
        let tabs = window?.tabGroup?.windows.compactMap { $0.windowController as? DocumentWindowController } ?? []
        return tabs.contains { $0 === self } ? tabs : [self]
    }

    /// The tab that people see.
    var front: DocumentWindowController {
        window?.tabGroup?.selectedWindow?.windowController as? DocumentWindowController ?? self
    }

    /// Takes over the look of the window after joining it, or a copy after leaving. Whoever was there first decides.
    private func shareLook() {
        let group = window?.tabGroup.map(ObjectIdentifier.init)
        if membership.group != group || membership.number == 0 {
            Self.joined += 1
            membership = (group, Self.joined)
        }
        let tabs = tabs
        if tabs.count > 1 {
            guard
                let first = tabs.filter({ $0.membership.number > 0 }).min(by: {
                    $0.membership.number < $1.membership.number
                })
            else { return }
            for tab in tabs where tab.look !== first.look {
                tab.look = first.look
                tab.settings.join(first.settings.window)
            }
        } else if NSApp.windows.contains(where: {
            guard let other = $0.windowController as? DocumentWindowController else { return false }
            return other !== self && other.look === look
        }) {
            look = look.copy()
            settings.leave()
        }
        // The new one may need more room, or has to fill another margin.
        Task {
            guard let view = front.view, front.change == nil else { return }
            if front.width(forColumns: view.columns) > view.frame.width.rounded(.up), view.style.columns == .automatic {
                front.fit(columns: view.columns)
            } else {
                front.fillMargin()
            }
        }
    }

    private func tabDidChange(from old: NSWindow?) {
        (document as? Document)?.session.isBehind = !isInFront
        if let old { takePlace(of: old) }
    }

    /// Comes to the front instead of another tab, with the same size and the same inspector.
    ///
    /// An inspector that opens in a hidden tab doesn't always get the width that we ask for. On macOS 26 it is now and then as narrow as
    /// possible. AppKit then fits the window to it, and would do so in front of everybody.
    private func takePlace(of old: NSWindow) {
        guard isInFront, let window, old !== window else { return }
        let frame = (old.windowController as? DocumentWindowController)?.finishMoving() ?? old.frame
        if window.frame != frame { window.setFrame(frame, display: false) }
        window.layoutIfNeeded()
        // It may have become wider, to fill a margin. If the window is narrower now, AppKit would make it wide again for that.
        let most = max(look.chosenInspectorWidth, frame.width - DocumentView.smallestWidth)
        moveDivider(to: min(look.inspectorWidth, most))
        // In case that SwiftUI has only now begun to arrange it.
        Task { fillMargin() }
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { (document as? NSDocument)?.undoManager }
}
