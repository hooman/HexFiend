import AppKit
import HexFiend

/// A menu item that knows what it does, when it can, and whether it is on.
///
/// Commands that AppKit or the hex view define go to whoever has the keyboard, as usual. The rest are closures, so that
/// ``MainMenu`` reads like a list of everything that the app can do.
final class CommandItem: NSMenuItem, NSMenuItemValidation {
    private let act: () -> Void
    private let isEnabledNow: () -> Bool
    private let isOn: (() -> Bool)?

    init(
        _ title: String.LocalizationValue, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command,
        symbol: String? = nil, isEnabled: @escaping () -> Bool = { true }, isOn: (() -> Bool)? = nil,
        action: @escaping () -> Void
    ) {
        (act, isEnabledNow, self.isOn) = (action, isEnabled, isOn)
        super.init(title: String(localized: title), action: #selector(perform), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        target = self
    }

    /// A command about the document in front, only available if there is one.
    convenience init(
        _ title: String.LocalizationValue, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command,
        symbol: String? = nil, if isEnabled: @escaping (Session) -> Bool = { _ in true }, isOn: ((Session) -> Bool)? = nil,
        session act: @escaping (Session) -> Void
    ) {
        self.init(
            title, key, modifiers, symbol: symbol, isEnabled: { Session.current.map(isEnabled) ?? false },
            isOn: isOn.map { isOn in { Session.current.map(isOn) ?? false } },
            action: { if let session = Session.current { act(session) } })
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("Menus are made in code.") }

    @objc private func perform() { act() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if let isOn { state = isOn() ? .on : .off }
        return isEnabledNow()
    }
}

extension Session {
    /// The session of the document in front.
    static var current: Session? {
        let window = NSApp.mainWindow ?? NSApp.keyWindow
        return (window?.windowController?.document as? Document)?.session
    }
}

/// Everything that the app can do.
enum MainMenu {
    private static let settings = Settings.shared

    static func make() -> NSMenu {
        let menu = NSMenu()
        for part in [app, file, edit, view, go, bookmarks, window, help] {
            let item = NSMenuItem()
            item.submenu = part
            menu.addItem(item)
        }
        return menu
    }

    // MARK: Building

    private static func menu(_ title: String.LocalizationValue, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: String(localized: title))
        menu.items = items
        return menu
    }

