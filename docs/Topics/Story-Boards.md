# Story boards: Every open issue sits on one

This page is the standard for project boards. It applies to every repo on a Forgejo host. A
repo that lives only on GitHub is out of scope.

## The model

A repo files its work on two axes. A milestone says **when**. A project board says **what**.

| | Milestone | Project board |
|---|---|---|
| Holds | A wave | A story |
| Answers | The time the work lands | The long piece of work it's part of |
| Lifetime | Closes when the wave ships | Spans many waves. It stays open after the story ends |
| Set by | `/issue-triage` Phase 4 | `/issue-triage` Phase 4, at the same time |

Each board uses the basic kanban template. It has four columns: Backlog, To Do, In Progress,
and Done.

## The stage rules

The first rule that holds puts the card in its column.

| Column | The issue |
|---|---|
| Done | Has the state `closed` |
| In Progress | Carries `⏳in-progress`, or a worker has it, or an open PR closes it |
| To Do | Sits in the current wave's milestone, and carries neither `blocked` nor `needs-scoping` |
| Backlog | Matches none of the three rules before this one |

**A chunked board has one more rule.** Some boards hold a backlog that a repo works one chunk
at a time. On those, only the next chunk goes in To Do. The triage session picks that chunk.
The consuming repo marks the board as `chunked` in its story table.

## Who moves cards

**Only the triage session moves a card.** That's `/issue-triage`, or the nurse of a
`/triage-loop` ward. A background worker never moves one, because every session shares one
browser login. The nurse moves cards at three times:

| When | The move |
|---|---|
| It admits a patient | The patient's issues go to In Progress |
| It discharges a patient | Closed issues go to Done. Issues left open go back by the stage rules |
| Each round's board bead | Every card that the check reports as misplaced |

## Using projects

| Topic | The rule |
|---|---|
| Start a board | For a story that runs across more than one wave or PR, and that no board covers. Ask the human with a button first |
| Name a board | A noun phrase for the story, such as `CI runner reliability`. Never a wave, and never a date |
| No board | A one-off task, a bot's dashboard, or a log issue. Those go on the exempt list |
| Boards for each issue | One. If an issue fits two stories, pick the story its `Done when` serves |
| Read a board | The column counts show the state of the story. To Do is what starts next. In Progress must match the live claims |
| A finished story | Boards stay open. Never close one, because it holds the story's history. A finished story keeps its board, with every card in Done. New work on the story goes on the same board. The triage report can say that the story finished |
| The list of boards | The consuming repo's `docs/story-boards.md`. The triage session keeps it current, in the same round that changes a board |

**Extend a story. Don't start a near copy of one.** A new board is right only when no story
fits. Lead the button question with a one-line recap: the issue, the story you'd start, and
the nearest board that almost fits.

How a board relates to the other tracker fields:

| Field | Says | Who sets it |
|---|---|---|
| Milestone | When the work lands (the wave) | `/issue-triage` |
| Labels | The kind of work, and its status | `/issue-triage`, and a bot for its own labels |
| `⏳in-progress` | A live session has it now | The worker that claims it. It moves the card to In Progress |
| Board and column | Which story it serves, and how far it has got | The triage session only |

## What a consuming repo declares

A consuming repo keeps one file, `docs/story-boards.md`. The check script reads it from the
default branch. It has two sections:

| Section | Holds |
|---|---|
| `## Stories` | A table: the board id, the story, a `Mode` (`all` or `chunked`), a one-line scope, and a link to the board |
| `## Exempt` | A table: each exempt issue as a link, and why it's exempt |

