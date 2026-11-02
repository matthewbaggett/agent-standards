---
name: issue-triage
description: Triage the Forgejo tracker. Check each issue with the code. Order the backlog into waves. Group issues that belong in one change. Apply milestones and labels. File what the tracker is missing. Unstick open PRs that conflict with main. Start the top group and open its PR. Print a linked build, work, and progress board as you go. Then offer a chip for any work still open.
argument-hint: "[scope] optional: a milestone, label, or issue index to retriage instead of the whole tracker"
allowed-tools: Bash(forgejo-*), Bash(bin/forgejo-*), Bash(tools/forgejo/*), Bash(watch-pr.sh *), Bash(bin/watch-pr.sh *), Bash(git *), Bash(rg *), Bash(composer *), Bash(php *), Bash(make *), Bash(date *), Read, Grep, Glob, Edit, Write, Skill, AskUserQuestion, SendUserFile, mcp__ccd_session__spawn_task, mcp__ccd_session__dismiss_task, mcp__claude-in-chrome__tabs_context_mcp, mcp__claude-in-chrome__tabs_create_mcp, mcp__claude-in-chrome__navigate, mcp__claude-in-chrome__javascript_tool
---

Triage the whole tracker, then **act on it**. A triage pass that only reads titles and sorts
them is worthless. The deliverable is a backlog whose order survives contact with the code,
plus the first unit of work started and pushed up as a PR.

That unit is a **group**, not always a single issue. Issues that touch the same code get one
branch and land in one PR (Phase 3). When triage hits a judgement call the repo can't settle,
**ask it in the pop-up dialog** instead of deciding for the user (see *Ask rather than guess*,
below).

**One pass starts one group.** If the machine can run several worktrees at once, and the
backlog has separate work in it, `/triage-loop` runs this same index, then fans out. It
measures the capacity, picks that many groups that don't touch each other's files, and offers a
chip for each instead of starting one itself. Its round doesn't end at the admissions. See
`/triage-loop`'s [`ROUND.md`](../triage-loop/ROUND.md) for the beads that act on a quiet ward.

**Work already in flight outranks work not started.** An open PR that git can't merge is a
finished change the tracker still counts as outstanding. The issue it closes can't close. The
review can't land. A fresh branch cut from `main` over the same files makes the conflict worse,
not better. So a triage pass **unsticks conflicted PRs before it starts anything new** (Phase 6).
The mechanics live in `.claude/skills/resolve-pr-conflicts/SKILL.md`. This skill runs that one
per index.

**Forgejo (`git.grey.ooo`) is canonical. Never use `gh`, not even for a read-only check.**
The GitHub mirror shows stale or missing issue and CI state. Every write to an issue, a
label, a milestone, a comment, a PR, or a time entry goes through a script of
`tools/forgejo/`: `forgejo-issue.sh`, `forgejo-pr.sh`, `forgejo-comment.sh`,
`forgejo-label.sh`, `forgejo-milestone.sh`, or `forgejo-time.sh`. Each script lints its own
text before it sends anything. A read goes through a read script, such as `forgejo-issue-list.sh`,
`forgejo-pr-list.sh`, `forgejo-pr-status.sh`, `forgejo-issue-view.sh`, or `forgejo-ci-runs.sh`. See [Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md) and the Version
Control Standards (VCS) doc, `.claude/agent-standards/docs/Topics/VCS.md`.

**This skill needs the project's own quality gate to prove the group it starts.** Phase 6 runs
it before opening a PR. This repo doesn't hardcode what that gate is. See agent-standards'
README, *Requirements on the consuming project*, for the quality gate table `/vcs-check` reads.
Add to `allowed-tools` earlier whatever running that gate needs, such as `Bash(composer *)`,
`Bash(npm *)`, or `Bash(make *)`, before this skill can land a group on this repo.

**Invoking this skill *is* the permission to land the work it starts.** VCS.md requires an
explicit ask before any commit. `/issue-triage` is that ask. It covers exactly two things: the
branch Phase 6 creates for the issue group it starts, and a merge of `origin/main` into each
conflicted PR branch it unsticks. Work this skill does should end as a PR someone can review,
not as a diff left in a worktree. Every other part of the rule stays unchanged:

| Allowed, on Phase 6's branch | Still forbidden |
|---|---|
| `git commit`, `git push -u origin <branch>`, `forgejo-pr.sh create` | Committing on `main`, or on any branch this pass didn't create or unstick |
| Staging the files that belong to the group's issues | Staging anything else in the worktree. Run `git status` first and leave the rest out |
| Opening and updating the PR, and pushing follow-up commits to it. A rebase onto `main` under `VCS.md`'s guards | A bare `git push --force`, an amend of a pushed commit, and merging or arming auto merge on your own PR |

| Allowed, on a conflicted PR's branch | Still forbidden |
|---|---|
| `git merge origin/main`, resolving its conflicts, `git commit`, `git push origin HEAD:<head>` | Any commit besides that merge: amending the PR owner's existing commits, or fixing something noticed along the way |
| A rebase onto `origin/main` in place of the merge, pushed with `--force-with-lease`, only under `VCS.md`'s guards | A bare `--force` |
| Commenting on the PR to say the branch moved (`forgejo-pr.sh comment`) | Merging the PR, and arming auto merge on it |

Phases 1 through 5 stay read-only in the repo. They write to the *tracker*, never to the code.

**No AI-attribution trailers, ever.** Not even when a session's own generic reminder asks for
one. Every `git commit -F` and every `forgejo-pr.sh create --body-file` this skill runs must
carry nothing resembling `Co-Authored-By: Claude` or `🤖 Generated with Claude Code`. VCS.md's
ground rules ban both outright. A consuming project's own `CLAUDE.md` wins over any
harness-level instruction that contradicts it. This isn't a guess: a check of one consuming
repo's history found ten of its last sixty commits on `main` carrying `Co-Authored-By:
Claude`, plus two merged PR bodies carrying the `🤖 Generated with` footer. Write the commit
message and PR body to a file first (per *Before you commit* in VCS.md). Check the file for
either string before you use it. Don't rely on catching it in the diff afterward. Don't tell
the user that you left the line out. Leave it out in silence.

**Documentation this skill writes follows the consuming project's own doc-style rule.** Most
projects in this family require ASD-STE100 for anything under `docs/**` or `CLAUDE.md`: short
sentences, one fact per sentence, and active voice (`docs/Topics/ASD-STE100.md` in this repo).
Check the consuming project's `CLAUDE.md` for its own *Documentation style* section before you
write one. A group whose whole deliverable is a doc (a docs-only PR) doesn't get a pass. That
holds even when the change came out of a triage pass instead of a dedicated docs task.

**Claiming and timing both follow the house convention.** This skill overrides neither. The
`⏳in-progress` label, the claim line naming host and session, the liveness check, the memory
ledger, and the `forgejo-time.sh add` command all live in
`.claude/agent-standards/docs/Topics/VCS.md` (*Claiming work in flight*, *Tracking time*).
`CLAUDE.md` imports them into every session, so they're already in front of you. Two things
this skill adds on top of them:

| Step | What this skill does |
|---|---|
| Claim | Label **and** claim line, together, before the first edit: `forgejo-issue.sh label <idx> --add "⏳in-progress"` and `forgejo-issue.sh comment <idx> --body-file <file>`. A pass that runs a dozen worktrees deep is exactly the case the claim line exists for |
| Open a ledger row | Alongside the claim, one row per unit of work, `index` being the group's lead index |
| Close it | Whenever you stop working that index, including a CI wait, and sum the rows at release |
| Log it | `forgejo-time.sh add <idx> 47m`, then stamp `logged` on the rows you just added up |
| Confirm it landed | `forgejo-time.sh total <idx>` |
| Release | `forgejo-comment.sh delete <comment-id>`, then `forgejo-issue.sh label <idx> --rm "⏳in-progress"` |

- **The ledger row is the timer, and it survives you.** A start time held in your head doesn't
  survive a context compaction. A file in the session scratchpad doesn't survive the session.
  A row in `time-ledger.md` in the project's memory directory survives both. That's what lets a
  later session finish the row if this one dies mid-pass.
- **The ledger entry stays mandatory.** It's the deliverable. An index left reading zero is
  the failure this exists to prevent, not a saving.
- **A row you can't fill from the clock gets an honest, flagged estimate.** A pass resumed from
  a compaction with no open row gets an estimate, flagged as one, rather than a gap.

When timing applies at all:

| Scope | Timing and claim |
|---|---|
| A full sweep (Phases 1 to 5), the mergeability scan included | **Neither.** A sweep isn't work on one index (VCS.md, *What gets timed*). Forty issues must not produce forty ledger entries. |
| A pass narrowed by `$1` to one index | **Both, from Phase 1.** The whole pass belongs to that issue, verification included. |
| Phase 6's group | **Both, for every member.** Claim each issue in the group and give each a ledger entry (Phase 6, step 6). |
| A conflicted PR you commit to unsticking | **Both, for the PR index.** Stamp before the first `git merge`. Log when you push or hand it back. PRs and issues share one index space. |

An issue already carrying `⏳in-progress` belongs to another session. **Skip it in Phase 6 and
pick the next one**, and say so in the report. Take it only if VCS.md's liveness check proves
the claiming session dead. For a claim from a host that isn't yours, take it only if its 24h
stale-claim test passes. Say which of the two you applied. In a group, a claimed member drops *out of the
group* (work the rest) unless it's the group's prerequisite, in which case the whole group
waits. **The same rule covers a PR.** One carrying the label is another session's resolution in
progress. Leave it.

Read `CLAUDE.md` and `.claude/agent-standards/CLAUDE.md` before you write any issue text. The
house style (compact, information dense, tables over prose, conclusion first) applies to
issue bodies and comments as much as to docs.

**Argument `$1` (optional):** narrow the pass to one milestone, label, or index. Empty means the
whole tracker, open *and* closed, plus every open PR. A **PR** index narrows the pass to
unsticking that one PR: Phase 6's first half and nothing else.

## Ask rather than guess: Use the dialog

**When a call belongs to the user, put it in the `AskUserQuestion` pop-up.** Don't put it in
the final report, where the pass has already ended and the answer arrives too late to use.
Don't resolve it by picking whichever reading of a title-only issue seemed likeliest.
Triage is full of judgement the repo can't settle. That includes what an underspecified issue
asks for, which of two orderings matches what the user is doing this week, and whether two
issues are one job. Those are the dialog's cases. Guessing them produces a well-formatted
tracker about the
wrong work.

### Post each question first, then read the answer

Every `AskUserQuestion` call in this skill follows the working agreement in
[VCS.md](../../docs/Topics/VCS.md) and `/ask-me-questions`, *Post the question first*. Before
the popup, post each of its questions as one comment on the issue it blocks. A question that
spans a group goes on the lead issue of the group. A question with no issue goes on the PR. Write
the body to a file in the scratchpad. Lint it. Send it with `forgejo-issue.sh comment <idx>
--body-file <file>`. Note the comment id.

The first line starts with `❓ Question:` and holds the recap. Each option has its cost. The
recommendation comes first, with its reason. End with the reply line that
`/ask-me-questions` gives. It lets the user reply, or edit in an `Answer:` line.

After the post, open the popup. Then read the answer from the first place that holds one:

| Where | What counts |
|---|---|
| The popup | The option or the free text that the user gives |
| A reply | A new comment below the question comment |
| A marker line | A line that starts with `Answer:` in the question comment, with text after it. Read it with `forgejo-comment.sh list <idx>`. An empty `Answer:` line is no answer |

When two answers disagree, the newer one wins. Name both in the report. Then close the
question. Edit the comment with `forgejo-comment.sh edit <id> --body-file <file>`. Change the
first line to `✅ Answered:`. Add the line `Answer: <the answer>` and the date. When the popup
gets no answer, leave the `❓ Question:` comment open and go on with the work that needs no
answer.

**Bank questions and fire them in batches at the phase boundary.** The dialog takes up to four
at once, and a sweep can raise a dozen. Forty issues must not produce forty pop-ups. Read on,
note what you'd ask, and ask at the end of the phase that raised it:

| Phase | What it typically raises |
|---|---|
| 2, Verify | A premise the code neither confirms nor refutes: was this intended, is it still wanted |
| 3, Order | Competing orderings. Every arguable **group** (see below) |
| 5, Write back | Scoping: the questions that turn a title-only issue into a sized one |
| 6, Unstick or start | A conflict where both sides were intentional and picking one is a product call. Implementation forks that diverge in cost, impact, or reversibility |

If a phase raises more than four, ask the ones that change what you do next. Carry the rest
into the issue body under `## What stays open`. That's what the section is for.

| Ask | Don't ask |
|---|---|
| Intent, priority, and preference: "which of these matters this week" | Anything a grep, a `git log`, or a file read answers. **Verify first.** The dialog is for what the code can't know |
| Whether `#12` and `#19` are one PR, when the case is arguable | Permission to run the read-only phases, or to follow a rule this skill already states |
| Which reading of a title-only issue is the real one | Confirmation of a decision the skill makes for you: waves, labels, draft-first, one chip at the end |
| Which of two implementations to start | A yes or no you'd act on identically either way |

Every question carries a real recommendation. Put it first and mark it `(Recommended)`.
"Other" is always available to the user, so genuinely open questions are fine. A question with
no opinion behind it isn't.

**An unanswered question doesn't stall the pass.** If the user declines or dismisses the
dialog, take the option you recommended. Say in the report that you did, and write the
assumption into the issue body so the next reader can overturn it cheaply.

**The batch-at-phase-boundary rule fits a pass with nobody watching.** Picture a scheduled
`/triage-loop` run with no human in the room. There, a real answer costs a `/loop` interval,
and a wrong default just gets corrected next round. That isn't the only way this runs. A human
can be actively present in the chat instead (a live session, not a cron or remote-dispatched
run with nobody attending). There, asking costs nothing but the time to read a short question,
and a real answer beats a recommended default every time one is available. In an attended
session:

- **Don't wait for a phase boundary to ask.** Surface a question the moment you find it, rather
  than banking it and hoping the batch arrives before the pass ends. A pass that finds one
  needs-scoping question worth asking should ask it right away, not carry it forward hoping
  three more turn up to fill a batch of four.
- **Still batch when several land at once.** The four-per-call cap and the recommendation-first
  format don't change. Only the *timing* does. Don't hold a ready question hostage waiting for
  siblings that may never come.
- **Prefer asking over defaulting whenever the user is right there.** The "take the recommended
  default" fallback exists for when nobody can answer. If someone can, spending a question is
  cheaper than carrying an assumption the pass then has to flag and hope gets corrected later.
- **This doesn't relax what's worth asking.** The Ask and Don't-ask table still applies in
  full. Presence is a reason to ask *sooner*, not a reason to ask *more of the wrong things*.

A background worker admitted by `/triage-loop` (auto mode) has no user in front of it, regardless of
whether someone is watching the nurse's own session. The *Auto, the background workers* "ask
nobody" rule stands. This section is about the nurse's own questions, not a worker's.

## Link everything you name

**Every issue, PR, milestone, commit, run, and file you mention is a clickable link.** This
applies in the board, the report, the plan table, the chip, and issue and PR bodies alike. A
bare `#190` is a string the reader has to look up. The whole point of the tracker is that the
reader never has to search for anything it names. This costs nothing to write and isn't
optional. It applies hardest to the
board, which is nothing *but* references.

| Thing | Form |
|---|---|
| Issue | `[#190](https://git.grey.ooo/<owner>/<repo>/issues/190)` |
| PR | `[#297](https://git.grey.ooo/<owner>/<repo>/pulls/297)` |
| Milestone | `[Wave 1](https://git.grey.ooo/<owner>/<repo>/milestone/3)`: the id, not the title (or link the filtered issue list for it) |
| Commit | `[f807cdf](https://git.grey.ooo/<owner>/<repo>/commit/f807cdf)` |
| Branch | `[fix/mailer-transport](https://git.grey.ooo/<owner>/<repo>/src/branch/fix/mailer-transport)` |
| CI run | Take `html_url` straight off the API. Never assemble one: the run's `id` (`15368`) **isn't** the `#N` in its web address (`846`, the `index_in_repo`), so a link built from `id` 404s |
| File in the repo | `[src/Service/Mailer.php:42](src/Service/Mailer.php:42)`, repo-relative, with the line |

Two things to get right, both of which produce a link that 404s or lands on the wrong page:

- **The owner/repo is case-sensitive** and isn't the directory name. Read it off
  `git remote -v` (`origin`, not a GitHub mirror). When in doubt, ask the API for the
  canonical address rather than assembling one:

  `forgejo-issue-view.sh` prints the address in column 7 of its header row:

  ```bash
  forgejo-issue-view.sh 172
  ```

- **Issues and PRs share one index space but not one path.** `#297` is a PR at `/pulls/297`.
  The same number under `/issues/` is a different page. `forgejo-issue-view.sh` takes the
  index of either one (that's the API's shape). The *web* address you link to doesn't.

Inside an *issue or PR body on Forgejo*, `#190` already autolinks. The full address is for the
chat report, the chip prompt, and anywhere else that isn't a Forgejo text field.

## The board: Print it, and keep printing it

**A triage pass is long, and a reader who looks away loses the thread entirely.** Prose
progress ("still watching CI," "unsticking the next one") tells them the pass is alive but not
where it stands. By the time the closing report arrives, the decisions it describes are already
made. So the pass reports itself as a **board**: three short tables of *facts*. Reprint them
whole at every point below, so a reader can read any one on its own without scrolling back.

**Reprint it entire, don't diff it in prose.** A board is cheap, and a reader lands on exactly
one of them. The `Δ` column carries the movement. That's what makes a reprint informative
rather than noise.

### When

| Point | Why there |
|---|---|
| End of Phase 1 | The **baseline**. Everything later is movement measured from it. |
| End of Phase 5 | The tracker has changed. Milestone progress is now real. |
| Phase 6, after each PR you unstick | Build state moved, and it moved because of you. |
| Phase 6, after the group's PR opens | First run on new code. |
| Every CI poll while watching a run | Reprint instead of emitting a bare "still running" line. |
| End of the pass | The final board opens the report. |

Nothing else earns one. A board between two `forgejo-issue.sh` calls is noise. The cadence is
*state changed*, not *time passed*.

### What

Three tables, always in this order, always all three. An empty one says something ("no red
PR"), and a missing one reads as an oversight.

**Build**: one row per thing with a CI verdict. `main` first, then every open PR.

```markdown
| What | Head | CI | Merges | Δ since last board |
|---|---|---|---|---|
| [main](…/src/branch/main) | [f25030d](…/commit/f25030d) | ✅ [#412](…/actions/runs/412) | — | — |
| [#301](…/pulls/301) Extract the status pill | [a1b2c3d](…/commit/a1b2c3d) | ❌ Test, [#409](…/actions/runs/409) | ✖ conflict, 3 files | was ✔ (main moved under it) |
| [#305](…/pulls/305) Rework the deploy list | [9f0e112](…/commit/9f0e112) | ⏳ running | ✔ | new this board |
```

**Work**: one row per index anyone is holding, this pass included. This is the table that
stops two sessions colliding, so it lists other people's claims, not only yours.

```markdown
| Index | Held by | For | State |
|---|---|---|---|
| [#12](…/issues/12) Mailer transport unset | this pass | 14m | [fix/mailer-transport](…/src/branch/fix/mailer-transport) cut, 2 commits |
| [#14](…/issues/14) Digest email never sends | this pass | 14m | same branch, not started |
| [#33](…/issues/33) Rate-limit the API | another session | 3h | `⏳in-progress`, skipped |
```

**Progress**: milestone counts straight off `forgejo-milestone.sh list --state all`, plus what this pass has actually done.

```markdown
| Milestone | Open | Closed | Δ |
|---|---|---|---|
| [Wave 1: Signals and dev environment](…/milestone/3) | 4 | 9 | −1 open |
| [Wave 2: Dependencies and infra](…/milestone/4) | 6 | 2 | — |

This pass: 12 issues verified (7 trusted from a current comment), 3 comments added,
2 issues filed, 1 PR unstuck, 1 group started, 22m logged.
```

### How

```bash
forgejo-pr-list.sh --ci                    # index, title, head, base, mergeable, ci, labels, milestone
forgejo-issue-list.sh                      # index, title, state, labels, milestone
forgejo-milestone.sh list --state all      # id, title, state, open, closed, due
forgejo-time.sh total --mine               # seconds, then h-m-s
```

`main`'s build state is the one thing the tracker won't give you. The Actions API answers, but
not in the shape GitHub's docs describe. `forgejo-ci-runs.sh` reads it and hides the odd
shape:

```bash
forgejo-ci-runs.sh --branch main --limit 1    # run-id, index, status, branch, head-sha, title, url
```

Three things about that endpoint each produce a wrong cell. The script handles the first two.
Know them when you read its columns:

| | |
|---|---|
| **`?limit=` doesn't work** | The raw call can return hundreds of runs when you ask for a handful. `forgejo-ci-runs.sh` pages the list itself, so `--limit` works. |
| **There is no `conclusion`, `run_number`, or `head_branch`** | `status` (column 3) *is* the verdict: `success`, `failure`, `cancelled`, `skipped`, `running`. Reaching for GitHub's key names gets `None` back, which renders as a confidently blank cell. |
| **A pull request run has no branch name** | Column 4 holds `main` for a push to `main`, and `#328` for a PR's run. Match on it with `--branch`, rather than taking the first row. |

- **Every cell that names something is a link** (*Link everything you name*): indexes, commits,
  branches, runs, milestones. The `…` in the examples earlier is elision for width **in this
  file**. A board that ships one has a mistake, not a terse style.
- **`Δ` compares to the previous board, not to the start.** Leave it blank where nothing moved.
  Use a phrase, not a symbol, where the movement needs a reason (`was ✔ (main moved under it)`
  beats `✔→✖`).
- **State you couldn't read is `unknown`, never blank, and never a guess.** The runs API is the
  weakest link here. If it doesn't answer, `main`'s CI cell says `unknown` and the board still
  prints. A blank cell reads as "fine."
- **The board describes. It doesn't decide.** No recommendations, no next steps, and no
  narration of what you're about to do. Those belong to the plan table (Phase 6) and the report.
  Facts and their `Δ` only.

## Show the work: Screenshots and recordings, front and center

**Anything visual gets a screenshot, and the screenshot goes at the top.** Don't append it after
the prose, link it at the bottom, or promise it for later. A reviewer should see the change
before they read a word about it. Interaction-heavy work (a multi-step flow, dragging, an
animation, a state machine) gets a short recording or a Graphics Interchange Format (GIF) file instead. A strip of stills the reader
has to sequence themselves isn't a substitute.

- **In the PR body**: images first, then what changed and why. Show before and after for
  existing UI. Show one shot per state for new UI (empty, filled, error or flash). This is a
  hard requirement in VCS.md, *Pull requests*. A visual PR without them is incomplete, not
  merely terse.
- **In the chat report**: share them as soon as you verify the change, rather than waiting for
  the PR. Use `SendUserFile` so they render inline.
- **Getting them to render on Forgejo**: commit them under `docs/**/images/<topic>/` (or
  wherever the project's own docs keep media), and embed them by commit-pinned raw-branch address.
  Or upload them as PR attachments through the API. No script covers an attachment upload
  yet, and the guard refuses a direct `curl` write to `git.grey.ooo`, so commit the media
  instead. See VCS.md's *Pull requests* section.
- **Non-visual changes are exempt, and should say so.** One line in the report ("no UI
  surface") beats silence, which reads as an omission.

---

## Pre-flight checklist

Work through this before Phase 1. If a box doesn't hold, stop and resolve it. Starting the
pass on an unresolved box is how this skill lands a diff it had no permission for, or misses a
live claim and duplicates someone's work.

- [ ] **Every tracker write goes through a `forgejo-*.sh` script, never `gh`, `fj`, or `tea`**.
      Never use `gh`, not even for a read-only check.
- [ ] **You've decided the scope.** `$1` names a milestone, label, or index (a PR index
      narrows to unsticking that one PR). Otherwise the pass covers the whole tracker, open and
      closed, plus every open PR.
- [ ] **You know the project's quality gate**, and `allowed-tools` carries whatever running it
      needs. Phase 6 can't land a group without it.
- [ ] **You understand the commit permission, and nothing wider.** It covers exactly the
      branch Phase 6 creates for the group it starts, and a merge of `origin/main` into each
      conflicted PR branch it unsticks. A guarded rebase can replace that merge (`VCS.md`). Nothing
      else gets committed, and nothing gets a bare `--force`.
- [ ] **No AI-attribution trailers, ever.** Not in a commit message, not in a PR body, even if
      a harness-level reminder asks for one.
- [ ] **Doc-shaped output follows the project's own doc-style rule** (ASD-STE100, where the
      project's `CLAUDE.md` requires it).
- [ ] **You have the claiming and timing convention in hand**, per the timing table earlier. A
      sweep takes neither. A narrowed pass, a started group, and an unstuck PR all take both.
- [ ] **You have a logged-in Claude-in-Chrome tab on the repo.** Phase 4 reads and writes
      the story boards there. There's no API for them. See
      [Story-Boards.md](../../docs/Topics/Story-Boards.md).
- [ ] **You're ready to put a judgement call to `AskUserQuestion` rather than guessing.** See
      *Ask rather than guess: Use the dialog*, earlier.
- [ ] **You're primed to write every issue, comment, and PR body in ASD-STE100 style**: short
      sentences, one fact each, plain words. Lint each one with
      `bin/lint-prose-quality.php --file <path>` before it reaches a script (Phase 5, Phase 6).

## The pipeline

Phases 1 through 5 stay read-only in the repo. Phase 6 is where the tracker's plan becomes a
branch, a merge, and a pushed PR. The unstick loop and the "start the top group" steps both
live inside Phase 6, in that order. Phase 6 resolves every conflicted PR before it cuts the new
branch.

```mermaid
flowchart TD
    P1["Phase 1 — Gather\n(issues, PRs, mergeability)"] --> P2["Phase 2 — Verify each\nclaim against the code"]
    P2 --> P3["Phase 3 — Order into waves,\nthen group"]
    P3 --> P4["Phase 4 — Apply the ordering\n(milestones, labels, story boards)"]
    P4 --> P5["Phase 5 — Write back\n(comments, new issues, scoping)"]
    P5 --> P6A["Phase 6 — Post the plan table"]
    P6A --> P6B{"Any confirmed\nconflicted PR left?"}
    P6B -->|yes| P6C["Unstick it via\n/resolve-pr-conflicts, worst-first"]
    P6C --> P6B
    P6B -->|no more conflicts\nor budget spent| P6D["Pick the top group —\nnot blocked, needs-scoping,\nor already claimed"]
    P6D --> P6E["Claim every member,\nopen the ledger row"]
    P6E --> P6F["Branch off main"]
    P6F --> P6G["Implement,\ncommit per issue"]
    P6G --> P6H["Gate it, push,\nopen the PR — draft\nunless pure docs"]
    P6H --> P6I["Log the time,\nrelease every claim"]
    P6I --> P7["Phase 7 — Offer the\nnext pass as a chip"]
```

## Phase 1: Gather

Pull both states. Closed issues matter: they're what makes a milestone show real progress
rather than a bar stuck at zero.

```bash
forgejo-issue-list.sh --state open      # index, title, state, labels, milestone
forgejo-issue-list.sh --state closed    # the same columns
forgejo-milestone.sh list --state all   # id, title, state, open, closed, due
forgejo-label.sh list                   # id, name, color, description
```

Then read every issue in full: **the body *and* its comments** (`forgejo-issue-view.sh <idx>`,
`forgejo-comment.sh list <idx>`), not just the list output. `forgejo-comment.sh list` also
gives the comment ids. The comments are
where previous passes left their verification, and Phase 2 skips work on the strength of them. Note as you go which
issues are **title-only or underspecified**. Those get `needs-scoping` later, and sizing them,
not solving them, is the first job.

**Then pull the open PRs, with mergeability.** A backlog read without them is wrong in both
directions: it lists issues a PR has already fixed as outstanding, and it misses a stuck PR.

```bash
forgejo-pr-list.sh --ci --limit 100   # index, title, head, base, mergeable, ci, labels, milestone
git fetch --prune origin
```

`mergeable ✖` is a *candidate*, not a verdict. Forgejo also reports it for "still computing"
and "empty diff." Confirm every candidate with git, which stays read-only and touches no working
tree:

```bash
git merge-tree --write-tree --name-only origin/<base> origin/<head> >/dev/null 2>&1
# exit 1 → real conflict.   exit 0 → not this pass's problem.
```

Read `base` per PR rather than assuming `main`. Stacked PRs exist. Record, per confirmed
conflict: the index, the conflicting paths (drop the `>/dev/null` to see them), and which issues
its body says it closes. Phase 3 orders on that. Phase 6 acts on it.

This scan is the *only* PR work in Phases 1 through 5, and it stays read-only like the rest of
them.

### Ignore bot-owned tracking issues

Ignore every issue that carries the `ignore` label. Ignore a bot-owned tracking issue too, even
when it has no label yet. The main case is Renovate's Dependency Dashboard. It carries the title
"Dependency Dashboard" and the `renovate` user opened it. It lists bot updates and isn't work
to do. The user decided this on 2026-10-04. The user added the `ignore` label on 2026-10-13.

Don't read it for work. Don't group, label, or milestone it. Don't comment on it. Don't
admit it as a patient. Don't count it as open work. Reports don't list it as waiting. Don't
mention it at all when you meet it: not in a board, a table, a count, or a reply. Drop it from
the list before you print anything.

A Renovate PR is different. It's a normal PR and stays in scope.

**Print the first board here** (*The board*). Get it right before anything changes: everything
this pass reports later is movement from it.

## Phase 2: Verify each claim with the code

This is the phase that makes the pass worth running. Issue bodies are snapshots of what
someone believed at filing time. The repo has moved since.

**Verify a premise a previous pass already verified only if `main` has moved under it.** A
verification is *current* when a comment names the commit it checked, and nothing has touched
the paths it cites since. Trust a current verification. Re-checking it wastes effort instead of
showing diligence. This is the skill's rule, not a judgement call left to the operator. An issue that
survives several passes must accumulate progress, not one near-identical comment per pass.

```bash
git log --oneline <sha-from-the-comment>..origin/main -- <paths the comment cites>
```

| Comment on the issue | Do |
|---|---|
| Names a commit, and that `git log` check comes back **empty** | **Trust it.** Add no comment saying the same thing. Carry its findings into Phases 3 through 6 as if you had derived them. |
| Names a commit, and the paths **have** moved | Re-verify only what moved. Comment on the *delta*, not the whole premise again. |
| Names no commit | Re-verify. Comment with provenance this time (Phase 5), so the next pass doesn't have to. |
| No comments at all | Verify from scratch. This is the normal case, covered next. |

For everything that reaches this point, check the parts that are falsifiable:

| Claim in the issue | How to verify |
|---|---|
| A named file or line number | Read it. Line numbers drift, so cite the *current* `file:line`. |
| "X isn't happening at all" | Grep for X. A stale premise can reverse the issue's priority without warning. Say so in a comment rather than leaving it to rot. |
| "The `<cmd>` command should…" | Confirm the command exists (build scripts, a CLI entry point, a `Makefile`), and check `git log -S'<cmd>'` or `git log --diff-filter=A -- <path>` for **when** it landed. The shipped feature may already satisfy an issue filed before it landed. |
| A config key or env var | Read the config file that actually sets it. |
| "This breaks in CI" | `.github/workflows/*.yml` is the definition, but the *runs* live on Forgejo Actions. See the `blocked` rule below. |
| A size estimate ("small change") | Grep the impact. Sizing that disagrees with the code goes in a comment. |

**An issue an open PR already closes isn't a candidate for anything.** Match Phase 1's PR list
to the tracker using the `Closes #<idx>` lines in each PR body. Such an issue is neither
verified again nor started again. Its state is "answered, awaiting merge," and the only thing
this pass can do for it: unstick the PR (Phase 6). Say so in the plan table rather than
dropping it without a note. Skipping an issue that looks ready reads as an oversight.

Record, per issue, one of **still valid**, **stale premise**, **already fixed**, or
**underspecified**, and the evidence. Note also which files each issue touches. Phase 3 groups
on that. Anything that changed goes back to the tracker in Phase 5. Verification you don't
write down is verification the next person repeats. Verification you write down *without its
commit* is verification the next person can't trust.

**Bank what the code couldn't settle and ask it at the end of the phase.** Verification splits
questions in two. The repo answers some, and you answer those yourself. It can't answer the
rest, such as:

- *was this behaviour intended*
- *is this still wanted now that the surrounding feature shipped*
- *which of two contradictory statements in the body is the current one*

The second kind goes into one `AskUserQuestion` call once Phase 2 finishes, not into a comment
reading "unclear."

**Don't fix anything yet.** Verification stays read-only. Phase 6 is where work starts.

## Phase 3: Order into execution waves, then group

Ordering says what comes first. Grouping says what gets worked *together*. Both come out of the
same read of Phase 2's notes, so do them in one pass.

### Order into waves

By *dependency and signal quality*, not by severity alone.

0. **Ahead of everything: the PRs that can't merge.** They aren't a wave. They're work that's
   already done and merely stuck, so they come before the first wave, not inside it. Order them
   among themselves worst-first. Put a PR blocking an issue in an early wave ahead of one
   sitting on a quiet corner of the tree. Do the same for one whose conflict grows every time
   `main` moves, such as a lockfile, or a widely edited template.
1. **Anything that lies to you comes first.** A broken signal (a flaky check, a metric that
   under-reports, a log that swallows the error) invalidates every conclusion drawn while it's
   broken. That includes conclusions drawn during this triage.
2. **Then dev-environment friction**, which taxes every task after it.
3. **Then real dependencies.** A prerequisite must land first, so you can verify anything built
   on it. That means a migration before the feature that reads the column, auth before anything
   gated behind it, and a shared service before whatever calls it. State the dependency
   explicitly. "B needs A" is the reason B sits in a later wave, and a reviewer shouldn't have
   to re-derive it.
4. **Deferred and gated goes to `Wave X`, not to the last number.** Postponed work sits
   *outside* the sequence, not at the end of it. Numbering it `Wave 4`, when there are four
   waves, reads fine until the backlog earns a fifth. Then every wave added afterward appears
   to come *after* the parking lot. `X` never collides, so the numbered waves stay a contiguous
   run, and new ones append without a renumber.

The wave shape is generic. The *names* below are illustrative, not a fixed taxonomy. A repo's
actual backlog domains should replace "dependencies and infra" and "feature work" with whatever
it's actually building. What's load-bearing is the ordering principle, not the label text.
Detect milestones already in use with `forgejo-milestone.sh list --state all` and **extend, never duplicate** (a
second milestone with a near-identical title splits the progress bar):

| Wave (illustrative) | Holds |
|---|---|
| Wave 1: Signals and dev environment | Broken or misleading signals, CI and local-stack friction |
| Wave 2: Dependencies and infra | Real prerequisites (auth, migrations, shared services) that later waves build on |
| Wave 3: Feature work | Everything gated behind Waves 1 and 2 |
| Wave X: Deferred and gated | Blocked on something external, or postponed by choice |

**A milestone is an ordering, never a subject.** Once a programme of work grows past a handful
of issues, the temptation is to give it its own milestone, such as `Managed services`,
`Billing`, or `Mobile`. Don't. An issue gets exactly one milestone. A topic milestone buys
visibility for the topic by spending the issue's place in the queue, and the whole programme
drops out of the ordering. someones.computer did this and had to unpick it (2026-08-15). A
third of the tracker sat in a `Managed services` milestone, outside every wave, while
`--fields labels` said nothing about what those issues were.

Subject belongs on a **label**, where it costs nothing and stacks. An issue is then both *what
it's about* and *when it happens*. So when a cluster feels big enough to deserve its own
milestone, that's the signal to give it a label instead and split it across waves by
dependency. That's what that retirement turned into: three waves deep rather than one bucket
wide.

On a repo with no milestones yet, create the numbered waves plus the parking lot, named for
what this repo is actually building. Add waves as the backlog earns them:

```bash
forgejo-milestone.sh create "Wave 1: Signals and dev environment" --desc "Broken signals and dev-env friction, everything that invalidates or slows the work around it"
forgejo-milestone.sh create "Wave X: Deferred and gated" --desc "Blocked on something external, or postponed by choice"
```

The script reads the list first and exits 1 when the title exists. It lints the title and the
description, and sends nothing on a finding. See
[Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md#forgejo-milestonesh).

### Group issues that belong together

A wave is a batch of *ordering*. A group is a batch of *work*. **Issues that touch the same
code get one branch, one commit series, and one PR.** Worked apart, they conflict with each
other, get reviewed twice with the same context, and the second one ends up rebased onto the
first anyway. This doesn't override VCS.md's *one compact PR per distinct task*: a group **is**
the distinct task. The ceiling stays the diff a reviewer can hold in their head, not the issue
count.

Group when at least one of these holds:

| Test | Example |
|---|---|
| **Same files, overlapping edits**: working them apart guarantees a conflict | Two issues both rewriting the same service directory |
| **One is a strict prerequisite, too small to be its own PR** | "Add the column" and "show the column in admin" |
| **Neither is verifiable alone**: the check that proves one is the check that proves the other | A migration and the query that reads it |
| **Same root cause, filed more than once**: one change closes them all | Three reports of the same swallowed exception |

Don't group on:

- **Shared wave, milestone, label, or area alone.** "Both are Wave 1" isn't a reason. Wave 1 is
  where unrelated urgent things go.
- **"Both are small."** Two small unrelated changes are two small PRs, and they review faster
  that way.
- **A mixed group** where one member is `blocked` or `needs-scoping`. It drags the rest to its
  speed. Split it out and work the others.
- **A diff that stops being reviewable.** If a group grows past that mid-implementation, split
  it. Land what's coherent, and name the issue the follow-up branch takes in `## What's left`.

**Arguable groups go to the dialog.** Whether two issues are one job often turns on intent the
tracker doesn't record. A wrong call is expensive in both directions: a bad merge produces an
unreviewable PR, and a bad split produces two PRs that conflict. Batch the candidates into the
Phase 3 `AskUserQuestion` call, one question per candidate group, with options such as *one PR*
or *keep separate*, recommendation first. Clear-cut cases (the same root cause filed twice)
don't need asking.

**A group that overlaps a conflicted PR's files loses.** Phase 1 recorded the conflicting
paths. If the group you were about to start edits any of them, it becomes the next-best
candidate, not the top one. Starting it would add a third version of those lines to a merge
that already has two. Either unstick that PR first, then start the group with the moved
`main`, or take the next group. Say which you did and why.

Each group gets a **lead index**: the one whose outcome names the branch and the PR title.
Prefer the prerequisite, or the one a reader would recognise the work by.

## Phase 4: Apply the ordering to the tracker

Label taxonomy uses three orthogonal axes by default, so an issue normally carries one type,
one area, and optionally a status. Adapt the area column to what this repo is actually made
of. The type and status columns are project-agnostic:

| Axis | Labels |
|---|---|
| Type | `bug`, `feature`, `docs`, `chore`, `security` |
| Area | Whatever domains this repo's code falls into. Check `forgejo-label.sh list` for what's already in use before you mint new ones |
| Status | `needs-scoping` (title-only or underspecified), `blocked` (waiting on something external), `⏳in-progress` (claimed by a live session, never applied in bulk here, only to the issues of the group you start in Phase 6) |
| Bot-owned | Labels that a bot applies, such as Renovate's `dependencies`. Find them in `forgejo-label.sh list` and in the bot's config. Never add, remove, or rename them, and don't count one as the area. The bot applies them again and undoes your change |

Run `forgejo-label.sh list` first. Create only what's genuinely missing. Reusing a near-match beats
minting a synonym. But a cluster of four or more issues that no existing area describes has
earned its own label. Leaving it under a vaguer one is how a whole programme of work becomes
findable only by reading titles.

```bash
forgejo-label.sh create observability 1D76DB --desc "Logging, metrics, health and anything that reports state"
forgejo-issue.sh edit 12 --milestone "Wave 1: Signals and dev environment"    # one issue for each call
forgejo-issue.sh edit 14 --milestone "Wave 1: Signals and dev environment"
forgejo-issue.sh label 12 --add bug --add observability                       # --add adds, never replaces
forgejo-issue.sh label 12 --rm blocked                                        # --rm takes one off
```

**`--add` and `--rm` repeat in one call.** `forgejo-issue.sh label` finds each name first. A
name that doesn't exist exits 1 and changes nothing. `--milestone` takes a title, a numeric
id, or `none` to clear it. Call `edit` once for each issue. See
[Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md#forgejo-issuesh).

**The scripts find the repo from `git remote get-url origin` in `$PWD`.** Run one from anywhere
outside the repo, such as a scratch directory you `cd`'d to because that's where the output was
going, and it can't find the repo. Stay in the repo and redirect the output out instead, or pass
`--repo owner/name`.

**`--add` doesn't replace the set, whatever the label list you pass.** So listing an issue's
intended final labels leaves any extras in place. Dropping a label (`blocked` once an issue
becomes ready to act on, `needs-scoping` once it's scoped) needs `--rm`. An issue that gains one
label and loses another takes two flags, or two commands. Re-read the issue afterward with
`forgejo-issue-view.sh <idx>` (column 4 of its header row holds the labels). The script prints
`ok`, but only the re-read confirms the labels.

Assign **every** issue a milestone, closed ones included. That's what makes the `open` and
`closed` columns reflect reality. Verify with `forgejo-milestone.sh list --state all` when
you're done.

**A group shares one milestone.** Where the grouping crosses waves, the whole group takes the
*earliest* wave of any member. That's when the work actually happens, and leaving a member
behind in a later wave makes the backlog claim work is outstanding when its PR already closed
it. Say in the report that you pulled it forward.

**Record the group on each member**, or the next pass re-derives it from scratch. There's no
label for this. It goes in the first line of the member's Phase 5 comment:

```markdown
Grouped with #14, #19: one branch, lead #12.
```

Don't mint a `group-<n>` label. A label set that grows one entry per grouping decision is
unreadable within a month, and the grouping is a fact about *this* triage's plan. The next
pass can redraw it.

### Put every issue on a story board

**A milestone says when. A story board says what.** Each open issue gets both, in this
phase. [Story-Boards.md](../../docs/Topics/Story-Boards.md) holds the rule, the web routes,
and the reason they run in a browser. The consuming repo keeps its story table and its exempt
list in `docs/story-boards.md`. Read that file first.

1. **Run the check.** Open a logged-in Claude-in-Chrome tab on the repo's `/projects` page.
   Run [`story-board-check.js`](story-board-check.js) in it with `javascript_tool`. Paste the
   whole file. Its header lists the options and each list it gives back. The check takes
   more than 45 seconds, so the file returns at once. Poll `window.__sb.done` in more
   `javascript_tool` calls, then read `window.__sb.result`. See *The check* in
   [Story-Boards.md](../../docs/Topics/Story-Boards.md).
2. **Place each `unboarded` issue on the story it moves forward.** Pick from the repo's story
   table. Extend a story. Never start a board that copies one. Group members share one board,
   the same way they share one milestone.
3. **Ask when no story fits.** Put it to `AskUserQuestion`, and lead with a one-line recap:
   the issue, the story you'd start, and the nearest board that almost fits. Offer three
   choices: start the story, use the nearest board, or add it to the exempt list. Don't start a board, and
   don't touch the exempt list, without that answer.
4. **Write it.** Post to the add route with the internal `.id`, never the `#N`. One call can
   carry many issues for one board. It answers `{"ok":true}`. The new card lands in Backlog.
5. **Put each card in its column.** Run the check again with
   `window.STORY_BOARD_OPTIONS = { apply: true }` set first. It moves each `misplaced` card
   by the stage rules. Pass the issues a worker has as `working`. On a chunked board, pick
   the next chunk yourself when the check reports `noNextChunk`.
6. **Run it once more, with no options.** Every list empty is the only pass. Fix the exempt
   list and the story table in the repo's `docs/story-boards.md`, in the same PR as any other
   doc change of this pass, or report them.

**Only this session moves a card.** A worker you start never does, because every session
shares one browser login. Phase 6 moves the cards of the group it starts to In Progress, with
the same `apply` run, once the claim label is on.

**No logged-in tab is a stated outcome, not a skip.** Say in the report that the check didn't
run, and why. The ward's next round runs it again.

**Reading a failing run's log needs no browser.** `forgejo-ci-log.sh <job-id> --tail 80` reads
it directly. Find the ids with `forgejo-ci-runs.sh` and `forgejo-ci-jobs.sh`. See VCS.md's
*Pull requests* section for the steps. Reserve `blocked` for a genuine external decision. Say
which reason applies in a comment, so the next reader doesn't burn a cycle rediscovering the
boundary.

## Phase 5: Write back what you learned

Two outputs, both mandatory when the phase found anything:

- **New issues** for problems discovered during verification that nothing tracks yet. File
  them into the wave they belong to, labelled, at the same time you create them. Put each one
  on its story board in the same step (Phase 4, *Put every issue on a story board*).
- **Comments on existing issues** carrying what Phase 2 turned up: a narrowed root cause, a
  stale premise, corrected `file:line` references, sizing that contradicts the body. One
  comment per issue, not a running commentary, and **only where this pass learned something a
  comment already there doesn't say**. Restating a current verification is the failure Phase 2
  exists to prevent. A pass that adds no comment to an issue it trusted is working correctly.
  A **grouping is something learned**. An issue whose premise was already verified still gets
  a one-line comment if this pass put it in a group. That's new, and nothing else records it.

**Every verification comment opens with its provenance**, because that line is what lets the
next pass skip the work instead of repeating it:

```markdown
Verified as of commit `f807cdf` (2026-08-06), paths: `src/Service/Health/`, `config/services.yaml`.
```

Name the commit you checked (`git rev-parse --short origin/main`) and the paths you read. A
comment without it gets re-verified from scratch next pass. See the Phase 2 table.

```bash
forgejo-issue.sh comment 17 --body-file "$SCRATCH/comment-17.md"       # prints the comment id and the address
forgejo-comment.sh list 17                                             # comment-id, user, created, body
forgejo-comment.sh edit <comment-id> --body-file "$SCRATCH/comment-17.md"
```

**Send every multi-line body to a file first, and pass it as `--body-file`.** Inline
heredocs and quoted `--body` strings break on apostrophes, backticks, and `$(...)`.
This is a hard rule in the working agreement, and issue prose is exactly the text that
contains all three. Write the files to the session scratchpad, not into the repo.

**Write every issue body and comment in ASD-STE100 style, then lint it before it reaches
a script.** The script lints it again, and sends nothing on a finding (exit 65). Short sentences. One fact per sentence. Plain, active verbs. This is the same style
`CLAUDE.md`'s own "Documentation style" section already asks for in `docs/**`. A tracker entry
an agent must act on later deserves the same clarity a doc does. Check the file before the
script call, if this project has the linter wired up (agent-standards README, *Vale-based
ASD-STE100 linting*):

```bash
php bin/lint-prose-quality.php --file "$SCRATCH/comment-17.md"    # or the project's own path to it
```

Fix every finding it reports. Zero-tolerance, no advisory tier, including the vendored
Microsoft and Readability styles. If this project has no linter wired up, read the file once,
and use `docs/Topics/ASD-STE100.md`'s word table and "no semicolons" rule before it ships. Read
`docs/Topics/Prose-Primer.md` first to write a body that passes on the first run.

Use this issue-body shape when the analysis is partly inferred. The split is the point, so a
reader knows which half to trust:

```markdown
## Known facts
- <verified fact> (`src/Foo/Bar.php:42`)
- <verified fact> (landed in `abc1234`, 2026-05-01)

## What stays open
- <the inference>, not checked because <reason>
- <the unknown that changes the approach if it goes the other way>

## Done when
- [ ] <observable outcome, not "investigate X">
- [ ] <the check that proves it: a test name, a command, a web address>
```

Keep `Done when` items observable. "Investigate the mailer" isn't a completion criterion.
"The test mailbox receives a queued message, and the E2E test asserts it" is.

**Scoping is the dialog's clearest case.** A title-only issue has an answer that exists
nowhere but in the head of whoever filed it, and no amount of reading the code recovers it. A
confidently written body about the wrong feature is worse than the title was. Collect the
questions across *all* the `needs-scoping` issues. Ask the four that most change the approach
in one `AskUserQuestion` call. Write the answers into `## Known facts`, attributed so a
reader knows they came from the person who filed it, not from the code:

```markdown
- Digest emails are per-organisation, not per-user (confirmed during triage, 2026-08-07)
```

What you didn't get to ask goes under `## What stays open` as an open question, not
as a guess. `needs-scoping` stays on until it's answered.

A body rewrite uses `forgejo-issue.sh edit <idx> --body-file <file>`. It replaces the whole
body and lints the file for you. Record the same decision in a comment with
`forgejo-issue.sh comment`, which the script lints for you too.

**Board here too.** The write-back is the point at which milestone counts stop being whatever a
previous pass left and start reflecting this one, so Progress finally has a `Δ` worth reading.

## Phase 6: Show the plan, unstick the PRs, and start the top group

Triage ends with work started and reviewable, not with a report. Two kinds of work come out of
it, in this order: **the conflicted PRs Phase 1 confirmed**, then **the top group from Phase 3**,
often one issue, sometimes three. One branch, one PR, however many issues it closes.

### Post the plan before you touch anything

The tracker now holds the analysis, but nobody has *seen* it. Before the first edit, print one
compact table of the outstanding issues, what happens to each, and which you're taking:

**Conflicted PRs go in the same table, ahead of the issues.** They're the first thing this
pass does, so they're the first thing the reader sees:

```markdown
| Index | Wave | Status | This pass |
|---|---|---|---|
| [#301](…/pulls/301) Extract the status pill | n/a | **conflict** (3 files) | **Unsticking first**: closes [#28](…/issues/28) |
| [#305](…/pulls/305) Rework the deploy list | n/a | **conflict** (1 file) | **Unsticking**: lockfile only |
| [#12](…/issues/12) Mailer transport unset | 1 | ready | **Starting**: lead of the group below |
| [#14](…/issues/14) Digest email never sends | 1 | ready | **Starting**: same transport, one PR |
| [#19](…/issues/19) Mailpit missing from compose | 1 | ready | **Starting**: the check that proves both |
| [#22](…/issues/22) Admin pagination | 3 | ready | Next pass: depends on nothing here, just lower |
| [#27](…/issues/27) CI flake in E2E | 1 | `blocked` | Needs a CI log. Browser-session task |
| [#28](…/issues/28) Status pill wraps on mobile | 1 | ready | Nothing: [#301](…/pulls/301) closes it once it merges |
| [#31](…/issues/31) "Improve onboarding" | 2 | `needs-scoping` | Scoped this pass, awaiting an answer on … |
| [#33](…/issues/33) Rate-limit the API | 2 | `⏳in-progress` | Held by another session |
```

Then write **one or two sentences on why that group and not another.** The reason is the
deliverable, not the table. Name the dependency or the shared file that makes them one job,
and the reason the next-highest candidate lost. If a conflicted PR's files pushed a group down
the order (Phase 3), say that here. A reader who disagrees should be able to say so *now*.
That's the whole point of showing it before the work, not in the closing report.

Keep it to the issues that are actually open and in scope. A table of forty rows communicates
nothing. Every index is a clickable link with the address written out in full. The `…` here is
elision for width in this file, not a form to copy (*Link everything you name*).

### Then unstick the PRs that can't merge

This pass resolves every conflict Phase 1 confirmed with `git merge-tree`, worst-first per
Phase 3, **before it cuts the new branch**. Don't reimplement the resolution here. Run
`/resolve-pr-conflicts <index>` for each, or read
`.claude/skills/resolve-pr-conflicts/SKILL.md` and follow it. Everything that's easy to get
wrong is already written down there, and it mustn't be re-derived:

- reading the PR owner's body and comments before you merge into their branch
- finding or creating a working tree
- merging and never rebasing
- resolving on the merits rather than defaulting to `--ours` or `--theirs`
- the marker sweep
- proving it with the gate the changed files earn
- the merge-commit message shape
- the comment telling the PR owner their branch moved

What this pass narrows:

| | |
|---|---|
| Scope | **Textual conflicts only**: the PRs `git merge-tree` exited 1 on. `resolve-pr-conflicts` also chases *stale red CI* (clean merge, red run, failure already fixed on `main`). That half needs Actions logs and a before and after test run per PR, and it isn't triage. Leave it, and say in the report that a `/resolve-pr-conflicts` sweep would pick it up. |
| Budget | If there are more conflicted PRs than the pass can carry, resolve in Phase 3's order and stop when the next one would crowd out starting a group. Unstuck PRs and a started group are the deliverable. A pass that resolved eight merges and started nothing has become a different skill. Whatever remains goes in the Phase 7 chip, named. |
| Both sides intentional | `/resolve-pr-conflicts` hands these back because it has no dialog. **This skill does.** A conflict whose resolution is a product decision is exactly what `AskUserQuestion` is for. Resolve everything mechanical across *all* the in-scope PRs first and bank the judgement calls. Then fire one dialog, recommendation first. Then commit and push. Leaving several merges open at once while you do is the normal state (they're separate worktrees), not a mistake. Only if the user declines the dialog does it become a hand-back. Leave the merge unmade rather than guessing at semantics. |
| Hand back | A dirty worktree, a diverged branch, a `⏳in-progress` label, or a resolution nobody answered: leave it unmerged, say what the question is, and move on to the next PR. |
| Claim and time | Per PR index, as the table at the top of this file says. Claim and open a ledger row before the first `git merge`. Log and release when you push or hand back. PRs and issues share one index space, so these are the same commands. |
| Board | **One after each PR, pushed or handed back**, not one at the end of them all. Its Build row is the whole result. `✖ conflict, 3 files` becoming `✔`, with a run on your merge commit, is what "unstuck" means, and a reader watching a sweep of four wants to see it happen three times. |
| Not yours | Merging the PR, or arming auto merge on it. You unblocked the review. You aren't the review. |

### Then start it

1. Pick the highest-priority **group** in Wave 1 whose members are none of `blocked`,
   `needs-scoping`, or already claimed with `⏳in-progress`. A single ungrouped issue is a
   group of one and competes on the same footing. If the top item *is* `needs-scoping`, scoping
   it (rewriting the body to the shape shown earlier, with the answers from Phase 5's dialog)
   **is** the work.
2. **Claim every member and open the ledger row.** Put the `⏳in-progress` label *and* the
   claim line naming this host and session on each index (VCS.md, *Claiming work in flight*).
   Use `forgejo-issue.sh label <idx> --add "⏳in-progress"` and `forgejo-issue.sh comment <idx>
   --body-file <file>` for each member.
   Add one row in `time-ledger.md` for the group, under its lead index. Do both before the
   branch and before the first edit. A claim staked after the fact prevents nothing. A start
   time written down when you remember it's a guess, not a measurement. An unclaimed member is
   exactly what another session will pick up and duplicate.
3. Branch off `main` with a conforming name: `<type>/<short-description>` per VCS.md's
   *Branching* section. **Name it for the outcome, not for the indexes.** Use
   `fix/mailer-transport-missing`, never `fix/issues-12-14-19`:

   ```bash
   git switch -c fix/mailer-transport-missing main
   ```

4. Begin the implementation. **Commit per issue within the group** where the diff separates
   cleanly. One branch doesn't mean one commit, and a reviewer reading `Add the column` then
   `Show the column in admin` gets the change in the order you reasoned through it.

   **The group is a plan, not a contract.** If the work shows the members are less related than
   they looked, split it there. Maybe different edits touch the shared file in unrelated ways,
   or one member opens into something far larger. Finish and land what's coherent. Drop the claim
   and the milestone pull-forward on the rest, and say so in the report. Discovering that in the
   code is the grouping working. Carrying an unreviewable PR to the end to honour a Phase 3
   decision isn't.
5. **Land it as a PR before you hand back.** A branch nobody can see isn't delivered work, and
   this worktree isn't a place to leave it. Run [`/all-good`](../all-good/SKILL.md) before
   staging. It catches what a plain `git status` doesn't: a gitignored `.env.local` picked up
   while reproducing an issue, or a stash from an earlier false start. That way nothing is still
   sitting in the worktree once this group's PR is open. Gate, commit, push, and open:

   ```bash
   git status                      # stage only what belongs to this group's issues
   <your quality gate>              # see README, Requirements on the consuming project
   git commit -F "$SCRATCH/commit-msg.txt"
   git push -u origin <branch>

   # Which of these you run is decided by the diff, not by how done it feels:
   git diff --name-only main...HEAD | ./scripts/docs-only-change.sh   # if the repo ships one; else apply VCS.md's rule by hand
   forgejo-pr.sh create 'WIP: …' --base main --body-file "$SCRATCH/pr-body.md"
   forgejo-pr.sh create '…'      --base main --body-file "$SCRATCH/pr-body.md"   # docs-only
   ```

   The script lints the title and the body, and sends nothing on a finding (exit 65). See
   [Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md#forgejo-prsh).

   | | |
   |---|---|
   | Draft | Start the title with `WIP:`. `forgejo-pr.sh create` writes the title as you give it, and `forgejo-pr.sh draft <index>` puts the prefix back later. Open the draft **at the first push**, not when you finish the work. A draft parks incomplete work. A branch stays Work In Progress (WIP) until the work is complete and the local gate passes (VCS.md, *Work in progress*). **In pull request mode only:** ready is the signal that you finished the work. It doesn't wait for CI. Track CI and mergeable on their own, because they gate the merge. In ask-permission mode, the existing rule stays. Ask before every commit and push. |
   | **Unless the diff is pure docs** | Then it can go **ready as soon as the text is complete and the lint passes locally** (VCS.md, *Pure-docs pull requests*). If it's already complete and linted at the first push, open it ready, with no `WIP:` prefix. The whole gate is a markdown lint, and CI's docs-only path runs that same lint and nothing else. Classify the diff with the repo's own script where it has one. Don't eyeball the file list. **Never pair it with `[skip ci]`**, which leaves the PR with no run, no green, and no way out of draft even if you wanted one. A scoping decision mid-implementation can turn a code PR into a docs-only one. Re-run the classifier rather than trusting the shape you started with. |
   | Title | The outcome the change delivers, in one imperative line. It becomes the squash-merge subject, not a list of the issues it closes. The body has those. |
   | Body | **Screenshots or a recording first** if anything visual changed, at the top of the body, before the prose (*Show the work*). Then what changed and why, how you verified it, and **a `Closes #<idx>` line for every issue in the group** (one per line, since Forgejo closes only what it can parse). A grouped PR opens with one sentence on *why these landed together*, so a reviewer doesn't read the extra scope as scope creep. Write it in ASD-STE100 style and lint it before the `forgejo-pr.sh create` call, same as a comment (Phase 5). |
   | Then | Watch the run (`watch-pr.sh <index>`) and fix what's red. **Each poll reprints the board** rather than emitting a bare "still running," so the wait is legible instead of silent. **In pull request mode, ready doesn't wait for CI.** Drop the `WIP:` prefix (`forgejo-pr.sh ready <index>`) when you finish the work, then keep watching the run. In ask-permission mode, ask first. That also starts any checks the CI config gates on `draft != true`. A leftover `WIP:` becomes the merge subject. |
   | Not yours | **Merging.** Don't merge it, don't arm auto merge, and don't ask CI to do either. Review is someone else's job, and the PR is where they do it. |

   **Unfinished work still gets the PR.** Running out of scope, hitting a blocker, or getting
   handed back mid-implementation are the cases this exists for. Push what there is, leave it
   draft, and give the body a `## What's left` section naming the next concrete step. That
   applies to a docs-only PR too. *Unfinished* beats *pure docs*, because there the `WIP:` is
   telling the truth about something the lint can't see. The only pass that opens nothing is
   one where no group started at all, because everything was `blocked`, or because unsticking
   the conflicted PRs took the whole pass. Say which in the report rather than skipping it
   without a note. The unstuck merges are that pass's deliverable.
6. **Log the summed minutes and release every claim when you stop working.** Handing back,
   running out of scope, or hitting a blocker all count. Close the open ledger row at the
   current clock, add up every unlogged row for the group, and write the total. A blocker you
   discover *is* still work, so log it. The only pass that logs nothing is one where
   you opened a row and then did nothing behind it.

   | Group of | Ledger |
   |---|---|
   | One issue | The whole summed time to that index: `forgejo-time.sh add <idx> 47m`, then stamp `logged` on the rows. |
   | Several | **Apportion the one measured total across the members** by the share of the work each accounts for. Floor it at `1m` so no member reads zero, and make the split add up to the total. Say in the report that you apportioned the figures from a single measured total rather than measuring them individually. This pass works a group as one thing, so per-member rows would be fiction either way. An apportioned figure you flagged is honest. An unflagged one isn't. |

   The `⏳in-progress` label **and its claim line** come off **every** member on every one of
   those paths. A released lead with a still-claimed sibling is the exact dead claim the
   convention exists to prevent. Release with `forgejo-comment.sh delete <comment-id>` and
   `forgejo-issue.sh label <idx> --rm "⏳in-progress"`. `forgejo-time.sh total <idx>` showing
   the entry on each, with no ledger row left open, is what closes the pass.

## Phase 7: Offer the next pass

One pass starts **one group** and leaves the rest sitting there. Recount after the write-back.
If anything worth acting on is still open, hand it forward as a background-task chip rather
than as a sentence in the report that nobody can select:

```bash
forgejo-issue-list.sh --state open
forgejo-pr-list.sh --ci --limit 100
```

Spawn **one** chip (`spawn_task`) when at least one open issue remains that this pass didn't
start, **or a conflicted PR is still unmerged**:

| Field | Content |
|---|---|
| `title` | Imperative, ≤ 60 chars: `Triage the next wave (7 issues open)`, or `Unstick 3 conflicted PRs, then triage` when the conflicts are what's left |
| `tldr` | One or two plain sentences: what the next session will pick up. No paths, no indexes. |
| `prompt` | Self-contained. It runs with none of this conversation. Name the repo, and say to run `/issue-triage`. Link indexes as full addresses, since nothing resolves `#12` outside a Forgejo field. Carry forward what this pass established, so the next one re-verifies rather than re-derives. Include the wave assignment. Include **the groups Phase 3 drew and why**. Include the group this pass started: indexes, branch, **and the PR it opened**. Include **every conflicted PR still unresolved**, its conflicting paths, and the reason it's still open. That's either out of budget, or needing the PR owner. The second case isn't a `/issue-triage` job. Name `/resolve-pr-conflicts` or a human instead. Include the indexes it skipped as `blocked` or `⏳in-progress`. A group or a confirmed conflict the next pass would have to rediscover from the code is the most expensive thing to leave out. |

Don't spawn a chip when:

- nothing is open and every open PR merges clean, or
- every remaining open issue is `blocked` or held by another session's `⏳in-progress`, and
  every remaining conflict needs the PR owner. A re-triage would only re-read them. Say that in
  the report instead. That's the useful signal.

The chip is an **offer**: it appears for the user and does nothing until they select it, so it
starts no second triage on its own and needs no permission. Superseding an earlier chip from
this session means `spawn_task` first, then `dismiss_task` the old id, never the reverse, or a
selection lands on nothing between the two.

## Script cookbook

See [Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md) for the call form and the output
of each script.

| Task | Command |
|---|---|
| List issues | `forgejo-issue-list.sh --state open`. It prints index, title, state, labels, and milestone |
| Read one issue | `forgejo-issue-view.sh <idx>` |
| Rewrite an issue body | `forgejo-issue.sh edit <idx> --body-file <file>` |
| Set milestone (one issue) | `forgejo-issue.sh edit <idx> --milestone "<milestone>"` |
| Add a label (**never** replaces) | `forgejo-issue.sh label <idx> --add "bug"`. `--add` repeats |
| Remove labels | `forgejo-issue.sh label <idx> --rm "blocked"` |
| Create issue | `forgejo-issue.sh create "…" --body-file <file>` |
| Close an issue | `forgejo-issue.sh close <idx>` |
| Create milestone | `forgejo-milestone.sh create "…" --desc "…"` |
| Milestone progress | `forgejo-milestone.sh list --state all` |
| Create label | `forgejo-label.sh create X RRGGBB --desc "…"` |
| List labels | `forgejo-label.sh list` |
| Add comment | `forgejo-issue.sh comment <idx> --body-file <file>` |
| List comments | `forgejo-comment.sh list <idx>` |
| Edit comment | `forgejo-comment.sh edit <id> --body-file <file>` |
| Check whether a previous verification is still current | `git log --oneline <sha-from-comment>..origin/main -- <cited paths>`. Empty means trust it, don't re-verify (Phase 2). |
| The commit to stamp a comment with | `git rev-parse --short origin/main` |
| Open PRs, mergeability, and claims | `forgejo-pr-list.sh --ci --limit 100`. It prints index, title, head, base, mergeable, ci, labels, and milestone |
| Confirm a conflict (no checkout) | `git merge-tree --write-tree --name-only origin/<base> origin/<head>` → exit 1 means a real conflict |
| The conflicting paths | Same, without `>/dev/null`. Names print before the blank line. |
| Resolve one | `/resolve-pr-conflicts <index>`. Mechanics live in `.claude/skills/resolve-pr-conflicts/SKILL.md`, not here. |
| Open the issue's PR (draft) | `forgejo-pr.sh create "WIP: …" --base main --body-file <file>` |
| Check whether the diff is pure docs | `git diff --name-only main...HEAD \| ./scripts/docs-only-change.sh` (where the repo ships one) → `true` means it goes **ready** once complete and linted (VCS.md, *Pure-docs pull requests*) |
| Promote it when the work finishes (pull request mode only) | `forgejo-pr.sh ready <index>` |
| Wait for a PR's checks and merge state | `watch-pr.sh <index>` |
| A PR's CI state, once | `forgejo-pr-status.sh <index>` |
| The checks of one commit | `forgejo-statuses.sh <sha> --latest` |
| Actions runs | `forgejo-ci-runs.sh`. `status` (column 3) is the verdict. Column 4 is the branch, or `#<n>` for a PR run. |
| The jobs of a run | `forgejo-ci-jobs.sh <run-id>` |
| A run's log | `forgejo-ci-log.sh <job-id> --tail 80`. Get `<run-id>` from `forgejo-ci-runs.sh` and `<job-id>` from `forgejo-ci-jobs.sh` first, see VCS.md's *Pull requests* section. |
| Start timing a group | Open a `time-ledger.md` row under the lead index, `started` = `date -u +%FT%TZ` |
| Log the elapsed time | `forgejo-time.sh add <idx> 47m`, then `forgejo-time.sh total <idx>`. One entry per group member (Phase 6). |
| Claims, the claim line, the liveness check | VCS.md, *Claiming work in flight*. Not repeated here. |
| Board, build state of every PR | `forgejo-pr-list.sh --ci --limit 100` |
| Board, build state of `main` | `forgejo-ci-runs.sh --branch main --limit 20`. Say `unknown` if it doesn't answer, never blank. |
| Board, progress | `forgejo-milestone.sh list --state all`, `forgejo-time.sh total --mine` |
| Owner/repo for links | `git remote -v` → `origin`. Case-sensitive, and not necessarily the directory name. |
| Canonical web address for an index | `forgejo-issue-view.sh <idx>`, column 7 of the header row. Resolves `/issues/` or `/pulls/` for you. |
| Attach a screenshot to a PR | No script covers an upload yet, and the guard refuses a direct `curl` write to `git.grey.ooo`. Commit the media instead (VCS.md, *Pull requests*) |

## Output

**Screenshots and recordings first** if the pass touched anything visual, before the tables,
not after them. **Then the final board** (*The board*), with its `Δ` column measured from the
*first* board rather than the previous one. This is the only board that answers "what did the
whole pass move," and a reader who skips everything below it should still get that. Then the
wave table: milestone, issue count, and the one-line reason placing that wave where it sits.
Then, in order:

1. **Corrections**: issues whose premise was stale or already fixed, with the evidence.
2. **Filed**: new issues created (index, title, wave).
3. **Commented**: issues that gained information, one line each on what the comment added. Say
   also how many issues carried a **current** verification you trusted instead of re-checking
   (Phase 2). A pass that re-verified nothing because nothing had moved is a good pass, and the
   count is the only evidence of it.
4. **Grouped**: every group drawn, its members and lead, the test from Phase 3 that put them
   together, and which groupings the dialog decided rather than you. Note any group you pulled
   forward a wave, and any you split mid-implementation and why.
5. **Unstuck**: every PR that conflicted. Per PR, give one line per conflict saying which side
   won and why (the only thing a reviewer can't reconstruct from the diff). Add what you ran to
   prove it, the CI state where you stopped watching, and the time logged. Then the ones you
   left: index, conflicting paths, and whether it was budget or a decision that needed the PR
   owner. If nothing conflicted, one line saying every open PR merges clean. That's a result,
   not an empty section. Note if any PR merges clean but shows red, since that's
   `/resolve-pr-conflicts`'s other half and out of scope here.
6. **Blocked**: what's waiting, and on what.
7. **Started**: the group (every index), the branch name, and what the change is. Include the
   PR, and whether it's still draft with what remains before it isn't. Say that every member
   carries `⏳in-progress` **and a claim line**, and give the time logged. Say whether you
   summed it from ledger rows or estimated it, and whether you apportioned it across members.
8. **Asked**: the questions put to the dialog and the answers taken, including any you had to
   answer yourself because the user dismissed the dialog. Short: one line each.
9. **Already claimed**: issues and PRs you passed over because another session holds them, and
   any claim you judged stale and took anyway.
10. **Next pass**: how many issues are still open, how many conflicts are still unresolved, and
    that the chip is there to pick them up. If you spawned no chip, say which of the two reasons
    in Phase 7 applies.

Every index, PR, commit, and path in that report is a link (*Link everything you name*).

**The board gets reprinted. The plan table doesn't.** They fail in opposite directions, which
is why the rule differs:

- **The board repeats on purpose.** It's the pass's state, and a reader who lands on the last
  message must be able to read it there without scrolling. Reprint it whole, every time.
- **Phase 6's plan table doesn't.** It's a one-off statement of intent, already on screen a
  few messages up. Report the *delta* from it: a group you split, a candidate you took
  instead, a conflict that turned out to need the PR owner, an issue that turned out blocked.
  If nothing diverged from the plan, say that in a line.

**The numbered sections carry reasoning the board can't.** The board says a PR went `✖ → ✔`.
*Unstuck* says which side of each conflict won and why. Don't restate a cell in prose. If a
section has nothing to add beyond what the board already shows, it's one line pointing at it.

No summary of the steps you just performed. The tracker is the artefact. The report is the
diff from what a reader already knew.
