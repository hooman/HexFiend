# 2. A persistent rope

**Status:** accepted

## Situation

People open files of hundreds of gigabytes and insert a byte at the start. They expect that to be instant, to be able to
undo it, and to go on working while a search or a save runs over the same bytes.

## Decision

A document is a [`ByteRope`](../../Sources/HexFiendCore/Bytes): a balanced tree whose leaves say “these bytes of that
file” or hold a few bytes that were typed. It is a value. An edit makes a new tree that shares all but a few nodes with
the old one, and the old one stays as it was.

A simplified picture:

![An edit shares most of the tree](../images/rope.svg)

Three things then need no code of their own:

- **Undo** keeps the old value.
- **Background work** takes the value and is not disturbed by further typing. No locks, no copies.
- **Copy and paste** of any size moves a reference. Pasting ten gigabytes takes as long as pasting ten bytes.

## Alternatives

- **A mutable tree with an undo log**, as in the original. It needs a rule for every operation on how to reverse it, and
  a lock or a copy for each background task.
- **A gap buffer or array.** Simple and fast, for files that fit in memory.
- **The rope in [swift-collections](https://github.com/apple/swift-collections)**, which is made for text but would do. It is
  not public API yet: see [no dependencies](0009-no-dependencies.md). If it becomes stable, compare the two.
- **A piece table in an array.** Good for thousands of edits. Replacing every line end in a large file makes millions.

## Consequences

- An edit costs a handful of small allocations. Typing cannot tell.
- The undo history keeps old file handles open, on purpose: see [saving](0003-saving.md).
- The tree must stay balanced. We use AVL trees with a join operation, about 200 lines, and test them with random
  edits against an array.
