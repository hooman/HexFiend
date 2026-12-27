# PNG Explorer

Drop a PNG file on the window, and see the chunks it consists of: as a list, and as colours in the bytes.

The example shows two libraries that go well together. [Swift Binary Parsing](https://github.com/apple/swift-binary-parsing)
turns bytes into values and never reads past the end, however damaged the file is. Hex Fiend shows the bytes. What connects
them is a range: the parser knows where it is, and `HexEditorView` marks ranges.

- [Chunk.swift](Sources/PNGChunks/Chunk.swift): the parser
- [PNGExplorer.swift](Sources/PNGExplorer/PNGExplorer.swift): the window

```bash
swift run --package-path Examples/PNGExplorer PNGExplorer
```

The first build takes a while, because Swift Binary Parsing uses macros and may have to compile the syntax library of Swift.

In the Hex Fiend app you would do this with a [template](../../Templates), without compiling anything. A parser in Swift is
the better choice inside an app of your own that has to work with the values, not only show them.
