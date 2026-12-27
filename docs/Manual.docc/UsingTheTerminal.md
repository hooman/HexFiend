# Using the Terminal

Do the same things with a command, `hexf`.

## Overview

Choose *Hex Fiend → Install Command Line Tool*, copy the command that you see there, and run it once. After that:

```sh
hexf photo.jpg                       # open in the app
hexf --offset 0x200 disk.img         # open at an offset
curl -s https://example.com | hexf   # open what comes in
hexf compare old.bin new.bin         # compare in the app
```

These print to the terminal and do not need the app, so they also work over SSH:

```sh
hexf dump --range 0x100:0x180 photo.jpg
hexf find --hex "FF D8 FF" disk.img
hexf find --regex 'https?://[a-z.]+' memory.dmp
hexf diff old.bin new.bin
hexf inspect data.bin 0x40
hexf template auto photo.png
```

`hexf --help` explains all options. `find` and `diff` report through their exit code whether there was anything, like
`grep` and `diff` do, so you can use them in scripts.