The check reads every `#N` in the `## Exempt` section. So keep other issue numbers out of that
section. The first consumer is `Grey.ooo/Someones.Computer`. Its
[`docs/story-boards.md`](https://git.grey.ooo/Grey.ooo/Someones.Computer/src/branch/main/docs/story-boards.md)
is the worked example.

## No projects endpoint

Checked on Forgejo 16.0.1 (Gitea 1.22 base), on 2026-09-27.

| Gap | So |
|---|---|
| No Representational State Transfer (REST) API for projects | Every board read and write runs through a web route |
| No project field in the issue JSON | `tea` can't tell you the board of an issue |
| No projects command in `tea` | `tea` can't read or change a board |
| `/api/v1` ignores the session cookie | A browser tab can't call it. It uses the web routes |
| The web routes want the session cookie | A token doesn't reach them |

The Forgejo source (`routers/web/web.go`) shows why. The project routes sit in the
session-only auth group. The "mixed" group takes a token, but it holds only raw files,
archives, and attachments. Since Forgejo 16 a web write checks the `Origin` and
`Sec-Fetch-Site` headers (`crossOriginProtection`) and no longer checks a token. A `curl` call
sends neither header, so a session cookie is all that a board call needs.

So a script can drive a board with no browser. Run `forgejo-session.sh login` once. Then
[`forgejo-board.sh`](Forgejo-Scripts.md#forgejo-boardsh) lists, reads, adds, and moves. The
browser tab is the fallback: use Claude-in-Chrome, because the in-app Browser pane has no
Forgejo session. Nobody has yet tested the `add` and `move` writes of the script on a live
board.

## The web routes

**A page can have no Cross-Site Request Forgery (CSRF) token.** On git.grey.ooo, the
`/projects` list and each board page have no `meta[name=_csrf]` and no
`window.config.csrfToken` (2026-09-28). A move with only the session cookie and
`Content-Type: application/json` answered HTTP 200 `{"ok":true}`, and the card moved. So
send the token only when the page has one. Read it from
`document.querySelector('meta[name=_csrf]')?.content`, or from `window.config?.csrfToken`.
Nobody has tested the two form routes with no token.

| Task | Route | Payload |
|---|---|---|
| Start a board | `POST /{owner}/{repo}/projects/new` | Form: `_csrf`, `title`, `content`, `template_type=1`, `card_type=1` |
| Put issues on a board | `POST /{owner}/{repo}/issues/projects` | Form: `_csrf`, `id=<board id>`, `issue_ids=<internal ids, comma list>` |
| Move cards to a column | `POST /{owner}/{repo}/projects/<board id>/<column id>/move` | Header `X-Csrf-Token`, only when the page has a token. JSON `{"issues":[{"issueID":<internal id>,"sorting":<n>}]}` |
| Read the boards | `GET /{owner}/{repo}/projects?state=<open or closed>&page=<n>` | None |
| Read one board | `GET /{owner}/{repo}/projects/<id>` | None |
| Read issues | `GET /{owner}/{repo}/issues/search?state=open&type=issues&limit=50&page=<n>` | None. `project=<id>` narrows it to one board |

- **The routes take the internal id, not the `#N`.** It's the `.id` field of the issue JSON.
  Column 6 of the header row from `forgejo-issue-view.sh <n>` gives it.
- **A move body lists the whole column, in order.** Send the cards already there, then the
  cards you move in.
- **A board page holds one `.project-column` for each column.** Each has the column id in
  `data-id`, the title in `.project-column-title-label`, and one `.issue-card` for each card.
  A card holds the internal id in `data-issue`.
- **Each write answers `{"ok":true}`.** A new card lands in Backlog.

## The check

[`story-board-check.js`](../../skills/issue-triage/story-board-check.js) runs in a logged-in
tab on any page of the repo. It reads every board, open or closed, and every open issue. By
default it only reads. With `apply: true`, it moves each misplaced card. It never puts an
issue on a board, it never starts one, and it never closes one. A board where every card is
in Done passes. Its header lists every option.

**Don't wait for the check in one call. Poll it.** A full check takes more than 45 seconds
on git.grey.ooo. Claude-in-Chrome's `javascript_tool` stops waiting before that. So the file
starts the check and returns at once. It keeps the state in `window.__sb`:

1. Paste the whole file into `javascript_tool`. It returns a "Started" line.
2. Poll with `window.__sb.done` in a new `javascript_tool` call, until it's `true`.
3. Read `window.__sb.result`. When the check fails, `window.__sb.error` holds the message.

Don't put `await` in front of the file. Then the tool waits for the whole check, and times out.

| It reports | Do this |
|---|---|
| `unboarded` | Put each issue on the story it serves. Ask the human when none fits |
| `misplaced` | Run it again with `apply: true` |
| `inProgressUnproved` | Confirm a worker has it. Pass the ward's beds as `working` to settle it |
| `waveless` | The repo has no `Wave <n>` milestone, so the check left these cards where they are. Place each one by hand, or add a wave milestone |
| `noNextChunk` | Pick the next chunk, and move it to To Do |
| `exemptButBoarded`, `exemptClosed` | Fix the exempt list in `docs/story-boards.md` |
| `boardsNotInTable`, `tableRowsNoBoard` | Fix the story table in `docs/story-boards.md` |
| `closedBoards` | Reopen each one in the web UI. Boards stay open |

A run with every list empty is the only pass. `/issue-triage` runs the check in Phase 4. The
ward runs it in every round.
