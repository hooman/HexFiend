import HexFiend
import SwiftUI

/// Shows what the bytes at the caret mean as numbers, dates and so on, and changes them when you type another value.
struct DataPanel: View {
    let session: Session
    @Bindable private var settings = Settings.shared

    var body: some View {
        VStack(spacing: 0) {
            List {
                ForEach(settings.inspections) { kind in
                    InspectionRow(kind: kind, session: session, bytes: bytes, isBigEndian: settings.isBigEndian)
                        .contextMenu {
                            Button("Remove", systemImage: "minus.circle") {
                                settings.inspections.removeAll { $0 == kind }
                            }
                        }
                }
                .onMove { settings.inspections.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { settings.inspections.remove(atOffsets: $0) }
            }
            .listStyle(.inset)
            Divider()
            HStack {
                Picker("Byte Order", selection: $settings.isBigEndian) {
                    Text("Little Endian").tag(false)
                    Text("Big Endian").tag(true)
                }
                .labelsHidden()
                .fixedSize()
                .help("Which byte of a number comes first: the least or the most significant one")
                Spacer()
                kinds
            }
            .padding(8)
        }
    }

    private var kinds: some View {
        Menu("Rows", systemImage: "plus") {
            ForEach(Inspection.allCases) { kind in
                Toggle(kind.title, isOn: isShown(kind))
            }
            Divider()
            Button("Usual Rows") { settings.inspections = Settings.usualInspections }
        }
        .labelStyle(.iconOnly)
        .fixedSize()
        .help("Choose what to show")
    }

    private func isShown(_ kind: Inspection) -> Binding<Bool> {
        Binding {
            settings.inspections.contains(kind)
        } set: { isShown in
            if isShown { settings.inspections.append(kind) } else { settings.inspections.removeAll { $0 == kind } }
        }
    }

    /// As many bytes as any kind needs, from the start of the selection; none if they cannot be read, which leaves the rows
    /// empty.
    private var bytes: [UInt8] {
        let start = session.editor.selection.bounds.lowerBound
        return (try? session.editor.contents.read(start..<min(start + Inspection.longest, session.editor.count))) ?? []
    }
}

/// One meaning of the bytes.
private struct InspectionRow: View {
    let kind: Inspection
    let session: Session
    let bytes: [UInt8]
    let isBigEndian: Bool
    @State private var text = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(kind.title).foregroundStyle(.secondary).font(.callout)
            Spacer(minLength: 12)
            // TODO: When there is a translation into Arabic or Hebrew, see whether dates have the time first. They do if macOS
            // is told to write everything from right to left, and SwiftUI's `layoutDirection` does not help (26.6).
            TextField(kind.title, text: $text, prompt: Text("–"))
                .labelsHidden()
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(.body.monospaced())
                // A number without its exponent would look like another one.
                .truncationMode(.middle)
                .help(value)
                .focused($isEditing)
                .disabled(!canEdit)
                .onSubmit(commit)
                .onExitCommand { (text, isEditing) = (value, false) }
        }
        .onChange(of: value, initial: true) { text = value }
        .onChange(of: isEditing) {
            if isEditing, let length = reading?.length { showExtent(length) } else { text = value }
        }
    }

    private var reading: Inspection.Reading? { kind.read(bytes, isBigEndian: isBigEndian) }
    private var value: String { reading?.text ?? "" }
    private var canEdit: Bool { kind.isEditable && session.editor.isEditable && reading != nil }

    /// Selects the bytes that a value covers, so that you see what you are about to change.
    private func showExtent(_ length: Int) {
        let start = session.editor.selection.bounds.lowerBound
        if session.editor.selection.count != length { session.editor.select(start..<start + length) }
    }

    private func commit() {
        guard text != value, let length = reading?.length else { return }
        guard let new = kind.write(text, isBigEndian: isBigEndian) else {
            NSSound.beep()
            text = value
            return
        }
        // In a file whose length must not change, a longer value has no place.
        guard session.editor.mode == .insert || new.count == length else { return NSSound.beep() }
        let start = session.editor.selection.bounds.lowerBound
        session.editor.replace(
            start..<start + length, with: ByteRope(new), named: String(localized: "Change of \(kind.title)"))
        session.editor.select(start..<start + new.count)
    }
}
