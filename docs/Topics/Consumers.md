# Consumers: The registry and the sweep

A consumer is a repo that imports agent-standards as a submodule. This page describes how to
list the consumers, and how to check that each one is current and fully installed.

## The registry

`docs/consumers/registry.tsv` lists each consumer. `tools/consumers/consumers-scan.sh` writes it.

| Column | Holds |
|---|---|
| `repo` | `owner/name` |
| `branch` | The default branch |
| `archived` | `true` or `false` |
| `path` | The submodule path, from `.gitmodules` |
| `first_seen` | The date of the first scan that found the repo |
| `status` | `active`, or `gone` when a later scan finds no submodule |

A repo is a consumer when its default branch has a `.gitmodules` entry that names
`agent-standards`. The scan reads each repo that its token can see. Run it with a token that
sees the private repos. A scan never removes a row. It marks a lost repo `gone`, and a person
decides.

```bash
TEA_LOGIN=<login> tools/consumers/consumers-scan.sh
```

## The sweep

`tools/consumers/consumers-sweep.sh` reads the registry. It checks each active, unarchived
consumer through the API. It clones nothing and changes nothing.

| Column | Meaning |
|---|---|
| `pin` | The gitlink commit of the submodule |
| `behind` | The commits between the pin and the default branch of agent-standards |
| `stamp` | `ok` when `.claude/agent-standards.stamp` equals the pin. Else `stale` or `missing` |
| `hooks` | The count of expected `.claude/hooks` entries that are not a symlink |
| `wiring` | `ok` when `.claude/check-wiring.sh` and `.claude/settings.json` both exist |
| `restamp` | `ok` when `.github/workflows/restamp-agent-standards.yml` equals the template. Else `missing` or `stale`. `n/a` when the consumer has no workflow folder |
| `ci` | `ok` when a workflow checks out with `submodules: true` and runs `check-wiring.sh --ci`. Else `no-submodules`, `no-step`, or `none`. `n/a` when the consumer has no workflow besides the restamp one |
| `verdict` | `ok`, `behind`, `incomplete`, or `unreadable`. `incomplete` wins over `behind`. A `restamp` or `ci` fault is `incomplete`. `unreadable` means that the token cannot read the consumer's branch. Each other column of that row is `?`, and `own` is `0` |
| `own` | The count of paths that `.claude/own-copies` lists. `0` when the file is absent. It never changes the `verdict` |

The script exits 1 when any consumer is not `ok`. The flag `--ci-gaps` prints only the rows with a
`restamp` or `ci` fault and the `unreadable` rows, and exits 1 only for those. The hourly checklist
uses it.

```bash
TEA_LOGIN=<login> tools/consumers/consumers-sweep.sh
```

### Review the own copies

An own copy is a path that a consumer lists in `.claude/own-copies`. The installer leaves it alone.
A consumer with an own copy no longer follows the shared file, so a person reviews it. The sweep
reads the list through the API, as it reads each other file. Only active, unarchived consumers
count. The `own` column shows the count. The flag `--own-copies` adds a second table after the
first, with the header `repo`, `path`, and `reason`. It has one row for each listed path.

```bash
TEA_LOGIN=<login> tools/consumers/consumers-sweep.sh --own-copies
```

For each row, decide one of these:

| Decision | Action |
|---|---|
| The reason still holds | Keep the entry |
| The shared file now does the job | Replace the copy with the symlink. Take the path off the list |
| The change helps every consumer | Move it into agent-standards through a pull request |

## The canary

`tools/consumers/consumers-canary.sh` checks if a commit breaks a consumer.
The `consumer-canary` job of `ci.yml` runs it on each pull request and each push to `main`. It
tests three active consumers, so a wiring fault shows in this repo's own pipeline. Before this
job, each consumer pipeline found the fault after a release.

For each picked consumer, the script does these steps:

1. It clones the consumer. It reads the consumer's gitlink to find the current pin.
2. It runs both checks at the current pin. This is the baseline.
3. It puts the commit under test at `.claude/agent-standards` as the new pin.
4. It runs `bin/install.sh`, as a real bump does.
5. It runs `hooks/check-wiring.sh --ci` and `bin/install.sh --check`.

The script reads the exit status and the stderr of each check. A non-zero exit is a failure. An
exit 0 with stderr output is a warning. The script names both.

| Verdict | Meaning | Fails the job |
|---|---|---|
| `ok` | Both checks pass, with no output on stderr | No |
| `warn` | Both checks pass, and one wrote to stderr | No |
| `breaks` | A check fails at the new pin, and passed at the current pin | Yes |
| `broken` | A check fails at both pins. The change is not to blame | No |
| `unknown` | A check fails, and the script could not test the current pin | Yes |
| `skipped` | The clone failed, for example on a fork PR with no token | No |

