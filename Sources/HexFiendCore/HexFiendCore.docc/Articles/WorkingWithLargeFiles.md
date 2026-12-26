# Working with Large Files

What is fast, what is not, and what to look out for.

## Overview

A ``ByteRope`` does not contain the bytes of a file. It contains notes about where to find them: “bytes 0 to 499 of this
file, then these three, then bytes 500 to the end”. That decides what operations cost:

| Operation | Time |
|---|---|
| Opening a file, copying a rope, taking a slice | None to speak of |
| Inserting, removing, replacing, whatever the size | A few microseconds |
| Reading | As long as the disk takes for those bytes |
| Saving a change in the middle | On APFS, as long as writing the bytes that moved or changed |

### Read in parts

``ByteRope/read(_:)`` returns an array. Ask for as much as you need at once, not for the whole file:

```swift
for start in stride(from: 0, to: bytes.count, by: 1 << 20) {
    let block = try bytes.read(start..<min(start + 1 << 20, bytes.count))
    checksum.update(block)
}
```

### Save safely

``ByteRope/write(to:replacing:progress:)`` makes a new file. To replace the one that the rope reads from, write next to it and
swap the two, as `NSDocument` does. Never write over a file that a rope still needs: all ropes that you made from it
read from the same place.

### Bring your own source

Bytes can come from anywhere: a device, a server, another process. Make a type that conforms to ``ByteSource``, with a
count and a way to read a range, and make a rope from it.
