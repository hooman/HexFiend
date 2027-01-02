# 17. Nothing moves without a reason

**Status:** accepted

## Situation

Somebody who reads bytes keeps a place with the eyes. If the lines break elsewhere because a panel opened, the place is lost, and
it has to be found again among digits that all look alike. The first version of the rewrite did that, and more: an inspector in one
tab made the next tab look different, and some settings could be switched on and off without leading back.

Each of these was a small thing with its own cause. What was missing is the rule.

## Decision

What people see changes only where they changed something, and only as much as necessary.

1. **What opens beside the bytes doesn't move them.** The window gets wider for the inspector and the map, and narrower again after
   them, as in Hex Fiend 2. If the screen has no more room, lines get shorter: once, not at every step of an animation, and they
   start at the same byte.
2. **Off again means as before.** Whatever somebody switches on and off again, the window, the lines and the first byte are the
   same. That also holds if the screen had no room in between. Only a change by hand, such as another size for the window, counts as
   a new start.
3. **Tabs change the bytes and nothing around them, until somebody wants it otherwise.** What the View menu changes counts for the
   window: the tabs behind the one in front follow. But somebody who changes a second tab as well means that tab. So the tab that was
   changed first goes on leading the window, and what is changed in another one sticks there, one setting at a time. Going back to
   what the window has ends that ([`TabSettings`](../../Sources/HexFiendModels/TabSettings.swift)). A tab that joins takes over the
   look of the window, one that leaves keeps its own. The bar for searching stays with its document, because the search does.
4. **All tabs have the same window.** It fits the tab that needs the most, because its file is large and has longer offsets, or
   because only that one has the inspector. The others get more room, and with “Fit Window” longer lines. Switching never changes
   the size ([`DocumentWindowController`](../../App/Sources/Document/DocumentWindowController.swift)).
5. **Each window looks the way that somebody left it.** A change in one does nothing to the others. A new window begins with what was
   changed last, as in Hex Fiend 2. Only the settings window is about all of them.
6. **A window is as wide as its bytes.** A line gets longer in steps, and between two of them there would be an empty margin that is
   good for nothing. So the edge of the window moves in the same steps, and the zoom button makes it tall but not wider than
   necessary. Apple's guidelines asked for that until they were shortened: “The zoom button should not cause the window to fill the
   entire screen” (2008, page 223).
7. **Full screen belongs to the system.** The window fills the screen, or macOS puts black bars beside it. The margin is to the right
   of the bytes. An open inspector takes it, up to 700 points.

## How we check it

[`Scripts/steady.sh`](../../Scripts/steady.sh) builds the app with [checks](../../Tests/Windows/Steadiness.swift) instead of a
person, and CI runs it for every change. It goes through the View menu, switches each item on and off, and compares what is on
screen before and after, in every tab, and once more in a second tab that is meant to differ. It finds the items by itself, so a new
one is covered as soon as it is in the menu. Only those without a mark, such as “Bigger”, need an entry that says what takes them
back; without one, the check fails. Items that open a dialog are left out.

The same check also does what people do without thinking: it drags the divider, clicks while something moves, switches tabs before a
movement has ended, and pulls a tab out of the window. Its mouse is pretended, so nobody who works on the same Mac can change a
result. It runs in parts, side by side, because it mostly waits.

It cannot go into full screen, where AppKit asks the window things that it doesn't ask otherwise. Try that by hand after a change to
[`DocumentWindowController`](../../App/Sources/Document/DocumentWindowController.swift): with the inspector and while it is still
moving, with bits, with a second tab, and back.

## Consequences

- A window must not change its size while AppKit arranges its views, for example because the frame of a view changed. That seems to
  work, and then AppKit stops the app. So the window moves beside the inspector, in the same time and with the same curve. They can be
  apart by one step on the way, and the map with them; the bytes do not notice.
- The narrowest window is wider than eight bytes, for the sake of the bars, and has a margin. So does a tab with a small file beside a
  very large one.
- Windows for comparing do not follow these rules yet.
