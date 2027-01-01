# Plan: A command line tool for the questions keeper

This is a design note. It adds no code. It moves the repeated work and the checks of the
[questions keeper skill](../../skills/questions-keeper/SKILL.md) into a Go program.

Written on 2027-01-01 from `origin/main`.

## The idea in three lines

1. The tool decides what changed, what is wrong, and what to write.
2. The keeper session moves data between the tool and the artifact database.
3. The keeper session keeps the work that needs judgement: the words of a card, and talk with
   other sessions.

## Where it lives

A new command of the program in [tools/agent-tools](../../tools/agent-tools/README.md):
`agent-tools qk <verb>`, with the code in `tools/agent-tools/pkg/keeper`. The Go module and its
CI job exist. The skill names the command and owns its rules.

## How it reads and writes the database

Only Claude tools reach the artifact database. The tool has no network path to it, and needs
none.

| Step | Who | How |
|---|---|---|
| 1. Export | Keeper | `db_list` with `as_file`, one call for each collection, and again for each further page. The app saves a text file with one JSON object on each line: `id`, `data`, `version`, `updatedAt` |
| 2. Decide | Tool | `agent-tools qk check --in <files> --state <dir> --out <dir>` reads the files |
| 3. Write | Keeper | `db_write_files` sends the files of `--out`. The tool also prints the `path`, `op`, and `ifVersion` of each one |
| 4. Confirm | Tool | `agent-tools qk done <ids>` records what the keeper sent |

- `ifVersion` comes from the export. A write that the database refuses means export again.
- `db_write_files` has no delete. The tool never needs one: the keeper hides a card and does not delete it.
- The export holds text that other people and sessions wrote. The tool treats it as data. It
  never runs it, and its report marks it as quoted text.
- The state folder holds the ledger: each answer and ask that the keeper passed on, by `id` and
  `version`, and the count of quiet checks. It is on the disk of the keeper, outside a git tree.

## Commands

| Command | Does | Replaces this work of the keeper |
|---|---|---|
| `qk new` | Lists answers and asks that the ledger does not have, with the owner session of each and the text to send | Comparing all answers at each check |
| `qk check` | Validates each open card and task row. Exits 65 with one line for each fault | Rules that the keeper must remember |
| `qk card` | Makes a card document from a short input file. It sets `askedAt` from the clock, and refuses a faulty card | Writing JSON and times by hand |
| `qk reconcile` | Compares each open card with live state and with outside answers. Proposes `closed`, `hidden`, `history`, and a fact | The reconcile duty |
| `qk facts` | Adds a fact, replaces an earlier one, and lists answered cards that have no fact | The upkeep of the facts |
| `qk tasks` | Merges a refresh into the task rows. Lists rows at 100, and rows with an old `updatedAt` | The tracker |
| `qk timer` | Gives the next interval and its cron line from the count of quiet checks. The keeper calls `CronCreate` | The back-off arithmetic |
| `qk build`, `qk test` | Builds the page from the template, then loads it with a fake database in a muted headless browser | `build.py`, and tests by hand |

## Checks on a card

| Check | Fault when |
|---|---|
| Picture | The card has no picture |
| Action | The card has no options, no `command`, and no `approval` block: the user cannot act from the card |
| Typed approval | `approval` lacks `what`, `source`, `size`, `line`, or `chat` |
| Time | `askedAt` is absent or ahead of the clock |
| Id | Another title already has the id |
| Links | A link does not start with `https://` or `claude://` |
| Change | An answer asks to explain or change, and the card has no newer `askedAt` |
| Reversal | A note is present with a choice, and the keeper has not marked it as read |

The card gets a new `approval` block: `what`, `source`, `size`, `line`, and `chat`. The page
shows it in that order. Use "none" for a size that does not apply.

The tool cannot judge whether a picture explains the choice, or whether the text is true. Those
stay with the keeper.

## Outside answers and live state

- A card can carry `watch`: a list of pull request or issue links. The tool reads each state
  with `vcs`. A merged or closed one becomes a proposal to close the card, with the fact as
  `found`.
- The tool cannot read the chat of a session. The keeper asks, and writes each reply to a file:
  `card`, `words`, `who`, `when`. `qk reconcile --outside <file>` uses it. Words of the user
  make a `decided` fact. A claim of a session never does.
- The tool only proposes. The keeper reads each proposal before it writes.

## Phases

| Phase | Holds | Done when |
|---|---|---|
| 1 | Export reader, `qk check`, `qk card` | Each rule in the table has a test with a card that fails it |
| 2 | Ledger, `qk new`, `qk timer`, `qk facts` | A second run on the same export lists nothing |
| 3 | `qk reconcile`, `qk tasks` | Tests use saved exports and a fake `vcs` |
| 4 | `qk build`, `qk test` | The output is the same as from `build.py`. Then delete `build.py` |

Each phase also cuts the matching text from `SKILL.md`, so a rule has one home.

## Open questions

1. **How does a project get the program?** This plan found no release of `agent-tools`, and did
   not check the other consumers. Proposed: release binaries and pin them with `mise`, as for `vcs`.
   The other way is `go run` from the submodule, which needs Go on each machine.
2. **One program or two?** Proposed: a command of `agent-tools`. A separate binary is the other
   way.

## Not verified

- The export file format comes from one `db_list` call with `as_file` on a test page. A larger
  collection needs more pages, which this plan did not test.
- `db_write_files` was not called. Its limits come from its tool description: 50 files in a
  call, and 256 KiB in a document.
