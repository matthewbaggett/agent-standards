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
| 2. Record and decide | Tool | `agent-tools qk import <files>` puts them in the record file, then checks them and writes the changes to `--out` |
| 3. Write | Keeper | `db_write_files` sends the files of `--out`. The tool also prints the `path`, `op`, and `ifVersion` of each one |
| 4. Confirm | Tool | `agent-tools qk done <ids>` records what the keeper sent |

- `ifVersion` comes from the export. A write that the database refuses means export again.
- `db_write_files` has no delete. The tool never needs one: the keeper hides a card and does not delete it.
- The export holds text that other people and sessions wrote. The tool treats it as data. It
  never runs it, and its report marks it as quoted text.

## One record file

One SQLite file for each project holds everything:
`~/.local/share/questions-keeper/<project>.db`, mode `0600`. It is outside every git tree, and
each session of the same user on the machine can read it.

| Table | Holds |
|---|---|
| `cards` | Each version of each card that an import saw, and drafts that wait for the keeper |
| `answers`, `asks` | Each version that an import saw. A later one does not erase an earlier one |
| `facts`, `tasks` | The facts list and the task rows |
| `ledger` | Each answer and ask that the keeper passed on, and the count of quiet checks |
| `files` | The images and diagrams themselves, by content hash |
| `sync` | The time of each import, for each collection |

Only the tool writes the file. The keeper runs the imports and the ledger. Any session can add a
draft card with `qk add`. SQLite handles two writers at one time. The Go code needs a SQLite
library, which the module does not have yet.

## The answers that the user gave

Any session can ask:

```bash
agent-tools qk answers --project <name> [--card <id>] [--since <time>] [--max-age 30m]
```

- The output holds only what came from the page. It gives the choice key and its label as the
  card showed it. It gives the note word for word, the time, the card title, and the version.
- Each answer has one mark: `current`, `replaced`, or `stale`. `replaced` means that a later
  answer exists. `stale` means that the keeper asked the card again or changed it after the answer.
- The first line gives the time of the last import and its age. With `--max-age`, an older file
  gives exit 75 and no answer.
- A quote that a session relays from a chat is a claim, and this command never returns it.
- A note with no choice, `explain`, and `dismissed` show as what they are. None is a yes.

Limits, which the command also prints:

- The file is only as new as the last import. The tool cannot reach the database itself.
- The export does not say who wrote a document. A Claude session that has the artifact can
  write to `answers`, and any process of the user can write the file. So this is a record, and
  not proof.
- An answer from this command never replaces a typed approval that a permission rule asks for.

## Commands

| Command | Does | Replaces this work of the keeper |
|---|---|---|
| `qk new` | Lists answers and asks that the ledger does not have, with the owner session of each and the text to send | Comparing all answers at each check |
| `qk import` | Puts an export in the record file, with the time | Reading collections by eye |
| `qk answers` | Gives any session the answers of the user | Asking the keeper what the user said |
| `qk check` | Validates each open card and task row. Exits 65 with one line for each fault | Rules that the keeper must remember |
| `qk card` | Makes a card document from a short input file. It sets `askedAt` from the clock, and refuses a faulty card | Writing JSON and times by hand |
| `qk reconcile` | Compares each open card with live state and with outside answers. Proposes `closed`, `hidden`, `history`, and a fact | The reconcile duty |
| `qk facts` | Adds a fact, replaces an earlier one, and lists answered cards that have no fact | The upkeep of the facts |
| `qk tasks` | Merges a refresh into the task rows. Lists rows at 100, and rows with an old `updatedAt` | The tracker |
| `qk timer` | Gives the next interval and its cron line from the count of quiet checks. The keeper calls `CronCreate` | The back-off arithmetic |
| `qk build`, `qk test` | Builds the page from the template, then loads it with a fake database in a muted headless browser | `build.py`, and tests by hand |

## Checks on a card

A card checker exists on the Tamagotchi branch `chore/keeper-actionable`:
`tools/questions/lint_card.py`, commit `9a74765`. `qk check` takes its rules and its test cases,
and replaces it. The user since removed approval cards from the page, so the table differs there. It skips a closed or hidden card.

