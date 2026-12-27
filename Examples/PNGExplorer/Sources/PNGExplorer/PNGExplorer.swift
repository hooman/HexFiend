import HexFiend
import PNGChunks
import SwiftUI

/// Shows the chunks of a PNG file in a list, and marks them in the bytes.
@main
struct PNGExplorer: App {
    init() {
        // Started with `swift run`, this is not a real app yet, and would have neither a menu nor the keyboard.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("PNG Explorer") { ContentView() }
    }
}

struct ContentView: View {
    @State private var editor = HexEditor(mode: .readOnly)
    @State private var chunks: [Chunk] = []
    @State private var selection: Chunk.ID?
    @State private var problem: String?

    var body: some View {
        NavigationSplitView {
            List(chunks, selection: $selection) { chunk in
                LabeledContent(chunk.type, value: chunk.range.count.formatted(.byteCount(style: .file)))
            }
        } detail: {
            HexEditorView(editor, highlights: highlights, revealing: selectedChunk?.range)
                .overlay {
                    if let problem {
                        ContentUnavailableView(problem, systemImage: "photo.badge.exclamationmark")
                    } else if chunks.isEmpty {
                        ContentUnavailableView("Drop a PNG file here", systemImage: "photo")
                    }
                }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            open(url)
            return true
        }
        .onChange(of: selection) {
            if let selectedChunk { editor.select(selectedChunk.range) }
        }
    }

    private var selectedChunk: Chunk? { chunks.first { $0.id == selection } }

    /// Two colours in turn, so that one can see where a chunk ends and the next one starts.
    private var highlights: [Highlights] {
        let (even, odd) = (
            chunks.enumerated().filter { $0.offset.isMultiple(of: 2) },
            chunks.enumerated().filter { !$0.offset.isMultiple(of: 2) }
        )
        return [
            Highlights(even.map(\.element.range), color: .systemBlue.withAlphaComponent(0.2)),
            Highlights(odd.map(\.element.range), color: .systemOrange.withAlphaComponent(0.2)),
        ]
    }

    private func open(_ url: URL) {
        (chunks, selection, problem) = ([], nil, nil)
        editor.reset(to: [])
        do {
            let file = try ByteRope(contentsOf: url.path)
            chunks = try Chunk.all(in: file)
            editor.reset(to: file)
        } catch is Chunk.NotPNG {
            problem = "This is not a PNG file"
        } catch {
            problem = "This PNG file is damaged or cannot be read"
        }
    }
}
