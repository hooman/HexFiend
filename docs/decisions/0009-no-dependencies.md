# 9. No dependencies

**Status:** accepted

## Decision

The package depends on nothing but the system.

## Why

The hex view is meant to be put into other apps. Whatever we depend on, they depend on, with our idea of its version.
And someone who wants to study or change this code should need nothing but a clone and Xcode.

The price would have been an inflate library, a regular expression engine and Tcl. We wrote
[Inflate](../../Sources/HexFiendCore/Bytes/Inflate.swift) in 250 lines, and the other two gain from being made for the purpose:
see [templates](0005-templates.md) and [search](0006-search.md).

## Consequences

- More code of our own to look after. All of it is plain Swift with tests.
- The engine also builds on Linux, where the tests take a minute and find anything that depends on Apple's frameworks by
  accident.
