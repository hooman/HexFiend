import HexFiend
import SwiftUI

struct ContentView: View {
    @State private var editor = HexEditor(ByteRope("Hello, bytes!".utf8))

    var body: some View {
        HexEditorView(editor)
            .hexStyle {
                $0.columns = .fixed(16)
                $0.byteColors = .kind
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first, let bytes = try? ByteRope(contentsOf: url.path) else { return false }
                editor.reset(to: bytes)
                return true
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    ForEach([Inspection.uint8, .uint32, .float32]) { kind in
                        LabeledContent(kind.rawValue, value: text(of: kind))
                    }
                }
                .padding()
            }
    }

    private func text(of kind: Inspection) -> String {
        let start = editor.selection.bounds.lowerBound
        let end = min(start + Inspection.longest, editor.count)
        let bytes = (try? editor.contents.read(start..<end)) ?? []
        return kind.read(bytes, isBigEndian: false)?.text ?? "–"
    }
}
