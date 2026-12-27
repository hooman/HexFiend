import HexFiend
import SwiftUI

/// The bar for going to an offset, or for selecting everything on the way there.
struct JumpBar: View {
    let session: Session
    @State private var text = ""
    @State private var extends = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Picker("Action", selection: $extends) {
                Text("Go to").tag(false)
                Text("Select to").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            TextField("Offset", text: $text, prompt: Text("300, 0x1F, +16, end-512"))
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
                .focused($isFocused)
                .onSubmit(go)
                .onExitCommand { session.closeBar() }
                .environment(\.layoutDirection, .leftToRight)
            if let target {
                Text(session.style.text(forOffset: target)).monospaced().foregroundStyle(.secondary)
            } else if !text.isEmpty {
                Label("Not in this file", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            }
            Button("Go", action: go).disabled(target == nil)
        }
        .barStyle()
        .onAppear { isFocused = true }
    }

    private var target: Int? { session.offset(text, asShown: true) }

    private func go() {
        guard let target else { return NSSound.beep() }
        if extends {
            session.editor.select(Selection(anchor: session.editor.selection.anchor, caret: target))
            session.view?.reveal(target..<target)
        } else {
            session.go(to: target..<target)
        }
        session.closeBar()
    }
}

extension View {
    /// The look of the bars above the bytes.
    func barStyle() -> some View {
        controlSize(.regular)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}
