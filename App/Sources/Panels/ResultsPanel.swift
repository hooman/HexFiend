import HexFiend
import SwiftUI

/// Lists everything that the search has found.
struct ResultsPanel: View {
    let session: Session
    @State private var selected: Int?

    /// More rows than anyone scrolls through.
    private static let limit = 10_000

    var body: some View {
        let matches = session.find.matches
        if matches.isEmpty {
            ContentUnavailableView {
                Label("No Results", systemImage: "text.magnifyingglass")
            } description: {
                Text("Press ⌘F to find text, bytes or patterns.")
            }
        } else {
            List(0..<min(matches.count, Self.limit), id: \.self, selection: $selected) { index in
                ResultRow(session: session, range: matches[index])
            }
            .listStyle(.inset)
            .onChange(of: selected) {
                guard let selected, selected < matches.count else { return }
                session.editor.select(matches[selected])
                session.view?.reveal(matches[selected], isEmphasized: true)
            }
            Divider()
            Text(
                matches.count > Self.limit ? "The first \(Self.limit) of \(matches.count)" : "\(matches.count) results"
            )
            .font(.callout).foregroundStyle(.secondary).padding(8)
        }
    }
}

private struct ResultRow: View {
    let session: Session
    let range: Range<Int>

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(session.style.text(forOffset: range.lowerBound)).font(.caption.monospaced()).foregroundStyle(
                .secondary)
            Text(context).font(.callout.monospaced()).lineLimit(1)
        }
    }

    /// The match with a little of what is around it.
    private var context: AttributedString {
        let before = max(0, range.lowerBound - 8)..<range.lowerBound
        let match = range.lowerBound..<min(range.upperBound, range.lowerBound + 64)
        let after = match.upperBound..<min(match.upperBound + 24, session.editor.count)
        var middle = text(match)
        middle.inlinePresentationIntent = .stronglyEmphasized
        middle.foregroundColor = .accentColor
        return text(before) + middle + text(after)
    }

    private func text(_ range: Range<Int>) -> AttributedString {
        // The list may be older than the bytes for a moment.
        guard range.upperBound <= session.editor.count, let bytes = try? session.editor.contents.read(range) else {
            return ""
        }
        return AttributedString(
            session.style.encoding.string(bytes).map { $0.isNewline || $0 == "\0" ? "·" : $0 }.reduce(into: "") {
                $0.append($1)
            })
    }
}
