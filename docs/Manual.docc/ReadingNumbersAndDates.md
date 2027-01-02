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

## Less Common Numbers

Some rows are not there until you choose them with the + button:

- **BFloat16**, **Float8 E4M3** and **Float8 E5M2** are for the models of machine learning, which store their numbers in few
  bits. E4M3 has no infinity and ends at 448; E5M2 goes up to 57344 with fewer digits.
- **Decimal64** and **Decimal128** can be exactly 0.1, as amounts of money need it. Each has two rows, because there are two ways
  to store one and the bytes do not say which it is. **BID** is the one of BSON, which MongoDB uses, and of Intel's library.
  **DPD** is the one of IBM's processors.

When you type a number that has no exact form in a row, you get the nearest one. A decimal number with too many digits is refused
instead.
