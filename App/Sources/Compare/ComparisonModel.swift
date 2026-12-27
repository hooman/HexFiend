import AppKit
import HexFiend

/// Two sequences of bytes, side by side. Both are copies that nobody edits, so the differences stay true.
@Observable
final class ComparisonModel {
    /// One of the two.
    struct Side {
        let name: String
        let contents: ByteRope
        /// Where the contents begin in their file, if they are only a part of it.
        var start = 0
    }

    let left: HexEditor
    let right: HexEditor
    let sides: (left: Side, right: Side)
    /// How the two are lined up.
    var alignment = ByteComparison.Alignment.shifting { didSet { compare() } }
    private(set) var comparison: ByteComparison?
    private(set) var problem: String?
    /// The number of the difference that was visited last.
    private(set) var current: Int?

    @ObservationIgnored weak var leftView: HexView?
    @ObservationIgnored weak var rightView: HexView?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Keeps the two views from scrolling each other back and forth.
    @ObservationIgnored private var isFollowing = false

    init(_ left: Side, _ right: Side) {
        sides = (left, right)
        self.left = HexEditor(left.contents, mode: .readOnly)
        self.right = HexEditor(right.contents, mode: .readOnly)
        compare()
    }

    /// The comparison in the window in front.
    static var current: ComparisonModel? { (NSApp.mainWindow?.windowController as? ComparisonWindow)?.model }

    private func compare() {
        task?.cancel()
        (comparison, current, problem) = (nil, nil, nil)
        task = Task { [alignment] in
            do {
                let result = try await ByteComparison(of: left.contents, and: right.contents, alignment: alignment)
                if !Task.isCancelled { comparison = result }
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }

    func stop() { task?.cancel() }

    // MARK: Going through the differences

    /// Goes to the next difference in a direction, starting over at the other end.
    func step(_ direction: HexEditor.Direction) {
        guard let count = comparison?.differences.count, count > 0 else { return NSSound.beep() }
        let next =
            switch (current, direction) {
            case (nil, .forward): 0
            case (nil, .backward): count - 1
            case (let current?, .forward): (current + 1) % count
            case (let current?, .backward): (current + count - 1) % count
            }
        show(next)
    }

    func show(_ index: Int) {
        guard let difference = comparison?.differences[index] else { return }
        current = index
        isFollowing = true
        defer { isFollowing = false }
        left.select(difference.left)
        right.select(difference.right)
        leftView?.reveal(difference.left, isEmphasized: true)
        rightView?.reveal(difference.right, isEmphasized: true)
    }

    /// Scrolls one view to where the other one is.
    func follow(_ side: ByteComparison.Side) {
        guard !isFollowing, let source = side == .left ? leftView : rightView,
            let target = side == .left ? rightView : leftView
        else { return }
        isFollowing = true
        defer { isFollowing = false }
        let top = source.visibleRange.lowerBound
        target.scroll(toOffset: comparison?.counterpart(of: top, on: side) ?? top)
    }

    func highlights(_ side: ByteComparison.Side) -> [Highlights] {
        guard let comparison else { return [] }
        let ranges = comparison.differences.map { side == .left ? $0.left : $0.right }.filter { !$0.isEmpty }
        let color = side == .left ? NSColor.systemRed : .systemGreen
        return [Highlights(ranges, color: color.withAlphaComponent(0.25))]
    }

    /// The numbers in one line.
    var summary: String {
        if let problem { return problem }
        guard let differences = comparison?.differences else { return String(localized: "Comparing…") }
        guard !differences.isEmpty else { return String(localized: "The bytes are the same.") }
        guard let current else { return String(localized: "\(differences.count) differences") }
        return String(localized: "Difference \(current + 1) of \(differences.count)")
    }
}
