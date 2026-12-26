# Opening Disks

Look at a disk below its files and folders.

## Overview

Choose *File → Open Disk*. The list shows the disks that are connected and, indented, their parts. macOS asks for an
administrator's password, because this goes past all permissions of files.

Disks open read-only. To change something, tick *Allow changes* first. When you save, Hex Fiend asks again.

> Warning: Changes to a disk take effect at once and cannot be undone. A single wrong byte can make everything on it
> unreadable. Work on a copy if you can: Disk Utility can make an image of a disk, and you can open that like any file.

macOS does not allow changes to a disk that is in use. Unmount it in Disk Utility first. The disk that your Mac started
from can never be changed.
