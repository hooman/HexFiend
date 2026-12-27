# ``HexFiendTemplates``

Explain the bytes of binary formats with small scripts.

## Overview

A template is a script that walks through a file and names what it finds. The result is a tree in which each entry has a
name, a value and the range of bytes that it describes.

```swift
import HexFiendCore
import HexFiendTemplates

let template = Template(name: "Point", source: """
    int32 "x"
    int32 "y"
    """)
let result = await template.run(on: ByteRope([1, 0, 0, 0, 2, 0, 0, 0]))
print(result.text)
```

Scripts are written in Tcl. They cannot reach files, processes or the network, and they stop when the task that runs them
is cancelled, so you can run templates that you do not know.

To find out what a file is, ask a ``TemplateLibrary`` for the templates that suit it.

## Topics

### Writing Templates

- <doc:WritingATemplate>
- <doc:TemplateReference>

### Running Templates

- ``Template``
- ``TemplateResult``
- ``TemplateNode``

### Finding Templates

- ``TemplateLibrary``
- ``Template/Metadata``
