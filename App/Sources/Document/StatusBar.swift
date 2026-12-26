import HexFiend
import SwiftUI

/// The line at the bottom: where you are, how much is selected, how large the file is, and how text is read.
struct StatusBar: View {
    let session: Session

    var body: some View {
        HStack(spacing: 14) {
            Button(position) { session.bar = .jump }
                .help("The offset of the caret, in hexadecimal and decimal. Click to go somewhere else.")
            if !selection.isEmpty { Text(selection).foregroundStyle(.secondary) }
            Spacer()
            if let progress = session.find.progress {
                ProgressView(value: progress).progressViewStyle(.linear).frame(width: 80)
                    .help("Searching")
            }
            Text(Int64(session.editor.count), format: .byteCount(style: .file))
                .foregroundStyle(.secondary)
                .help("\(session.editor.count.formatted()) bytes")
            encodings
        }
        .buttonStyle(.plain)
        .font(.callout)
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var position: String {
        let caret = session.editor.selection.bounds.lowerBound + session.firstOffset
        return "0x\(String(caret, radix: 16, uppercase: true)) (\(caret.formatted()))"
    }

    private var selection: String {
        let selection = session.editor.selection
        guard !selection.isCaret else { return "" }
        let end = selection.bounds.upperBound - 1 + session.firstOffset
        let count =
            selection.count == 1
            ? String(localized: "1 byte selected") : String(localized: "\(selection.count) bytes selected")
        return "– 0x\(String(end, radix: 16, uppercase: true)), \(count)"
    }

    private var encodings: some View {
        Menu(session.style.encoding.name) {
            ForEach(TextEncoding.all) { encoding in
                Toggle(encoding.name, isOn: isUsing(encoding))
            }
        }
        .menuStyle(.button)
        .fixedSize()
        .help("How the text column reads the bytes in this window")
    }

    private func isUsing(_ encoding: TextEncoding) -> Binding<Bool> {
        Binding {
            session.style.encoding == encoding
        } set: { _ in
            session.encodingID = encoding.id
        }
    }
}
