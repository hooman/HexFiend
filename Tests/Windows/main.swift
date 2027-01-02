import AppKit

// The app itself, without its windows on screen, and with checks instead of a person. `Scripts/steady.sh` builds it and starts it once
// for each part. Without the name of a part, it says which ones there are.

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

/// A mouse that only the checks move. The real one belongs to somebody who is working on this Mac, and must not change a result.
enum Mouse {
    static var isDown = false
    /// On the screen. Far away from everything at first.
    static var location = NSPoint(x: -10_000, y: -10_000)
}

extension NSEvent {
    @objc class func buttonsOfChecks() -> Int { Mouse.isDown ? 1 : 0 }
    @objc class func locationOfChecks() -> NSPoint { Mouse.location }
}

final class Checks: NSObject, NSApplicationDelegate {
    private let part: Steadiness.Part

    init(_ part: Steadiness.Part) { self.part = part }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { [part] in
            let steadiness = Steadiness()
            await steadiness.check(part)
            print("\(steadiness.passed) checks passed, \(steadiness.failures.count) failed: \(part.rawValue)")
            exit(steadiness.failures.isEmpty ? 0 : 1)
        }
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
// Not an argument: AppKit would open that as a file.
guard let part = ProcessInfo.processInfo.environment["STEADY_PART"].flatMap(Steadiness.Part.init) else {
    for part in Steadiness.Part.allCases { print(part.rawValue) }
    exit(0)
}
if let seen = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.order(_:relativeTo:))),
    let unseen = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.orderUnseen(_:relativeTo:)))
{
    method_exchangeImplementations(seen, unseen)
}
for (real, pretended) in [
    (#selector(getter: NSEvent.pressedMouseButtons), #selector(NSEvent.buttonsOfChecks)),
    (#selector(getter: NSEvent.mouseLocation), #selector(NSEvent.locationOfChecks)),
] {
    if let real = class_getClassMethod(NSEvent.self, real),
        let pretended = class_getClassMethod(NSEvent.self, pretended)
    {
        method_exchangeImplementations(real, pretended)
    }
}
UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
let application = QuietApplication.shared
application.setActivationPolicy(.accessory)
let checks = Checks(part)
application.delegate = checks
application.mainMenu = MainMenu.make()
application.run()
