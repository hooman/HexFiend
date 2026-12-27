# 4. Reading with `pread`

**Status:** accepted

## Situation

Mapping a file into memory is the obvious way to read a small part of a large one: the kernel caches, and there is
nothing to write.

## Decision

Read with `pread`, always.

## Why

When a mapped file becomes shorter, or a disk is pulled out, touching the memory raises `SIGBUS` and ends the app, with
all unsaved work in all windows. There is no good way to catch that. `pread` returns an error that can be shown where the
bytes would be.

The kernel caches the pages either way. A screen takes a
few kilobytes, and a search reads blocks of four megabytes, so the additional copy hardly matters.

## Consequences

- Every read can fail, and says so in its signature: `throws(ByteError)`.
- Raw devices accept only whole sectors. `FileSource` rounds and keeps the last block.
