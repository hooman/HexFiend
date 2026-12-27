# 9. No dependencies

**Status:** accepted. Looked at again in December 2026, package by package; that is most of this page.

## Decision

The package depends on nothing but the system. Examples may use what they like: each is a package of its own, and nobody but
its readers gets what it depends on.

## Why

The hex view is meant to be put into other apps. Whatever we depend on, they depend on, with our idea of its version. That is
true even for a part that they never use. We tried: when only the tool in a package needs swift-argument-parser, an app that
uses only the *library* of that package still downloads it, and still has to agree on a version (Swift 6.3, December 2026).

And someone who wants to study or change this code should need nothing but a clone and Xcode.

So the question for each package is not “is it good?”. Most of those below are, and you should know them. It is “does it save
more than it costs everybody who embeds the view?”.

## What we looked at

### Reading binary formats

| Package | Use it when | Why it is not in here |
| --- | --- | --- |
| [swift-binary-parsing](https://github.com/apple/swift-binary-parsing), Apple | You write a parser for a format in Swift. It cannot read past the end or overflow unnoticed, whatever is in the file | Our formats are templates, read at run time. The rest of the engine moves bytes without knowing what they mean. It is also at 0.0.4, and its macros need swift-syntax: where that is not at hand ready-made, compiling it takes several minutes. **We use it in an [example](../../Examples/PNGExplorer)** |
| [BinaryParseKit](https://github.com/FlickerSoul/BinaryParseKit) | You would rather describe a structure than parse it: macros on top of the package above, which can also write | The same, and its licence is GPL 3; ours is BSD |
| [swift-parsing](https://github.com/pointfreeco/swift-parsing), Point-Free | You parse text, or want one description that both reads and prints | The three things we parse are Tcl, a regular expression and offsets such as `end-0x200`. Each is one short file that reads from top to bottom, and has limits of its own against hostile input |
| [Kaitai Struct](https://github.com/kaitai-io/kaitai_struct) | You need one description of a format for many languages | Its compiler makes no Swift, and the [runtime for Swift](https://github.com/kaitai-io/kaitai_struct_swift_runtime) has rested since 2019. The large collection of formats is tempting, see [templates](0005-templates.md) |
| [ImHex patterns](https://github.com/WerWolv/PatternLanguage) | You use ImHex, the best known hex editor of all systems | C++, and another language than the one that all Hex Fiend templates are written in |
| [MachOKit](https://github.com/p-x9/MachOKit) | You want to know everything about a Mach-O file | One format. We have templates for it |

### Data structures and algorithms

| Package | Use it when | Why it is not in here |
| --- | --- | --- |
| [swift-collections](https://github.com/apple/swift-collections), Apple | Nearly always, once an app needs a deque, a heap, or an ordered or persistent dictionary | **The closest call.** It contains a rope, and ours is the heart of the engine. But that module, `_RopeModule`, is not public API; its README calls it unstable. The rest we do not need: our set of bytes is two integers |
| [swift-algorithms](https://github.com/apple/swift-algorithms), Apple | You write your third loop over neighbours, chunks or combinations | We would use `chunks(ofCount:)`, in a few places |
| [swift-async-algorithms](https://github.com/apple/swift-async-algorithms), Apple | You combine streams of events, or need `debounce` | We wait before a search or a template starts. Cancelling the task and `Task.sleep` do that in one line |
| [swift-numerics](https://github.com/apple/swift-numerics), Apple | You calculate with complex numbers, or write generic mathematics | We only show numbers |

### System and files

| Package | Use it when | Why it is not in here |
| --- | --- | --- |
| [swift-system](https://github.com/apple/swift-system), Apple | You call the system often. On a Mac it is built in: `import System` | On Linux it is a dependency. We need about ten calls, and one [function](../../Sources/HexFiendCore/Platform/POSIX.swift) turns their failures into errors |
| [swift-subprocess](https://github.com/swiftlang/swift-subprocess) | You run other programs, above all if you read what they print | We do it twice: `hexf` calls `open`, and the app calls `authopen` for disks. That one answers with an open file through a socket, which needs code of its own anyway |
| [SWCompression](https://github.com/tsolomko/SWCompression), [ZIPFoundation](https://github.com/weichsel/ZIPFoundation), [GzipSwift](https://github.com/1024jp/GzipSwift) | You open archives. The first is all Swift and knows most formats, the second is the usual choice for ZIP, the third is a small layer over zlib | One template command, `zlib_uncompress`, needs one algorithm. [Inflate](../../Sources/HexFiendCore/Bytes/Inflate.swift) is 218 lines, and stops at a limit that we choose |

### The command line

`hexf` is where a library would help most, so this deserves more than a row.

[**swift-argument-parser**](https://github.com/apple/swift-argument-parser), from Apple, is what you should use for a tool of
your own. A command is a type, its options are properties, and help, completion for the shells and suggestions for typing
errors come for free. For us it would replace the 100 lines of [Arguments.swift](../../Sources/hexf/Arguments.swift), and
costs about 1 MB in the tool (a tool with one command, on Linux, without symbols) and a dependency for everybody who embeds
the view.

[**CmdArgLib**](https://github.com/ouser4629/cmd-arg-lib), by Peter Summerland, is little known and has good ideas. A macro
turns an ordinary function into a command, so that its parameters *are* the options:

```swift
@MainFunctionMacro
static public func printM(l: Flag, u: Flag, count: Int = 1, phrase: String) { … }
```

You lay out the help yourself, from a list of elements. The same list makes a manual page, for which
swift-argument-parser needs a plugin, and completion for zsh and fish. Mistakes are reported together rather than one by one. The
author [reports](https://forums.swift.org/t/a-little-brother-for-swift-argument-parser/83634) smaller tools as well. When we
looked, in December 2026, we could not use it: the packages that it consists of are not public (`main` and version 0.5.2),
so it does not build; and its licence changed from Apache 2 to GPL 3 after that version, which would make `hexf` GPL. It is
a young project of one person, and worth another look.

**Change this when** `hexf` gets many more commands, or when somebody wants completion or a manual page. Then it moves to a package of its
own and uses swift-argument-parser; the library stays as it is.

### The app

| Package | Use it when | Why it is not in here |
| --- | --- | --- |
| [Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture), [Dependencies](https://github.com/pointfreeco/swift-dependencies), Point-Free | A team builds a large app and wants one way to do state, effects and tests | A document, a few observable models, and `NSDocument` for the life of a file. An architecture on top would be larger than what it organizes |
| [Sparkle](https://github.com/sparkle-project/Sparkle) | You distribute an app outside the App Store. It is the standard | **The most likely to come**, because only the app would have it. It needs notarized releases and a key that somebody looks after |
| [Defaults, Settings, KeyboardShortcuts](https://github.com/sindresorhus), Sindre Sorhus | You support older systems, or want settings with types or global shortcuts | We have one window of settings and one [class](../../App/Sources/Settings.swift) that keeps them. It has to read old values with care, which no package does for us |
| [STTextView](https://github.com/krzyzanowskim/STTextView) | You need a text editor for source code | It lays out text. A hex view knows where each byte goes without measuring: see [drawing](0012-drawing.md) |

### Development

| Package | Use it when | Why it is not in here |
| --- | --- | --- |
| [SwiftLint](https://github.com/realm/SwiftLint), Realm; the [style guide](https://github.com/airbnb/swift) of Airbnb | You want rules about more than layout | `swift format` comes with Swift, so there is nothing to install |
| [SnapshotTesting](https://github.com/pointfreeco/swift-snapshot-testing), Point-Free | A picture is the easiest way to say what is right | Text looks a little different on each version of macOS. We test the [layout](../../Tests/HexFiendTests/LayoutTests.swift) as numbers |
| [Benchmark](https://github.com/ordo-one/benchmark), Ordo One | Speed is a promise that a change could break. Google's [swift-benchmark](https://github.com/google/swift-benchmark) is archived | A good **first contribution**: a package beside this one, like the example, that measures search, edits and comparison |
| [swift-docc-plugin](https://github.com/swiftlang/swift-docc-plugin) | You publish documentation and do not want to write a script | Our [script](../../Scripts/docs.sh) joins three modules and the manual into one website |

Licences, versions and dates are from December 2026.

## What it costs

- An inflate library, a regular expression engine, a rope and Tcl are ours to look after. All of it is plain Swift with
  tests. Three of them also gain from being made for the purpose: see [the rope](0002-persistent-rope.md),
  [templates](0005-templates.md) and [search](0006-search.md).
- `hexf` has no completion and no manual page.
- When one of the packages above fixes a bug, we do not notice.

## What it gives

- One line in `Package.swift` adds a hex view to an app, and nothing else.
- A clone builds without a network. The engine also builds on Linux, where the tests take a minute and find anything that
  depends on Apple's frameworks by accident.
