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
| `hooks` | The count of expected `.claude/hooks` entries that aren't a symlink |
| `wiring` | `ok` when `.claude/check-wiring.sh` and `.claude/settings.json` both exist |
| `verdict` | `ok`, `behind`, or `incomplete`. `incomplete` wins over `behind` |

The script exits 1 when any consumer isn't `ok`.

```bash
TEA_LOGIN=<login> tools/consumers/consumers-sweep.sh
```

## Fix a row

| Verdict | Fix, inside the consumer |
|---|---|
| `behind` | Bump the submodule to the latest commit. Run `.claude/agent-standards/bin/install.sh`. Commit the bump with the stamp. |
| `incomplete` | Run `.claude/agent-standards/bin/install.sh --check`. It names each difference. Run it without `--check` to fix them. |

The sweep is the cheap, remote half. `bin/install.sh --check` is the exact test, and it also reads
the `settings.json` keys. The hook list in the sweep mirrors the table at the top of
`bin/install.sh`. Update both when the installer gains a hook.

Pin lag isn't always drift. See `/self-check` for the full wiring check of one consumer.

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
