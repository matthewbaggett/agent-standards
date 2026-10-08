# The agent-tools program

`agent-tools` is one compiled program for the tooling of this repo. It replaces the loose scripts one
group at a time. The [plan](https://git.grey.ooo/Grey.ooo/agent-standards/pulls/277) holds the whole design. This folder
holds phase 0: the prose lint.

## What exists

| Command | Does |
|---|---|
| `agent-tools lint [file \| - \| text]` | Lints Markdown with the ASD-STE100 rules. It reads a file, stdin, or the text of the argument |
| `agent-tools version` | Prints the version |

The lint prints each finding as `line N: message`, with the matched text on the next line. It exits 0
when the text is clean, 65 when it finds a problem, 64 on a usage error, and 69 when it can't run.
This is the output of `tools/vale/lint-prose.sh`. The exit code for a finding is 65 here, not 1.

## How the lint works

It doesn't call Vale. It reads the same YAML rule files that Vale reads, from `tools/vale/styles/`,
and runs them in process. `go:embed` puts the rule files in the binary. A change to a
rule needs a new build and no change to the Go code.

| Part | File | Job |
|---|---|---|
| Loader | `pkg/prose/rule.go` | Reads each rule file. A rule of an unknown kind, or with an unknown key, is an error |
| Scoper | `pkg/prose/scope.go`, `htmlblock.go` | Reads Markdown with `goldmark`. It makes a block of prose for each paragraph, heading, list item, quote, table cell, and front matter value. Each rune keeps its line and column |
| Checkers | `existence.go`, `substitution.go`, `occurrence.go`, `capitalization.go`, `conditional.go`, `metric.go` | One for each of the six rule kinds that the rule files use |

The Go module root is `tools/`, not this folder. The rule files must sit inside the module for
`go:embed` to reach them.

## Test it

```bash
cd tools
go test -short ./...        # unit tests, with no Vale
REQUIRE_VALE=1 go test ./... # also the oracle test: needs Vale 3.21 on PATH
```

The oracle test runs real Vale and the Go linter on the same corpus. It compares the rule, the line,
the matched text, and the message of each finding. A second test compares the counts that the
readability scores read. The corpus is the Markdown of this repo, plus the files of
`pkg/prose/testdata/`. Point it at other text with `ORACLE_DIR=<folder>`, `ORACLE_FILES=<a,b>`,
`ORACLE_STRIDE=<n>`, and `ORACLE_LIMIT=<n>`. `ORACLE_RULE=<name>` shows only the differences of one rule.

## Known differences from the old lint

On the corpus of this repo the two agree, except for the eight findings in `knownDifferences` in
`oracle_test.go`. On 863 Markdown files of Go module docs, the two agree on about 98 findings in
100. The rest have three causes.

| Cause | Detail |
|---|---|
| Vale drops a finding | Vale finds a match in the text, then looks for it in the source. Some shapes of markup around the match make that search fail, and Vale drops the finding. Examples: a question mark that ends a strong span, and a match that crosses a line break in a list item. The Go linter keeps the finding |
| Vale places a finding on a wrong line | When a text occurs twice, Vale can report the later place. The Go linter reports the true place |
| Readability counts | The counts match on 98 files in 100. The rest differ by a few words, for example around footnotes and inline HTML |

On the corpus of this repo, the Go linter never finds less than Vale.
