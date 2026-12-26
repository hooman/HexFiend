# 1. Rewrite instead of repair

**Status:** accepted

## Situation

Hex Fiend began in 2005. Its core ideas have aged very well: files that are opened but never loaded, edits kept as a
tree of slices, and saving that writes only what changed. The code around them has not. It is Objective‑C and C++ with
manual tricks for machines of that time, an app of XIB files that few dare to touch, a bundled Tcl, a privileged helper
for disks, and an API of categories and notifications. Eighty issues and pull requests were open. Many asked for the same
thing: make this easier to change.

## Decision

Write it again in Swift 6 for macOS 26, module by module, and keep what made Hex Fiend good: the ideas above, the
template language with its library of templates, and an interface with very little in it.

We take the behaviour from the original and the open requests, not the code. [The triage](../Triage.md) lists what
became of every request.

## Alternatives

- **Move to Swift file by file.** Safe, but the result has the shape of the old code, and the shape was the problem. The
  core types are mutable, shared and guarded by convention. That is what strict concurrency forbids.
- **Keep the Objective‑C core under a Swift interface.** Fast to do and leaves the hard part unreadable.

## Consequences

- Nothing older than macOS 26 can run it. The original remains for those who need it.
- Programs that embed the old framework must change to the new API. It is much smaller.
- Bugs that were fixed over twenty years could come back. Tests describe the behaviour that we know about, and all
  bundled templates run in them.
- Two features are gone: memory of other processes, which the system now blocks for ordinary apps, and the app for iOS.
