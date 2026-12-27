# Standards

How code, comments, tests and texts are written here, with the reasons, and where to read more. Where this page and the code
disagree, one of them is wrong; please fix it.

The coding conventions come from the [Hooman Method](https://github.com/hooman/hooman-method): its
[Swift conventions](https://github.com/hooman/hooman-method/blob/main/coding-conventions/swift/swift-conventions.md) and
[comment standard](https://github.com/hooman/hooman-method/blob/main/coding-conventions/swift/comment-standard.md). We use its
conventions, not its process.

## Code

**Read like prose.** Names say what a thing is, following the
[API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/). Short enough to see whole. A table instead
of a chain of branches, an expression instead of a variable that is assigned four times. An abstraction must make the place
that uses it shorter *and* clearer.

**Values and small scopes.** Structures over classes, `let` over `var`, private over internal, constraints over `any`. An
immutable value can go to any thread, and needs no explanation.

**Each rule has one home.** The second time that you write the same arithmetic or the same check, move it to the type that owns the
rule. The groups of bytes were once worked out in three places, and ⌥→ did not stop where the display had its gaps. Now
`HexLayout` answers for all of them, and `HexEditor` trims each new state in one place, wherever it comes from.

**Logic does not live in a view.** What can be decided without a window belongs into a package target, where a test reaches it, also
on Linux. `HexFiendModels` is the place for what only the app needs; it says as a value what is wrong, and the app finds the words.

**Let the compiler check it.** [Package.swift](../Package.swift) turns on the Swift 6 language mode, the features that become
defaults in Swift 7, and [strict memory safety](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0458-strict-memory-safety.md)
in the engine. Do not silence it: no `!`, no `try!`, no `@unchecked Sendable` without a comment that proves it, and `unsafe` only
in `Platform`, or beside a call into the C library.

**Errors have a type and say what happened as a value.** The interface finds the words ([languages](decisions/0013-languages.md)).
An error is never dropped without a comment that says why that is right.

**Use what is new where it helps the reader.** A new feature of Swift or macOS is welcome if it removes code or makes a mistake
impossible, not because it is new. If you have to use the older way, say what is missing, with version and date, so that somebody
can come back to it.

**Know what exists before you write it, and before you add it.** There are good packages for most things.
[No dependencies](decisions/0009-no-dependencies.md) lists those next to our work, when to use each, and why it is not in here.
Look there first, and add what you find out.

## Untrusted input

Files, templates, links, disks and the results of other programs come from strangers, and so does each number in them. This is
what an editor for suspicious files is for, so it is the rule and not the exception.

- **Bound every count, length and offset before you use it.** Compare as `count <= limit - start`, never `start + count <= limit`,
  which can overflow.
- **Arithmetic on such numbers must not trap.** Swift's overflow check turns a wrong number into a crash: right for our mistakes,
  wrong for a file. Use `addingReportingOverflow` and its relatives, `Int(exactly:)` or `Int(clamping:)`.
- **Everything that nests has a limit,** because a thread has little stack; 512 KB for most.
- **Everything that grows has a limit,** and everything that can take long looks at cancellation.
- **Refuse aloud.** A wrong value that looks right is worse than an error. An option that is not known is an error, too.
- **Let go.** What reads a file holds it open, and then its disk cannot be ejected. A closure that is stored must not hold what
  stores it.

[Hostile input](decisions/0014-hostile-input.md) says how we check this.

## Comments

Comments are part of the work, not decoration. The [comment standard](https://github.com/hooman/hooman-method/blob/main/coding-conventions/swift/comment-standard.md)
has the rules and their reasons; in short:

- Say **why**, not what. If the reason is a technique, a specification or a decision, name it.
- Every file and every type with rules of its own begins with what it is for, where it belongs in the design, and what
  callers can rely on.
- A doc comment is a contract: preconditions, errors, limits, units, what `nil` means. If a name or a value is stored in a
  file, say so.
- Where something can go wrong without a word, say what keeps it from doing so: conversions that drop bits, wrapping
  arithmetic, `unsafe`, `try?`, an error that is ignored.
- Facts about a system or a tool that may change get the version and the date.
- A `TODO` says what has to happen first, and links to it. [Tail calls](decisions/0005-templates.md#tail-calls-something-to-come-back-to)
  are an example: what we wait for, what it would give us, and why it is not a debt.
- If a function only calls its opposite or its neighbour, say why that is right. Shift-Tab simply did what Tab does, which was right
  with two columns and wrong with one.
- A wrong comment is a bug. Leave out history, commented-out code and what the line says anyway.

### The second read

When the code works, read the diff once more, only for its comments. For each line that could surprise somebody, write down why
it is right. **If you cannot explain a line honestly, that is usually because the line is wrong.** Fix it instead. This finds more
bugs than it writes comments.

### One question at a time

Reading for everything finds little. Go through the diff once for each of these; most passes are over in a minute.

1. **Inputs.** Where does each number come from? What if it is huge, zero or negative?
2. **Lifetime.** Who holds this, and when is it let go? Above all closures that are stored, and tasks.
3. **Symmetry.** Do backward and forward, undo and redo, open and close mirror each other? Is each state that an edit begins also ended by
   all the others?
4. **Duplicates.** Where else is this rule written?
5. **Coverage.** Which new lines does no test reach? Look there first: that is where the last bugs were.

## Tests

- [Swift Testing](https://developer.apple.com/documentation/testing), with names that are sentences: ``@Test func `a fast click is one click`()``.
- A fix comes with a test that fails without it. See it fail.
- Best of all is a second, simple way to get the answer: the rope is compared with an array, a search with looking everywhere, our
  Tcl with the real one.
- Test what is always true, and not only examples: right and then left leads back, the keyboard and the mouse agree on groups,
  bookmarks are inside the document. [Random editing](../Tests/HexFiendCoreTests/EditingSessionTests.swift) checks such rules after
  every step; a new edit gets a step there.
- Use awkward sizes: ten bytes in groups of four, an empty file, a short last line. Round numbers hide mistakes.
- Random input has a seed, so that a failure can be repeated.
- A check has to prove that it ran, and that it can fail. An exit code of 0 once hid that half of the tests had not run. Break the
  code on purpose, and see the test notice.
- What several test targets need is in [`TestSupport`](../Tests/TestSupport/TestSupport.swift): random numbers, temporary folders, and
  `isReleased` for whatever holds a file.
- [Coverage](../Scripts/coverage.sh) shows what no test reaches. It is a way to find gaps, not a goal: a line that is reached is not
  yet a line that is checked.

## Texts

For the manual, DocC, messages and pull requests alike.

- Short sentences and common words. Say what the reader can do; leave out what is only interesting to whoever wrote it.
- Give the example first, then the rule.
- Text on screen says what will happen. Whole sentences, never parts, so that [it can be translated](../CONTRIBUTING.md#translate).
- A decision that shapes the design gets a page in [decisions](decisions/README.md): the situation, what we chose, what we turned
  down, and what it costs. The last two are what people come back for.
- Be exact about what was tried and what was not.

## The interface

- A new feature takes no space from those who do not use it.
- Use what macOS has before you make something: its controls, menus, shortcuts and words.
- Everything works with the keyboard and with VoiceOver, in dark mode, and mirrored for Arabic and Hebrew. Bytes always run from
  left to right.

## Worth reading

- [The Swift Programming Language: concurrency](https://docs.swift.org/swift-book/documentation/the-swift-programming-language/concurrency/)
  and [Swift Evolution](https://www.swift.org/swift-evolution/), for the reasons behind the language.
- [swift-binary-parsing](https://github.com/apple/swift-binary-parsing): how to parse without trusting. The
  [PNG Explorer](../Examples/PNGExplorer) uses it.
- [capnproto-swift](https://github.com/hooman/capnproto-swift): the same conventions, applied to a format from the network and to
  chips without an operating system.
