# Plan: One binary for Forgejo

This plan is a design note. It adds no code. It asks whether to replace the Bash scripts of
`tools/forgejo/` with one Go program. The [script pack plan](forgejo-script-pack.md) holds the
design that the scripts follow today.

Written on 2026-10-08 from `main`. The pack has about 20 scripts and 20 test files. Together
they hold 7,759 lines.

## Why change

| Pain today | What Go does |
|---|---|
| Each script tries `fj`, then `tea`, then `curl`. Each tool has quirks the library hides | One HTTP client calls the Forgejo API. No tool fallback |
| `fj pr comment` prints no comment id. `fj` has no body-from-file. `tea api` exits 0 on a 404 | The quirks go away with the tools |
| `forgejo-lib.sh` needs `perl`, `jq`, and `curl` | One static binary |
| `forgejo-test-lib.sh` (401 lines) fakes the tools | `go test` with `httptest` fakes the server |
| About 20 script names to learn | One command: `forgejo pr create`, `forgejo issue list` |
| Every writing script must call the lint. A new script can forget | One send function. Every write goes through it |

## What stays the same

- The output is tab-separated text, with no header. Skills parse it today.
- The exit codes stay: 0 ok, 1 failed, 64 usage, 65 lint finding, 69 no tool or no linter, 77
  token refused.
- The text always comes from a file, never from the command line.
- The lint runs on every title, body, and comment, before any request. Nothing turns it off.
- The prose lint stays a call to `tools/vale/lint-prose.sh`. Vale isn't Go.
- The tool line on stderr stays, as `forgejo: tool=api`.

## Costs and risks

| Risk | Note |
|---|---|
| The repo has no Go code | It needs a `go.mod`, a CI job, and a row in the quality gate table |
| Consuming projects symlink scripts from a submodule | The shims fetch a pinned binary. See [Distribution](#distribution) |
| Auth | `fj` and `tea` hold the logins today. The app must read `~/.netrc` and the `tea` config, or take a token variable |
| Callers parse the output | A golden test for each command must prove the output is byte-equal to the old output |
| `watch-pr.sh` and `notify-on-failure.sh` do long polling | Port them last. They need care with time and signals |

## Distribution

The user decided on 2026-10-08: CI builds the binaries. No machine needs Go. A `go run` shim
and committed binaries are out.

| Piece | Rule |
|---|---|
| Build | A Forgejo Actions job cross-builds a static binary for `darwin` and `linux`, on `arm64` and `amd64`. It runs on every tag |
| Publish | The job attaches the four binaries and a `SHA256SUMS` file to a Forgejo release |
| Pin | The repo holds a `tools/forgejo/VERSION` file. A submodule bump moves the pin, so the binary always matches the shims |
| Fetch | The shim checks `~/.cache/agent-standards/forgejo/<version>/`. When the binary is missing, it downloads the one for the host OS and CPU |
| Verify | The shim compares the download with `SHA256SUMS` before it runs it. A mismatch exits 69 and runs nothing |
| Offline | A cached binary runs with no network. A first run with no network exits 69 and says why |

The release page of a private repo needs a token. The shim reads the same `~/.netrc` login
that the app uses.

## Phases

| Phase | Work | Done when |
|---|---|---|
| 1 | Core: config, auth, API client, output cleaner, lint hook, exit codes | `forgejo version` and `forgejo pr status` match the Bash output |
| 2 | Reads: `pr-list`, `issue-list`, `issue-view`, `issue-timeline`, `statuses`, `ci-*`, `runners`, `protection` | A golden test passes for each |
| 3 | Writes: `pr`, `issue`, `comment`, `label`, `milestone`, `time`, `stopwatch`, `secret`, `workflow` | A test proves that a lint finding sends nothing |
| 4 | Each `forgejo-*.sh` becomes a one-line shim that calls the binary | No skill changes. Every old test still passes |
| 5 | `watch-pr` and `notify-on-failure` | The old test files pass on the Go code |
| 6 | Delete the shims and the Bash tests. Update the skills and [Forgejo-Scripts.md](../Topics/Forgejo-Scripts.md) | Nothing names a `.sh` script |

Each phase is its own pull request. Phase 4 keeps the old names alive, so a consuming project
never breaks between two phases.

## Open questions

1. Pick a home for the Go code: `tools/forgejo/` next to the shims, or a new `tools/forgejo-go/`.
2. Decide on auth: read the `fj` and `tea` logins, or only `~/.netrc` and a token variable.
3. Decide on the phase split. Phases 2 and 3 could merge.
4. Decide when a release happens: every tag, or only a tag of the Go code.
