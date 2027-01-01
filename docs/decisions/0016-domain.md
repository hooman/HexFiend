# 16. Places are not numbers

**Status:** on trial

## Situation

An offset, a length, a distance and a number of columns were all `Int`, so the compiler could not tell them apart. The
rules for where a key or a click leads were spread over the view, the layout and the editor, and the ones in the view
could only be tested with a window.

## Decision

[`HexFiendDomain`](../../Sources/HexFiendDomain) has a type for each of these, and all rules for moving, selecting, drawing,
and keeping marks in place during an edit. It knows nothing about files, memory or windows. The other modules turn numbers
into its types on the way in, and back on the way out.

```mermaid
graph LR
  Motion --> Cursor
  Grid --> Cursor
  Grid --> Picture
  Edit --> Stretch
  Cursor --> Stretch --> Gap --> Extent --> Length
```

A gap plus a gap does not compile, and a gap cannot be outside of its document. Each type says what is always true about
it, and names the test.

[`Picture`](../../Sources/HexFiendDomain/Picture.swift) answers where a byte is drawn, and what is under a point. The two take
different things on purpose. A question about a byte takes any offset, because the view marks the place after the last byte,
and a host may highlight bytes that are not there. An answer about a point is always a gap or a stretch in the document.

The public interface is still in `Int`. The module is not a product, and may change at any time.

## Alternatives

- **Leave it.** It worked: the tests found no difference between the old rules and the new ones.
- **Types in the public interface at once.** Better for those who use the library, but it breaks their code. First we
  want to see whether the types earn their place.
- **`Unit`, `Span`, `Point` and `Rectangle` as names.** Foundation, the standard library, macOS and SwiftUI have them already.
- **A type for each kind of coordinate**, such as across and down. `Spot` keeps the two together and says that it counts from
  the start of the document. More would make the arithmetic harder to read than the mistakes are likely.
- **Only gaps in the questions about drawing.** Safer to read, but highlights behind the end would be drawn differently.

## Consequences

- Moving and selecting are tested without a window, also on Linux, with every document of up to 12 bytes.
- There is more code than before, most of it documentation and tests.
- At the edges, numbers are converted by hand. Those places show where the public interface could change.
- `Edit` stops the program if it is asked about a mark from a document of another length. Two states of equal length
  look the same to it. Telling them apart is only worth it once places are kept across edits, and the public interface
  keeps numbers.
- Bookmarks are stored as plain numbers.
- The view still asks `HexLayout`, which turns numbers and `CGFloat` into these types and back, and has no rules of its own.
- Positions are the same as before to the last bit. The order of the operations matters for that, and a test holds it.
- Lengths have 64 bits, also where an `Int` has 32, as in a browser. The module builds for Embedded
  Swift, and its rules need no heap. That is why `Picture` gives the box of one line at a time, and not a list of them.
