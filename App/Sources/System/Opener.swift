import AppKit
import HexFiend

/// Opens files and follows `hexfiend:` links, which is how the command line tool and other apps talk to this one.
///
/// ```
/// hexfiend://open?path=/tmp/picture.png&offset=0x10&length=4&template=Images/PNG.tcl
/// hexfiend://compare?left=/tmp/a&right=/tmp/b
/// ```
///
/// Links can come from anywhere, web pages included. They can show a file that is already on this Mac to the person in
/// front of it, and nothing else. Do not add an action that changes, copies or sends anything.
///
/// The links are a public interface (docs/decisions/0010-command-line-tool.md): what they are called does not change.
enum Opener {
    /// Opens a file in a document window.
    static func open(_ url: URL, then act: @escaping (Document) -> Void = { _ in }) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { document, _, error in
            if let document = document as? Document {
                act(document)
            } else if let error, (error as NSError).code != NSUserCancelledError {
                NSApp.presentError(error)
            }
        }
    }

    static func follow(_ link: URL) {
        let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let values = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        switch link.host() {
        case "open":
            guard let path = values["path"] else { return NSSound.beep() }
            open(URL(filePath: path)) { document in
                let session = document.session
                if let text = values["offset"] {
                    guard let offset = session.offset(text) else { return NSSound.beep() }
                    // Any number may be in the link. The range ends within the file, also if the sum wraps around.
                    let length = values["length"].flatMap { OffsetExpression.evaluate($0, here: 0, end: 0) } ?? 0
                    session.go(to: offset..<max(offset, min(offset &+ length, session.editor.count)))
                }
                if let id = values["template"] { session.template.choose(id) }
                if let panel = values["panel"].flatMap(Session.Panel.init) { session.show(panel) }
            }
        case "compare":
            guard let left = values["left"], let right = values["right"] else { return NSSound.beep() }
            compare(URL(filePath: left), URL(filePath: right))
        default: NSSound.beep()
        }
    }

    static func compare(_ left: URL, _ right: URL) {
        do throws(ByteError) {
            let sides = [
                ComparisonModel.Side(name: left.lastPathComponent, contents: try ByteRope(contentsOf: left.path)),
                ComparisonModel.Side(name: right.lastPathComponent, contents: try ByteRope(contentsOf: right.path)),
            ]
            ComparisonWindow.show(sides[0], sides[1])
        } catch {
            NSAlert(error: error.forAlert).runModal()
        }
    }

    static func chooseFile(_ message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.message = message
        panel.treatsFilePackagesAsDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Makes a new, unsaved document.
    static func makeDocument(_ contents: ByteRope, name: String) {
        do {
            let document = try NSDocumentController.shared.openUntitledDocumentAndDisplay(true)
            guard let document = document as? Document else { return }  // there is no other class
            document.provisionalName = name
            document.session.editor.replaceContents(with: contents, named: String(localized: "New from Selection"))
            document.session.editor.select(0..<0)
        } catch {
            NSApp.presentError(error)
        }
    }
}

extension ByteError {
    /// The error in the form that AppKit shows best.
    nonisolated var forAlert: NSError {
        NSError(
            domain: code == 0 ? "HexFiend" : NSPOSIXErrorDomain, code: Int(code),
            userInfo: [NSLocalizedDescriptionKey: description])
    }
}

/// Opens files from the Services menu of other apps.
final class ServicesProvider: NSObject {
    @objc func openFiles(
        _ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        for case let url as URL in urls ?? [] { Opener.open(url) }
    }
}
