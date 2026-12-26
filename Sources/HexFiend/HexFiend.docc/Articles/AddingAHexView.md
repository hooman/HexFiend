# Adding a Hex View

Put the package into your project, open a file, and save it again.

## Overview

In Xcode, choose *File → Add Package Dependencies* and enter `https://github.com/hooman/HexFiend`. In a package, add:

```swift
.package(url: "https://github.com/hooman/HexFiend", branch: "master")
```

Then depend on the product `HexFiend`. It has no dependencies of its own. It needs macOS 26.

### Open a file

```swift
let editor = HexEditor(try ByteRope(contentsOf: url.path), mode: .overwrite)
let view = HexView(editor: editor)
```

Nothing is read except what is on screen, so you can do this on the main actor.

The mode says what typing does: `insert`, `overwrite`, or nothing at all in `readOnly`.

### Follow the editor

`HexEditor` is observable. A SwiftUI view that reads from it stays up to date by itself:

```swift
Text("\(editor.selection.count) of \(editor.count) bytes selected")
```

And you can change it. The view follows.

```swift
editor.select(0..<16)
editor.replaceSelection(with: [0, 0, 0, 0], named: "Clear")
```

### Support undo

``HexEditorView`` uses the undo manager of its window. In AppKit, say where edits should go:

```swift
editor.recordUndo(with: undoManager)
```

### Save

```swift
try editor.contents.write(to: newURL.path, replacing: url.path)
```

In a document-based app, let `NSDocument` choose the new place and swap the files. The source of the Hex Fiend app shows
how, in `Document.swift`.
