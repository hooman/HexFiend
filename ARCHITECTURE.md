# Architecture

This page is a tour of the source for people who want to change it, or just to know how it works. It takes ten minutes.
The reasons behind the design are in [docs/decisions](docs/decisions/README.md).

## Three libraries, three programs

![Modules](docs/images/modules.svg)

| Folder | What is in it | Runs on |
|---|---|---|
| [`Sources/HexFiendDomain`](Sources/HexFiendDomain) | The rules for moving, selecting, editing and drawing: places, lines and groups, the cursor, what an edit does to marks, where each byte is drawn | any actor; macOS, Linux |
| [`Sources/HexFiendCore`](Sources/HexFiendCore) | The engine: bytes, editing, searching, comparing, saving | any actor; macOS, Linux |
| [`Sources/HexFiendTemplates`](Sources/HexFiendTemplates) | Explains binary formats with Tcl scripts | a thread of its own; macOS, Linux |
| [`Sources/HexFiend`](Sources/HexFiend) | The view that shows and edits bytes | the main actor; macOS |
| [`Sources/hexf`](Sources/hexf) | The command line tool | macOS, Linux |
| [`App`](App) | The app and the Quick Look preview | macOS |
| [`Sources/HexFiendModels`](Sources/HexFiendModels) | The part of the app that needs no window: finding, replacing and comparing | the main actor; macOS, Linux |
| [`Templates`](Templates) | The templates, by topic | |

[`Examples`](Examples) shows how to use the libraries from outside, in packages of their own.

The compiler guards the borders. The engine is compiled with strict memory safety, so that each line that could touch
memory it should not is marked `unsafe`; there are few, most of them around system calls. Code for the screen is bound to
the main actor, the engine to none.

## The life of a byte

### Opening

`Document` opens the file and hands the open file to a `ByteRope`. Nothing has been read yet. The rope is a tree of
*pieces*, and right now it has one: “all of this file”.

### Showing

`HexView` asks which lines are visible, reads those bytes from the rope and draws them. The answer comes from the
`Picture` in the domain, through a `HexLayout`. When you scroll, it does that again.

![The hex view](docs/images/hexview.svg)

### Changing

Typing goes to the `HexEditor`, the model behind the view. It makes a new rope, in which one more piece holds what you
typed. It keeps the bookmarks in place and reports the change, and the document registers the old state for undo.

![An edit](docs/images/rope.svg)

Because a rope never changes, anything can work with it in the background: search, comparison, templates, the map, a
save. None needs a lock, and none sees half an edit.

```mermaid
flowchart LR
    key[A key] --> view[HexView]
    view -- "type(hexDigit:)" --> editor[HexEditor]
    editor -- "new ByteRope" --> editor
    editor -- "old state" --> undo[UndoManager]
    editor -. observed by .-> view
    editor -. observed by .-> panels[Inspector, status bar, map]
    editor -- "a copy of the rope" --> work[Search, templates, saving]
```

The dotted lines are Swift's Observation. Nobody sends notifications: a view that has read `editor.selection` is drawn
again when it changes.

### Saving

![Saving](docs/images/saving.svg)

The rope knows which of its pieces are still where they were in the file. `write(to:replacing:)` clones the file and
writes only the others. After that the document reads from the new file, and nothing counts as changed.

## Where to look

**Ropes** ([`Bytes`](Sources/HexFiendCore/Bytes)). `ByteRope` is an AVL tree with an operation to join two trees.
Splitting, replacing and inserting are all made of it. `ByteSource` is the protocol for where bytes come from. There are
two sources, memory and files, and yours can be the third.

**Searching** ([`Search`](Sources/HexFiendCore/Search)). `ByteSearch` divides the file into blocks and searches several at
once. `BytePattern` finds sequences of a fixed length, `ByteRegex` everything else.

**Comparing** ([`Compare`](Sources/HexFiendCore/Compare)). `ByteComparison` looks for equal blocks at any distance with a
rolling checksum, starting with large blocks, and then looks closely at what lies between them.

**Templates** ([`HexFiendTemplates`](Sources/HexFiendTemplates)). `TclInterpreter` runs scripts and knows nothing about
bytes. `TemplateHost` adds the commands that read fields and build the tree. `TemplateLibrary` finds the templates that
suit a file.

**The view** ([`HexFiend`](Sources/HexFiend)). Where everything is comes from
[`Picture`](Sources/HexFiendDomain/Picture.swift) in the domain; `HexLayout` translates it into the numbers of
AppKit. `HexView` is divided into drawing, input and editing. `HexEditorView` wraps it for SwiftUI.

**The app** ([`App/Sources`](App/Sources)). `Session` is all that one window shows. `MainMenu` lists all commands.
`Document` reads and saves. Each panel is one file. `FindModel`, `ComparisonModel` and `TabSettings`, which says what the tabs of a
window have in common, are in [`HexFiendModels`](Sources/HexFiendModels), where tests reach them; the model of the template panel
can follow.

![A window](docs/images/window.svg)

## Tests

- The engine is tested on Linux and macOS. Ropes, selections and searches are compared with a simple, slow version of
  the same thing on random input.
- Random editing sessions run beside a plain array, and check after every step what must always be true.
- The Tcl interpreter is compared with the results of the real one, and has to survive scripts that are made to break it.
- Every template that comes with the app runs on random data, to see that it uses nothing that we do not support.
- A fuzzer makes up input for everything that comes from outside ([why](docs/decisions/0014-hostile-input.md)).
- The view is tested in a window that is never shown.
- The windows of the app are tested by going through the View menu: nothing may move without a reason
  ([why](docs/decisions/0017-steady-windows.md)).
- CI also builds the app, starts it, opens files in it and takes the pictures that you see in the README.
