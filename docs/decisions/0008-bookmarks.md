# 8. Bookmarks beside the file

**Status:** accepted

## Situation

People want their bookmarks back when they open a file again. The original can put them into extended attributes of the
file.

## Decision

Keep them in `~/Library/Application Support/Hex Fiend/Bookmarks`, one small JSON file for each file that has any.

## Why

A hex editor is often used on evidence: a crash dump, a suspicious download, a disk image. Looking at such a file must
not change it, not even its attributes or dates.

Each bookmark also keeps a number. Colours alone don't tell them apart: there are six, and not everybody sees the difference. The
number is on a flag at the first byte, as in Hex Fiend 2, in the list, and in what VoiceOver says.

## Consequences

- Bookmarks do not travel with a file, and a file that is moved loses them.
- Files from before there were numbers get them in the order in which the bookmarks were made.
- A flag covers about one byte of the line above. It can be switched off. A name would cover several, so it only appears when
  somebody points at the flag, or at the dot before the offset. Pointing at the bytes shows nothing: some bookmarks fill the screen.
- The setting “Keep bookmarks when a file is closed” turns it off.
