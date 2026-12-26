# ``HexFiendCore``

Work with binary data of any size: edit, search, compare, inspect and save it.

## Overview

This is the engine of Hex Fiend, without a user interface. It runs on macOS and Linux and depends on nothing.

At its centre is ``ByteRope``, a sequence of bytes that can be larger than your memory. It behaves like an array: a value
that you can copy, slice and change.

```swift
import HexFiendCore

var bytes = try ByteRope(contentsOf: "/tmp/disk.img")   // reads nothing yet
bytes.replaceSubrange(0..<4, with: [0xDE, 0xAD])        // takes no time
try bytes.write(to: "/tmp/changed.img")
```

A rope that you have copied never changes, so you can search one in the background while someone edits another.

## Topics

### Essentials

- ``ByteRope``
- <doc:WorkingWithLargeFiles>

### Editing

- ``HexEditor``
- ``Selection``
- ``Bookmark``

### Finding Bytes

- <doc:Searching>
- ``ByteSearch``
- ``SearchError``

### Comparing

- ``ByteComparison``

### Making Sense of Bytes

- ``Inspection``
- ``TextEncoding``
- ``ByteOverview``

### Converting

- ``HexText``
- ``CopyFormat``
- ``Base64``
- ``Inflate``
- ``OffsetExpression``

### Files and Other Sources

- ``ByteSource``
- ``FileSource``
- ``FileIdentity``
- ``ByteError``
