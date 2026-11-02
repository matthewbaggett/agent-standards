# Meta-project workteam: One session coordinates many repos

On 2026-10-26, one meta session coordinated about twelve repos for six hours. The repos sat in
three orgs on a self-hosted Forgejo. The user asked for the method in writing. This
page holds the reasoning, the roles, the rules, and the failure log. The working procedure is
the [`workteam` skill](../../skills/workteam/SKILL.md). Run it as `/loop 5m /workteam`.

## Why a meta session

A worker session lives in one repo. It sees one `CLAUDE.md`, one tracker, one build. A goal that
spans repos has no owner in that model. The meta session is that owner. It has no repo, so it
holds no repo's context. It holds the whole queue, the user's instructions, and the state of the
shared host.

| Without a meta session | With one |
|---|---|
| Each worker guesses what the others do | One session admits work and checks dependencies |
| The user relays between sessions | The meta session relays |
| Nobody owns the build host | The meta session pins and wakes it |
| A merge waits for the user | The meta session merges verified green PRs under a grant |

## The roles

```mermaid
flowchart TD
    U[User] -->|instructions, grant| M[Meta session, no repo]
    M -->|start_session, cwd in repo| W1[Worker: repo A]
    M -->|start_session, cwd in repo| W2[Worker: repo B]
    M -->|start_session| P[pr-patrol]
    W1 -->|PR| F[(Forgejo)]
    W2 -->|PR| F
    P -->|fixes| F
    M -->|merge, verify| F
    M -->|pin, wake| H[Build host]
    W1 --> H
    W2 --> H
```

| Role | Starts in | Merges | Notes |
|---|---|---|---|
| Meta | No repo | Green PRs, under a grant | Runs a 5-minute loop. Keeps the to-do list |
| Worker | Inside the target repo | Never | One task, one PR. The repo's hooks and tools apply |
| Patrol | Inside one repo | Never | Long-lived. Fixes red and conflicted PRs |
| Build host | Not a session | Not applicable | Suspends when idle. Pinned by a refcount |

**The worker starts inside the repo.** That's how the repo's `CLAUDE.md`, check-wiring hook, and
scripts load. A worker started elsewhere has none of them.

## The rules

