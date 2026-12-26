import AppKit
import CryptoKit
import HexFiend
import Synchronization
import UniformTypeIdentifiers

/// An open file.
///
/// Reading a file only opens it, and saving writes only what is different, so neither depends on the size of the file.
/// The rest (tabs, versions of the title, asking before closing) is what every document in AppKit gets.
final class Document: NSDocument {
    let session: Session
    /// The file that the bytes come from, as it was when we opened or saved it.
    private var identity: FileIdentity?
    /// The bytes to save, for the thread that saves them.
    private let saving = Mutex<ByteRope>([])
    /// The disk, if this is one rather than a file.
    private(set) var disk: Disk?

    override init() {
        session = Session(editor: HexEditor())
        super.init()
        // Our own undo steps group what was typed; the event loop would group by event.
        session.editor.recordUndo(with: undoManager)
    }

    // A hex editor should not change files behind your back.
    nonisolated override class var autosavesInPlace: Bool { false }
    nonisolated override class var readableTypes: [String] { [UTType.data.identifier] }
    nonisolated override class var writableTypes: [String] { [UTType.data.identifier] }
    nonisolated override class func isNativeType(_ type: String) -> Bool { true }
    nonisolated override class func canConcurrentlyReadDocuments(ofType typeName: String) -> Bool { false }

    nonisolated override func fileNameExtension(
        forType typeName: String, saveOperation: NSDocument.SaveOperationType
    ) -> String? {
        fileURL?.pathExtension
    }

    override func makeWindowControllers() {
        let controller = DocumentWindowController(session: session)
        addWindowController(controller)
        session.template.chooseAutomatically(
            fileName: session.fileName, type: fileType.flatMap { UTType($0) } ?? typeOfFile)
    }

    // MARK: Reading

    nonisolated override func read(from url: URL, ofType typeName: String) throws {
        do throws(ByteError) {
            let source = try FileSource(path: url.path)
            MainActor.assumeIsolated { load(source, from: url) }
        } catch {
            throw NSError(
                domain: NSPOSIXErrorDomain, code: Int(error.code),
                userInfo: [NSLocalizedDescriptionKey: error.description])
        }
    }

    private func load(_ source: FileSource, from url: URL) {
        let contents = ByteRope(source)
        let isFirst = identity == nil
        identity = source.identity
        session.fileName = url.lastPathComponent
        let bookmarks = Settings.shared.keepsBookmarks ? BookmarkStore.load(for: url) : []
        session.editor.reset(to: contents, bookmarks: bookmarks)
        undoManager?.removeAllActions()
        guard isFirst else { return }
        session.editor.mode =
            FileManager.default.isWritableFile(atPath: url.path) ? Settings.shared.openingMode : .readOnly
        if Settings.shared.guessesEncoding, let start = try? contents.read(0..<min(contents.count, 4096)) {
            session.encodingID = TextEncoding.guess(for: start)?.id
        }
    }

    /// Shows a disk instead of a file.
    func open(_ disk: Disk, _ source: FileSource, canWrite: Bool) {
        self.disk = disk
        displayName = disk.name
        session.fileName = disk.name
        session.editor.reset(to: ByteRope(source))
        session.editor.mode = canWrite ? .overwrite : .readOnly
    }

    private var typeOfFile: UTType? {
        fileURL.flatMap { try? $0.resourceValues(forKeys: [.contentTypeKey]).contentType }
    }

    // MARK: Saving

    override func save(
        to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        let contents = session.editor.contents
        let revision = session.editor.revision
        saving.withLock { $0 = contents }
        super.save(to: url, ofType: typeName, for: saveOperation) { [self] error in
            if error == nil, saveOperation == .saveOperation || saveOperation == .saveAsOperation {
                didSave(contents, at: url, revision: revision)
            }
            completionHandler(error)
        }
    }

    /// Reads from the new file from now on, so that nothing counts as edited any more.
    ///
    /// The old file stays open as long as the undo history needs it, even though its name is gone.
    private func didSave(_ contents: ByteRope, at url: URL, revision: Int) {
        guard let source = try? FileSource(path: url.path), source.count == contents.count else { return }
        identity = source.identity
        session.fileName = url.lastPathComponent
        if session.editor.revision == revision { session.editor.rebase(onto: ByteRope(source)) }
        keepBookmarks()
    }

