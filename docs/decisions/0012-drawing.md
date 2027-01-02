# 12. One view that draws

**Status:** accepted

## Situation

A file of a terabyte has 64 billion lines. Scrolling through it should feel like scrolling through a page.

## Decision

[`HexView`](../../Sources/HexFiend/HexView.swift) is one view that draws the forty lines on screen, from scratch, each
time. Above it lies a transparent scroll view with an empty document as tall as all lines together, which gives us
elastic scrolling, scroll bars and momentum exactly as the system does them.

![How the hex view is built](../images/hexview.svg)

Drawing is fast because of what is *not* done: no attributed strings and no layout of text. The font is monospaced, so
[`Picture`](../../Sources/HexFiendDomain/Picture.swift) computes positions, and glyphs of one colour go to Core Graphics
in one call.

## Alternatives

- **A view for each line**, reused while scrolling, as in the original. Most of its complexity was in this.
- **Text views or SwiftUI `Text`.** Convenient and an order of magnitude slower.
- **Metal.** Not needed: the frame is ready long before the display is.

## Colour is never alone

Not everybody can tell all colours apart, and red and green are the hardest. So what a colour says, a shape says as well. We draw
the lines ourselves, as there is no text that could have an underline, and each has one meaning:

| Mark | In a document | In a comparison |
|---|---|---|
| Line | changed | other bytes on the other side |
| Dots | | only on this side |
| Triangle between two bytes | | missing here |
| Flag with a number | bookmark | |

A third kind of line would be too much for a byte of two digits. The map still has nothing but colours.

## Consequences

- Positions are `Double`s. They are exact to a fraction of a point up to 2⁵⁰ bytes, which the tests check.
- `Picture` is a value without a view ([why it is in the domain](0016-domain.md)), so that clicking,
  selecting and drawing can be tested without a window.
