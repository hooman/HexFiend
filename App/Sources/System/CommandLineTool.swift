import AppKit

/// The `hexf` tool inside the app.
enum CommandLineTool {
    /// Says how to use the tool in Terminal.
    ///
    /// The link goes into a folder that belongs to the administrator. An app that asks for a password to put it there
    /// asks for a lot of trust; one line to copy shows what will happen.
    static func explain() {
        guard let tool = Bundle.main.url(forAuxiliaryExecutable: "hexf") else { return NSSound.beep() }
        // The app may be in a folder with an apostrophe, which would end the quotation.
        let path = tool.path.replacing("'", with: #"'\''"#)
        let command = "sudo mkdir -p /usr/local/bin && sudo ln -sf '\(path)' /usr/local/bin/hexf"
        let alert = NSAlert()
        alert.messageText = String(localized: "Use Hex Fiend in Terminal")
        alert.informativeText = String(
            localized: """
                The app contains a command line tool, hexf, that opens, dumps, searches and compares files. To make it \
                available everywhere, run this once:

                \(command)
                """)
        alert.addButton(withTitle: String(localized: "Copy Command"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    }
}
