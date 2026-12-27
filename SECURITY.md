# Security

People open files in a hex editor *because* they do not trust them. Hex Fiend must be a safe place to do that.

## Report a problem

Please report it privately: [**Report a vulnerability**](https://github.com/hooman/HexFiend/security/advisories/new), not an issue.
Say what you did and what happened, with the version or commit, and add the file or template if there is one. You get an answer
there, and credit if you like.

Fixes go into the latest version. There is no support for older ones, and the original Hex Fiend is
[another project](https://github.com/HexFiend/HexFiend).

## What we promise

| From a stranger | It can | It must not |
|---|---|---|
| A file or a disk | Show anything, also nonsense | Crash or hang the app, run code, change itself or another file |
| A template | Read the open file, and take time and memory until you stop it | Reach other files, except templates in its folders; start programs; use the network; crash the app |
| A `hexfiend:` link, on a web page for example | Show a file that is already on your Mac, to you | Change, copy or send anything |
| A search pattern | Take time in proportion to the file | Take forever, or crash the app |

If one of these is not true, it is a vulnerability, however small it looks. So is anything in the
[release workflow](.github/workflows/release.yml) that lets others publish in our name.

Not covered: what somebody can do who already controls your account or your Mac, and the parts of macOS that draw text and
pictures.

## How it is made

- The engine is Swift with strict memory safety: the lines that could touch the wrong memory are marked, few, and in one place.
- The app has no rights of its own. For a raw disk, macOS asks for your password and hands us that one disk
  ([why](docs/decisions/0011-permissions.md)).
- The Quick Look preview, which sees files that you did not open, is in the sandbox. The app is not, and has the hardened runtime.
- No dependencies, so nobody else's update reaches you through us.
- Hostile tests, sanitizers and fuzzing run on every pull request: [how](docs/decisions/0014-hostile-input.md).
