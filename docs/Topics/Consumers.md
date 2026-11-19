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
| `restamp` | `ok` when `.github/workflows/restamp-agent-standards.yml` equals the template. Else `missing` or `stale`. `n/a` when the consumer has no workflow folder |
| `ci` | `ok` when a workflow checks out with `submodules: true` and runs `check-wiring.sh --ci`. Else `no-submodules`, `no-step`, or `none`. `n/a` when the consumer has no workflow besides the restamp one |
| `verdict` | `ok`, `behind`, or `incomplete`. `incomplete` wins over `behind`. A `restamp` or `ci` fault is `incomplete` |

The script exits 1 when any consumer isn't `ok`. The flag `--ci-gaps` prints only the rows with a
`restamp` or `ci` fault, and exits 1 only for those. The hourly checklist uses it.

```bash
TEA_LOGIN=<login> tools/consumers/consumers-sweep.sh
```

## Fix a row

| Verdict | Fix, inside the consumer |
|---|---|
| `behind` | Bump the submodule to the latest commit. Run `.claude/agent-standards/bin/install.sh`. Commit the bump with the stamp. |
| `incomplete` | Run `.claude/agent-standards/bin/install.sh --check`. It names each difference. Run it without `--check` to fix them. |

### Give a consumer the restamp job

A pin bump leaves the stamp behind, and a consumer with no restamp job fails CI after each bump.
`tools/consumers/consumers-restamp-pr.sh --repo owner/name` reads the sweep row of one consumer.
It prints the plan for one pull request that adds the missing parts. It only plans: it clones
nothing and opens nothing. Run the printed steps only after the owner agrees. The steps run
`bin/install.sh` in the consumer. The installer copies
`templates/workflows/restamp-agent-standards.yml` and
`templates/workflows/check-agent-standards-wiring.yml` when the consumer lacks them. The secret
`RESTAMP_TOKEN` is an org-level secret, so the consumer needs no setup. See
[Session-Scripts.md](Session-Scripts.md#a-pin-bump-with-a-stale-stamp).

The sweep is the cheap, remote half. `bin/install.sh --check` is the exact test, and it also reads
the `settings.json` keys. The hook list in the sweep mirrors the table at the top of
`bin/install.sh`. Update both when the installer gains a hook.

Pin lag isn't always drift. See `/self-check` for the full wiring check of one consumer.
