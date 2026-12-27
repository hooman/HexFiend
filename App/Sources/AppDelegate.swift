import AppKit
import HexFiend
import SwiftUI

/// What the app does as a whole: starting, opening things, and the windows that belong to no document.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private lazy var settingsWindow = makeWindow(String(localized: "Settings"), SettingsController())
    private lazy var diskWindow = makeWindow(
        String(localized: "Open Disk"), NSHostingController(rootView: DiskPicker()))

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = ServicesProvider()
        NSWindow.allowsAutomaticWindowTabbing = true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await TemplateStore.shared.ready() }  // read them now, so that the first file does not have to wait
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.isFileURL { Opener.open(url) } else { Opener.follow(url) }
        }
    }

    // MARK: Menu commands

    @objc func showSettings(_ sender: Any?) { settingsWindow.makeKeyAndOrderFront(sender) }
    @objc func openDisk(_ sender: Any?) { diskWindow.makeKeyAndOrderFront(sender) }

    /// Shows the licence, whose text has to come with every copy of the app.
    @objc func showAbout(_ sender: Any?) {
        let license =
            Bundle.main.url(forResource: "License", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "BSD 2-Clause License"
        // The lines of the file are broken for 80 columns, which the panel does not have. A blank line is a real break.
        let paragraphs = license.replacing("\n\n", with: "\u{2029}").replacing("\n", with: " ")
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.labelColor,
        ]
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: paragraphs, attributes: attributes)
        ])
    }

    @objc func compareFiles(_ sender: Any?) {
        guard let left = Opener.chooseFile(String(localized: "Choose the first file to compare.")),
            let right = Opener.chooseFile(String(localized: "Choose the second file to compare."))
        else { return }
        Opener.compare(left, right)
    }

    @objc func openTemplatesFolder(_ sender: Any?) { TemplateStore.shared.showUserFolder() }
    @objc func showHelp(_ sender: Any?) { NSWorkspace.shared.open(Links.manual) }
    @objc func showProject(_ sender: Any?) { NSWorkspace.shared.open(Links.project) }

    private func makeWindow(_ title: String, _ content: NSViewController) -> NSWindow {
        let window = NSWindow(contentViewController: content)
        window.title = title
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}

/// Places on the web. The fallbacks are never used; they are there because a URL made from text is optional.
enum Links {
    static let project = URL(string: "https://github.com/hooman/HexFiend") ?? URL(filePath: "/")
    static let manual = URL(string: "https://hooman.github.io/HexFiend/manual/documentation/manual") ?? project
}
