import AppKit

/// Opens a file in the blank window that the app began with, if nobody has used that yet.
///
/// People know this from TextEdit, but AppKit does not do it: each app that does has its own version, Hex Fiend 2 included. We
/// found no page by Apple that asks for it (December 2026).
///
/// The first document controller that is made becomes the shared one. That is why `main.swift` makes this one before anything
/// else.
final class DocumentController: NSDocumentController {
    /// The only document, if it is blank.
    var blankDocument: Document? {
        guard documents.count == 1, let document = documents.first as? Document, document.isBlank else { return nil }
        return document
    }

    override func openDocument(
        withContentsOf url: URL, display: Bool,
        completionHandler: @escaping (NSDocument?, Bool, (any Error)?) -> Void
    ) {
        guard display, let blank = blankDocument else {
            return super.openDocument(withContentsOf: url, display: display, completionHandler: completionHandler)
        }
        // Without this, the file would already have a window of its own.
        super.openDocument(withContentsOf: url, display: false) { document, wasOpen, error in
            if let document, document.windowControllers.isEmpty {
                // Several files can be opened at once. The first one takes the window, and the others find it gone.
                if let document = document as? Document, blank.isBlank, self.documents.contains(blank) {
                    document.takeWindow(from: blank)
                } else {
                    document.makeWindowControllers()
                }
            }
            document?.showWindows()
            completionHandler(document, wasOpen, error)
        }
    }
}
