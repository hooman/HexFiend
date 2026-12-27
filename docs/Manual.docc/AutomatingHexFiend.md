# Automating Hex Fiend

Use it from Shortcuts, from other apps, and in Finder.

## Overview

### Shortcuts

The Shortcuts app has these actions: *Find Bytes in File*, *Get Bytes of File*, *Describe Binary File*, which uses the
template that suits, and *Open File at Offset*.

The app has to be in the *Applications* folder, or Shortcuts does not list them.

> Note: In a copy that is not signed by an Apple developer team, such as one from this project's builds, the actions are
> listed but may not run: macOS 27.3 stops with “The operation couldn’t be completed”. <doc:UsingTheTerminal> has the same
> functions and always works.

### Finder

Select a file and choose *Services → Open in Hex Fiend* from its context menu.

Press the space bar to see the bytes of a program, a `.bin` file or a file without an extension. If there is no preview,
turn on *Hex Fiend Preview* in *System Settings → General → Login Items & Extensions → Quick Look*. For a file with an
extension that no app knows, such as `.dat`, macOS shows its own card: open it with the service instead.

### Links

Notes, scripts and web pages can link to a place in a file:

```
hexfiend://open?path=/tmp/photo.png&offset=0x10&length=8
hexfiend://open?path=/tmp/photo.png&template=Images/PNG.tcl&panel=template
hexfiend://compare?left=/tmp/old.bin&right=/tmp/new.bin
```

Links can only show a file that is on your Mac. They cannot change or send anything.
