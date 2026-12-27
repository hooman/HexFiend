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

## Translate

This needs Xcode, but no Swift. If your language is not there yet:

1. Open `App/HexFiend.xcodeproj`, select the project, and add the language under *Info → Localizations*.
2. Translate the catalogs in `App/Resources`, and `Sources/HexFiend/Localizable.xcstrings` with the same language.
   A comment says where a text appears if the text alone does not.
3. Look at the result. This takes pictures of the windows, here in German:

```bash
Scripts/screenshots.sh "path/to/Hex Fiend.app" pictures -AppleLanguages "(de)"
```

Keep it as short as the English, and use the words that Apple uses in Finder and Xcode. Leave `%@`, `%lld` and
`${file}` in the text; you can move them, as `%1$@` and `%2$@`. A native speaker should read a translation before it is
merged. [Languages](docs/decisions/0013-languages.md) says what stays in English and why.

If you change code: a text on screen needs nothing more than `Text("…")` or `String(localized: "…")`, or in the view module
`String(localized: "…", bundle: .module)`. Write whole sentences, never parts. Build in Xcode and commit the catalogs that
it updates; CI checks them. Then see whether twice the length still fits, with `-NSDoubleLocalizedStrings YES`.

## Change code

- Say what you want to do in an issue first if it is more than a few hours of work.
- One pull request, one purpose. Describe the problem before the solution.
- A fix comes with a test that fails without it.
- If you change your mind about something in [docs/decisions](docs/decisions/README.md), add a page there. That
  is as valuable as the code.

[**Standards**](docs/Standards.md) says how code, comments, tests and texts are written here. It takes ten minutes, and saves
more in the review. If you only read three lines: say *why* in comments, never trust input, and look at how the file next door
does it. `swift format --in-place --recursive Sources Tests App Examples` takes care of the layout.

If an agent helps you, point it to [AGENTS.md](AGENTS.md). You answer for what it writes: read it before you send it.

## Report a bug

Say what you did, what you expected and what happened, with the versions of the app and of macOS. A small file that
shows the problem is worth more than anything else. If it is a security problem, please [report it privately](SECURITY.md).

## Release

[Releasing](docs/Releasing.md) is for maintainers: certificates, a trial run, and publishing.
