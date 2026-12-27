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
