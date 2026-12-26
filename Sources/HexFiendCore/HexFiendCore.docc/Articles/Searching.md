# Searching

Find text, bytes with gaps, and regular expressions.

## Overview

Make a ``ByteSearch`` once and use it as often as you like. There are three kinds:

```swift
let text = try ByteSearch(text: "Hello", encoding: .utf16LittleEndian, ignoringCase: true)
let bytes = try ByteSearch(hex: "DE AD ?? E?")
let pattern = try ByteSearch(regex: #"GIF8[79]a"#)
```

Look for one match, or for all of them as they come in:

```swift
if let first = try await pattern.firstMatch(in: rope) { print(first) }

for try await update in text.matches(in: rope) {
    show(update.matches, progress: update.progress)
}
```

Cancel the task to stop.

## Regular Expressions

Expressions work on bytes, not on characters. `.` matches any byte at all, line ends included.

| Pattern | Matches |
|---|---|
| `a`, `\x89` | A byte |
| `.` | Any byte |
| `[a-z]`, `[^\x00]` | One of these bytes, or none of them |
| `\d` `\w` `\s` | An ASCII digit, a letter, digit or `_`, white space |
| `\n` `\r` `\t` `\0` | The usual control characters |
| `ab\|cd` | One or the other |
| `( )` | A group |
| `*` `+` `?` `{2,4}` | Repetitions, as long as possible |
| `*?` `+?` | Repetitions, as short as possible |

Characters outside ASCII stand for their bytes in UTF-8.

The time that a search takes depends on the size of the file and never on the expression. In exchange, there are no back
references and no look-around. A match ends after 64 KB at the latest, and expressions that would match nothing at all,
such as `a*`, are not allowed.
