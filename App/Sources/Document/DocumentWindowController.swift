import AppKit
import HexFiend
import SwiftUI

/// The window of a document.
final class DocumentWindowController: NSWindowController, NSWindowDelegate {
    init(session: Session) {
        let content = NSHostingController(rootView: DocumentView(session: session))
        // Lets the SwiftUI view fill in the toolbar.
        content.sceneBridgingOptions = [.toolbars]
        content.sizingOptions = [.minSize]
        let window = NSWindow(contentViewController: content)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.setContentSize(NSSize(width: 960, height: 620))
        window.center()
        window.toolbarStyle = .unified
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "document"
        super.init(window: window)
        shouldCascadeWindows = true
        windowFrameAutosaveName = "Document"
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Windows are made in code.") }

    /// Shows another document from now on.
    func show(_ session: Session) {
        (contentViewController as? NSHostingController<DocumentView>)?.rootView = DocumentView(session: session)
        // Whoever opened the document may want to scroll right away, and that needs the new hex view.
        window?.layoutIfNeeded()
        // The window may be the main one already, and then it does not become that again.
        Task { focusIfNew() }
    }

    func windowDidBecomeMain(_ notification: Notification) {
        // SwiftUI makes the views of a new window a moment later.
        Task { focusIfNew() }
    }

    /// The first time, the keyboard belongs to the bytes.
    private func focusIfNew() {
        guard let window, let session = (document as? Document)?.session, window.firstResponder === window else {
            return
        }
        session.focusBytes()
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { (document as? NSDocument)?.undoManager }
}