| Check | Fault when |
|---|---|
| Title | It does not end with `?` |
| Asker | `from` is empty |
| Reason | `context` is empty |
| Options | Fewer than 2 or more than 5, a `key` or `label` is absent, two keys match, more than one `pick`, or an option without `pick` has no `cost` |
| Old label | An option says `Explain more first` |
| Picture | The card has no picture, or a picture lacks `src` or `caption` |
| Approval | The card asks for a download, publication, release, payment, deletion, printer action, permission, or secret. It goes to the clearinghouse |
| One selection | The card has a `command`, or an option says that the user typed something or sends the user to another place |
| Time | `askedAt` is absent or ahead of the clock |
| Id | Another title already has the id |
| Links | A link does not start with `https://` or `claude://` |
| Change | An answer asks to explain or change, and the card has no newer `askedAt` |
| Reversal | A note is present with a choice, and the keeper has not marked it as read |

The tool cannot judge whether a picture explains the choice, or whether the text is true. Those
stay with the keeper.

## A session adds a question

Any session can add a question, with more than one picture and with diagrams:

```bash
agent-tools qk add card.json --image before.png --image after.png --diagram flow.mmd
```

`--image -` reads a tar stream of pictures from standard input, so a script can pipe in many.

1. The tool checks the card, draws each diagram, and puts a draft card and its files in the
   record file. A faulty card stops here, with exit 65.
2. The keeper takes each draft out. It uploads the files with `upload_asset`, and gives the tool
   the addresses.
3. The tool writes the card document, and the keeper sends it.

## Diagrams

The source is Mermaid. The output is an SVG that looks good, not the Mermaid render.

- The tool reads the Mermaid text in Go. The first set is `flowchart` and `sequenceDiagram`.
- D2 does not read Mermaid. The tool turns what it read into a D2 diagram.
- It draws with the layout and themes of the D2 library, with one house style, a light theme,
  and a dark theme.
- Syntax that it does not read is an error with the line number. It never falls back to a
  Mermaid render.
- Each SVG passes the checks of `tools/svg/lint-svg.sh`.
- A test keeps one approved SVG for each example diagram. The user approves the look from
  examples before phase 2 ends.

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
| 1 | Record file, `qk import`, `qk answers`, `qk check`, `qk card` | Each rule in the table has a test with a card that fails it |
| 2 | `qk add`, drafts, and diagrams | The user approves the example diagrams |
| 3 | Ledger, `qk new`, `qk timer`, `qk facts` | A second run on the same export lists nothing |
| 4 | `qk reconcile`, `qk tasks` | Tests use saved exports and a fake `vcs` |
| 5 | `qk build`, `qk test` | The output is the same as from `build.py`. Then delete `build.py` |

Each phase also cuts the matching text from `SKILL.md`, so a rule has one home.

## How a project gets the program

The user chose this on 2027-01-01, in these words: "initially go run, later publish after
stable." Start with `go run` from the submodule, which needs no release. Publish releases when
the tool is stable.

```bash
go -C .claude/agent-standards/tools run ./agent-tools/cmd/agent-tools qk <verb>
```

- Each machine needs the Go version that `tools/go.mod` names.
- The first run downloads the Go libraries and builds, so it needs the network.
- `go -C` changes the folder. Give each file path in full.

## Open questions

1. **One program or two?** Proposed: a command of `agent-tools`. A separate binary is the other
   way.

## Not verified

- The export file format comes from one `db_list` call with `as_file` on a test page. A larger
  collection needs more pages, which this plan did not test.
- The D2 pages say that the licence is the Mozilla Public License 2.0, and that Go code can call it. They also say that it draws
  sequence diagrams with light and dark themes. No code has called it yet.
- This plan chose no SQLite library and tried none.
- No test showed that `upload_asset` takes an SVG file.
- `db_write_files` was not called. Its limits come from its tool description: 50 files in a
  call, and 256 KiB in a document.
