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

## Consequences

- Bookmarks do not travel with a file, and a file that is moved loses them.
- The setting “Keep bookmarks when a file is closed” turns it off.
