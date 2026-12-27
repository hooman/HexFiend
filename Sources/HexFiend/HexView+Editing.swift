public import AppKit
public import HexFiendCore

// What the user can do to the bytes by menu. Everything goes through the editor, which decides whether it is allowed.
// Commands that cannot do anything beep: that is how a Mac says no.

// MARK: - The Edit menu

extension HexView: NSUserInterfaceValidations {
    /// The most bytes to turn into text for the clipboard. More would take minutes to paste anywhere.
    private static let textLimit = 64 << 20

    /// Copies the selection: as bytes for another hex view, and as text, hexadecimal or not, for everything else.
    ///
    /// Any size works between hex views in the same app. Other apps are offered bytes up to 512 MB and text for up to 64 MB.
    @objc public func copy(_ sender: Any?) {
        let selection = editor.selection
        guard !selection.isCaret else { return NSSound.beep() }
        HexPasteboard.write(selectedBytes, to: .general) { [activeColumn, encoding = style.encoding] bytes in
            activeColumn == .text ? encoding.string(bytes) : CopyFormat.spacedHex.text(for: bytes)
        }
    }

    /// Copies the selection in the format that the menu item stands for.
    @objc public func copyAs(_ sender: Any?) {
        guard let item = sender as? NSMenuItem, let name = item.representedObject as? String,
            let format = CopyFormat(rawValue: name), let bytes = readSelection()
        else { return NSSound.beep() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(format.text(for: bytes), forType: .string)
    }

    /// Makes a menu with all formats for ``copyAs(_:)``.
    public static func copyAsMenu() -> NSMenu {
        let menu = NSMenu(title: String(localized: "Copy As", bundle: .module))
        for format in CopyFormat.allCases {
            let item = menu.addItem(withTitle: format.title, action: #selector(copyAs(_:)), keyEquivalent: "")
            item.representedObject = format.rawValue
        }
        return menu
    }

    /// Copies the selection and removes it.
    @objc public func cut(_ sender: Any?) {
        guard editor.mode == .insert, !editor.selection.isCaret else { return NSSound.beep() }
        copy(sender)
        editor.delete(named: String(localized: "Cut", bundle: .module))
    }

    /// Puts what is on the clipboard in place of the selection.
    ///
    /// Text goes in as the bytes it spells in the hexadecimal column if it can be read that way, and in the encoding of
    /// the text column otherwise.
    @objc public func paste(_ sender: Any?) {
        guard editor.isEditable, let bytes = pastedBytes() else { return NSSound.beep() }
        editor.replaceSelection(with: bytes, named: String(localized: "Paste", bundle: .module))
        reveal(editor.selection.caret..<editor.selection.caret)
    }

    private func pastedBytes() -> ByteRope? {
        if let bytes = HexPasteboard.bytes(from: .general) { return bytes }
        guard let text = NSPasteboard.general.string(forType: .string) else { return nil }
        if activeColumn == .hex, let bytes = HexText.bytes(text) { return ByteRope(bytes) }
        return style.encoding.encode(text).map { ByteRope($0) }
    }

    /// Removes the selection.
    @objc public func delete(_ sender: Any?) { deleteBackward(sender) }

    public override func selectAll(_ sender: Any?) { editor.selectAll() }

    /// The selected bytes, one range after the other.
    private var selectedBytes: ByteRope {
        var result = ByteRope()
        for range in editor.selection.ranges.ranges { result.append(editor.contents[range]) }
        return result
    }

    private func readSelection() -> [UInt8]? {
        let bytes = selectedBytes
        guard !bytes.isEmpty, bytes.count <= Self.textLimit else { return nil }
        return try? bytes.read(0..<bytes.count)
    }

    public func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)): !editor.selection.isCaret
        case #selector(copyAs(_:)): !editor.selection.isCaret && editor.selection.count <= Self.textLimit
        case #selector(cut(_:)), #selector(delete(_:)): editor.mode == .insert && !editor.selection.isCaret
        case #selector(paste(_:)): editor.isEditable
        case #selector(selectAll(_:)): editor.count > 0
        default: true
        }
    }
}

// MARK: - The Services menu

extension HexView: @MainActor NSServicesMenuRequestor {
    public override func validRequestor(
        forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?
    ) -> Any? {
        let canSend = sendType == nil || sendType == .string && !editor.selection.isCaret
        let canReceive = returnType == nil || returnType == .string && editor.isEditable
        return canSend && canReceive ? self : super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    public func writeSelection(to pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard let bytes = readSelection() else { return false }
        let text = activeColumn == .text ? style.encoding.string(bytes) : CopyFormat.spacedHex.text(for: bytes)
        return pasteboard.setString(text, forType: .string)
    }

    public func readSelection(from pasteboard: NSPasteboard) -> Bool {
        guard let text = pasteboard.string(forType: .string), editor.isEditable else { return false }
        let bytes = activeColumn == .hex ? HexText.bytes(text) : style.encoding.encode(text)
        guard let bytes else { return false }
        editor.replaceSelection(with: ByteRope(bytes), named: String(localized: "Services", bundle: .module))
        return true
    }
}

// MARK: - Undo

extension HexEditor {
    /// Makes every edit from now on undoable.
    ///
    /// The undo manager does not keep the editor alive. If it lives longer, call `removeAllActions(withTarget:)` on it with
    /// the editor before you let go of that. This replaces what was in `onChange`.
    ///
    /// - Parameter undoManager: Where to register the edits, usually the document's or the window's.
    @MainActor
    public func recordUndo(with undoManager: UndoManager?) {
        onChange = { [weak self, weak undoManager] change in
            // Characters typed one after the other are undone together, from before the first one.
            guard let self, let undoManager, !change.continuesPrevious else { return }
            undoManager.registerUndo(withTarget: self) { editor in
                // Undo comes from a menu or from code on the main actor; the manager's interface does not say so.
                MainActor.assumeIsolated { editor.restore(change.before, named: change.name) }
            }
            undoManager.setActionName(change.name)
            // A new bookmark is no reason to ask whether to save the file.
            if !change.affectsBytes { undoManager.setActionIsDiscardable(true) }
        }
    }
}

extension CopyFormat {
    /// The name to show in a menu.
    public var title: String {
        switch self {
        case .hex: String(localized: "Hexadecimal", bundle: .module)
        case .spacedHex: String(localized: "Hexadecimal with Spaces", bundle: .module)
        case .cArray: String(localized: "C Array", bundle: .module)
        case .swiftArray: String(localized: "Swift Array", bundle: .module)
        case .base64: String(localized: "Base64", bundle: .module)
        }
    }
}
