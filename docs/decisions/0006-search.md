# 6. Our own search

**Status:** accepted

## Situation

Finding is what a hex editor is used for most. People look for text in some encoding, for bytes with gaps
(`DE AD ?? EF`), and asked for regular expressions.

## Decision

Two engines, both over *bytes*, and both working on several blocks of the file at once, on all cores.

**Fixed lengths.** Text, bytes and gaps become a list of sets: at each place, these bytes are allowed. `DE ?? BE`, `4?`
and text without regard to case are all the same thing. Horspool's algorithm from 1980 skips through the file, the
longer the pattern the faster.

**Patterns.** A regular expression becomes a deterministic automaton that is built while it runs, as in RE2. One table
lookup per byte, and never a second look: `(a+)+b` cannot hang the app.

## Alternatives

- **`Regex` from the standard library.** It works on characters. `\xFF` is not a byte for it, and binary data is not
  valid text. It also backtracks, and it cannot go on where a block ends.
- **`NSRegularExpression`.** The same, on UTF‑16.
- **RE2 or Hyperscan.** Excellent, and a dependency in C++ many times the size of the app.

## Consequences

- No back references and no look‑around: those are what makes other engines slow.
- Blocks overlap by the length of the longest match, so there must be one: a match of a pattern ends after 64 KB.
- An expression that matches nothing at all, such as `a*`, is refused, because it would match everywhere.

## Measurements

500 MB of random bytes, already in the file cache, on a virtual machine with four cores, with `hexf find --count`:

| Search | Time |
|---|---|
| Five bytes | 0.29 s |
| Eight letters, in either case | 0.24 s |
| `FF??FF??FF` | 1.3 s |
| The pattern `ab[0-9]+cd` | 1.2 s |
