# Writing a Template

Build a template for bitmap images, one line at a time.

## Overview

You need a text editor and a file to look at. Any `.bmp` image will do.

### Read one number

Choose *Help → Open Templates Folder* and make a text file `My Bitmap.tcl` in the folder that opens:

```tcl
ascii 2 "Signature"
uint32 "File Size"
```

Open the image in Hex Fiend, show the template panel with ⌘2, choose *Reload Templates* from the menu there, and then
*My Bitmap*. You see two entries. Click one, and its bytes light up.

Each command reads the next bytes, shows them under the name you give, and moves on.

### Say what the template is for

Bitmaps begin with the letters `BM`. Put this at the top:

```tcl
# Windows bitmap images
# .types = ( com.microsoft.bmp, bmp );

little_endian
requires 0 "42 4D"
```

`.types` names the kinds of files, and `requires` checks the bytes. Both let the app choose the template by itself. A
file that does not begin with `42 4D` gets a friendly message instead of nonsense.

### Skip and group

Four bytes are reserved, and then a second header begins. A section gives it a place of its own in the tree:

```tcl
move 4
set start [uint32 "Start of Pixels"]

section "Image" {
    uint32 "Header Size"
    set width [int32 "Width"]
    set height [int32 "Height"]
    uint16 "Planes"
    uint16 "Bits per Pixel"
    sectionvalue "$width × $height"
}
```

Commands return what they read. `set` keeps it, and `$width` uses it.

### Give numbers a meaning

A number such as 0 or 3 means little. This procedure translates it, and `-cmd` puts it to use:

```tcl
proc compression {code} {
    set names {0 None 1 RLE8 2 RLE4 3 Bitfields}
    if {[dict exists $names $code]} { return "[dict get $names $code] ($code)" }
    return $code
}

uint32 -cmd compression "Compression"
```

### Mark what is large

Pixels are not worth an entry each. One for all of them is enough, in a colour that is easy to find:

```tcl
goto $start
bytes eof "Pixels"
```

### When something goes wrong

An error stops the template. What it found up to there stays visible, and the message below the tree says where it
happened. `puts` writes to the same place, which is often the quickest way to find a mistake:

```tcl
puts "start is $start"
```

## See Also

- <doc:TemplateReference>