    private static func submenu(_ title: String.LocalizationValue, _ items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: String(localized: title), action: nil, keyEquivalent: "")
        item.submenu = menu(title, items)
        return item
    }

    /// An item for something that AppKit or the view with the keyboard does.
    private static func item(
        _ title: String.LocalizationValue, _ action: Selector, _ key: String = "",
        _ modifiers: NSEvent.ModifierFlags = .command, tag: Int = 0
    ) -> NSMenuItem {
        let item = NSMenuItem(title: String(localized: title), action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.tag = tag
        return item
    }

    private static var line: NSMenuItem { .separator() }

    // MARK: The menus

    private static var app: NSMenu {
        let services = NSMenu(title: String(localized: "Services"))
        NSApp.servicesMenu = services
        let servicesItem = NSMenuItem(title: services.title, action: nil, keyEquivalent: "")
        servicesItem.submenu = services
        return menu(
            "Hex Fiend",
            [
                item("About Hex Fiend", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
                line,
                item("Settings…", #selector(AppDelegate.showSettings(_:)), ","),
                CommandItem("Install Command Line Tool…") { CommandLineTool.explain() },
                line,
                servicesItem,
                line,
                item("Hide Hex Fiend", #selector(NSApplication.hide(_:)), "h"),
                item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
                item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
                line,
                item("Quit Hex Fiend", #selector(NSApplication.terminate(_:)), "q"),
            ])
    }

    private static var file: NSMenu {
        let hasSelection: (Session) -> Bool = { !$0.editor.selection.isCaret }
        // AppKit finds this menu by its first command and fills it in.
        let recent = submenu(
            "Open Recent", [item("Clear Menu", #selector(NSDocumentController.clearRecentDocuments(_:)))])
        return menu(
            "File",
            [
                item("New", #selector(NSDocumentController.newDocument(_:)), "n"),
                submenu(
                    "New from Selection",
                    [
                        CommandItem("Same Bytes", "n", [.command, .option], if: hasSelection) { $0.extract(.none) },
                        line,
                        CommandItem("Decode Base64", if: hasSelection) { $0.extract(.base64) },
                        CommandItem("Decode Hexadecimal Text", if: hasSelection) { $0.extract(.hex) },
                        CommandItem("Decompress (zlib, gzip or Deflate)", if: hasSelection) { $0.extract(.deflate) },
                    ]),
                item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"),
                recent,
                item("Open Disk…", #selector(AppDelegate.openDisk(_:)), "o", [.command, .shift]),
                line,
                item("Compare Files…", #selector(AppDelegate.compareFiles(_:)), "k", [.command, .shift]),
                CommandItem(
                    "Compare Front Two Windows", "k", [.command, .option], isEnabled: { Opener.frontSessions.count > 1 }
                ) { Opener.compareFrontWindows() },
                line,
                item("Close", #selector(NSWindow.performClose(_:)), "w"),
                item("Save…", #selector(NSDocument.save(_:)), "s"),
                item("Save As…", #selector(NSDocument.saveAs(_:)), "s", [.command, .shift]),
                item("Revert to Saved", #selector(NSDocument.revertToSaved(_:))),
            ])
    }

    private static var edit: NSMenu {
        let canEdit: (Session) -> Bool = { $0.editor.isEditable }
        let copyAs = NSMenuItem(title: String(localized: "Copy As"), action: nil, keyEquivalent: "")
        copyAs.submenu = HexView.copyAsMenu()
        return menu(
            "Edit",
            [
                item("Undo", Selector(("undo:")), "z"),
                item("Redo", Selector(("redo:")), "z", [.command, .shift]),
                line,
                item("Cut", #selector(NSText.cut(_:)), "x"),
                item("Copy", #selector(NSText.copy(_:)), "c"),
                copyAs,
                CommandItem("Copy Offset", "c", [.command, .option]) { $0.copyOffset() },
                item("Paste", #selector(NSText.paste(_:)), "v"),
                item("Delete", #selector(NSText.delete(_:))),
                item("Select All", #selector(NSText.selectAll(_:)), "a"),
                line,
                submenu(
                    "Find",
                    [
                        CommandItem("Find…", "f") { $0.bar = .find },
                        CommandItem("Find and Replace…", "f", [.command, .option], if: canEdit) { $0.bar = .replace },
                        CommandItem("Find Next", "g", if: { !$0.find.pattern.isEmpty }) { $0.findNext(.forward) },
                        CommandItem("Find Previous", "g", [.command, .shift], if: { !$0.find.pattern.isEmpty }) {
                            $0.findNext(.backward)
                        },
                        CommandItem("Use Selection for Find", "e", if: { !$0.editor.selection.isCaret }) {
                            $0.findSelection()
                        },
                        CommandItem("Show All Results", "f", [.command, .shift]) { $0.show(.results) },
                    ]),
                CommandItem("Fill Selection…", if: { canEdit($0) && !$0.editor.selection.isCaret }) { $0.fill() },
                line,
                CommandItem("Insert", isOn: { $0.editor.mode == .insert }) { $0.editor.mode = .insert },
                CommandItem("Overwrite", isOn: { $0.editor.mode == .overwrite }) { $0.editor.mode = .overwrite },
                CommandItem("Read-Only", isOn: { $0.editor.mode == .readOnly }) { $0.editor.mode = .readOnly },
            ])
    }

    private static var view: NSMenu {
        /// Items of which one is on.
        func choices<Value: Equatable>(
            _ property: ReferenceWritableKeyPath<Settings, Value>, _ values: [(String.LocalizationValue, Value)]
        ) -> [NSMenuItem] {
            values.map { title, value in
                CommandItem(title, isOn: { settings[keyPath: property] == value }) { settings[keyPath: property] = value }
            }
        }
        func toggle(
            _ title: String.LocalizationValue, _ property: ReferenceWritableKeyPath<Settings, Bool>, _ key: String = ""
        ) -> NSMenuItem {
            CommandItem(title, key, isOn: { settings[keyPath: property] }) { settings[keyPath: property].toggle() }
        }
        func resize(_ title: String.LocalizationValue, _ key: String, _ change: @escaping (Double) -> Double) -> NSMenuItem {
            CommandItem(title, key) { settings.style.fontSize = min(max(change(settings.style.fontSize), 6), 48) }
        }
        let panels = zip(Session.Panel.allCases, 1...).map { panel, number in
            let item = CommandItem(
                "", "\(number)", isOn: { $0.showsInspector && $0.panel == panel },
                session: { session in
                    if session.showsInspector, session.panel == panel { session.showsInspector = false } else {
                        session.show(panel)
                    }
                })
            item.title = panel.title
            return item
        }
        return menu(
            "View",
            panels + [
                line,
                toggle("Map", \.showsMap),
                toggle("Status Bar", \.showsStatus, "/"),
                line,
                submenu(
                    "Columns",
                    [
                        toggle("Offsets", \.style.showsOffsets), toggle("Hexadecimal", \.style.showsHex),
                        toggle("Bits", \.style.showsBinary), toggle("Text", \.style.showsText),
                    ]),
                submenu(
                    "Bytes per Line",
                    choices(\.style.columns, [("Fit Window", .automatic)])
                        + [line] + [8, 16, 24, 32, 64].flatMap { choices(\.style.columns, [("\($0)", .fixed($0))]) }
                        + [line, CommandItem("Other…") { askForColumns() }]),
                submenu(
                    "Group Bytes",
                    choices(
                        \.style.bytesPerGroup,
                        [("Not at All", 0), ("Single", 1), ("By 2", 2), ("By 4", 4), ("By 8", 8), ("By 16", 16)])),
                submenu(
                    "Offsets In",
                    choices(\.style.offsetFormat, [("Hexadecimal", .hexadecimal), ("Decimal", .decimal)])),
                submenu("Color Bytes", ByteColors.allCases.flatMap { choices(\.style.byteColors, [($0.title, $0)]) }),
                submenu(
                    "Zeros", choices(\.style.zeros, [("Like Other Bytes", .normal), ("Gray", .dimmed), ("Hidden", .hidden)])),
                toggle("Changed Bytes in Red", \.style.showsEdits),
                line,
                resize("Bigger", "+") { $0 + 1 },
                resize("Smaller", "-") { $0 - 1 },
                resize("Actual Size", "0") { _ in HexStyle().fontSize },
                line,
                item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
            ])
    }

    private static func askForColumns() {
        guard let text = ask("How many bytes should a line have?", prompt: "16"), let number = Int(text),
            (1...1024).contains(number)
        else { return }
        settings.style.columns = .fixed(number)
    }

    private static var go: NSMenu {
        menu(
            "Go",
            [
                CommandItem("Go to Offset…", "l") { $0.bar = .jump },
                CommandItem("Go to Selection", "j") { $0.view?.revealSelection() },
                line,
                CommandItem("Next Difference", "]", isEnabled: { ComparisonModel.current != nil }) {
                    ComparisonModel.current?.step(.forward)
                },
                CommandItem("Previous Difference", "[", isEnabled: { ComparisonModel.current != nil }) {
                    ComparisonModel.current?.step(.backward)
                },
                line,
                CommandItem("Next Change", "]", [.command, .option]) { $0.goToEdit(.forward) },
                CommandItem("Previous Change", "[", [.command, .option]) { $0.goToEdit(.backward) },
            ])
    }

    private static var bookmarks: NSMenu {
        let hasSome: (Session) -> Bool = { !$0.editor.bookmarks.isEmpty }
        return menu(
            "Bookmarks",
            [
                CommandItem("Add Bookmark", "d") { $0.addBookmark() },
                line,
                CommandItem("Next Bookmark", String(UnicodeScalar(NSDownArrowFunctionKey) ?? " "), [.command, .option], if: hasSome) {
                    $0.goToBookmark(.forward)
                },
                CommandItem("Previous Bookmark", String(UnicodeScalar(NSUpArrowFunctionKey) ?? " "), [.command, .option], if: hasSome) {
                    $0.goToBookmark(.backward)
                },
                line,
                CommandItem("Remove All Bookmarks", if: hasSome) {
                    $0.editor.setBookmarks([], named: String(localized: "Remove All Bookmarks"))
                },
            ])
    }

    private static var window: NSMenu {
        let menu = menu(
            "Window",
            [
                item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
                item("Zoom", #selector(NSWindow.performZoom(_:))),
                line,
                item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
            ])
        NSApp.windowsMenu = menu
        return menu
    }

    private static var help: NSMenu {
        let menu = menu(
            "Help",
            [
                item("Hex Fiend Manual", #selector(AppDelegate.showHelp(_:)), "?"),
                item("Open Templates Folder", #selector(AppDelegate.openTemplatesFolder(_:))),
                item("Project on GitHub", #selector(AppDelegate.showProject(_:))),
            ])
        NSApp.helpMenu = menu
        return menu
    }
}

/// Asks for a line of text.
func ask(_ question: String.LocalizationValue, details: String.LocalizationValue? = nil, prompt: String) -> String? {
    let alert = NSAlert()
    alert.messageText = String(localized: question)
    alert.informativeText = details.map { String(localized: $0) } ?? ""
    let field = NSTextField(string: "")
    field.placeholderString = prompt
    field.frame.size = NSSize(width: 230, height: 24)
    alert.accessoryView = field
    alert.addButton(withTitle: String(localized: "OK"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    alert.window.initialFirstResponder = field
    return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
}
