import HexFiend
import SwiftUI

struct ContentView: View {
    @State private var editor = HexEditor(ByteRope("Hello, bytes!".utf8))

    var body: some View {
        Text("\(editor.count) bytes")
    }
}
