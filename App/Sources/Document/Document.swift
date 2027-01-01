import AppKit
import CryptoKit
import HexFiend
import Synchronization
import UniformTypeIdentifiers

/// An open file.
///
/// Reading a file only opens it, and saving writes only what is different, so neither depends on the size of the file.
/// docs/decisions/0003-saving.md describes how that works and what happens if it is interrupted. The rest (tabs,
/// restoring windows, asking before closing) is what every document in AppKit gets.
final class Document: NSDocument {
    let session: Session
    /// The file that the bytes come from, as it was when we opened or saved it.
    private var identity: FileIdentity?
    /// The bytes to save, for the thread that saves them. `nil` while nobody is saving.
    private let saving = Mutex<ByteRope?>(nil)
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

    /// What to call this document as long as it has no file: the name of a disk, or where its bytes came from.
    ///
    /// Setting `displayName` is not enough. The window of an untitled document kept the title “Untitled” (macOS 27.3).
    var provisionalName: String? {
        didSet {
            for controller in windowControllers {
                controller.synchronizeWindowTitleWithDocumentName()
                // Only files are opened again when the app starts. This would come back empty and without its name.
                controller.window?.isRestorable = provisionalName == nil
            }
        }
    }

    override var displayName: String? {
        get { fileURL == nil ? provisionalName ?? super.displayName : super.displayName }
        set { super.displayName = newValue }
    }

    /// Whether nobody has done anything with this document yet.
    ///
    /// Something that was typed and undone counts: it can still be redone.
    var isBlank: Bool {
        fileURL == nil && provisionalName == nil && session.editor.count == 0 && !isDocumentEdited
            && undoManager?.canUndo != true && undoManager?.canRedo != true && windowForSheet?.attachedSheet == nil
    }

    override func makeWindowControllers() { move(into: DocumentWindowController(session: session)) }

    /// Takes the place of a blank document, which closes. The window stays where it is, as large as it is.
    func takeWindow(from blank: Document) {
        guard let controller = blank.windowControllers.first as? DocumentWindowController else {
            return makeWindowControllers()
        }
        // The inspector belongs to the window for whoever opened it there.
        (session.showsInspector, session.panel) = (blank.session.showsInspector, blank.session.panel)
        blank.removeWindowController(controller)
        controller.show(session)
        move(into: controller)
        blank.close()
    }

    private func move(into controller: DocumentWindowController) {
        addWindowController(controller)
        session.template.chooseAutomatically(
            fileName: session.fileName, type: fileType.flatMap { UTType($0) } ?? typeOfFile)
    }

    // MARK: Reading

    nonisolated override func read(from url: URL, ofType typeName: String) throws {
        let source = try FileSource(path: url.path)
        // `canConcurrentlyReadDocuments` says no, so AppKit reads on the main thread.
        MainActor.assumeIsolated { load(source, from: url) }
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
        // If the first bytes cannot be read, there is nothing to guess from, and the hex view says what is wrong.
        if Settings.shared.guessesEncoding, let start = try? contents.read(0..<min(contents.count, 4096)) {
            session.encodingID = TextEncoding.guess(for: start)?.id
        }
    }

    /// Shows a disk instead of a file.
    func open(_ disk: Disk, _ source: FileSource, canWrite: Bool) {
        self.disk = disk
        provisionalName = disk.name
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
            saving.withLock { $0 = nil }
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
        // If this fails, the file is safe all the same. We go on with the old one, which is still open, and the bytes that
        // were edited stay red.
        guard let source = try? FileSource(path: url.path), source.count == contents.count else { return }
        identity = source.identity
        session.fileName = url.lastPathComponent
        provisionalName = nil
        // Someone who went on typing while we saved has other bytes by now.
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
        // AppKit may also call this without `save(to:…)`, for a copy. Never write an empty file then.
        let current = Thread.isMainThread ? MainActor.assumeIsolated { session.editor.contents } : nil
        guard let contents = saving.withLock({ $0 }) ?? current else { throw CocoaError(.fileWriteUnknown) }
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
                let (contents, revision) = (session.editor.contents, session.editor.revision)
                let descriptor = try await disk.open(forWriting: true)
                try await Self.write(contents, to: descriptor, disk)
                let source = try FileSource(takingOwnershipOf: await disk.open(forWriting: false), path: disk.path)
                // The history reads unchanged bytes from the disk, and those are different now.
                undoManager?.removeAllActions()
                // Someone may have typed in the meantime. That is not on the disk yet and stays red.
                guard session.editor.revision == revision else { return updateChangeCount(.changeDone) }
                session.editor.reset(to: ByteRope(source))
                updateChangeCount(.changeCleared)
            } catch {
                presentError(error)
            }
        }
    }

    @concurrent
    private static func write(_ contents: ByteRope, to descriptor: Int32, _ disk: Disk) async throws {
        try contents.writeInPlace(takingOwnershipOf: descriptor, path: disk.path)
    }

    /// The Save command. Closing a disk with changes does not come here: AppKit then offers to save them to a file, which
    /// is the harmless choice.
    override func save(_ sender: Any?) {
        if disk == nil { super.save(sender) } else { saveDisk() }
    }

    // MARK: Changes from outside

    /// Follows a file that another program changes, as long as there is nothing of ours to lose.
    nonisolated override func presentedItemDidChange() {
        super.presentedItemDidChange()
        Task { @MainActor in
            // A file that is gone or cannot be opened any more is no reason to take away what is on screen.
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
        session.editor.select(caret..<caret)  // the file may be shorter by now; the editor stays within it
        session.view?.scroll(toOffset: coder.decodeInteger(forKey: "top"))
    }
}

/// Keeps bookmarks in files of our own, one for each file that has any.
///
/// Extended attributes would travel with the file, but they would also change a file that someone may be examining
/// precisely because it must not change (docs/decisions/0008-bookmarks.md).
///
/// The names and the JSON inside are a format that later versions must still read. Failures are not reported: bookmarks are
/// kept without being asked for, and an alert whenever a file is closed would be worse than losing them.
enum BookmarkStore {
    private static func place(for url: URL) -> URL? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        // The path as a name: readable for people, unique for us. A path that is too long for that gets a number.
        let path = url.standardizedFileURL.path
        var name = path.replacing("%", with: "%25").replacing("/", with: "%2F")
        // A name in APFS and HFS+ can have 255 bytes, and “.json” needs some.
        if name.utf8.count > 240 { name = HexText.string(Array(SHA256.hash(data: Data(path.utf8)))) }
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
