# Changing Bytes

Edit without fear: nothing reaches the file until you save, and all of it can be undone.

## Overview

Click a byte and type hexadecimal digits. Press Tab, or click the text, to type characters instead. Changed bytes are red
and underlined until you save. ⌥⌘] takes you from one change to the next. In a new document all bytes are new, so none has a line.

![The word kind is typed into a letter and appears in red, is saved, and is taken back with Command-Z.](editing)

### Choose what typing does

The menu in the toolbar has three modes:

- **Insert.** Typing adds bytes, and what follows moves along.
- **Overwrite.** Typing replaces bytes, and the file keeps its length. Most file formats and all disks need this: they
  refer to things by position, and one byte more breaks everything after it.
- **Read-Only.** Typing does nothing. This is for looking at something that must not change.

In *Settings* you can say how files should open.

![The settings of Hex Fiend.](settings)

### Copy and paste

Copied bytes stay bytes when you paste them into Hex Fiend, even gigabytes, and turn into text everywhere else. *Edit →
Copy As* offers source code, Base64 and more.

When you paste text into the bytes and it looks like hexadecimal, such as `DE AD` or `0xDE, 0xAD`, you get those bytes.
Paste into the text column to get the characters.

### Fill

*Edit → Fill Selection* repeats one or more bytes over all that is selected.

### Take something out

*File → New from Selection* makes a new document of what is selected. It can also decode it first: Base64,
hexadecimal text, or data compressed with zlib, gzip or Deflate.

### Save

Saving is quick, even for a huge file, because only what changed is written. If something goes wrong on the way, the old
file is still there, complete. You can undo even after you have saved.
