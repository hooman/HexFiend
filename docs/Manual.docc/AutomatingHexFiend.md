# Automating Hex Fiend

Use it from Shortcuts, from other apps, and in Finder.

## Overview

### Shortcuts

The Shortcuts app has these actions: *Find Bytes in File*, *Get Bytes of File*, *Describe Binary File*, which uses the
template that suits, and *Open File at Offset*.

The app has to be in the *Applications* folder, or Shortcuts does not list them.

> Note: The actions only run in a copy that is signed by an Apple developer team. In other copies, such as those from this
> project's builds, macOS lists them but stops after half a minute with “The operation couldn’t be completed” (27.3). To
> sign your own, set your team in Xcode, or use <doc:UsingTheTerminal>, which needs no signature.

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
