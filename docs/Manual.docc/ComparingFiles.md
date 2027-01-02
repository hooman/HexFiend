# Comparing Files

See exactly where two files differ.

## Overview

Choose *File → Compare Files* and pick two. To compare files that are already open, bring their windows to the front and
choose *Compare Front Two Windows*. If something is selected in both, only those parts are compared.

![Two versions of a file side by side, with the changed bytes in red and green.](compare)

Differences are red on the left and green on the right. The line under them says what is different:

- **A line:** the other side has other bytes in this place.
- **Dots:** the other side has no such bytes.
- **A small triangle** between two bytes: something is missing here that the other side has.

⌘] takes you to the next difference and ⌘[ to the one before. The two sides scroll together.

![A command goes from one difference to the next: something added, something changed, something removed. Both sides scroll along.](comparing)

### Choose how they line up

- **Follow Insertions** notices when bytes were added or removed, so what comes after them lines up again. Use this for
  most files.
- **Same Offsets** compares each byte with the one at the same position. Use this for disks and memory dumps.
