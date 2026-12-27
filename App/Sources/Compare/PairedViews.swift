import AppKit
import HexFiend
import HexFiendModels

/// The two hex views of a comparison, which always show the places that line up.
final class PairedViews {
    private weak var left: HexView?
    private weak var right: HexView?
    /// Keeps the two from scrolling each other back and forth.
    private var isFollowing = false

    /// Makes the view for one side.
    func makeView(_ side: ByteComparison.Side, of model: ComparisonModel) -> HexView {
        let view = HexView(editor: model.editor(side))
        if side == .left { left = view } else { right = view }
        view.onScroll = { [weak self, weak model] in
            guard let self, let model else { return }
            follow(side, in: model)
        }
        return view
    }

    /// Shows a difference on both sides.
    func reveal(_ difference: ByteComparison.Difference) {
        isFollowing = true
        defer { isFollowing = false }
        left?.reveal(difference.left, isEmphasized: true)
        right?.reveal(difference.right, isEmphasized: true)
    }

    /// Scrolls the other view to where this one is.
    private func follow(_ side: ByteComparison.Side, in model: ComparisonModel) {
        guard !isFollowing, let source = side == .left ? left : right, let target = side == .left ? right : left else {
            return
        }
        isFollowing = true
        defer { isFollowing = false }
        target.scroll(toOffset: model.counterpart(of: source.visibleRange.lowerBound, on: side))
    }
}
