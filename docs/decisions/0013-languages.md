# 13. Languages

**Status:** accepted. The app is ready for translations; English is the only language so far.

## Situation

The app should be translatable, by people who do not write code. Most texts were already marked for that, but the errors of
the engine were English sentences, some of them put together from parts: “Could not” + “open” + name + reason. Many
languages need another order or another form of the verb, so nobody can translate those parts.

The engine also runs on Linux and in `hexf`, where scripts read what it prints.

## Decision

**The engine says what happened as a value.** `ByteError` has an operation and a reason, and `SearchError` is an
enumeration. Their `description` is English, for logs and the command line.

**The module `HexFiend` has the sentences.** `Languages.swift` makes both errors a `LocalizedError`, with one whole
sentence for each case. Any app with the view gets the right words from `localizedDescription`.

**Each part brings its own words,** in string catalogs that the compiler keeps up to date:

| Catalog | Words |
|---|---|
| `App/Resources/Localizable.xcstrings` | Menus, windows, alerts, actions for Shortcuts |
| `App/Resources/AppShortcuts.xcstrings` | What people say to Siri |
| `App/Resources/InfoPlist.xcstrings`, `ServicesMenu.xcstrings` | The copyright line, the command in other apps |
| `Sources/HexFiend/Localizable.xcstrings` | The menu of the view, undo, errors, names of encodings |

CI builds the app and fails if a catalog and the source differ.

**Bytes run from left to right in every language.** In Arabic or Hebrew the window is mirrored, but offsets, hexadecimal
digits and the two sides of a comparison are not. Nobody has used it in one of these languages yet.

**Some things stay in English:** `hexf`, because its output is an interface; the names and errors of templates, because
their authors write them and look them up; types such as `Int32`; and for now the manual.

## What we turned down

- **The words of the view in the host app.** That was the first design, and it needs no resources in the package. But
  every app would have to find and translate the same sixty texts, without a list of them.
- **Keys such as `error.open.folder`.** The English text as the key keeps the source readable. The price: when the English
  changes, its translations are marked as new. For a text that needs two translations, give `String(localized:)` a key
  and a `defaultValue`.
- **Sentences in the engine.** Resources on Linux, and words in a layer that should not know who is reading.

## Consequences

- An app that embeds the view carries a small resource bundle. A view only speaks languages that the app around it has
  too; that is how macOS chooses.
- A new error needs a case, an English sentence and a localized one. The compiler finds a missing case, and
  `LanguageTests` finds sentences that differ.
- `swift build` copies the catalog without compiling it. Programs built that way speak English; Xcode builds have
  everything.
