# Comparing Files

See exactly where two files differ.

## Overview

Choose *File → Compare Files* and pick two. To compare files that are already open, bring their windows to the front and
choose *Compare Front Two Windows*. If something is selected in both, only those parts are compared.

![Two versions of a file side by side, with the changed bytes in red and green.](compare)

Bytes that are only on the left are red, those only on the right green. ⌘] takes you to the next difference and ⌘[ to the
one before. The two sides scroll together.

![A command goes from one difference to the next: something added, something changed, something removed. Both sides scroll along.](comparing)

### Choose how they line up

- **Follow Insertions** notices when bytes were added or removed, so what comes after them lines up again. Use this for
  most files.
- **Same Offsets** compares each byte with the one at the same position. Use this for disks and memory dumps.
