# 11. Disks without a helper

**Status:** accepted

## Situation

Only root may read raw disks. The original installs a privileged helper that opens them, and that anyone could then talk
to if it had a mistake.

## Decision

Ask `/usr/libexec/authopen`, a part of macOS. It shows the system's password dialog, opens one device, and sends us the
open file descriptor through a socket. We never run anything as root and nothing stays installed.

Disks open read‑only unless the person ticks “Allow changes”. Writing asks a second time.

The app is not in the sandbox. A sandboxed app cannot use `authopen`, follow links to files, or open the files that a
template or `hexf` names. The hardened runtime is on, and the Quick Look preview, which handles files that nobody chose
to open, is in the sandbox.

## Consequences

- One password per disk and direction.
- The app cannot be in the Mac App Store as it is.
