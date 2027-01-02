# Changing the Appearance

Choose columns, grouping, colours and fonts, and mark what is important.

## Overview

A ``HexStyle`` says how bytes look. In SwiftUI it comes from the environment, so one modifier can apply to many views:

```swift
HexEditorView(editor)
    .hexStyle {
        $0.columns = .fixed(16)
        $0.bytesPerGroup = 2
        $0.byteColors = .kind
        $0.showsBinary = true
    }
```

In AppKit, set ``HexView/style``. A style is a value that can be encoded, so you can keep what people choose in the user
defaults.

A line gets longer in steps, so most widths leave an empty stripe beside the bytes. If the view fills your window, let the edge of
the window move in the same steps: ask ``HexView/columns(forWidth:)`` what fits, and ``HexView/width(forColumns:)`` how much room
that needs. While something slides in or out beside the view, ``HexView/heldColumns`` keeps the lines from changing at every step.

### Mark some bytes

``Highlights`` colour the background, or draw a line under the bytes. They can hold a million ranges: only those on
screen cost anything.

```swift
let headers = Highlights([0..<8, 512..<520], color: .systemYellow.withAlphaComponent(0.3))
HexEditorView(editor, highlights: [headers])
```

Not everybody sees every colour. If the colour means something, add a ``Highlights/Look`` that says the same: a line, dots, or a
small triangle where something is missing.

```swift
let changed = Highlights([16..<20], color: .labelColor, look: .underline)
```

The ranges can come from a parser of your own. The
[PNG Explorer](https://github.com/hooman/HexFiend/tree/master/Examples/PNGExplorer) finds the parts of a file with Apple's
Swift Binary Parsing and colours them.

### Show something

In SwiftUI, say which bytes to scroll to. The view does so when the value changes, and leaves people alone otherwise:

```swift
HexEditorView(editor, revealing: selectedField?.range)
```

In AppKit, ``HexView/reveal(_:isEmphasized:)`` scrolls to some bytes, only as far as needed. With emphasis they jump out
for a moment, like a match in Find.

### Put it into a larger page

A hex view scrolls by itself. To place one between other things in a scroll view, turn that off:

```swift
view.isScrollable = false
```

It then asks for the height of all its lines, and still draws only those on screen.
