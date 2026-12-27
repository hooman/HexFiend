import HexFiend
import SwiftUI

/// A narrow picture of the whole file: text, zeros, random-looking and other data, and what is on screen now.
///
/// Click or drag to go somewhere. It is made from samples, so it takes the same time for any file; `ByteOverview` says how.
struct MapView: View {
    let session: Session
    @State private var overview: ByteOverview?
    @State private var height: CGFloat = 1

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size)
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            height = max(1, $0)
        }
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 0).onChanged { scroll(to: $0.location.y) })
        .task(id: Request(revision: session.editor.revision, rows: Int(height / 2), count: session.editor.count)) {
            // Not with every key: this reads from all over the file.
            if overview != nil { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled, height > 1 else { return }
            // Without a map there is an empty strip. That a disk fails is said where the bytes are.
            overview = try? await ByteOverview(of: session.editor.contents, blockCount: Int(height / 2))
        }
        .help(
            "A map of the file. Green is text, orange looks random or compressed, blue is other data, empty is zeros."
        )
        .accessibilityHidden(true)
    }

    private struct Request: Equatable {
        let revision: Int
        let rows: Int
        let count: Int
    }

    private func draw(in context: inout GraphicsContext, _ size: CGSize) {
        let count = max(session.editor.count, 1)
        if let overview, !overview.blocks.isEmpty {
            let step = size.height / CGFloat(max(overview.blocks.count, 1))
            for (index, block) in overview.blocks.enumerated() where !block.isBlank {
                let place = CGRect(x: 3, y: CGFloat(index) * step, width: size.width - 6, height: step + 0.5)
                context.fill(Path(place), with: .color(color(of: block)))
            }
        }
        for bookmark in session.editor.bookmarks {
            let y = size.height * CGFloat(bookmark.range.lowerBound) / CGFloat(count)
            context.fill(
                Path(CGRect(x: 0, y: y, width: size.width, height: 2)), with: .color(Color(bookmark.tint.color)))
        }
        // Where the caret is.
        let caret = size.height * CGFloat(session.editor.selection.caret) / CGFloat(count)
        context.fill(Path(CGRect(x: 0, y: caret - 0.5, width: size.width, height: 1.5)), with: .color(.primary))
    }

    private func color(of block: ByteOverview.Block) -> Color {
        if block.text > 0.85 { return .green.opacity(0.75) }
        if block.entropy > 0.9 { return .orange.opacity(0.75) }
        return .blue.opacity(0.25 + block.entropy * 0.5)
    }

    private func scroll(to y: CGFloat) {
        let offset = Int(Double(session.editor.count) * min(max(y / height, 0), 1))
        session.view?.scroll(toOffset: offset)
    }
}
