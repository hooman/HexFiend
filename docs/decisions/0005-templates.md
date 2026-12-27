# 5. Our own Tcl

**Status:** accepted

## Situation

Templates explain the bytes of a file format. More than fifty exist, written over years, and people have their own. They
are written in Tcl with a few dozen commands added. The original bundles the Tcl library, version 8.6.

## Decision

Keep the language and write an [interpreter](../../Sources/HexFiendTemplates/Tcl) for it: values, a parser, expressions
and the commands that a template can use for calculations, strings, lists and dictionaries.

What a template could misuse does not exist in it: files, processes, sockets and loading code. Templates get passed
around, and the file under examination may come from an attacker. A template is now no more dangerous than a stylesheet.

## Alternatives

- **Link the Tcl library.** Complete, but it is a C library of megabytes to build, sign and update, not safe to stop in
  the middle of a script, and full of commands that must be removed again. macOS has not included a usable one for years.
- **A new, declarative format.** Nicer for simple formats. Real ones need loops, lookups and arithmetic, and then the
  declarative format becomes a language too. Fifty templates would have to be translated.
- **JavaScriptCore.** Free on macOS, and nobody's templates would work.

## Consequences

- A script that uses an exotic part of Tcl gets an error that names the command. We compare about 400 scripts with
  the results of the real Tcl, and run all bundled templates on random data in the tests.
- Scripts can be stopped at any time. Every loop looks for that.
- The interpreter recurses on the stack like the script does, so it runs in a thread with a large one, and everything
  that can be nested has a limit. `HostileTests` holds scripts that try to break out of them.
- A command refuses an option that it does not know. Ignoring it would show a wrong value that looks right.
- There is no limit for the memory of a script as a whole, only for each text and list. A template can waste memory until
  someone stops it.

## Tail calls: something to come back to

**Look at this again when** a Swift release that we require guarantees tail calls. In December 2026 they are a
[pitch](https://forums.swift.org/t/pitch-guaranteed-tail-calls-with-become/91738): `become f(x)` would end the current
function and let `f` use its stack frame, or not compile. Spelling and details are still being discussed.

Interpreters are the example in that pitch, so why does ours not simply wait for it? Because our calls are not *tail* calls.
A call is one only if nothing is left to do after it, and the interpreter always has something left:

| After the call returns, | we still have to |
| --- | --- |
| `run(_: TclScript)` | count `depth` down, and go on with the next command |
| `run(_: TclScript.Command)` | add the command to the trace, if there was an error |
| `call(_: Procedure, …)` | remove the variables of the procedure, and turn `return` into a value |

That is what a tree walker is: what is left to do is kept on Swift's stack, for free. It makes the code short, and it is why
a script that nests deeply needs a large stack and a limit.

Tail calls suit another design. The parser would turn a script into a flat list of small instructions, and what is left to do
would be kept in an array of our own. Each instruction then ends by becoming the next one:

```swift
// A sketch, in the syntax of the pitch.
func add(_ machine: Machine, _ next: Int) throws(Interruption) -> TclValue {
    try machine.addTopTwo()
    become machine.code[next].run(machine, next + 1)
}
```

What we would gain:

- The depth of a script would only cost memory of our own, which we can count. The thread with 64 MB could go, and so could the
  limits on evaluation that exist because of the stack. The parser and the freeing of nested values recurse as well and would
  keep theirs.
- Tcl's own `tailcall` command would be easy to add.
- Processors guess better where to go next if each instruction has a jump of its own, instead of all sharing the one of a large
  `switch`. That matters when instructions are tiny. A template mostly reads fields and builds text, so measure before
  hoping for much.

What it would cost: errors, traces and cleaning up, which `catch` and `defer` do for us now, would have to be written out. A
loop around a `switch`, or the `reswitch` that the discussion brings up, would keep the stack flat as well and needs no tail
calls; `become` is attractive because each instruction stays a function that can be read alone.

So this is an opportunity and not a debt. Without a template that runs into the limits, the tree walker is the better trade.
