# Finding Bytes

Look for text, bytes with gaps, or patterns, and replace what you find.

## Overview

Press ⌘F and type. All matches light up at once. Return goes to the next one, Shift-Return to the one before. *Show All*
lists them beside the bytes.

![While IDAT is typed into the bar above the bytes, all matches turn yellow. Return goes from one to the next, and Command-4 lists them.](finding)

The menu on the left decides what you are looking for:

- **Text**, in the encoding that you choose under *Options* (⋯). Windows programs often store text as UTF-16.
- **Hex**: bytes such as `DE AD BE EF`. A question mark stands for any digit, so `DE ?? 4?` finds `DE 00 42`.
- **Pattern**: a regular expression over bytes. `\x89PNG|GIF8[79]a` finds PNG and GIF images, even in the middle of another
  file.

To look only in a part of the file, select it first and choose *Options → Only in Selection*.

Select something and press ⌘E to look for more of the same.

### Replace

Press ⌥⌘F for a second line, for what should go in the place of each match. In *Hex*, type bytes; otherwise, type text.
*All* replaces every match in a single step that you can undo.

![The bar with a second line for the replacement.](replace)

> Tip: A replacement of a different length moves everything after it. In file formats with fixed positions, use one that
> has the same length.