The skill holds each rule as a table. This page gives the reason. The row ids point to the
[failure log](#failure-log).

| Rule | Reason | Row |
|---|---|---|
| Check the dependency before you assign | An issue waited on an unbuilt queue | N1 |
| Every CI job green on the live head, newest status only | A later push changes the head | N3 |
| Visual change needs commit-pinned image proof | Three UI PRs merged with none | N2 |
| Read the merge back and check the ancestor | A merge call lied | N4 |
| Verify a follow-up fix is in `main` | A human merged before the fix landed | N5 |
| Retrigger CI with an empty commit | No rerun API | N6 |
| Keep a glossary | One word named three repos | N7 |
| Repair wiring first, in a chore PR | A dangling symlink blocked every Bash call | N8 |
| Stop at a classifier denial and ask | A workaround is the fault | N9, N10 |
| Pin the host while any loop runs | The host suspended and killed sessions | N11 |
| Ask before the first wake or pin | A wake is the user's call | N12 |
| Batch owner questions | One round beats many pings | N13 |

## Admission

An issue starts when it has no `needs-owner` label, no unmerged dependency, no live claim, and
no file overlap with a live worker. A build slot must be free.

| Limit | Value | Reason |
|---|---|---|
| Concurrent builds | 3 by default | The host and the laptop have a ceiling |
| Docker cargo builds for one session | 1 | A second competes for the same cores |
| Docker builds on the laptop | 2 at most | Three or more overloaded it |
| Preferred host | The remote build host | It has more cores than the laptop |

## The merge gate

Merge only when all seven rows hold on the live head. The skill lists them. After the merge,
read the PR back, check `git merge-base --is-ancestor <head> origin/main`, and check that the
issue closed. A merge call proves nothing until the read-back agrees.

## The build host

A host that suspends when idle kills every session and job on it. The `cc-pin` helper counts
holds.

| Command | Does |
|---|---|
| `cc-pin hold <name>` | Adds a named hold. One hold for each session |
| `cc-pin release <name>` | Removes it |
| `cc-pin touch <name>` | Renews the time limit |
| `cc-pin list` | Lists live holds |

A marker file exists while any hold is live. The host's idle check reads that file. The meta
session keeps its hold while any long-lived loop exists.

**Detect a suspension.** SSH fails with `port 65535`. Or a session shows `isRunning` with a
stale `lastActivityAt`. Wake the host with the wake script. Then nudge each stalled
session.

**Permission.** The first wake or pin needs the user's say-so. A standing instruction such as
"use it as much as possible" covers later ones. Installing a binary needs the user's OK. `vale`
went in checksum-verified, into `~/.local/bin`.

**Design for the classifier.** The helper avoids `rm` on a variable path. It writes a holds file,
moves it with `mv`, and runs `rm` on a literal path.

## Decisions and the to-do list

The meta session keeps one task list. It holds every user instruction across sessions and
repos, each as `done`, `pending`, or `blocked on owner`. The user's decisions go to memory or
docs at once. Owner questions go out in one `AskUserQuestion` round. A review finding never goes
to the tracker before the user sees it.

## Failure log

Each row is one incident from the run of 2026-10-26. The skill's rules came from these.

| Id | What happened | Cause | Rule now |
|---|---|---|---|
| N1 | A worker got issue 44. It needed the queue of issue 29, which didn't exist. The worker stopped | Admission read the title, not the dependency | Check the dependency before you assign |
| N2 | Three UI PRs merged with no image proof. The user caught it | The gate had no visual row | Row 6: real images, commit-pinned links |
| N3 | A status read showed an old row as the result | An old `failure` sat under a newer `success`, or the reverse | Newest row per context, on the live head |
| N4 | A "merge when checks succeed" call returned `merged: true`, and nothing merged | The call reported intent as fact | Read the PR back. Check the ancestor. Check the issue closed |
| N5 | A human merged a PR before the worker's follow-up commits landed. The fixes stayed on the branch | The merge came before the last push | Verify each fix commit is in `main`. Open a follow-up PR |
| N6 | A red job needed a re-run. The rerun API answered 404 | This Forgejo has no rerun endpoint | Push an empty commit. Read the failing job to tell a flake from a regression |
| N7 | The word "launcher" meant the greeter, an Android TV launcher repo, and a game launcher. An hour went to the wrong one | No glossary | Keep a glossary. Ask which repo before you build |
| N8 | A fresh worktree had dangling symlinks. The PreToolUse wiring hook blocked every Bash call. Workers stalled until the user approved a fix | Install had run in the main checkout only | Run `check-wiring.sh`, then `install.sh`. Keep `.claude/` out of feature commits. One chore PR for each repo |
| N9 | The classifier denied a filing in another repo and a repo rename through the API | Cross-repo writes need the user | Stop. Say what and why. Ask |
| N10 | The classifier blocked `docker kill` and `rm` with a variable path | The path could expand to anything | Never route around it. Use a holds file, `mv`, and a literal-path `rm` |
| N11 | The build host suspended while idle and killed every session and job on it | Nothing held it awake | Refcounted pin. Keep the meta hold while any loop runs |
| N12 | A wake or pin without the user's say-so | The first use is the user's call | Ask the first time. A standing instruction covers later ones |
| N13 | Owner questions arrived one by one | No batching | One `AskUserQuestion` round. Mark `needs-owner` as a blocker |

## Open gaps

| Gap | Effect |
|---|---|
| `forgejo-pr.sh merge` has no `--head` flag | The gate can't pass `head_commit_id`. The skill re-reads the head right before the call instead |
| `cc-pin` isn't in this repo | The skill names the helper. A project supplies it |
| The wake script and the `cc-pin` marker path are per-host | Each deployment states them in its own docs |
