# 15. A Mac of our own for the checks

**Status:** accepted, and off until the variable below is set.

## Situation

GitHub has few Macs with Apple silicon for free. In December 2026 a job often waited for 25 minutes and was then given up
without having run. That says nothing about the code, but it looks like a failure.

We can lend a Mac. But this repository is public, and a pull request is code from a stranger. GitHub
[advises against](https://docs.github.com/en/actions/reference/security/secure-use) runners of one's own in this case.

## Decision

**Each job gets a new virtual machine,** made from a prepared image with [Tart](https://github.com/openai/tart) and deleted
afterwards. Its runner is registered for one job. There are no shared folders and no keys in it, and it cannot reach the
network at home.

**A variable of the repository says where jobs run.** `MAC_RUNNER` has the labels of the runner as JSON:

```json
["self-hosted", "hexfiend-tart"]
```

Without it, jobs use the Macs of GitHub. Delete it when the Mac is away, or jobs wait for it.

| Job | Where |
|---|---|
| Libraries on Apple silicon, App, Documentation | Our Mac, if the variable is set |
| Libraries on macOS | GitHub, because it has Intel |
| Everything for Linux | GitHub |
| Release, and the documentation that is published | GitHub, because they have keys or write for everyone |

**Pull requests from forks use GitHub.** The workflows say so, but that is not what protects the Mac: a pull request
brings its own copy of them and could ask for our runner by name. Two other things do. GitHub is set to *Require
approval for all external contributors*, and the virtual machine holds nothing and does not last.

## What we turned down

- **A runner directly on the Mac.** The pictures change settings and turn on dark mode, and a bad job would stay.
- **One virtual machine that keeps running.** Simpler, but each job would find what the last one left.
- **Only our own Mac.** Nobody else could then check a change in their fork, and nothing would test Intel.

## Consequences

- Before you approve a run for somebody's pull request, look at what it changes in `.github` and `Scripts`.
- One job runs at a time. macOS allows two virtual machines of itself on one Mac.
- The image has the versions of macOS and Swift that GitHub's has. When GitHub's changes, the image has to follow.
