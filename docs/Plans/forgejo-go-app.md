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
- The prose lint rules stay the YAML files of `tools/vale/styles/`. The app runs them in
  process. See [Prose lint without Vale](#in-process-prose-lint).
- The tool line on stderr stays, as `forgejo: tool=api`.

## Command map

One binary, named `forgejo`. The first word is the noun. The second word is the verb. A
script of today becomes a verb group, so the pack keeps its shape.

| Script of today | Command | Kind |
|---|---|---|
| `forgejo-pr-status.sh` | `forgejo pr status <n>` | Read |
| `forgejo-pr-list.sh` | `forgejo pr list` | Read |
| `forgejo-pr.sh` | `forgejo pr create\|edit\|ready\|draft\|close\|merge\|comment` | Write |
| `forgejo-issue-list.sh`, `-new`, `-view`, `-timeline` | `forgejo issue list\|new\|view\|timeline` | Read |
| `forgejo-issue.sh` | `forgejo issue create\|edit\|label\|close\|comment` | Write |
| `forgejo-comment.sh` | `forgejo comment list\|edit\|delete` | Read and write |
| `forgejo-label.sh`, `forgejo-milestone.sh` | `forgejo label ...`, `forgejo milestone ...` | Read and write |
| `forgejo-time.sh`, `forgejo-stopwatch.sh` | `forgejo time ...`, `forgejo stopwatch list` | Read and write |
| `forgejo-statuses.sh` | `forgejo statuses <sha>` | Read |
| `forgejo-ci-runs.sh`, `-jobs`, `-failed`, `-log` | `forgejo ci runs\|jobs\|failed\|log` | Read |
| `forgejo-workflow.sh` | `forgejo workflow dispatch` | Write |
| `forgejo-protection.sh`, `forgejo-runners.sh`, `forgejo-secret.sh` | `forgejo protection`, `forgejo runners`, `forgejo secret ...` | Read and write |
| `watch-pr.sh` | `forgejo pr watch <n>` | Read, long poll |
| `notify-on-failure.sh` | `forgejo pr notify` | Read, long poll |

Every old name stays as a one-line shim until phase 6. See [Phases](#phases).

## Layout

```text
tools/forgejo/
  go.mod
  cmd/forgejo/main.go        argument parsing and exit codes
  internal/api/              the HTTP client, auth, paging, and error text
  internal/cmd/<noun>/       one package for each noun
  internal/out/              tab-separated output and the cleaner
  internal/prose/            the in-process linter
  internal/testserver/       a fake Forgejo server for tests
  forgejo-*.sh               the shims, until phase 6
```

| Rule | Why |
|---|---|
| A write command takes text only through `internal/api.Send` | `Send` lints, then sends. A command can't skip the lint |
| A read command returns rows. `internal/out` prints them | One place owns the tab format |
| A command never calls `os.Exit` | `main` maps an error to an exit code. A test can read the error |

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

## In-process prose lint

Today every write calls `tools/vale/lint-prose.sh`. That script needs `vale`, `jq`, and a
temp file. The goal: the binary lints the text itself, with the same rules.

### What the source shows

| Finding | Source |
|---|---|
| Vale is Go and MIT-licensed | `github.com/vale-cli/vale/v3` |
| The app can't import it | All the code sits under `internal/`. Go refuses an import of that |
| The rules are data | 58 YAML files in `tools/vale/styles/` |
| Only six rule kinds occur | `existence` (37), `substitution` (9), `metric` (7), `occurrence` (1), `capitalization` (1), `conditional` (1) |
| Vale needs three libraries | `goldmark` for Markdown, `jdkato/prose` for sentences and syllables, and `regexp2` for lookaround |
| The rules use lookaround | 41 patterns use `(?!`, `(?<!`, `(?=`, or `(?<=`. Go's `regexp` can't run them. `regexp2` can |

### Options

| Option | Verdict |
|---|---|
| Fork Vale into this repo | Rejected. About 22,000 lines of code, and most serve features this repo doesn't use: spelling, scripts, sequences. The six checkers the rules need fill 1,516 lines |
| Run Vale as WebAssembly | Rejected. It still ships Vale, and the build is hard |
| Drop the rules the port can't match | Rejected. Zero tolerance is the point of the lint |
| **Run the same YAML in a small Go engine** | **Chosen.** One rule source. No second copy of a rule |

### Design

The package `internal/prose` has four parts.

| Part | Job |
|---|---|
| Loader | Reads the YAML. `go:embed` puts `tools/vale/styles/` and the `vale.ini` settings in the binary, so a rule change needs a new build, never a code change |
| Scoper | Turns Markdown into scoped text with `goldmark`. It skips code spans and fenced code. It marks headings, so heading rules read headings only |
| Checkers | One small checker for each of the six rule kinds. Each takes a rule and a text. Each returns findings with a line, a message, and a match |
| Metrics | Counts sentences, words, and syllables. Computes the seven readability scores over the whole text |

The checkers are the cheap part. A rule file already says what to match, what to print, and
how severe it is. Most of the work sits in the scoper, because Vale's sentence and scope rules
decide which text a rule sees.

The output keeps the format of `lint-prose.sh`: `line N: message`, a match line, a total,
exit 65 on a finding.

### Keeping it honest: Vale as the oracle

The port must give the same answer as Vale. A test proves it.

1. A corpus of text holds every doc in `docs/`, recent PR bodies and comments from the
   tracker, and hand-written cases for each rule.
2. A CI job runs real Vale, pinned to one version, over the corpus. It saves the findings.
3. `go test` runs the Go linter over the same corpus. It compares the findings: rule name,
   line, and match.
4. Any difference fails the build.

Vale stays a CI and developer tool. It's never a runtime need. The pre-push hook and the
`lint-prose-quality.php` repo lint keep using Vale for now.

### Limits

- The engine reads only the six rule kinds. A rule file of any other kind makes the loader
  fail, and the build fails with it. It never skips a rule without a sound.
- Sentence splitting and syllable counts can differ at the edge. The corpus test finds those.
  A metric rule that the test can't match gets a fixed fallback: the port rounds the same way
  Vale does, or the rule moves to a threshold with room.
- The PHP linter does diff scoping, code-comment masking, and a baseline. The port doesn't
  copy those. They serve repo files. The app lints only the text it sends.

## Phases

| Phase | Work | Done when |
|---|---|---|
| 0 | The linter: `internal/prose`, and a `forgejo lint <file>` command. The CI job that runs Vale on the corpus | The corpus test shows no difference from Vale |
| 1 | Core: config, auth, API client, output cleaner, lint hook, exit codes | `forgejo version` and `forgejo pr status` match the Bash output |
| 2 | Reads: `pr-list`, `issue-list`, `issue-view`, `issue-timeline`, `statuses`, `ci-*`, `runners`, `protection` | A golden test passes for each |
| 3 | Writes: `pr`, `issue`, `comment`, `label`, `milestone`, `time`, `stopwatch`, `secret`, `workflow` | A test proves that a lint finding sends nothing |
| 4 | Each `forgejo-*.sh` becomes a one-line shim that calls the binary | No skill changes. Every old test still passes |
| 5 | `watch-pr` and `notify-on-failure` | The old test files pass on the Go code |
| 6 | Delete the shims and the Bash tests. Update the skills and [Forgejo-Scripts.md](../Topics/Forgejo-Scripts.md) | Nothing names a `.sh` script |

Each phase is its own pull request. Phase 0 comes first, because the lint is the riskiest
part. If the port can't match Vale, the rest of the plan can still use `lint-prose.sh` from
Go with `os/exec`. Phase 4 keeps the old names alive, so a consuming project never breaks
between two phases.

## Test plan

| Layer | Tool | Proves |
|---|---|---|
| Unit | `go test` | Each parser, each row printer, each exit code |
| Fake server | `httptest` in `internal/testserver` | Each command sends the right request and prints the right rows. A lint finding sends nothing |
| Golden | Saved output of the Bash script, for the same fake answers | The new output is byte-equal to the old output |
| Lint oracle | Real Vale in CI | The Go linter finds what Vale finds |
| Live | One read-only run on `git.grey.ooo`, by hand | The fake server matches the real one |

The old `*.test.sh` files keep running on the shims through phase 5. They're the
safety net for the golden tests.

## Open questions

1. Pick a home for the Go code: `tools/forgejo/` next to the shims, or a new `tools/forgejo-go/`.
2. Decide on auth: read the `fj` and `tea` logins, or only `~/.netrc` and a token variable.
3. Decide on the phase split. Phases 2 and 3 could merge.
4. Decide when a release happens: every tag, or only a tag of the Go code.
5. Decide if the PHP repo lint should use the Go linter later. That drops Vale as a developer tool too.
