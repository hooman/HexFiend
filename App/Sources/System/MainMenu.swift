import AppKit
import HexFiend
import HexFiendModels

/// What a menu item does, when it can, and whether it is on.
///
/// Commands that AppKit or the hex view define go to whoever has the keyboard, as usual. The rest are closures, so that
/// ``MainMenu`` reads like a list of everything that the app can do.
private final class Command: NSObject, NSMenuItemValidation {
    let act: () -> Void
    let isEnabled: () -> Bool
    let isOn: (() -> Bool)?

    init(isEnabled: @escaping () -> Bool, isOn: (() -> Bool)?, act: @escaping () -> Void) {
        (self.act, self.isEnabled, self.isOn) = (act, isEnabled, isOn)
    }

    @objc func run(_ sender: Any?) { act() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if let isOn { item.state = isOn() ? .on : .off }
        return isEnabled()
    }
}

extension Session {
    /// The session of the document in front.
    static var current: Session? {
        let window = NSApp.mainWindow ?? NSApp.keyWindow
        return (window?.windowController?.document as? Document)?.session
    }
}

/// Everything that the app can do. There is no command that is only a button or only in a context menu.
enum MainMenu {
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

    /// An item for something that this app does.
    private static func command(
        _ title: String.LocalizationValue, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command,
        isEnabled: @escaping () -> Bool = { true }, isOn: (() -> Bool)? = nil, action: @escaping () -> Void
    ) -> NSMenuItem {
        let command = Command(isEnabled: isEnabled, isOn: isOn, act: action)
        let item = item(title, #selector(Command.run(_:)), key, modifiers)
        item.target = command
        // The target alone would not keep it.
        item.representedObject = command
        return item
    }

    /// An item for something about the document in front, only available if there is one.
    private static func command(
        _ title: String.LocalizationValue, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command,
        if isEnabled: @escaping (Session) -> Bool = { _ in true }, isOn: ((Session) -> Bool)? = nil,
        session act: @escaping (Session) -> Void
    ) -> NSMenuItem {
        command(
            title, key, modifiers, isEnabled: { Session.current.map(isEnabled) ?? false },
            isOn: isOn.map { isOn in { Session.current.map(isOn) ?? false } },
            action: { if let session = Session.current { act(session) } })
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
                item("About Hex Fiend", #selector(AppDelegate.showAbout(_:))),
                line,
                item("Settings…", #selector(AppDelegate.showSettings(_:)), ","),
                command("Install Command Line Tool…") { CommandLineTool.explain() },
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
        return menu(
            "File",
            [
                item("New", #selector(NSDocumentController.newDocument(_:)), "n"),
                submenu(
                    "New from Selection",
                    [
                        command("Same Bytes", "n", [.command, .option], if: hasSelection) { $0.extract(.none) },
                        line,
                        command("Decode Base64", if: hasSelection) { $0.extract(.base64) },
                        command("Decode Hexadecimal Text", if: hasSelection) { $0.extract(.hex) },
                        command("Decompress (zlib, gzip or Deflate)", if: hasSelection) { $0.extract(.deflate) },
                    ]),
                // AppKit adds “Open Recent” after this one. If we make it ourselves, it is there twice (macOS 27.3).
                item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"),
                item("Open Disk…", #selector(AppDelegate.openDisk(_:)), "o", [.command, .shift]),
                line,
                item("Compare Files…", #selector(AppDelegate.compareFiles(_:)), "k", [.command, .shift]),
                command(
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
                // The window answers these two, but no public header declares them, so there is no `#selector`.
                item("Undo", Selector(("undo:")), "z"),
                item("Redo", Selector(("redo:")), "z", [.command, .shift]),
                line,
                item("Cut", #selector(NSText.cut(_:)), "x"),
                item("Copy", #selector(NSText.copy(_:)), "c"),
                copyAs,
                command("Copy Offset", "c", [.command, .option]) { $0.copyOffset() },
                item("Paste", #selector(NSText.paste(_:)), "v"),
                item("Delete", #selector(NSText.delete(_:))),
                item("Select All", #selector(NSText.selectAll(_:)), "a"),
                line,
                submenu(
                    "Find",
                    [
                        command("Find…", "f") { $0.bar = .find },
                        command("Find and Replace…", "f", [.command, .option], if: canEdit) { $0.bar = .replace },
                        command("Find Next", "g", if: { !$0.find.pattern.isEmpty }) { $0.findNext(.forward) },
                        command("Find Previous", "g", [.command, .shift], if: { !$0.find.pattern.isEmpty }) {
                            $0.findNext(.backward)
                        },
                        command("Find First", if: { !$0.find.matches.isEmpty }) { $0.goToMatch(\.first) },
                        command("Find Last", if: { !$0.find.matches.isEmpty }) { $0.goToMatch(\.last) },
                        command("Use Selection for Find", "e", if: { !$0.editor.selection.isCaret }) {
                            $0.findSelection()
                        },
                        command("Show All Results", "f", [.command, .shift]) { $0.show(.results) },
                    ]),
                command("Fill Selection…", if: { canEdit($0) && !$0.editor.selection.isCaret }) { $0.fill() },
                line,
                command("Insert", isOn: { $0.editor.mode == .insert }) { $0.editor.mode = .insert },
                command("Overwrite", isOn: { $0.editor.mode == .overwrite }) { $0.editor.mode = .overwrite },
                command("Read-Only", isOn: { $0.editor.mode == .readOnly }) { $0.editor.mode = .readOnly },
            ])
    }

    /// How the window in front looks, or if there is none, the next one.
    private static func value<Value>(of setting: WritableKeyPath<ViewSettings, Value>) -> Value {
        let settings = Session.current?.settings ?? ComparisonWindow.current?.settings
        return (settings?.values ?? Settings.shared.latest)[keyPath: setting]
    }

    private static func set<Value: Equatable>(_ setting: WritableKeyPath<ViewSettings, Value>, to value: Value) {
        if let session = Session.current { return session.set(setting, to: value) }
        ComparisonWindow.current?.settings.set(setting, to: value)
        Settings.shared.latest[keyPath: setting] = value
    }

    private static var view: NSMenu {
        /// Items of which one is on.
        func choices<Value: Equatable>(
            _ setting: WritableKeyPath<ViewSettings, Value>, _ values: [(String.LocalizationValue, Value)]
        ) -> [NSMenuItem] {
            values.map { title, value in
                command(title, isOn: { self.value(of: setting) == value }) { set(setting, to: value) }
            }
        }
        func toggle(
            _ title: String.LocalizationValue, _ setting: WritableKeyPath<ViewSettings, Bool>, _ key: String = "",
            isEnabled: @escaping () -> Bool = { true }
        ) -> NSMenuItem {
            command(title, key, isEnabled: isEnabled, isOn: { value(of: setting) }) {
                set(setting, to: !value(of: setting))
            }
        }
        // A comparison has neither a map nor a bar with the offset.
        let isDocument = { ComparisonWindow.current == nil }
        func resize(_ title: String.LocalizationValue, _ key: String, _ change: @escaping (Double) -> Double)
            -> NSMenuItem
        {
            command(title, key) {
                set(\.style.fontSize, to: min(max(change(value(of: \.style.fontSize)), 6), 48))
            }
        }
        let panels = zip(Session.Panel.allCases, 1...).map { panel, number in
            let item = command(
                "", "\(number)", isOn: { $0.showsInspector && $0.panel == panel },
                session: { session in
                    if session.showsInspector, session.panel == panel {
                        session.showsInspector = false
                    } else {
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
                toggle("Map", \.showsMap, isEnabled: isDocument),
                toggle("Status Bar", \.showsStatus, "/", isEnabled: isDocument),
                toggle("Callouts", \.style.showsCallouts, "b", isEnabled: isDocument),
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
                        + [line, command("Other…") { askForColumns() }]),
                submenu(
                    "Group Bytes",
                    choices(
                        \.style.bytesPerGroup,
                        [("Not at All", 0), ("Single", 1), ("By 2", 2), ("By 4", 4), ("By 8", 8), ("By 16", 16)])),
                submenu(
                    "Offsets",
                    choices(\.style.offsetFormat, [("Hexadecimal", .hexadecimal), ("Decimal", .decimal)])
                        + [
                            line,
                            command("Start Counting At…", isOn: { $0.firstOffset != 0 }) { $0.askForFirstOffset() },
                        ]),
                submenu("Color Bytes", ByteColors.allCases.flatMap { choices(\.style.byteColors, [($0.title, $0)]) }),
                submenu(
                    "Zeros",
                    choices(\.style.zeros, [("Like Other Bytes", .normal), ("Gray", .dimmed), ("Hidden", .hidden)])),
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
        guard let text = ask("How many bytes should a line have?", details: "From 1 to 1024.", prompt: "16") else {
            return
        }
        guard let number = Int(text), (1...1024).contains(number) else { return NSSound.beep() }
        set(\.style.columns, to: .fixed(number))
    }

    private static var go: NSMenu {
        menu(
            "Go",
            [
                command("Go to Offset…", "l") { $0.bar = .jump },
                command("Go to Selection", "j") { $0.view?.revealSelection() },
                line,
                command("Next Difference", "]", isEnabled: { ComparisonWindow.current != nil }) {
                    ComparisonWindow.current?.step(.forward)
                },
                command("Previous Difference", "[", isEnabled: { ComparisonWindow.current != nil }) {
                    ComparisonWindow.current?.step(.backward)
                },
                line,
                command("Next Change", "]", [.command, .option]) { $0.goToEdit(.forward) },
                command("Previous Change", "[", [.command, .option]) { $0.goToEdit(.backward) },
            ])
    }

    private static var bookmarks: NSMenu {
        let hasSome: (Session) -> Bool = { !$0.editor.bookmarks.isEmpty }
        return menu(
            "Bookmarks",
            [
                command("Add Bookmark", "d") { $0.addBookmark() },
                line,
                command(
                    "Next Bookmark", String(UnicodeScalar(NSDownArrowFunctionKey) ?? " "), [.command, .option],
                    if: hasSome
                ) {
                    $0.goToBookmark(.forward)
                },
                command(
                    "Previous Bookmark", String(UnicodeScalar(NSUpArrowFunctionKey) ?? " "), [.command, .option],
                    if: hasSome
                ) {
                    $0.goToBookmark(.backward)
                },
                line,
                submenu(
                    "Sort By",
                    BookmarkOrder.allCases.map { order in
                        command(order.title, isOn: { Settings.shared.bookmarkOrder == order }) {
                            Settings.shared.bookmarkOrder = order
                        }
                    }),
                line,
                command("Remove All Bookmarks", if: hasSome) {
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

/// Asks for a line of text. Returns `nil` if the answer is Cancel.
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
