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
    }
}
