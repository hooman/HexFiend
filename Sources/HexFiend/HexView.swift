public import AppKit
public import HexFiendCore

/// A view that shows bytes and lets people select, copy and edit them.
///
/// The view draws what its ``editor`` says and tells the editor what the user does. It holds no bytes itself, so several
/// views can share an editor, and a file of a terabyte opens as fast as one of a kilobyte.
///
/// ```swift
/// let editor = HexEditor(try ByteRope(contentsOf: path))
/// let view = HexView(editor: editor)
/// view.style.columns = .fixed(16)
/// ```
///
/// Undo works once you call `recordUndo(with:)` on the editor. For SwiftUI there is ``HexEditorView``.
///
/// ## How scrolling works
///
/// The view draws only the lines on screen. On top of them lies a transparent scroll view whose document is an empty
/// view as tall as all lines together. It does what scroll views do, elastic edges included, and the hex view reads the
/// position from it. There are no tiles, no line views and nothing to recycle.
///
/// The view belongs to the main actor, and so does its editor while the view shows it.
public final class HexView: NSView {
    /// What to show and edit.
    public var editor: HexEditor {
        didSet { if editor !== oldValue { refresh() } }
    }

    /// How to show it.
    public var style = HexStyle() {
        didSet {
            guard style != oldValue else { return }
            // Another font or number of columns moves everything. Keep what was at the top there.
            let top = visibleRange(in: makeLayout(oldValue)).lowerBound
            applyStyle()
            guard window != nil, isScrollable else { return }
            layoutSubtreeIfNeeded()
            scroll(toRow: hexLayout.row(of: top))
        }
    }

    /// Marks to draw behind the bytes; later ones go on top.
    public var highlights: [Highlights] = [] {
        didSet { needsDisplay = true }
    }

    /// The column that typing goes into.
    public enum Column: Sendable {
        /// Typing enters hexadecimal digits.
        case hex
        /// Typing enters text.
        case text
    }

    /// The column that typing goes into. Clicking a column makes it this one, and so does the Tab key.
    public var activeColumn = Column.hex {
        didSet { if activeColumn != oldValue { refresh() } }
    }

    /// Whether the view scrolls by itself, which is the default.
    ///
    /// Set this to `false` to put the view into a larger scroll view together with other things. Its height is then the
    /// height of all lines, given as its intrinsic content size.
    public var isScrollable = true {
        didSet {
            scrollView.isHidden = !isScrollable
            invalidateIntrinsicContentSize()
            refresh()
        }
    }

    /// Called when the user or your code scrolls.
    public var onScroll: (() -> Void)?

    let scrollView: NSScrollView = LeftToRightScrollView()
    private let spacer = SpacerView()
    let insertionIndicator = NSTextInsertionIndicator()

    private(set) var font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private(set) var metrics = HexLayout.Metrics(characterWidth: 7, lineHeight: 16, baseline: 12)
    var glyphs = GlyphCache()
    /// The text that an input method is still working on.
    var markedText = ""
    private var isForwardingScroll = false
    private var lastSelection: Selection?

    /// Creates a view.
    public init(editor: HexEditor = HexEditor()) {
        self.editor = editor
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        setUp()
    }

