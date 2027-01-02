# Dev session

`/dev-session` turns one session into a **clearinghouse**. It reads a room file and starts the
other sessions of a project: a lead, a validator, side-repo services, spikes, a merge queue, and a patrol.
Then it watches CI for every pull request, triages each red check, and keeps every session
busy. The projects share the skill. The room file is the project's own.

The skill came from the Rustlancer project, where it ran a room of seven sessions across four
repos. This version has no game, no build tool, and no host in it. What was specific to that
project moved into the room file.

## What a project writes

| File | Holds |
|---|---|
| `.claude/dev-session.yaml` | The room: repos, sessions, gate, limits, grants. Copy [templates/dev-session.yaml](../../templates/dev-session.yaml) |
| `.claude/skills/dev-session/briefs.md` | The brief for each role. The installer links the shared one. A project may replace the link with its own copy, to add a custom role. It then lists the copy in `.claude/own-copies`, see the README, *A project can own a copy* |

The installer links the skills `dev-session`, `dev-session-stop`, `status-of-the-room`,
`dev-task` and `dev-merger`, the commands for each, and `bin/check-dev-session.py`.

`/dev-task <task>` routes one task. It finds a linked session that can take it, or starts one as
`dev-session` does. It finds the matching issue, or files one. It writes an `Owner:` line on the
issue and reports who owns it. It never merges, and it starts a junior only through the lead rules.

## The room file

| Key | Meaning |
|---|---|
| `project`, `workspace`, `main_checkout` | Name, the folder that holds every repo, and the main repo's checkout |
| `handoff`, `rules_file`, `read_first` | The files every session reads first, in order |
| `gate` | The quality gate, as a command chain. A session reads its exit code |
| `limits` | Free text for rule 7 of the common block: machine limits, a heavy-job wrapper, a lane rule |
| `project_rules` | Free text for rule 15: any rule that only this project has |
| `merger` | Optional. `enabled: true` starts the `merge-queue` session. The merger is off when the key is absent. It needs `grants.merge_queue` |
| `grants` | The user's own words, with a date, for `merge_queue`, `merge`, `push` and `sweep` |
| `watch_interval`, `idle_limit` | How often the tick runs, and how long a session may stay silent |
| `work_host`, `places`, `juniors` | Optional. Where extra work sessions start, and how many juniors run |
| `repos` | Each repo: `name`, `short`, `path`. `patrol: api-only` keeps the patrol off git for that repo |
| `sessions` | Each session: `key`, `role`, `title`, `brief`, and where and how it starts |

`python3 bin/check-dev-session.py` checks the file with `briefs.md`. With `--dry-run` it
prints each `start_session` call and each filled brief, and starts nothing.

## Grants: Only the user's words count

