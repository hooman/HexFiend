# Decisions

Each page records one decision that shaped the rewrite: what the problem was, what we chose, what we turned down, and
what it costs us. Read them in order and you have the design of Hex Fiend; read one and you know why a piece of code is
the way it is. Comments in the source point here.

| | Decision | In one sentence |
|---|---|---|
| [1](0001-rewrite.md) | Rewrite instead of repair | The ideas are kept, the code is new. |
| [2](0002-persistent-rope.md) | A persistent rope | A document is an immutable value, so undo and background work are free. |
| [3](0003-saving.md) | Saving | Clone the file, patch what changed, swap. |
| [4](0004-reading-files.md) | Reading with `pread` | A disk that is pulled out must be an error, not a crash. |
| [5](0005-templates.md) | Our own Tcl | Templates run in a small interpreter that can reach nothing. |
| [6](0006-search.md) | Our own search | Bytes, text and patterns in time that depends on the file alone. |
| [7](0007-user-interface.md) | AppKit outside, SwiftUI inside | Each does what it is best at. |
| [8](0008-bookmarks.md) | Bookmarks beside the file | Looking at a file never changes it. |
| [9](0009-no-dependencies.md) | No dependencies | An embedded view should not bring luggage. With a tour of the packages we looked at. |
| [10](0010-command-line-tool.md) | A tool that works alone | `hexf` needs the app only to show something. |
| [11](0011-permissions.md) | Disks without a helper | macOS asks for the password; we never hold the rights. |
| [12](0012-drawing.md) | One view that draws | No tiles, no line views, nothing to recycle. |
| [13](0013-languages.md) | Languages | The engine says what happened, the interface finds the words. |
| [14](0014-hostile-input.md) | Hostile input | A fuzzer looks for the attacks that we did not think of. |
| [15](0015-mac-runner.md) | A Mac of our own | Each job in a virtual machine that is thrown away; strangers use GitHub's. |
| [16](0016-domain.md) | Places are not numbers | The rules for moving, selecting, editing and drawing have their own types. |
| [17](0017-steady-windows.md) | Nothing moves without a reason | Off again means as before, and a check goes through the menu to see it. |

To propose a change to one of these, add a page with the next number and link the two.