    nonisolated override func canAsynchronouslyWrite(
        to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType
    ) -> Bool { true }

    nonisolated override func write(
        to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType,
        originalContentsURL: URL?
    ) throws {
        let contents = saving.withLock { $0 }
        // The bytes cannot change under us, so work may go on.
        unblockUserInteraction()
        // AppKit gives us a new place next to the file and swaps the two when we are done.
        try contents.write(to: url.path, replacing: originalContentsURL?.path)
    }

    /// Writes the changes back to a disk, after asking.
    func saveDisk() {
        guard let disk else { return }
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = String(localized: "Do you want to write your changes to “\(disk.name)”?")
        alert.informativeText = String(
            localized:
                "They go straight to the disk and cannot be undone. A mistake can make everything on it unreadable.")
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.addButton(withTitle: String(localized: "Write to Disk")).hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        Task {
            do {
                let contents = session.editor.contents
                let descriptor = try await disk.open(forWriting: true)
                try await Self.write(contents, to: descriptor, disk)
                let source = try FileSource(takingOwnershipOf: await disk.open(forWriting: false), path: disk.path)
                session.editor.reset(to: ByteRope(source))
                undoManager?.removeAllActions()
                updateChangeCount(.changeCleared)
            } catch {
                presentError((error as? ByteError)?.forAlert ?? error)
            }
        }
    }

    @concurrent
    private static func write(_ contents: ByteRope, to descriptor: Int32, _ disk: Disk) async throws {
        try contents.writeInPlace(takingOwnershipOf: descriptor, path: disk.path)
    }

    override func save(_ sender: Any?) {
        if disk == nil { super.save(sender) } else { saveDisk() }
    }

    // MARK: Changes from outside

    /// Follows a file that another program changes, as long as there is nothing of ours to lose.
    nonisolated override func presentedItemDidChange() {
        super.presentedItemDidChange()
        Task { @MainActor in
            guard let url = fileURL, disk == nil, !isDocumentEdited, let source = try? FileSource(path: url.path),
                source.identity != identity
            else { return }
            load(source, from: url)
            fileModificationDate = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate
        }
    }

    override func close() {
        keepBookmarks()
        session.find.stop()
        session.template.stop()
        super.close()
    }

    private func keepBookmarks() {
        guard let fileURL, Settings.shared.keepsBookmarks else { return }
        BookmarkStore.save(session.editor.bookmarks, for: fileURL)
    }

    // MARK: Restoring windows

    override func encodeRestorableState(with coder: NSCoder) {
        super.encodeRestorableState(with: coder)
        coder.encode(session.view?.visibleRange.lowerBound ?? 0, forKey: "top")
        coder.encode(session.editor.selection.caret, forKey: "caret")
    }

    override func restoreState(with coder: NSCoder) {
        super.restoreState(with: coder)
        let caret = coder.decodeInteger(forKey: "caret")
        session.editor.select(caret..<caret)
        session.view?.scroll(toOffset: coder.decodeInteger(forKey: "top"))
    }
}

/// Keeps bookmarks in files of our own, one for each file that has any.
///
/// Extended attributes would travel with the file, but they would also change a file that someone may be examining
/// precisely because it must not change (docs/decisions/0008-bookmarks.md).
enum BookmarkStore {
    private static func place(for url: URL) -> URL? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        // The path as a name: readable for people, unique for us. A path that is too long for that gets a number.
        let path = url.standardizedFileURL.path
        var name = path.replacing("%", with: "%25").replacing("/", with: "%2F")
        if name.utf8.count > 240 { name = SHA256.hash(data: Data(path.utf8)).map { String($0, radix: 16) }.joined() }
        return support?.appending(path: "Hex Fiend/Bookmarks/\(name).json")
    }

    static func load(for url: URL) -> [Bookmark] {
        guard let data = place(for: url).flatMap({ try? Data(contentsOf: $0) }) else { return [] }
        return (try? JSONDecoder().decode([Bookmark].self, from: data)) ?? []
    }

    static func save(_ bookmarks: [Bookmark], for url: URL) {
        guard let place = place(for: url) else { return }
        guard !bookmarks.isEmpty else {
            try? FileManager.default.removeItem(at: place)
            return
        }
        try? FileManager.default.createDirectory(
            at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(bookmarks).write(to: place)
    }
}
