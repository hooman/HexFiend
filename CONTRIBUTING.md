# Contributing

Thank you for looking at this! Small and large contributions are welcome: a template for a format you know, a better
sentence in the manual, a bug report with a file to try, or code.

## Build and run

You need Xcode 26 on macOS 26. There is nothing else to install.

```bash
open App/HexFiend.xcodeproj
```

Press ⌘R. For the libraries alone, on macOS or Linux:

```bash
swift test
```

[ARCHITECTURE.md](ARCHITECTURE.md) is a tour of the source.

## Write a template

This is the easiest way to begin, and needs no Swift. The [tutorial](Sources/HexFiendTemplates/HexFiendTemplates.docc/Articles/WritingATemplate.md) builds one step by step. Put
yours into the folder for its topic in [`Templates`](Templates), with these lines at the top:

```tcl
# HexFiend: what the format is, in one line
# .types = ( public.png, png );
```

Add a `requires` line for the bytes that identify the format, so that the app can choose the template by itself.

## Change code

- Say what you want to do in an issue first if it is more than a few hours of work.
- One pull request, one purpose. Describe the problem before the solution.
- A fix comes with a test that fails without it.
- If you change your mind about something in [docs/decisions](docs/decisions/README.md), add a page there. That
  is as valuable as the code.

### Style

Read a file or two before you begin; the rest should feel the same. What matters most:

- Names say what a thing is, so that comments can say why. See [Comments](#comments).
- Values over classes, `let` over `var`, and the smallest scope that works.
- No force unwrapping and no `try!`. Errors have a type.
- A new dependency needs a very good reason ([why](docs/decisions/0009-no-dependencies.md)).
- Text on screen is short and says what will happen. A new feature should not take space from those who do not use it.

### Comments

Comments are part of the work, not decoration. They follow this
[comment standard](https://github.com/hooman/hooman-method/blob/main/coding-conventions/swift/comment-standard.md); in short:

- Say **why**, not what. If the reason is a technique, a specification or a decision, name it.
- Every file and every type with rules of its own begins with what it is for, where it belongs in the design, and what
  callers can rely on.
- A doc comment is a contract: preconditions, errors, limits, units, what `nil` means. If a name or a value is stored in a
  file, say so.
- Where something can go wrong without a word, say what keeps it from doing so: conversions that drop bits, wrapping
  arithmetic, `unsafe`, `try?`, an error that is ignored.
- Facts about a system or a tool that may change get the version and the date.
- A `TODO` says what has to happen first, and links to it.
- A wrong comment is a bug. Leave out history, commented-out code and what the line says anyway.

If you cannot explain a line honestly, that is usually because the line is wrong. Fix it instead.

### Layout

`swift format --in-place --recursive Sources Tests App Examples` takes care of the rest.

## Report a bug

Say what you did, what you expected and what happened, with the versions of the app and of macOS. A small file that
shows the problem is worth more than anything else. If it is a security problem, please report it privately through
*Security → Report a vulnerability* on GitHub.
