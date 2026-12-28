# Using Templates

Let Hex Fiend explain the parts of a file.

## Overview

A template knows a file format. It names every field and shows its value, in a list that follows the bytes.

Press ⌘2. If there is a template for the file, Hex Fiend has already chosen it. Otherwise, choose one from the menu.

![The caret moves through the header of a picture, and the list beside it selects the width, the height and what follows.](templates)

- Click a field to see its bytes. Double-click to select them.
- Click a byte, and the list shows the field that it belongs to.
- Type in the field at the bottom to look for a name or a value.
- *Copy All as Text*, under ⋯, copies the whole list.

A format can be inside another file, such as a picture in a document. Put the caret at its first byte and choose *Start at
Selection*, under ⋯.

### Add your own

More than fifty templates come with the app: images, archives, programs, file systems and more. Each is a short script.
*Help → Open Templates Folder* is where yours go, and writing one is easier than you may think:
[Writing a Template](https://hooman.github.io/HexFiend/hexfiendtemplates/documentation/hexfiendtemplates/writingatemplate).
