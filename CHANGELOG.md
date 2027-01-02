# Changelog

## 3.0

A new Hex Fiend, written from scratch in Swift for macOS 26. [The triage](docs/Triage.md) lists every request that went into it.

### New

- **Regular expressions** over bytes, wildcards such as `DE AD ?? EF`, and a list of all results that lights up while
  you type.
- **Inspector** with the data inspector, the template tree, bookmarks and search results in one place.
- **Templates choose themselves** when you open a file they know. Fields can have colours, and the tree can be filtered
  and copied as text.
- **Comparison** that lines up again after inserted bytes, or compares offset by offset.
- **Map** of the whole file: text, compressed data and zeros at a glance.
- **Steady windows**: the bytes stay where they are when the inspector opens or you change tabs, and whatever you switch on and
  off again, everything is as before.
- **Bits** as a column of their own.
- **Numbers of today's file formats** in the data inspector and for templates: BFloat16, Float8 (E4M3 and E5M2), and Decimal64
  and Decimal128 in both encodings. Templates can read Float16 too.
- **Changed bytes** are red until you save, and you can go from one to the next.
- **Decode a selection**: Base64, hexadecimal text, zlib, gzip and Deflate, into a new document.
- **`hexf`** works without the app: `dump`, `find`, `diff`, `inspect` and `template`.
- **Shortcuts** actions, a Quick Look preview, `hexfiend:` links and a Service.
- **Safe with files from strangers**: [what we promise](SECURITY.md), checked by a fuzzer and sanitizers on every change.
- **Ready for translation**: every text on screen, with plurals and layouts from right to left. [Help is welcome](CONTRIBUTING.md#translate).
- **HexFiend for Swift**: a view for AppKit and SwiftUI, and the engine without a view.

### Changed

- Saving never leaves half a file. On APFS it writes only what changed.
- Undo works after saving, and is not limited.
- Copying and pasting takes no time, whatever the size.
- Disks open with the password dialog of macOS instead of a helper that stays installed.
- Templates run in an interpreter that cannot reach files or the network. Times are in UTC.
- Bookmarks are kept in Application Support instead of the file's attributes.

### Gone

- Memory of other processes. macOS does not let ordinary apps read it any more.
- Versions of macOS before 26, and the framework for iOS.
