# Reading Numbers and Dates

See what the bytes at the caret mean, and type another value to change them.

## Overview

Press ⌘1 for the data inspector. Each row reads the bytes at the caret in another way: as a small or a large number, with
or without a sign, as a fraction, a date, a UUID.

![The inspector beside the bytes shows the selected ones as numbers of different sizes, as bits and as a date.](data)

Click a value to see which bytes it covers. Type another one and press Return, and the bytes change.

The button at the bottom switches between *Little Endian*, where the last byte counts most, and *Big Endian*, where the
first one does. Macs, PCs and phones use little endian; many file formats and all network protocols use big endian.
If a number looks absurd, try the other one.

Use the + button to choose the rows. Drag them to change their order.