The commit hash sets the first row of the pick. Each commit tests different consumers, so the
script covers the whole registry over time. Run it by hand:

```bash
CONSUMER_TOKEN=<token> tools/consumers/consumers-canary.sh --count 3
CONSUMER_TOKEN=<token> tools/consumers/consumers-canary.sh --only Grey.ooo/Collar
```

The job needs the `GREYOOO_WRITE_PAT` secret to read private consumers. Without a token, a
private clone fails and the verdict is `skipped`.

## Fix a row

| Verdict | Fix, inside the consumer |
|---|---|
| `behind` | Bump the submodule to the latest commit. Run `.claude/agent-standards/bin/install.sh`. Commit the bump with the stamp. |
| `incomplete` | Run `.claude/agent-standards/bin/install.sh --check`. It names each difference. Run it without `--check` to fix them. |

### Give a consumer the restamp job

A pin bump leaves the stamp behind, and a consumer with no restamp job fails CI after each bump.
`tools/consumers/consumers-restamp-pr.sh --repo owner/name` reads the sweep row of one consumer.
By default it only plans: it prints the steps, and it writes nothing.

With `--open`, it writes the missing workflow files to the branch `fix/restamp-agent-standards`
through the Forgejo API. Then it opens one pull request with `vcs pr create`. It clones nothing
and runs no code of the consumer.

| Pull requests from that branch | What `--open` does |
|---|---|
| None, or a merged one | Opens a pull request |
| An open one | Prints its address and writes nothing |
| A closed one that nobody merged | Writes nothing. A person declined, so it stays declined |

The hourly run of this repo does this for each gap. `tools/consumers/consumers-repair.sh` reads
the findings and runs `--open` for each consumer. A person merges each pull request.

Before a merge, add the consumer to `local.restamp_repos` in `keys/restamp.tf` of
`Grey.ooo/Infrastructure`. Tofu then writes the secret `RESTAMP_TOKEN`, so CI runs on the restamp
commit. See [Session-Scripts.md](Session-Scripts.md#a-pin-bump-with-a-stale-stamp).

### Fetch the actions of the two workflows from a mirror

The two templates name each action in the short form, `uses: actions/checkout@v7`. A runner
fetches that form from its default actions address, which is often github.com. When the runner
can not reach github.com, each job stops before its first step.

A consumer that keeps mirrors of the actions on its own forge writes the address of that forge in
`.claude/actions-url`. The file holds one line. A blank line and a line that starts with `#` do not
count.

```text
https://git.grey.ooo
```

| Part | What it does with the address |
|---|---|
| `bin/render-workflow.sh` | Prints a template with `uses: https://git.grey.ooo/actions/checkout@v7` in place of each short form |
| `bin/install.sh` | Copies the rendered form, and reports a copy that differs from it as stale |
| `tools/consumers/consumers-sweep.sh` | Reads the file through the API, and compares the restamp job with the rendered form |

The address must be a plain https address: no query, no fragment. A bad address is a difference
that `bin/install.sh --check` reports. With no file, the copies match the templates byte for byte.
The mirror must hold each action at the tag that the template names. `templates/workflows/pr-body-rules.yml`
is a copy that a project makes by hand, so the installer does not render it.

The sweep is the cheap, remote half. `bin/install.sh --check` is the exact test, and it also reads
the `settings.json` keys. The hook list in the sweep mirrors the table at the top of
`bin/install.sh`. Update both when the installer gains a hook.

Pin lag is not always drift. See `/self-check` for the full wiring check of one consumer.

## What the pipeline wiring check fails on

A consumer runs `.claude/agent-standards/hooks/check-wiring.sh --ci` in its pipeline. The check
fails the job on a real fault only. A new standards release must not turn every consumer red.

| Finding | In `--ci` |
|---|---|
| The `.claude/agent-standards` submodule is empty | Fails |
| A symlink under `.claude/{commands,hooks,skills}` dangles | Fails |
| `CLAUDE.md` has no `@.claude/agent-standards/CLAUDE.md` import | Fails |
| `CLAUDE.md` has no quality-gate table | Fails |
| A stale stamp, a stale copy of `check-wiring.sh`, or other installer drift | Warns on stderr |
| The same drift, and the change moves the submodule pin | Fails |

The warn-only rows apply to a pipeline run, where `GITHUB_ACTIONS` is `true`. A local run of
`--ci`, such as the commit guard, still fails on drift.

The check finds the base of a pull request from `GITHUB_BASE_REF`. With no such variable, it uses
the first parent of a merge commit. With neither, the pin counts as unmoved. A pull request that
bumps the pin owes the install: run `.claude/agent-standards/bin/install.sh`, then commit `.claude/`
with the bump. `bin/install.sh --check` outside CI still exits 1 on any drift.
