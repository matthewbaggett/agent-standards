---
name: dead-code
description: Find dead code in a PHP or Go project, including the dead code a baseline hides. Sort each finding into delete, keep with a reason, or false positive. In fix mode, delete the confirmed dead code on a branch and make the baseline smaller
argument-hint: "[report|fix]  report (the default) only reads. fix deletes the confirmed dead code on a branch"
allowed-tools: Bash(git *), Bash(vcs *), Bash(forgejo-*), Bash(bin/forgejo-*), Bash(tools/forgejo/*), Bash(composer *), Bash(docker *), Bash(go *), Bash(vendor/bin/*), Bash(bin/deadcode-gate.sh *), Read, Grep, Glob, Edit
---

Find the dead code in this project, and decide what to do with each finding. The gates in
[languages/php/CLAUDE.md](../../languages/php/CLAUDE.md#quality-gate-dead-code) and
[languages/go/CLAUDE.md](../../languages/go/CLAUDE.md#quality-gate-dead-code) block new dead
code on each change. They cannot make the old dead code in a baseline go away. This skill does
that work. It also gives the judgement that a gate cannot give, because a dead-code tool is
sometimes wrong.

| Mode | What it does |
|---|---|
| `report` (the default) | Reads only. Lists each finding and its group. Changes no file |
| `fix` | Deletes the confirmed dead code on a branch, makes the baseline smaller, and opens a pull request |

**This skill needs the project's own quality gate** to prove a deletion in `fix` mode. See
[README.md § Requirements on the consuming
project](https://git.grey.ooo/Grey.ooo/agent-standards#requirements-on-the-consuming-project).
Add whatever the gate needs to the `allowed-tools` line at the top of this file.

---

## Phase 1: Find the languages

| File | Language | Tools |
|---|---|---|
| `composer.json` | PHP | PHPStan with `shipmonk/dead-code-detector`, and `shipmonk/composer-dependency-analyser` |
| `go.mod` | Go | `golangci-lint` with `unused`, and `bin/deadcode-gate.sh` |

A project can have both. Run the phases below for each language.

A tool that is not installed is a finding too. Report that the gate is missing, and give the
setup step from the language file. Do not install it in `report` mode.

## Phase 2: Collect every finding, with the baselined ones

A gate shows only new dead code. This phase also reads the baseline, because the baseline holds
the old dead code that this skill exists to remove.

**PHP.** Run PHPStan, and read the baseline:

```bash
vendor/bin/phpstan analyse --no-progress --error-format=json
grep -n -B3 "identifier: shipmonk\.dead" phpstan-baseline.neon
vendor/bin/composer-dependency-analyser
```

Each baseline entry with a `shipmonk.dead*` identifier is one old finding. Keep its path and
its message.

**Go.** Run both tools, and read the baseline:

```bash
docker run --rm -v "$PWD":/app -w /app golangci/golangci-lint:v2.14.0 golangci-lint run --enable-only unused,unparam,wastedassign,ineffassign ./...
docker run --rm -v "$PWD":/work -w /work golang:1.27 bin/deadcode-gate.sh
cat deadcode.baseline
go mod tidy -diff
```

Each `deadcode.baseline` line is one old finding. A line with a `# <reason>` has a known reason
to stay. Check that the reason is still true. Do not take it on trust.

## Phase 3: Sort each finding into a group

A dead-code tool reports what it cannot prove live. That is not the same as dead. Check each
finding before you put it in a group:

| Language | Check |
|---|---|
| PHP | `grep` the method or property name in `templates/`, `config/`, and every YAML, XML, and Twig file. Look for a string callable, `__call`, and `[$this, 'name']` |
| Go | Run `go run golang.org/x/tools/cmd/deadcode@v0.50.0 -whylive=<import path>.<function> ./...`. Look for `//go:linkname`, a build tag, and a `reflect` call |
| Both | Look for a caller in another repo, if the code is a public API |

Then put each finding in one group:

| Group | Test | Action |
|---|---|---|
| Delete | No check found a caller | Delete it in `fix` mode |
| Keep, with a reason | A real caller exists, but no tool can see it | PHP: add `@api`, or write a usage provider. Go: add `# <reason>` to the baseline line |
| False positive | A framework entry point that the tool does not know | Write a usage provider (PHP). File an issue on the tool if the case is common |

When a check cannot decide, the finding goes in the Keep group. Give it the reason
`unconfirmed`. A wrong deletion costs more than a dead method that stays.

## Phase 4: Act on the groups

**`report` mode stops here.** Go to [Output](#output).

**`fix` mode** works on a branch, through the [pull request
checklist](../../docs/Topics/VCS.md#the-pull-request-checklist). The project's working
agreement mode decides whether to ask before a commit or a push.

1. Make a branch: `vcs git branch create refactor/remove-dead-code`.
2. Delete the "Delete" group in small batches. One batch is one package or one directory. For
   PHP, `vendor/bin/phpstan analyse --error-format removeDeadCode` can do the deletion. Read its
   diff before you keep it.
3. After each batch, run the project's quality gate. A test that fails shows a caller that
   Phase 3 missed. Put that finding back, and move it to the Keep group.
4. Add the reasons for the "Keep" group: `@api`, a usage provider, or a `# <reason>`.
5. Make the baseline smaller:

   ```bash
   vendor/bin/phpstan analyse --generate-baseline   # PHP
   bin/deadcode-gate.sh --update                    # Go
   ```

   The new baseline must be smaller than the old one, or the same size. A baseline that gets
   bigger means that the branch added dead code. Find it and fix it.
6. Commit one batch in each commit. Open the pull request with `vcs pr create
   '<title>' --base main --body-file <file>`. State each deleted item in the body, so a
   reviewer can find it. The command lints the text first. See
   [Forgejo-Scripts.md](../../docs/Topics/Vcs-Binary.md#run-it-directly).

## Output

Open with the counts: how many findings, and how many in each group. Then a table with one row
for each finding. Give its path, its name, its group, and the check that decided the group.

| Path | Name | Group | Why |
|---|---|---|---|
| `src/Report/Builder.php` | `Builder::legacyExport` | Delete | No caller in `src/`, `templates/`, or `config/` |
| `internal/plugin` | `Register` | Keep | `reflect` call in `internal/loader/load.go` |

In `fix` mode, add the baseline size before and after, and a link to the pull request. A pass
that finds nothing says so in one line.
