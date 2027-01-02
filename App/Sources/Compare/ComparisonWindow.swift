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
                Legend()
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
        let marks = model.marks(on: side)
        // Red and green look the same to many people. The lines say more than the colours, and are black to be easy to see.
        let highlights = [
            Highlights(model.differences(on: side), color: color.withAlphaComponent(0.25)),
            Highlights(marks.changed, color: .labelColor, look: .underline),
            Highlights(marks.added, color: .labelColor, look: .dottedUnderline),
            Highlights(marks.missing, color: .labelColor, look: .gap),
        ]
        return VStack(spacing: 0) {
            Text(content.name).font(.callout.bold()).lineLimit(1).truncationMode(.middle).padding(6)
            Divider()
            ComparedBytes(model: model, views: views, side: side, style: style(content), highlights: highlights)
        }
    }

    private func style(_ content: ComparisonModel.Side) -> HexStyle {
        var style = settings.values.style
        style.firstOffset += content.start
        // Here, red and lines are about the other side, not about what was changed since saving.
        style.showsEdits = false
        return style
    }
}

/// What the lines under the bytes mean. Each text has the line that it is about.
private struct Legend: View {
    var body: some View {
        HStack(spacing: 16) {
            Text("Changed", comment: "Underlined, as an example: these bytes are different on the other side.")
                .overlay(alignment: .bottom) { Line().stroke(style: StrokeStyle(lineWidth: 1.5)).frame(height: 1.5) }
            Text("Only on this side", comment: "Underlined with dots, as an example: the other side has no such bytes.")
                .overlay(alignment: .bottom) {
                    // The underline with dots that text can have looks like dashes, unlike the one under the bytes.
                    Line().stroke(style: StrokeStyle(lineWidth: 1.5, dash: [1.5, 2])).frame(height: 1.5)
                }
            HStack(spacing: 4) {
                Image(systemName: "arrowtriangle.up.fill").font(.system(size: 7)).accessibilityHidden(true)
                Text("Missing here", comment: "After a small triangle: the other side has more bytes at this place.")
            }
        }
        .font(.callout)
        .lineLimit(1)
    }
}

private nonisolated struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

private struct ComparedBytes: NSViewRepresentable {
    let model: ComparisonModel
    let views: PairedViews
    let side: ByteComparison.Side
    let style: HexStyle
    let highlights: [Highlights]

    func makeNSView(context: Context) -> HexView { views.makeView(side, of: model) }

    func updateNSView(_ view: HexView, context: Context) {
        view.style = style
        view.highlights = highlights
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
