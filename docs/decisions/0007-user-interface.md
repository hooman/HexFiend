# 7. AppKit outside, SwiftUI inside

**Status:** accepted

## Situation

There are three candidates for the interface: AppKit throughout, a SwiftUI app with `DocumentGroup`, or a mixture.

## Decision

- **AppKit** for the life of the app, documents, windows and the menu. `NSDocument` brings tabs, restoration, “Save
  As”, the edited dot and the question before closing. `DocumentGroup` wants to read a document into memory and write it
  back as a whole; we do neither.
- **SwiftUI** for everything in the windows: bars, panels, settings. They read the model and update themselves.
- **No XIB files.** The menu is [one list in Swift](../../App/Sources/System/MainMenu.swift). It reads like
  documentation, and two people can change it without a conflict.

A window has three parts. The bytes are always in the middle. A bar appears above them while you look for something. The
inspector beside them has one panel at a time. All else is in the menus.

![The parts of a window](../images/window.svg)

What may move in a window, and when, is [a decision of its own](0017-steady-windows.md).

## Consequences

- The app and the hex view run on the main actor by default, the engine does not. The compiler checks the border.
- The two worlds share one source of truth, the observable `HexEditor`. AppKit views follow it too: since macOS 26,
  `draw` and `layout` are tracked like a SwiftUI body.
