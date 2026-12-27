# 3. Saving

**Status:** accepted

## Situation

The document points into the file that it is about to overwrite. If a save goes wrong halfway, or if the power fails, the
person must have either the old file or the new one. And saving one changed byte in 100 GB should not write 100 GB.

## Decision

1. Clone the file with `clonefile`. On APFS that takes no time and no space.
2. Write only the pieces of the document that are not already in the right place in the clone.
3. Wait until the bytes have reached the disk (`fsync`), then swap the clone and the original. `NSDocument` does that and keeps permissions, tags and the creation date.

![The three steps](../images/saving.svg)

The document then points at the new file. The old one has no name any more, but it stays open for as long as the undo
history needs its bytes, so undo works across a save.

On other file systems, step 1 fails and step 2 writes everything. The same happens for a file that is read-only: its
clone would be, too.

## Alternatives

- **Overwriting in place**, as the original does. It needs a dependency analysis to find an order in which no piece is
  overwritten before it is read, temporary storage when there is none, and it can leave a broken file. It also destroys
  what undo needs. We keep a simple version for disks, where there is no other way: it reads moved pieces into memory
  first and never changes the length.

## Consequences

- Inserting a byte at the start still writes everything after it. The volume needs room for that.
- A process that keeps the old file open does not see the change. That is true for nearly every Mac app.
- If the file has changed on disk since it was opened, cloning would mix two versions. The file's identity, size and
  date are compared first; if they differ, everything is written.
