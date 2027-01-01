# 16. Places are not numbers

**Status:** on trial

## Situation

An offset, a length, a distance and a number of columns were all `Int`, so the compiler could not tell them apart. The
rules for where a key or a click leads were spread over the view, the layout and the editor, and the ones in the view
could only be tested with a window.

## Decision

[`HexFiendDomain`](../../Sources/HexFiendDomain) has a type for each of these, and all rules for moving, selecting, and
keeping marks in place during an edit. It knows nothing about files, memory or windows. The other modules turn numbers
into its types on the way in, and back on the way out.

```mermaid
graph LR
  Motion --> Cursor
  Grid --> Cursor
  Edit --> Stretch
  Cursor --> Stretch --> Gap --> Extent --> Length
```

A gap plus a gap does not compile, and a gap cannot be outside of its document. Each type says what is always true about
it, and names the test.

The public interface is still in `Int`. The module is not a product, and may change at any time.

## Alternatives

- **Leave it.** It worked: the tests found no difference between the old rules and the new ones.
- **Types in the public interface at once.** Better for those who use the library, but it breaks their code. First we
  want to see whether the types earn their place.
- **`Unit` and `Span` as names.** Foundation and the standard library have them already.

## Consequences

- Moving and selecting are tested without a window, also on Linux, with every document of up to 12 bytes.
- There is more code than before, most of it documentation and tests.
- At the edges, numbers are converted by hand. Those places show where the public interface could change.
- `Edit` stops the program if it is asked about a mark from a document of another length. Two states of equal length
  look the same to it. Telling them apart is only worth it once places are kept across edits, and the public interface
  keeps numbers.
- Bookmarks are stored as plain numbers, and drawing still uses them.
- Lengths have 64 bits, also where an `Int` has 32, as in a browser. The module builds for Embedded
  Swift, and its rules need no heap.
