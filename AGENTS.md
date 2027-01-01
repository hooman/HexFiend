# Working on Hex Fiend

For anyone who changes this repository with the help of an agent, and for the agent. People can start with
[CONTRIBUTING.md](CONTRIBUTING.md); everything here is true for them as well.

A hex editor for macOS, a hex view for other apps, and an engine without a user interface. Written to be read and studied as
much as to be used: clear source and short, honest documents count as features.

## Find your way

| Question | Where |
|---|---|
| Where is what, and how does it work? | [ARCHITECTURE.md](ARCHITECTURE.md) |
| Why is it like that? | [docs/decisions](docs/decisions/README.md). Read the page before you change what it decides |
| How should code, comments, tests and texts be? | [docs/Standards.md](docs/Standards.md). **Read it before you write anything** |
| What can an attacker reach? | [SECURITY.md](SECURITY.md) |
| Was this asked for before? | [docs/Triage.md](docs/Triage.md) |

## Build and check

```bash
swift test                                     # the engine and hexf; on a Mac, the view as well
swift format lint --strict --recursive Sources Tests App Examples Fuzzing/Sources Package.swift
Scripts/coverage.sh                            # which lines no test reaches
Scripts/fuzz.sh 60 script                      # made-up input for one target; Linux only
Scripts/docs.sh site                           # the documentation; fails if a link is broken
Scripts/steady.sh                              # that nothing in a window moves without a reason; on a Mac
```

- **On Linux** there is no AppKit: `Sources/HexFiend` and `App` are left out without a word. If you changed them there, you have
  not compiled them. Say so, and let CI do it.
- **The app** is built by Xcode: `xcodebuild -project App/HexFiend.xcodeproj -scheme "Hex Fiend" build`. Then
  `Scripts/screenshots.sh` starts it, tries it, and takes the pictures and animations of the manual. Look at them after you change anything that people see:
  a script that ends well can still show the wrong thing. CI keeps them with each run, as *Pictures*.
- An *Apple silicon* job that failed without a single step never ran: GitHub had no Mac for it
  ([why](docs/decisions/0015-mac-runner.md)).
- CI uses Swift 6.3 and treats warnings as errors. Swift 6.4 has other opinions about `unsafe`; 6.3 decides.
- Logic that needs no window goes into `Sources/HexFiendModels` and not into `App`, so that it can be tested, also on Linux.
- Files in `App/Sources` and `App/Resources` belong to the project as soon as they exist. Nothing has to be registered.

## Before you say that it is done

1. The tests pass, and a fix has a test that failed before it.
2. The style check is silent, and you have read your own diff once for its comments ([the review](docs/Standards.md#the-second-read)),
   and once for each of [five questions](docs/Standards.md#one-question-at-a-time): inputs, lifetime, symmetry, duplicates, coverage.
3. New input from outside has a limit, a hostile test and, if it is parsed, a fuzzing target.
4. New text on screen is in the string catalogs.
5. Documents that are no longer true are changed: the manual, DocC, ARCHITECTURE, a new decision, `CHANGELOG.md`.
6. You say what you did not check. “It should work on a Mac” is useful; silence is not.

## Rules without exceptions

- No new dependency without a page in `docs/decisions` ([why](docs/decisions/0009-no-dependencies.md)).
- Nothing that lets a template, a file or a `hexfiend:` link change, copy or send anything.
- No test is skipped or weakened to get a green result.
- Never write to a user's file except by saving, and only as [Saving](docs/decisions/0003-saving.md) describes.
- Do not rename what is stored or used by others: settings, bookmarks, links, Shortcuts actions, options of `hexf`.
- No secrets, private names or machine details in code, comments, tests or commits.

## Commits and pull requests

One purpose each. The first line says what changes for whoever reads the history; the text says why. The description of a pull
request follows [the template](.github/pull_request_template.md), problem first.