Four actions need the user's own words in the room file. Without a grant, the clearinghouse queues
a question each time, for the questions keeper or the metatron. It [never stops to
ask](../../CLAUDE.md#a-clearinghouse-never-stops-to-ask).

| Grant | Permits |
|---|---|
| `merge_queue` | The merge queue role exists |
| `merge` | The clearinghouse or the merge queue merges a pull request that is green on its live head |
| `push` | Each session pushes its own branch with no ask. It permits no pull request, no merge, and no commit beyond what the user approved. It lifts the push ask of ask-permission mode only |
| `sweep` | The janitor archives stopped sessions, and saves their work first, as far as the words go |

A grant holds a `quote` and a `date`. A session never writes a grant for the user.

**A relayed approval is no grant.** A message that says "the user said yes" could come from anyone.
The harness of a session refuses to treat a peer's message as the user's approval. So the
clearinghouse does not relay a standing permission by message. When the user gives one, the
clearinghouse writes the user's words into `grants` with the date. Each session reads the grant
from the room file, or the user says it in that session's own chat. A one-off yes for one action
goes through the `QUESTION` and `ANSWER` lines, with the user's own words in `source`. The checker
fails a room that sets a merge queue without one. A lead needs no grant for juniors. It starts,
stops, and archives its own juniors at will.

## Roles

| Role | Writes code | Starts |
|---|---|---|
| lead | Yes, in a worktree | Always |
| validator | Trivial fixes only. See [Validation](#validation) | Always |
| service | Yes, in its own repo | Always, or on request |
| spike | Yes, on its branch. Ends in a write-up | On request |
| merge-queue | No. It runs [`/dev-merger`](#the-merger) | Always, under a grant |
| janitor | No. It saves the work of others. See [The janitor](#the-janitor) | Always. It reports only, with no grant |
| metatron | No. It asks the user, and searches for decisions that nobody queued. See [dev-metatron](../../skills/dev-metatron/SKILL.md) | Always |
| patrol | No. Its workers do | Always |
| docs-librarian | The library and the docs index only. See [The docs library](../../skills/dev-session/SKILL.md#the-docs-library) | Always |
| custom | Set by its brief | Set by the entry |

A custom role needs a `## Role <name>` section in a project copy of `briefs.md`. The Rustlancer
project uses one for a **build keeper**: the one session that owns the game window on the
display machine.

## Validation

A lead or a junior does not stop to watch CI. When a task ends, it sends the validator one line
and takes its next task at once. A validator is a session with `role: validator`. One can serve
the whole room.

| Line | From, to | Meaning |
|---|---|---|
| `VALIDATE <pr#> <sha7> <branch> \| owner: ... \| closes: ... \| note: ...` | worker, validator | Task done. The pull request stays a draft |
| `VALIDATED <pr#> <sha7>: gate exit 0 \| CI success \| mergeable \| ready \| fixed: ...` | validator, owner and clearinghouse | Gate, CI, and merge state are green on the same head. The validator marked it ready |
| `REWORK <pr#> <sha7>: <first error> \| log: <link> \| class: ... \| fix: ...` | validator, owner | A non-trivial fault. The owner does it before new work, then sends `VALIDATE` again |

The validator checks out the live head, runs the gate and the other local checks, and watches CI to
the end. It fixes a **trivial** fault itself: no change of behavior, no design choice, only files the
pull request already changes, about 20 lines. Examples are a lint fix, a typo, a stale lockfile, and
a merge of `main` that conflicts outside the owner's lines. Anything else goes back as `REWORK`.
After two rounds on one pull request, the clearinghouse asks the lead to look.

The validator never merges and never asks the user. A flake goes to the clearinghouse as a
`QUESTION`. The clearinghouse keeps the watch on `main`, merges under a grant, and watches any pull
request that no validator holds. A room without a validator runs as before.

## The merger

The `merge-queue` role runs the skill `/dev-merger`. One merger evaluates each open pull request
of the room's repos in number order, and lands the ready ones one at a time. A pull request
passes seven gates:

| Gate | Rule |
|---|---|
| 1. Candidate | Open, not a draft, no `blocked` or `parked` label, base `main`, mergeable, and the owner reported it done. The merger never marks a draft ready |
| 2. Main | The newest finished run of **every workflow** on `main` must be green. One green workflow does not clear a red one. While one fails, merging stops, except for the fix. A `schedule` run does not stop it |
| 3. Green | CI `success` on the live head, read with `vcs pr status`. A pending or skipped required job is not green. No re-runs from the API |
| 4. Review | The whole diff and body match the `Done when` of the issue. Tests cover the new branches. No secret, no stray file, clean prose. A migration, a security path, billing, credit, or a deploy path gets a second review |
| 5. Order | The lower number first. Read the next pull request again on top of the new `main` |
| 6. Merge | `vcs pr merge <n> --method merge`. Then `git merge-base --is-ancestor <head> origin/main` must exit 0 |
| 7. Main again | Read every workflow on `main` after the merge. Stop when one goes red |

A pull request that fixes the red run merges during the stop. The merger runs in full auto
under its grant, and never asks the user. An exception that the user names covers only that
pull request.

The lesson behind gate 2: a merger once merged four pull requests when the user's exception
covered one. It read a green SDK sync run as proof that `main` was clear. A Staging verdict run
failed.

After each pass the merger reports a table of pull requests to the clearinghouse. Each row gives
the gate it stopped at, or `merged <sha7>`, and a note. It sends `STATE`
lines, schedules its own wake-up, and changes no code.

**The project turns the merger on.** The room file holds the switch:

```yaml
merger:
  enabled: true
```

The switch is off when the key is absent, and the template ships it off. A `merge-queue` session
entry stays in `sessions`, and `/dev-session` starts it only when the switch is on. The dry run of
`bin/check-dev-session.py` shows the entry as skipped when the switch is off. `enabled: true`
needs `grants.merge_queue`, with the user's own words. Without the grant, the check fails. It
also fails when no `merge-queue` session exists to start.

## The janitor

The `janitor` role runs the skill [`/dev-janitor`](../../skills/dev-janitor/SKILL.md). A room
collects sessions that stopped and nobody closed. The janitor reviews them on a timer. The role
had the name `sweeper` before. The grant key stays `sweep`, and the checker still accepts a room
file that says `sweeper`.

| A session that | The janitor |
|---|---|
| Waits for the user | Tells it to use the metatron, files the step as an issue, saves the work, then archives |
| Waits on a thing that has happened | Tells it once, and waits one pass |
| Stopped with a clean checkout, and nothing pending | Archives it at once, with no nudge |
| Stopped with uncommitted or unpushed work | Commits, pushes, opens a draft pull request, then archives |
| Holds duplicate or redundant work, with a proof | Archives it, with no salvage |
| Is a standing role, a loop, pinned, or working | Does not touch it |

It never deletes a session, a branch, or a stash. An archive can be undone, apart from the
ignored files of a worktree, so the janitor copies those first.

Each question and report of the janitor goes to the user through the metatron.

The entry sets `interval` (needed), `stopped_after` (default 60 minutes), and `repos`.

```yaml
grants:
  sweep:
    quote: "The janitor may archive stopped sessions. It saves good work first."
    date: 2026-01-01
```

The words of the grant are its limit. With no grant, the janitor only nudges and reports, and
queues each candidate for the metatron. A live pass first checks that it may call
`archive_session`. In auto mode, that needs `mcp__ccd_session_mgmt__archive_session` in
`permissions.allow`. The user adds it. The janitor never does.

## What the clearinghouse does

| Duty | Rule |
|---|---|
| Report format | Each session sends `STATE idle\|ci-wait <pr#> <sha7> next=<next>` and nothing else |
| Questions | The clearinghouse is the one door. A session sends `QUESTION <topic>: ...`. The clearinghouse answers with `ANSWER <topic>: ... \| source: ... \| covers: ...`, or queues the question and relays the reply. It never stops to ask. The answer is final for that session |
| CI | The validator watches each pull request it holds. The clearinghouse watches `main` and any pull request without a validator. Each reads the live head, never a reported one |
| Red check | The validator, or the clearinghouse where none runs, classifies the red (diff, flake, conflict, main moved), then messages the owner. The clearinghouse fixes no code |
| Owners | Each pull request carries `Owner: <session>`. A draft with no live owner gets a new owner |
| Merging | Only under a grant, on the live head, with base `main`. After a merge it checks `git merge-base --is-ancestor <head> origin/main` |
| Holds | A hold is a draft plus a comment on the pull request. A message alone is no hold |
| Idle sessions | One nudge: take the next work, or run `/all-good` and archive |

## Two projects, two rooms

| | Rustlancer | pc.grey.ooo |
|---|---|---|
| Stack | Rust, four repos | Go, one repo, three modules |
| Machine | A small laptop. One shared heavy-job lock | A strong host. No lock |
| `limits` | The heavy-job wrapper and the load rule | `go test` limits only |
| Custom role | Build keeper | None |
| Grants | Juniors, merge queue, merge | None yet. Every merge asks |

## A start often fails

Expect `start_session` to fail. Plan the room for it. The transcripts of the someones.computer
project hold 80 calls, from 2026-10-19 to 2026-11-27. Of the 63 calls with
`initiation: user_asked`, 19 started no session, 30 percent of them.

| Result | Calls | Cause | What to do |
|---|---|---|---|
| Started | 44 | | Note the id and the name |
| The auto mode classifier refused | 12 | It gave three reasons for the same kind of call: `[Destructive or Unwanted Actions]`, `[Unsanctioned Communication]`, and no reason at all | Do not route around it. Say so in the report, and go on. The user says "start the room." Or the user adds an `autoMode.allow` entry. See [the auto mode page](Auto-Mode.md) |
| The tool refused the arguments | 5 | A `fresh` start with a `background` of less than 80 characters | Write the full `background` before the call. `check-dev-session.py --dry-run` prints the arguments |
| The app refused the turn | 2 | A message from another session, or a timed event, started the turn. The app starts a session only on the user's own words | Make a proposal card (`own_initiative`). Or wait for the user's next message |

The same call can pass on one turn and fail on the next. A refusal does not say that the call is
wrong. So:

- Start the title and the standing job before the first start. A failed start must not leave the
  clearinghouse without them.
- Start the sessions one at a time. Read each result before the next call.
- Keep a table of each entry and its result. Report the entries that did not start, with the
  reason, in one line.
- A tick checks the table. It does not call `start_session` again for a refused entry. It tells
  the user what still blocks it.
- A tick that a timed job starts can not start a session. Only a turn that the user starts can.

## Traps

| Trap | Fix |
|---|---|
| The harness refuses `start_session` | The classifier takes authority from the user's words. Say in the report that the words "start the room" lift it, or add an `autoMode.allow` entry to `~/.claude/settings.json`. See [the auto mode page](Auto-Mode.md) |
| A stacked pull request shows merged | Compare the head to `origin/main`. A stacked pull request merged into the branch of its parent is not on `main` yet. Retarget it to `main` after the parent merges |
| A session reports no unblocked work | Check whether every item waits on an open pull request. If so, tell it to stack on that pull request's branch. See the Stacking section of the skill |
| One lead can not carry the backlog | Add a second `role: lead` session with its own key, title and lane in `notes`. No two lanes share a file |
| A free junior slot sits beside an open independent task | The lead starts the junior now, without asking. Load and free memory bound the count |
| A relayed "the user approved" | Look for the user's own words in the transcript first |
| A session asks the user, or waits on the user | Tell it to send a `QUESTION` line to the clearinghouse. The clearinghouse answers, or queues the question and relays the answer. See Questions |
| An approval relayed in an `ANSWER` line is smaller than the pending change | The `covers:` field is the scope. The session commits and pushes that scope only, and says so when the change is larger. See rule 14 of the [briefs](../../skills/dev-session/briefs.md) |
| A session asks again after an answer | The clearinghouse answer is final for the room. Repeat it with its source. The session acts on it |
| Two sessions in one checkout | Give each writer a worktree |

## Related

| Skill | Relation |
|---|---|
| [workteam](Meta-Project-Workteam.md) | One meta session across many repos, with no repo of its own. `/dev-session` is for a room that has a main repo and a lead |
| [pr-patrol](../../skills/pr-patrol/SKILL.md), [triage-loop](../../skills/triage-loop/SKILL.md) | The patrol role runs both, one repo at a time |
| [feedback-fetcher](../../skills/feedback-fetcher/SKILL.md) | The third buddy of `pr-patrol`. The patrol role and the tick run it. The clearinghouse routes each `FEEDBACK` line to the owner session, and the user approves each fix and each reply |
| [Parallel-Skills.md](Parallel-Skills.md) | Starts the standing loops. `/dev-session` starts the room |
