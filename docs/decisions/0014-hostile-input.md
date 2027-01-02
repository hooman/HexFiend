# 14. Hostile input

**Status:** accepted

## Situation

[SECURITY.md](../../SECURITY.md) promises that a file, a template or a link cannot harm whoever looks at it. Swift keeps most of
that promise: it does not read past the end of an array, it stops. But stopping is a crash, and there are other ways to fail:
an endless loop, memory without limit, or a wrong value that looks right. We had tests for the attacks that we thought of.

## Decision

Look for those that we did not think of, on every pull request and longer once a week
([workflow](../../.github/workflows/robustness.yml)):

- **Fuzzing.** [libFuzzer](https://llvm.org/docs/LibFuzzer.html) makes up inputs, keeps those that reach new code and goes on from
  there. There is a [target](../../Fuzzing/Sources/Fuzz/Targets.swift) for each place where something from outside comes in. Where
  a simple way to the right answer exists, the target compares: a crash is easy to notice, a wrong answer is not.
- **AddressSanitizer** for the tests, to watch over the few `unsafe` lines, and **ThreadSanitizer** for those of the engine, where
  searches and comparisons use all processors.
- **[Scorecard](https://github.com/ossf/scorecard)** looks at the repository itself. The actions in our workflows are named by commit,
  because a tag can be moved to something else; Dependabot proposes updates.

What is found becomes an ordinary test, so that it stays fixed everywhere and not only where the fuzzer runs.

## What it found at once

- After a template had run, the interpreter, the document and its open file were never freed: a closure held the interpreter
  that held the closure. A disk that had been looked at could not be ejected until the app was closed.
- A USB stick that lies about its size could crash the app.

The first came from AddressSanitizer, the second from reading the code again with the list in
[Standards](../Standards.md#untrusted-input) at hand.

The fuzzer found its first crash in January 2027: a template that jumped behind the end of the file and read "the rest" there. Our
own template for `.exe` files did so if the file was broken.

## What we turned down

- **A service outside** for coverage or fuzzing. Another account, another party that can write to pull requests. The numbers come
  from our own CI, and the badge reads a file on our own website.
- **LeakSanitizer.** It does not recognize Swift's pointers when Swift marks their unused bits, and reports each table that lives as
  long as the program (Swift 6.3). A limit for memory and a test that watches one object do better.
- **A required coverage.** It rewards tests that call everything and check nothing.
- **The template engine in a process of its own.** A crash would then only take the template with it. It costs a second program,
  a protocol, and the direct access to edits that are not saved. Reconsider this if a template ever crashes the app.

## Consequences

- Each pull request waits for a few more jobs, on Linux, beside the others.
- libFuzzer comes with Swift for Linux and not with Xcode, so only the engine is fuzzed. The view gets its data from there.
- Who adds an input from outside also adds a target.