    /// Creates a view from a storyboard or a XIB, with an editor of its own.
    public required init?(coder: NSCoder) {
        editor = HexEditor()
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        clipsToBounds = true
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.documentView = spacer
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(didScroll), name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView)
        addSubview(scrollView)
        insertionIndicator.displayMode = .hidden
        addSubview(insertionIndicator)
        setAccessibilityElement(true)
        setAccessibilityRole(.textArea)
        setAccessibilityLabel(String(localized: "Bytes", bundle: .module))
        applyStyle()
    }

    private func applyStyle() {
        font = style.font
        let width = font.advancement(forGlyph: font.glyph(withName: "zero")).width
        let ascent = font.ascender.rounded(.up)
        metrics = .init(
            characterWidth: width > 0 ? width : font.maximumAdvancement.width,
            lineHeight: ascent + (-font.descender + font.leading).rounded(.up) + 2, baseline: ascent + 1)
        glyphs = GlyphCache(font: font)
        // Typing must not go into a column that is not there.
        let showsDigits = style.showsHex || style.showsBinary
        if activeColumn == .hex ? !showsDigits && style.showsText : !style.showsText && showsDigits {
            activeColumn = showsDigits ? .hex : .text
        }
        refresh()
    }

    /// Draws and arranges everything again.
    private func refresh() {
        needsDisplay = true
        needsLayout = true
    }

    // MARK: Layout

    public override var isFlipped: Bool { true }

    /// Always from left to right: offsets, bytes and their characters have one order in every language.
    public override var userInterfaceLayoutDirection: NSUserInterfaceLayoutDirection {
        get { .leftToRight }
        set {}
    }

    /// Where everything is right now.
    var hexLayout: HexLayout { makeLayout(style) }

    private func makeLayout(_ style: HexStyle) -> HexLayout {
        HexLayout(style: style, metrics: metrics, count: editor.count, availableWidth: availableWidth)
    }

    /// The width for bytes: everything except a scroller that does not lie on top, as with a mouse.
    private var availableWidth: CGFloat {
        guard isScrollable, NSScroller.preferredScrollerStyle == .legacy else { return bounds.width }
        return bounds.width - NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
    }

    /// The scroll position.
    var origin: CGPoint { isScrollable ? scrollView.contentView.bounds.origin : .zero }

    /// Places the scroll view, the caret and the height of the document.
    ///
    /// AppKit watches what this reads from the editor and calls it again when that changes, as it does with drawing.
    public override func layout() {
        super.layout()
        let layout = hexLayout
        scrollView.frame = bounds
        let size = NSSize(width: max(layout.width, availableWidth), height: layout.height)
        if spacer.frame.size != size {
            spacer.setFrameSize(size)
            invalidateIntrinsicContentSize()
        }
        placeInsertionIndicator(layout)
        if lastSelection != editor.selection {
            lastSelection = editor.selection
            NSAccessibility.post(element: self, notification: .selectedTextChanged)
        }
    }

    /// The size of all lines if the view does not scroll by itself.
    public override var intrinsicContentSize: NSSize {
        guard !isScrollable else { return NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
        return NSSize(width: NSView.noIntrinsicMetric, height: hexLayout.height)
    }

    public override func setFrameSize(_ newSize: NSSize) {
        // A new width may change the number of columns. Keep the first visible byte where it is.
        let top = visibleRange.lowerBound
        let columns = hexLayout.columns
        super.setFrameSize(newSize)
        guard isScrollable, hexLayout.columns != columns else { return }
        layoutSubtreeIfNeeded()
        scroll(toRow: hexLayout.row(of: top))
    }

    // MARK: Scrolling

    @objc private func didScroll() {
        refresh()
        onScroll?()
    }

    /// Mouse events are ours, even where the scroll view lies on top; only the scrollers keep theirs.
    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSScroller ? hit : self
    }

    public override func scrollWheel(with event: NSEvent) {
        // The scroll view hands on what it does not use, and we come next. Without the flag it would get it again, and
        // that goes on until the stack is full.
        guard isScrollable, !isForwardingScroll else { return super.scrollWheel(with: event) }
        isForwardingScroll = true
        scrollView.scrollWheel(with: event)
        isForwardingScroll = false
    }

    /// The bytes on screen, including those in lines that are partly visible.
    public var visibleRange: Range<Int> { visibleRange(in: hexLayout) }

    private func visibleRange(in layout: HexLayout) -> Range<Int> {
        let area = isScrollable ? CGRect(origin: origin, size: bounds.size) : visibleRect
        return layout.bytes(inRows: layout.rows(from: area.minY, height: area.height))
    }

    /// Scrolls so that the line with an offset is at the top.
    public func scroll(toOffset offset: Int) {
        layoutSubtreeIfNeeded()
        scroll(toRow: hexLayout.row(of: min(max(offset, 0), editor.count)))
    }

    /// - Precondition: The layout is up to date, or the scroll view stops at the old height.
    private func scroll(toRow row: Int) {
        // The first line keeps its margin; any other goes right to the edge, without a piece of the one before.
        scroll(toY: row == 0 ? 0 : hexLayout.y(ofRow: row))
    }

    func scroll(toY y: CGFloat) {
        guard isScrollable else { return }
        let highest = max(0, spacer.frame.height - scrollView.contentView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: origin.x, y: min(max(y, 0), highest)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Scrolls just far enough to show some bytes, or centres them if they are far away.
    ///
    /// - Parameters:
    ///   - range: The bytes to show. If they do not all fit, the first ones.
    ///   - isEmphasized: Whether to draw attention to them with a short animation, as Find does.
    public func reveal(_ range: Range<Int>, isEmphasized: Bool = false) {
        layoutSubtreeIfNeeded()
        let layout = hexLayout
        let first = layout.y(ofRow: layout.row(of: range.lowerBound))
        let last = layout.y(ofRow: layout.row(of: max(range.upperBound - 1, range.lowerBound))) + metrics.lineHeight
        if isScrollable {
            let (top, height) = (origin.y, bounds.height)
            if first < top - height || first > top + height * 2 {
                scroll(toY: first - (height - metrics.lineHeight) / 3)
            } else if first < top || last - first > height {
                scroll(toY: first - HexLayout.topMargin)
            } else if last > top + height {
                scroll(toY: last - height + HexLayout.topMargin)
            }
        } else {
            scrollToVisible(NSRect(x: 0, y: first, width: 1, height: min(last - first, 200)))
        }
        if isEmphasized { emphasize(range) }
    }

    /// Shows the selection, wherever it is.
    public func revealSelection() {
        let selection = editor.selection
        reveal(selection.isCaret ? selection.caret..<selection.caret : selection.bounds, isEmphasized: true)
    }

    // MARK: Focus

    public override var acceptsFirstResponder: Bool { true }

    public override func becomeFirstResponder() -> Bool {
        refresh()
        return super.becomeFirstResponder()
    }

    public override func resignFirstResponder() -> Bool {
        refresh()
        return super.resignFirstResponder()
    }

    /// Whether typing arrives here.
    var isActive: Bool { window?.firstResponder === self && window?.isKeyWindow == true }

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        let center = NotificationCenter.default
        let names = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification]
        for name in names {
            center.removeObserver(self, name: name, object: window)
            if let newWindow {
                center.addObserver(self, selector: #selector(focusDidChange), name: name, object: newWindow)
            }
        }
    }

    @objc private func focusDidChange() { refresh() }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    public override func resetCursorRects() {
        let gutter = max(0, hexLayout.gutterWidth - origin.x)
        addCursorRect(NSRect(x: gutter, y: 0, width: bounds.width - gutter, height: bounds.height), cursor: .iBeam)
    }

    // MARK: Accessibility

    public override func accessibilityValue() -> Any? {
        let selection = editor.selection
        let shown = selection.isCaret ? selection.caret..<min(selection.caret + 1, editor.count) : selection.bounds
        // Reading out a megabyte helps nobody. If the bytes cannot be read, the offset still says where we are.
        let bytes = (try? editor.contents.read(shown.prefix(64))) ?? []
        return "\(style.text(forOffset: shown.lowerBound)): \(HexText.string(bytes, separator: " "))"
    }

    public override func accessibilitySelectedText() -> String? {
        guard !editor.selection.isCaret else { return nil }
        let bytes = (try? editor.contents.read(editor.selection.bounds.prefix(64))) ?? []
        return HexText.string(bytes, separator: " ")
    }
}

extension Range<Int> {
    /// The first few numbers of a range, as a range.
    func prefix(_ count: Int) -> Range<Int> { lowerBound..<Swift.min(upperBound, lowerBound + count) }
}

/// Keeps the vertical scroller on the right in every language. On the left it would cover the offsets.
///
/// Setting `userInterfaceLayoutDirection` does not move it (macOS 26.6).
private final class LeftToRightScrollView: NSScrollView {
    override func tile() {
        super.tile()
        contentView.frame.origin.x = 0
        horizontalScroller?.frame.origin.x = 0
        if let verticalScroller { verticalScroller.frame.origin.x = bounds.width - verticalScroller.frame.width }
    }
}

/// Nothing at all, but as tall as the document.
private final class SpacerView: NSView {
    override var isFlipped: Bool { true }
}
