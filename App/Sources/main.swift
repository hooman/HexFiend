import AppKit

// AppKit's life cycle rather than SwiftUI's: documents of any size, tabs and window restoration are what NSDocument is
// good at. The contents of the windows are SwiftUI (docs/decisions/0007-user-interface.md).
let application = NSApplication.shared
_ = DocumentController()  // the first one becomes the shared one
let delegate = AppDelegate()
application.delegate = delegate
application.mainMenu = MainMenu.make()
application.run()
