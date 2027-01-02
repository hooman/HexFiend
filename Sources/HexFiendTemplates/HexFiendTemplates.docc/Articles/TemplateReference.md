# Template Commands

Everything that templates can do beyond standard Tcl.

## Overview

A template reads from a position that begins at the start of the file, or at the selection if you choose *Start at
Selection*. Offsets count from there.

In the tables, words in *italics* stand for values, and brackets surround what you can leave out. A command with a label
makes an entry in the tree; without one it only returns the value.

## Numbers

| Command | Reads |
|---|---|
| `uint8`, `uint16`, `uint24`, `uint32`, `uint64` | A number without a sign |
| `int8`, `int16`, `int32`, `int64` | A number with a sign |
| `float`, `double` | A floating-point number of 32 or 64 bits |
| `float16`, `bfloat16` | A floating-point number of 16 bits: half precision, or the upper half of a `float` |
| `float8_e4m3`, `float8_e5m2` | A floating-point number of 8 bits, named after those for the exponent and the fraction |
| `decimal64_bid`, `decimal128_bid` | A decimal number of 64 or 128 bits whose digits are one binary number, as in BSON |
| `decimal64_dpd`, `decimal128_dpd` | The same with three digits in every ten bits, as IBM's processors have them |
| `uleb128`, `sleb128` | A number of variable length, as in DWARF and WebAssembly |
| `uuid` | A UUID of 16 bytes |

```tcl
uint32 "Size"            ;# makes an entry and returns the number
set size [uint32]        ;# only returns the number
uint32 -hex "Checksum"   ;# shows the number as 0x0000ABCD
uint8 -cmd describe "Kind"  ;# shows, and returns, what `describe` makes of the number
```

`-cmd` works with all of these except the two of variable length. `-hex` works with `uint8`, `uint16`, `uint32` and
`uint64`.

### The order of bytes

`big_endian` and `little_endian` apply to everything that follows. Templates start with `little_endian`.

### Bits

`uint8_bits`, `uint16_bits`, `uint32_bits` and `uint64_bits` read a number and make a new one from some of its bits. List
the bits from the highest of the result to the lowest. Bit 0 is the lowest one of the number, in either byte order.

```tcl
uint8_bits 7,6,5 "Upper Three"
uint8_bits 4,5,6,7 "Reversed"   ;# 0x50 gives 10
```

To show several parts of the same byte, go back with `move -1` between them.

## Dates and Times

| Command | Reads |
|---|---|
| `unixtime32`, `unixtime64` | Seconds since 1970 |
| `macdate` | Seconds since 1904, as in classic Mac OS and HFS+ |
| `fatdate`, `fattime` | The two halves of a DOS date |

Times are shown in UTC. `-utcOffset` *seconds* shows another time zone.

## Bytes and Text

| Command | Reads |
|---|---|
| `bytes` *count* [*label*] | Bytes, as they are |
| `hex` *count* [*label*] | Bytes, as hexadecimal text |
| `ascii` *count* [*label*] | ASCII text |
| `utf16` *count* [*label*] | UTF-16 text in the current byte order; *count* is in bytes |
| `str` *count* *encoding* [*label*] | Text in any encoding, such as `utf8`, `latin1` or `macRoman` |
| `cstr` *encoding* [*label*] | Text that ends with a zero byte |
| `zlib_uncompress` *data* | Nothing: it decompresses what `bytes` returned |

The count can be `eof` for everything that is left. Text ends at the first zero byte.

## The Position

| Command | Does |
|---|---|
| `pos` | Returns the position |
| `move` *count* | Moves by so many bytes, backwards if negative |
| `goto` *offset* | Moves to an offset, counted from the end if negative |
| `len` | Returns the number of bytes in the file |
| `end` | Returns whether the end has been reached |

```tcl
while {![end]} { chunk }
```

## Sections

| Command | Does |
|---|---|
| `section` [`-collapsed`] *label* *body* | Groups the entries that the body makes |
| `section` [`-collapsed`] *label*, `endsection` | The same, without a body |
| `sectionname` *label* | Gives the current section another name |
| `sectionvalue` *value* | Shows a value beside its name |
| `sectioncollapse` | Closes it at first |
| `sectiondepth` | Returns how many sections are open |

## Other Entries

`entry` *label* *value* [*count* [*offset*]] makes an entry for something that you have calculated. Give a count to say
how many bytes it is about, from the position or from an offset. The position stays where it is.

`color` *name* gives the last entry one of the colours `yellow`, `green`, `blue`, `purple`, `pink` or `orange`.

## The File

| Command | Does |
|---|---|
| `requires` *offset* *bytes* | Stops unless these bytes are at the offset: `requires 0 "89 50 4E 47"` |
| `filename` | Returns the name of the file |
| `fileextension` | Returns the part after the last dot |
| `include` *path* | Runs another template, found from the top of the templates folder |
| `puts` *text* | Writes a line below the tree |

## Information for the App

Comments at the top of the file can tell the app about the template. A line that is not a comment ends them.

```tcl
# Portable Network Graphics
# .types = ( public.png, png );
# .hidden = true;
# .min_version_required = 2.17;
```

- term `.types`: The files that the template is for: type identifiers, extensions, patterns such as `"*.dat"` for the
  whole name, or expressions such as `"/^save[0-9]+$/"`.
- term `.hidden`: `true` for a file that is only there to be included.
- term `.min_version_required`: The version of Hex Fiend that the template needs.

When a file is opened, the app looks for templates whose type matches and whose `requires` lines hold. One that is about
the bytes wins over one that is only about the name.

## What Tcl Includes

Templates run in an interpreter that is made for them. It knows control structures, procedures, lists, dictionaries,
arrays, `string`, `format`, `scan`, `binary`, `regexp`, `regsub`, `expr` and `clock format`. Commands for files,
processes, sockets and packages do not exist.

### Limits

A template that goes too far ends with a message, and what it found so far stays. It can make 2 million entries, nest
sections 1000 deep and procedures 500 deep. A text in a variable can have 64 MB, and a list 4 million items. Whole numbers have
128 bits; a result that does not fit is an error rather than a wrong number. The same is true for an option that a command
does not know.
