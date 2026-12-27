<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>
<h1 align="center">Hex Fiend</h1>
<p align="center">A fast and clever hex editor for macOS, and a hex view for your own app.</p>

<p align="center">
<a href="https://github.com/hooman/HexFiend/actions/workflows/ci.yml"><img src="https://github.com/hooman/HexFiend/actions/workflows/ci.yml/badge.svg?branch=master" alt="CI"></a>
<a href="https://github.com/hooman/HexFiend/actions/workflows/robustness.yml"><img src="https://github.com/hooman/HexFiend/actions/workflows/robustness.yml/badge.svg?branch=master" alt="Robustness"></a>
<a href="Scripts/coverage.sh"><img src="https://img.shields.io/endpoint?url=https%3A%2F%2Fhooman.github.io%2FHexFiend%2Fbadges%2Fcoverage.json" alt="Test coverage of the libraries and the tool"></a>
<a href="https://scorecard.dev/viewer/?uri=github.com/hooman/HexFiend"><img src="https://api.scorecard.dev/projects/github.com/hooman/HexFiend/badge" alt="OpenSSF Scorecard"></a>
<br>
<a href="https://hooman.github.io/HexFiend/"><img src="https://img.shields.io/badge/documentation-DocC-blue" alt="Documentation"></a>
<img src="https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift&logoColor=white" alt="Swift 6.2 or later">
<img src="https://img.shields.io/badge/platforms-macOS%2026%2B%20%7C%20Linux%20(engine)-lightgrey" alt="macOS 26 or later; the engine also on Linux">
<a href="License.txt"><img src="https://img.shields.io/badge/license-BSD--2--Clause-green" alt="License: BSD, two clauses"></a>
</p>

<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/Manual.docc/Resources/app~dark@2x.png">
<img src="docs/Manual.docc/Resources/app@2x.png" width="960" alt="Hex Fiend showing a picture, with its header explained in the inspector">
</picture>

<p align="center"><img src="docs/Manual.docc/Resources/finding@2x.gif" width="892" alt="While IDAT is typed into the bar above the bytes, all matches turn yellow. Return goes from one to the next, and Command-4 lists them."></p>

- **Any size.** A terabyte opens like a kilobyte. Insert, delete and paste anywhere, at once.
- **Safe.** Nothing touches the file until you save. Undo goes back to the beginning, even after saving.
- **Explains files.** More than fifty templates name the parts of images, archives, programs and file systems.
- **Finds everything.** Text in any encoding, bytes with gaps, regular expressions. All matches light up as you type.
- **Compares.** Two files side by side, lined up again after every insertion.
- **At home on the Mac.** Tabs, dark mode, VoiceOver, Shortcuts, Quick Look, and a command line tool.

This is a complete rewrite in Swift of the [original Hex Fiend](https://github.com/HexFiend/HexFiend) by ridiculous_fish
and its contributors, whose ideas it keeps.

## Get the app

You need macOS 26 or later. For older systems, use the
[original](https://github.com/HexFiend/HexFiend/releases).

Download **Hex Fiend.zip** from the [releases](https://github.com/hooman/HexFiend/releases), or from the artifacts of the
latest [successful build](https://github.com/hooman/HexFiend/actions/workflows/ci.yml). The app is not notarized by Apple.
The first time, macOS refuses to open it: go to *System Settings → Privacy & Security* and choose *Open Anyway*.

To build it yourself, open `App/HexFiend.xcodeproj` in Xcode 26 and press ⌘R.

The [manual](https://hooman.github.io/HexFiend/manual/documentation/manual) explains everything in a few short pages.

## Use the view

```swift
import HexFiend
import SwiftUI

struct ContentView: View {
    @State private var editor = HexEditor(ByteRope("Hello, bytes!".utf8))

    var body: some View {
        HexEditorView(editor)
            .hexStyle { $0.columns = .fixed(16) }
    }
}
```

There are three libraries without any dependencies. Take what you need:

| Library | For |
|---|---|
| [HexFiend](https://hooman.github.io/HexFiend/hexfiend/documentation/hexfiend) | A view for SwiftUI and AppKit, with editing, undo and accessibility |
| [HexFiendCore](https://hooman.github.io/HexFiend/hexfiendcore/documentation/hexfiendcore) | Huge files, search, comparison. Also for Linux |
| [HexFiendTemplates](https://hooman.github.io/HexFiend/hexfiendtemplates/documentation/hexfiendtemplates) | Explaining binary formats. Also for Linux |

See it at work in the [PNG Explorer](Examples/PNGExplorer), an example of about a hundred lines. There is a [tutorial](https://hooman.github.io/HexFiend/hexfiend/tutorials/hexfiend) and a list of
[projects that use Hex Fiend](docs/ProjectsUsingHexFiend.md), most of them the original framework.

## Look inside

The source is meant to be read. Begin with the illustrated tour in [ARCHITECTURE.md](ARCHITECTURE.md), then see
[why it is the way it is](docs/decisions/README.md) and [what became of every open request](docs/Triage.md). If you want
to change something, [CONTRIBUTING.md](CONTRIBUTING.md) says how, and [AGENTS.md](AGENTS.md) tells your agent. What Hex Fiend
promises about files from strangers is in [SECURITY.md](SECURITY.md).

## License

[BSD, two clauses](License.txt), like the original.
