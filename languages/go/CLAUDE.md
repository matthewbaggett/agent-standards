<!--
  Grey.ooo shared agent-standards: Go rules and known traps.
  Import only from Go projects: @.claude/agent-standards/languages/go/CLAUDE.md
  Add only facts you confirmed in two or more repos. A quirk of one project belongs in that
  project's own docs/Topics/, not here.
-->

## Standing priorities for agents on this language

- **The latest stable versions.** Use the current stable Go release, and the current stable
  version of each module. When you touch a `go.mod`, name a `go` line that's behind.
- **Static checks with `golangci-lint` v2.** A new finding from a change blocks that change.
- **No new dead code.** A change that leaves a function with no caller blocks that change. See
  [Quality gate: Dead code](#quality-gate-dead-code).

## Quality gate: `golangci-lint`

Use `golangci-lint` v2 with `default: standard`. That set holds `errcheck`, `govet`,
`ineffassign`, `staticcheck`, and `unused`. Add the linters below for dead code. A project adds
more on top, as it needs:

```yaml
version: "2"

linters:
  default: standard
  enable:
    - unparam       # A parameter that every caller sets to the same value, or that nothing reads
    - wastedassign  # A value that the code writes, then overwrites before it reads it
```

Run it through Docker, so the host needs no install. See [Tooling.md](../../docs/Topics/Tooling.md):

```bash
docker run --rm -v "$PWD":/app -w /app golangci/golangci-lint:v2.14.0 golangci-lint run ./...
```

## Quality gate: Dead code

Two tools find dead Go code. Each one finds a different kind, so run both:

| Tool | Scope | What it finds |
|---|---|---|
| `unused`, in `golangci-lint` | One package at a time | An unexported function, type, field, or constant that its package never uses |
| [`deadcode`](https://pkg.go.dev/golang.org/x/tools/cmd/deadcode) | The whole program | Any function, exported or not, that no `main` package can reach |

`unused` can't see across packages. An exported function that no package calls passes it.
`deadcode` finds that function, because it starts from each `main` and follows every call.
`deadcode` needs a `main` package, so it suits an application. A library has no `main`, so it
runs `unused` only.

**This repo holds the gate script, so a project doesn't write its own:**
[`bin/deadcode-gate.sh`](bin/deadcode-gate.sh). `deadcode` exits 0 when it finds dead code, so
it can't gate a build on its own. The script compares the findings with a baseline file,
`deadcode.baseline`. It fails on two things:

| Result | What to do |
|---|---|
| A function that the baseline doesn't list | Delete it, or make it reachable |
| A baseline entry that `deadcode` no longer reports | Run `bin/deadcode-gate.sh --update`, then commit the baseline |

So the baseline only gets smaller. A project with no dead code keeps an empty baseline. Wire
the script in the same way as the shared slash commands:

```bash
mkdir -p bin
ln -s ../.claude/agent-standards/languages/go/bin/deadcode-gate.sh bin/deadcode-gate.sh
bin/deadcode-gate.sh --update   # Write the first baseline, then commit deadcode.baseline
```

It needs `bash` and `go`, so run it in the full `golang` image, not in `golang:*-alpine`:

```bash
docker run --rm -v "$PWD":/work -w /work golang:1.27 bin/deadcode-gate.sh
```

| Variable | What it sets |
|---|---|
| `DEADCODE_BASELINE` | The baseline file. Default `deadcode.baseline` |
| `DEADCODE_VERSION` | The `golang.org/x/tools` version. Default `v0.50.0` |

Pass `deadcode` flags after the script name. `-test` counts test binaries as roots, so a
function that only a test calls is no longer dead. Leave it off by default. Code that only a
test calls is dead in production.

### When `deadcode` is wrong

`deadcode` reports what it can't prove live. These cases look dead to it, but aren't:

| Case | Fix |
|---|---|
| A `//go:linkname` target | Keep the function in the baseline, with a reason |
| A function that only one `GOOS` or `GOARCH` calls | Run the gate once for each target the project ships. Set `GOOS` for each run. A target that needs cgo, such as `darwin`, runs only on a host of that OS |
| A function that only reflection calls | Keep it in the baseline, with a reason that names the caller |

Check a doubt with `-whylive`. It prints the call path from `main`, or it says that the
function is dead:

```bash
go run golang.org/x/tools/cmd/deadcode@v0.50.0 -whylive=<import path>.<function> ./...
```

To give a reason, end the baseline line with `# <reason>`. The script skips the reason when it
compares. `--update` keeps it:

```text
example.com/app/internal/plugin Register  # Called by reflection in internal/loader
```

## Unused modules

`go mod tidy -diff` prints the change that `go mod tidy` would make, and exits non-zero when
there is one. Add it to the gate. It catches a module that no package imports any more.
