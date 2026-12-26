# 10. A tool that works alone

**Status:** accepted

## Situation

The original has a small tool, `hexf`, that asks the app to open files or compare them. It talks to the app with
distributed notifications. Requests ask for more: opening at an offset, results as text, use over SSH.

## Decision

`hexf` uses the same engine as the app and works without it: `dump`, `find`, `diff`, `inspect` and `template` print
to the terminal. Only `open` and `compare` need the app.

Those two use links: `hexfiend://open?path=/tmp/a&offset=0x40`. The system starts the app if needed, and scripts, notes
and other apps can use the same links.

## Consequences

- Web pages can use the links as well. A link can therefore only *show* a local file, never change, send or run
  anything.
- The tool also runs on Linux, without the two commands.
- The app does not install the tool. It shows the command that makes the link, which needs an administrator's password.
