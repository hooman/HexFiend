import AppKit

// The app itself, without its windows on screen, and with checks instead of a person. `Scripts/steady.sh` builds and starts it.

/// Says which document window is in front, although the app never is.
final class QuietApplication: NSApplication {
    override var mainWindow: NSWindow? {
        NSDocumentController.shared.documents.lazy.compactMap { $0.windowControllers.first?.window }.first {
            $0.isVisible && $0.tabGroup?.selectedWindow ?? $0 === $0
        }
    }
}

extension NSWindow {
    /// Replaces the method that puts a window on screen. Somebody may be working on this Mac.
    @objc func orderUnseen(_ place: NSWindow.OrderingMode, relativeTo other: Int) {
        alphaValue = 0
        ignoresMouseEvents = true
        orderUnseen(place, relativeTo: other)  // the original, because the two have changed places
    }
}

final class Checks: NSObject, NSApplicationDelegate {
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            let steadiness = Steadiness()
            await steadiness.check()
            print("\(steadiness.passed) checks passed, \(steadiness.failures.count) failed")
            exit(steadiness.failures.isEmpty ? 0 : 1)
        }
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
if let seen = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.order(_:relativeTo:))),
    let unseen = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.orderUnseen(_:relativeTo:)))
{
    method_exchangeImplementations(seen, unseen)
}
UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
let application = QuietApplication.shared
application.setActivationPolicy(.accessory)
let checks = Checks()
application.delegate = checks
application.mainMenu = MainMenu.make()
application.run()
