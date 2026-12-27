# ``HexFiend``

Show bytes in your app, and let people edit them.

## Overview

This library is the view that the Hex Fiend app uses. It handles files of any size, edits with undo, copy and paste,
colours, text encodings, VoiceOver and dark mode. You need a line or two:

```swift
import HexFiend
import SwiftUI

struct ContentView: View {
    @State private var editor = HexEditor(ByteRope("Hello, bytes!".utf8))

    var body: some View {
        HexEditorView(editor)
    }
}
```

In AppKit, use ``HexView`` in the same way.

Importing `HexFiend` brings the engine along. The model behind the view, `HexEditor`, and the bytes themselves,
`ByteRope`, are described in the documentation of *HexFiendCore*.

![A window with bytes in groups of four, text beside them, and a selection.](app)

## Topics

### Essentials

- <doc:tutorials/HexFiend>
- <doc:AddingAHexView>
- ``HexEditorView``
- ``HexView``

### Appearance

- <doc:ChangingTheAppearance>
- ``HexStyle``
- ``ByteColors``
- ``Highlights``
