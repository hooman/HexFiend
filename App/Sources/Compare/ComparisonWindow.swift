import AppKit
import HexFiend
import HexFiendModels
import SwiftUI

/// The window that shows two files side by side.
final class ComparisonWindow: NSWindowController, NSWindowDelegate {
    private let model: ComparisonModel
    private let views = PairedViews()
    /// How both sides look. There are no tabs here, so nobody else follows.
    let settings = TabSettings(following: WindowSettings(Settings.shared.latest))
    /// Open windows. Nobody else holds on to them, as there is no document.
    private static var open: Set<ComparisonWindow> = []

    static func show(_ left: ComparisonModel.Side, _ right: ComparisonModel.Side) {
        let controller = ComparisonWindow(ComparisonModel(left, right))
        open.insert(controller)
        controller.showWindow(nil)
    }

    /// The comparison in the window in front.
    static var current: ComparisonWindow? { NSApp.mainWindow?.windowController as? ComparisonWindow }

    private init(_ model: ComparisonModel) {
        self.model = model
        let content = NSHostingController(rootView: ComparisonView(model: model, views: views, settings: settings))
        content.sceneBridgingOptions = [.toolbars]
        content.sizingOptions = [.minSize]
        let window = NSWindow(contentViewController: content)
        window.title = String(localized: "\(model.content(.left).name) and \(model.content(.right).name)")
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 1100, height: 600))
        window.center()
        window.tabbingMode = .disallowed
        super.init(window: window)
        windowFrameAutosaveName = "Comparison"
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Windows are made in code.") }

    static func setEverywhere<Value: Equatable>(_ setting: WritableKeyPath<ViewSettings, Value>, to value: Value) {
        for window in open { window.settings.setForWindow(setting, to: value) }
    }

    /// Goes to the next difference in a direction.
    func step(_ direction: HexEditor.Direction) { model.step(direction, showingIn: views) }

    func windowWillClose(_ notification: Notification) {
        model.stop()
        Self.open.remove(self)
    }
}

extension ComparisonModel {
    fileprivate func step(_ direction: HexEditor.Direction, showingIn views: PairedViews) {
        if let difference = step(direction) { views.reveal(difference) } else { NSSound.beep() }
    }

    /// The numbers in one line, or what went wrong.
    fileprivate var summary: String {
        if let problem { return problem.localizedDescription }
        guard let differences = comparison?.differences else { return String(localized: "Comparing…") }
        guard !differences.isEmpty else { return String(localized: "The bytes are the same.") }
        guard let current else { return String(localized: "\(differences.count) differences") }
        return String(localized: "Difference \(current + 1) of \(differences.count)")
    }
}

private struct ComparisonView: View {
    @Bindable var model: ComparisonModel
    let views: PairedViews
    let settings: TabSettings<ViewSettings>

    var body: some View {
        HStack(spacing: 0) {
            side(.left)
            Divider()
            side(.right)
        }
        // The text below and the arguments of `hexf compare` say which file is on the left, in every language.
        .environment(\.layoutDirection, .leftToRight)
        .frame(minWidth: 640, minHeight: 240)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Text(model.summary).font(.callout).monospacedDigit()
                Spacer()
                Text("Red bytes are only on the left, green ones only on the right.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(.bar)
        }
        .toolbar {
            ToolbarItem {
                Picker("Alignment", selection: $model.alignment) {
                    Text("Follow Insertions").tag(ByteComparison.Alignment.shifting)
                    Text("Same Offsets").tag(ByteComparison.Alignment.fixed)
                }
                .help("Whether bytes after an insertion line up again, or each byte meets the one at the same offset")
            }
            ToolbarItem {
                ControlGroup {
                    Button("Previous Difference", systemImage: "chevron.up") { step(.backward) }
                    Button("Next Difference", systemImage: "chevron.down") { step(.forward) }
                }
                .disabled(model.comparison?.differences.isEmpty ?? true)
            }
        }
    }

    private func step(_ direction: HexEditor.Direction) { model.step(direction, showingIn: views) }

    private func side(_ side: ByteComparison.Side) -> some View {
        let content = model.content(side)
        let color = side == .left ? NSColor.systemRed : .systemGreen
        let highlights = Highlights(model.differences(on: side), color: color.withAlphaComponent(0.25))
        return VStack(spacing: 0) {
            Text(content.name).font(.callout.bold()).lineLimit(1).truncationMode(.middle).padding(6)
            Divider()
            ComparedBytes(model: model, views: views, side: side, style: style(content), highlights: highlights)
        }
    }

    private func style(_ content: ComparisonModel.Side) -> HexStyle {
        var style = settings.values.style
        style.firstOffset += content.start
        return style
    }
}

private struct ComparedBytes: NSViewRepresentable {
    let model: ComparisonModel
    let views: PairedViews
    let side: ByteComparison.Side
    let style: HexStyle
    let highlights: Highlights

    func makeNSView(context: Context) -> HexView { views.makeView(side, of: model) }

    func updateNSView(_ view: HexView, context: Context) {
        view.style = style
        view.highlights = [highlights]
    }
}

extension Opener {
    /// The documents on screen, from front to back.
    static var frontSessions: [Session] {
        NSApp.orderedDocuments.compactMap { ($0 as? Document)?.session }
    }

    /// Compares the front two documents, or only what is selected if something is selected in both.
    static func compareFrontWindows() {
        let sessions = Array(frontSessions.prefix(2))
        guard sessions.count == 2 else { return NSSound.beep() }
        let isPartial = sessions.allSatisfy { !$0.editor.selection.isCaret }
        let sides = sessions.map { session in
            let range = isPartial ? session.editor.selection.bounds : 0..<session.editor.count
            return ComparisonModel.Side(
                name: session.fileName.isEmpty ? String(localized: "Untitled") : session.fileName,
                contents: session.editor.contents[range], start: range.lowerBound + session.firstOffset)
        }
        // The window in front is the one that was opened last, most likely the newer version.
        ComparisonWindow.show(sides[1], sides[0])
    }
}
