# Finding Your Way

The parts of the window, and how to get from one place in a file to another.

## Overview

From left to right, a window shows:

- **Offsets.** The position of the first byte in each line, counted from 0. Click one to select its line.
- **Bytes**, as hexadecimal digits.
- **Text.** The same bytes as characters. A dot stands for a byte that has none.
- **The map.** The whole file at a glance: green is text, orange is compressed or random, blue is other data, and gaps
  are zeros. Click it to go there.

The bar at the bottom shows where you are. On the right it says how bytes are read as text. If you see nonsense where you
expect words, choose another encoding there.

### Go somewhere

Press ⌘L, or click the position in the bottom bar. You can type:

| You type | You go to |
|---|---|
| `300` | Offset 300, read as hexadecimal or decimal like the offsets on the left |
| `0x1F` | Hexadecimal, always |
| `+0x10`, `-0x200` | That far from where you are |
| `end-0x200` | 512 bytes before the end |

Calculations work too: `0x200 * 3 + 8`.

![Command-L opens a bar above the bytes. After typing end-0x20 and Return, the caret is 32 bytes before the end.](going)

Choose *Select to* instead of *Go to* to select everything on the way.

### Change how it looks

The *View* menu has it all: the number of bytes per line, how they are grouped, bits as a column of their own, and
colours. If the file is a part of something larger, such as a dump of memory, *Offsets → Start Counting At* gives
its first byte the right number.

A change counts for the window with all its tabs. If you then change something in another tab as well, that stays in this tab, and
the rest goes on following the window. Other windows keep their look.

*Color Bytes → By Kind* is a good start: it makes text, control characters and other bytes easy to tell apart.

![The bytes of a picture, with each kind of byte in its own colour.](colors)
