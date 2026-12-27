import HexFiend
import HexFiendModels
import SwiftUI

/// The bar for finding and replacing.
///
/// All matches light up while you type; Return goes to the next one and Shift-Return to the one before.
struct FindBar: View {
    @Bindable var session: Session
    @Bindable var find: FindModel
    @FocusState private var isFocused: Bool
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
            GridRow {
                kindPicker
                TextField("Find", text: $find.pattern, prompt: Text(prompt))
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                    .focused($isFocused)
                    .onSubmit { step(.forward) }
                    // Hexadecimal digits have the order of the file. Only text goes the way of the language.
                    .environment(\.layoutDirection, find.kind == .text ? direction : .leftToRight)
                    .onKeyPress(.return, phases: .down) { key in
                        guard key.modifiers.contains(.shift) else { return .ignored }
                        step(.backward)
                        return .handled
                    }
                HStack(spacing: 8) {
                    ControlGroup {
                        Button("Previous", systemImage: "chevron.left") { step(.backward) }
                        Button("Next", systemImage: "chevron.right") { step(.forward) }
                    }
                    .fixedSize()
                    .labelStyle(.iconOnly)
                    .disabled(find.pattern.isEmpty)
                    options
                    Button("Done") { session.closeBar() }
                }
            }
            if session.bar == .replace {
                GridRow {
                    Text("Replace with").foregroundStyle(.secondary)
                    TextField("Replacement", text: $find.replacement, prompt: Text("Nothing"))
                        .textFieldStyle(.roundedBorder)
                        .font(.body.monospaced())
                    HStack(spacing: 8) {
                        Button("Replace") {
                            // The first time, this only goes to a match, so that you see what will change.
                            let isDone = find.current == nil || find.replaceCurrent(named: String(localized: "Replace"))
                            if isDone { step(.forward) } else { NSSound.beep() }
                        }
                        Button("All") {
                            Task {
                                let name = String(localized: "Replace All")
                                if await !find.replaceAll(named: name) { NSSound.beep() }
                            }
                        }
                    }
                    .disabled(find.pattern.isEmpty || !session.editor.isEditable)
                }
            }
            if !message.isEmpty {
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    Text(message).font(.callout).foregroundStyle(.secondary).monospacedDigit()
                    if find.matches.count > 1 {
                        Button("Show All") { session.show(.results) }.buttonStyle(.link)
                    } else {
                        Color.clear.frame(width: 1, height: 1)
                    }
                }
            }
        }
        .barStyle()
        .onAppear { isFocused = true }
        .onChange(of: session.editor.revision) { find.refresh() }
        .onExitCommand { session.closeBar() }
    }

    private var kindPicker: some View {
        Picker("Kind", selection: $find.kind) {
            ForEach(FindModel.Kind.allCases) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
    }

    private var prompt: String {
        switch find.kind {
        case .text: String(localized: "Text")
        case .hex: "DE AD ?? EF"
        case .regex: #"\x89PNG|GIF8[79]a"#
        }
    }

    private var options: some View {
        Menu {
            if find.kind != .hex { Toggle("Ignore Case", isOn: $find.ignoresCase) }
            Toggle("Only in Selection", isOn: isScoped)
                .disabled(find.scope == nil && session.editor.selection.isCaret)
            if find.kind == .text {
                Picker("Encoding", selection: $find.encodingID) {
                    ForEach(TextEncoding.all) { Text($0.localizedName).tag($0.id) }
                }
            }
        } label: {
            Label("Options", systemImage: "ellipsis.circle")
        }
        .labelStyle(.iconOnly)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var isScoped: Binding<Bool> {
        Binding {
            find.scope != nil
        } set: {
            find.scope = $0 ? session.editor.selection.bounds : nil
        }
    }

    private var message: String {
        if let problem = find.problem { return problem.localizedDescription }
        guard !find.pattern.isEmpty else { return "" }
        let count = find.matches.count
        let more = find.progress != nil || count >= FindModel.limit ? "+" : ""
        if count == 0 { return find.progress == nil ? String(localized: "Not found") : String(localized: "Searching…") }
        if let current = find.current { return String(localized: "\(current + 1) of \(count.formatted())\(more)") }
        return String(localized: "\(count.formatted())\(more) found")
    }

    private func step(_ direction: HexEditor.Direction) {
        session.findNext(direction)
    }
}

extension FindModel.Kind {
    fileprivate var title: String {
        switch self {
        case .text: String(localized: "Text")
        case .hex: String(localized: "Hex")
        case .regex: String(localized: "Pattern")
        }
    }
}

extension FindModel.Problem {
    /// What is wrong, in the user's language.
    fileprivate var localizedDescription: String {
        switch self {
        case .pattern(let error): error.localizedDescription
        case .reading(let error): error.localizedDescription
        case .replacementIsNotHex: String(localized: "The replacement is not hexadecimal.")
        case .replacementNotInEncoding(let encoding):
            String(localized: "The replacement has characters that \(encoding.localizedName) does not have.")
        case .lengthMustStay: String(localized: "While overwriting, the replacement must be as long as the match.")
        }
    }
}

extension Session {
    /// Goes to the next match. The keyboard stays where it is, so that Return can go on.
    func findNext(_ direction: HexEditor.Direction) {
        Task {
            guard let match = await find.next(direction) else { return NSSound.beep() }
            editor.select(match)
            view?.reveal(match, isEmphasized: true)
        }
    }

    /// Goes to one of the matches found so far.
    func goToMatch(_ which: KeyPath<[Range<Int>], Range<Int>?>) {
        guard let match = find.matches[keyPath: which] else { return NSSound.beep() }
        editor.select(match)
        view?.reveal(match, isEmphasized: true)
    }
}
