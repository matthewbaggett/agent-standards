---
name: ask-me-questions
description: Harvest the open decisions out of the Forgejo tracker and the codebase, put them to the user as multiple-choice questions, and write the answers back so the issues become buildable
argument-hint: "[scope]  optional: an issue/PR index, label, or milestone to search instead of the whole tracker"
allowed-tools: AskUserQuestion, Bash(forgejo-*), Bash(bin/forgejo-*), Bash(tools/forgejo/*), Bash(git *), Bash(rg *), Bash(date *), Read, Grep, Glob, Edit, Write, mcp__visualize__read_me, mcp__visualize__show_widget, mcp__ccd_session__spawn_task, mcp__ccd_session__dismiss_task, mcp__ccd_session_mgmt__list_sessions, mcp__ccd_session_mgmt__send_message
---

Find the decisions nobody has made yet and get them made. The tracker is full of work that
can't start. It's not hard work. A question in the middle of it has no answer: what period a
debit covers, what happens at a zero balance, whether the retention window is 30 days or 90.
Those are the user's to answer and nobody else's. Each one blocks real work while it sits
there.

The deliverable isn't a list of questions. It's a tracker where someone writes the answers down,
`needs-scoping` comes off, and the next session can start building without asking anything. A
pass that asks eight good questions and writes none of them back has done nothing.

**Ask in popups, not in prose.** Every question goes through `AskUserQuestion` with concrete
options. A wall of open-ended prose asked in the chat is the failure mode this skill exists
to replace. Phase 3 is the craft.

**Post each question on the issue first.** A popup reaches only a user who sits at the screen.
Post the question as a comment on the issue or the pull request it belongs to, and then ask it
in the popup. The user can answer in the popup, or on Forgejo. Phase 3 gives the comment shape
and the answer rules. The rule is in [the working agreement](../../docs/Topics/VCS.md#working-agreement-mode).

**Forgejo (`git.grey.ooo`) is canonical. Never use `gh`.** A write to the tracker goes
through a script of `tools/forgejo/` (`forgejo-issue.sh`, `forgejo-comment.sh`,
`forgejo-time.sh`). Each script lints its own text. A read goes through a read script, such as
`forgejo-issue-list.sh`, `forgejo-issue-view.sh`, or `forgejo-pr-list.sh`. See
[Forgejo-Scripts.md](../../docs/Topics/Forgejo-Scripts.md) and
`.claude/agent-standards/docs/Topics/VCS.md`, the project's Version Control System (VCS) doc.

**This pass writes to the tracker, never to the code.** It needs no commit permission and
must not take any: no `git commit`, no `git push`, no branches. `Edit`/`Write` are for
scratchpad files (issue bodies staged for a `forgejo-*.sh` script), not for repo source. A decision that
implies a code change becomes an issue, not a diff.

**Claiming and timing** follow `.claude/agent-standards/docs/Topics/VCS.md` (*Claiming work in
flight*, *Tracking time*) exactly: the `⏳in-progress` label with a claim line naming this
host and session, a row in `time-ledger.md` opened before the first edit, and
`forgejo-time.sh add <idx> <duration>` at the end. The claim and the release use
`forgejo-issue.sh label`, `forgejo-issue.sh comment`, and `forgejo-comment.sh delete`, with the
claim line worded as VCS.md words it. What applies here:

| Scope | Claim | Ledger row |
|---|---|---|
| A sweep of the whole tracker | **No.** A sweep isn't work on one index. | **No** (VCS.md, *What gets timed*) |
| `$1` narrowed to one index whose body you rewrite | **Yes**, before the first edit | **Yes**, the whole pass owes it |

**An issue carrying `⏳in-progress` is under work right now. Don't search it, and don't touch
its body.** Someone is editing it under you, and an unknown in an issue in flight is theirs to
raise, not yours to harvest. Skip it and say so.

Read `CLAUDE.md` and `.claude/agent-standards/CLAUDE.md` before writing any issue text. The
house style applies to issue bodies as much as to docs.

**Argument `$1` (optional):** an issue/PR index, label, or milestone to search. Empty means the
whole tracker plus the code.

---

## Pre-flight checklist

Work through this before Phase 1. If a box doesn't hold, stop and resolve it. Starting the
harvest on an unresolved box is how this skill spends a popup on something the repo already
answers, or writes to code it has no permission to touch.

- [ ] **Every tracker write goes through a `forgejo-*.sh` script, never `gh`, `fj`, or `tea`.**
- [ ] **The scope is clear.** `$1` names an issue/PR/label/milestone, or the pass covers the
      whole tracker plus the code.
- [ ] **This pass takes no commit permission.** It writes to the tracker only: no `git commit`,
      no `git push`, no branches. A decision that implies a code change becomes an issue.
- [ ] **Skip an issue that already carries `⏳in-progress`, and leave its body untouched.**
      Someone is editing it right now.
- [ ] **Every question goes through `AskUserQuestion`, never as open-ended prose in chat.**
- [ ] **Every visual comparison is shown inline in the chat, immediately above the popup that asks about it.**
- [ ] **Every question is on its issue as a `❓ Question:` comment before its popup opens.**
- [ ] **The claim/ledger rule is clear.** A sweep of the whole tracker takes neither. `$1`
      narrowed to one index takes both, before the first edit.
- [ ] **Primed to write every issue body and comment in ASD-STE100 style.** Use short
      sentences, one fact each, and plain words. Lint each one with
      `bin/lint-prose-quality.php --file <path>` before it reaches a script (Phase 5).

## The pipeline

```mermaid
flowchart TD
    A["Phase 1 — Harvest the unknowns\n(recent chat first, then issue bodies, needs-scoping, blocked,\nPRs, TODOs, code, contradictions)"] --> B["Phase 2 — Cut to what only\nthe user can answer"]
    B --> C["Phase 3 — Draft questions,\nask in batches of up to 4"]
    C --> D{"More batches queued?"}
    D -->|yes| E["Re-read the remaining questions —\nan answer can kill or reshape them"]
    E --> C
    D -->|no| F["Phase 4 — Chase each answer's\nconsequences"]
    F --> G["Phase 5 — Write the answers\nback to the tracker"]
    G --> H["Phase 6 — Offer the next pass\nas a chip, if unknowns remain"]
```

## Phase 1: Harvest the unknowns

Sweep every source. Read the recent chat first. The tracker's `## What stays open`
section is the richest after that: `/issue-triage` writes its open questions into the issue
body under a fixed heading, on purpose, for this skill to pick up.

| Source | How to find it |
|---|---|
| **The recent chat** | Read the last few turns of the conversation. Anchor on your own last open question or blocker, and take every question still unanswered after it. A run with no such question skips this row. |
| **Answers given on Forgejo** | A comment that starts with `❓ Question:` and still has no answer. Read it with `forgejo-comment.sh list <idx>`. Phase 3, *Read the answer*, says what counts. Settle each one before you ask anything new |
| **`## What stays open`** sections in issue bodies | `forgejo-issue-view.sh <idx>` across the tracker. This is the direct handoff from `/issue-triage`, already stated as decisions. |
| `needs-scoping` issues | `forgejo-issue-list.sh --label needs-scoping`. This lists titles only. The unknown is the whole body. |
| `blocked` issues | The label says "waiting on something external." Read the comment: sometimes the block is a **decision**, and this pass unblocks it. |
| Open PRs | `forgejo-pr-list.sh`, plus `## What's left` sections and review comments whose question never got an answer. |
| A TODO/backlog doc, where the repo keeps one | Unchecked items whose text carries an open design choice ("still open for bring-your-own endpoints: per-swarm credentials, timeouts, circuit-breaking"). |
| Code | `rg -n 'TODO\|FIXME\|@todo\|for now\|anticipated\|assume' <src dirs>`. Docblocks hedging a design are unknowns someone wrote down and walked away from. |
| Dead-end abstractions | An enum case nothing writes, a nullable column nothing sets, an interface with one implementation, and a comment about the second. The shape says someone deferred a decision. |
| Contradictions | Docs say X, code does Y. The unknown is which one is true. |

Record each as: **the question, where it came from (`file:line` or `#<idx>`), and what stays
blocked while it has no answer.** That last column drives Phase 2.

## Phase 2: Cut the list to what only the user can answer

Most harvested unknowns aren't questions for the user. Asking them anyway is the failure this
phase prevents: a popup that the repo already answers spends the user's attention on something
you should have read yourself.

| Kill it when | Instead |
|---|---|
| **The code answers it.** "Does the meter clip to a window?" | Go read the code. Grep it, cite the `file:line`, move on |
| **The tracker answers it.** A comment or a merged PR already decided it | Trust it. If the body still lists it as unknown, that's a **write-back** in Phase 5, not a question |
| **The house style answers it.** Naming, table-vs-prose, branch naming, test layout | `CLAUDE.md` and the surrounding code decide it. Follow the convention and say you did |
| **Nothing changes on either answer.** Both branches produce the same work | Not a decision. Drop it |
| **It's a preference with an obvious default** and a cheap reversal | Pick the default, state the assumption in the write-back, and let the user correct it |

What survives is a question that meets three tests. **(a)** Only the person who owns the
product can answer it. **(b)** It changes what gets built. **(c)** It's currently blocking or
mis-aiming real work.

**A recent chat question ranks first.** Each open question from the recent chat that blocks
the work goes ahead of every tracker question, whatever the impact. The user just heard it.
Put it in the first `AskUserQuestion` call. Run it through the kill table like any other
unknown, but don't drop it only because the tracker is silent on it.

Rank the other survivors by **impact**: how much work stays blocked, or gets built wrong,
without an answer. An issue changing the scheduler outranks one changing which colour a banner is. You
won't ask all (Phase 3 caps the pass), so the ranking decides what makes the cut.

**Sequence what depends on what.** If answer A changes what question B should even be, don't
put them in the same batch. Ask A, then draft B with the answer in hand.

## Phase 3: Draft the questions

This is the phase that makes the pass worth running. A good question is a **decision already
worked out to the point of options**, where the user's job is to pick, not to design.

### The bar for a question

- **Carry the evidence in the question text.** The `file:line`, the issue index, the one fact
  that makes the choice live. Never make the user go and look something up to answer you.
- **State the consequence, not the mechanism.** "Refuse the next deploy" and "let the balance
  go negative and chase it" are decisions. "Set `CreditTransactionType::Debit`" is plumbing.
- **Ask about the world, not the code.** The user picks outcomes. You pick the implementation.

### The bar for an option

- **Every option is a real, implementable position** with a distinct consequence spelled out
  in its `description`. Not `Yes` / `No` / `Not sure`.
- **Recommend, and earn it.** Put your recommendation first with `(Recommended)` in the label.
  Make it follow from evidence in the repo: an existing pattern, a doc, the cheaper
  reversal. An unsupported recommendation is noise. A question with no recommendation makes
  the user do the analysis you should have done.
- **Mutually exclusive**, unless you set `multiSelect: true`. That's right for "which of
  these are in scope," and wrong for "which one of these."
- **Never add your own "Other."** The tool appends one and takes free text through it.

### Mechanics

| | |
|---|---|
| Per call | **1 to 4 questions**, each with **2 to 4 options**. Batch what belongs to one decision area so the user answers a topic in one sitting |
| `header` | **≤ 12 chars**, a noun, such as `Zero balance`, `Retention`, or `Debit period` |
| `multiSelect` | Use it for "pick all that apply" only, and phrase the question to match |
| `preview` | Optional extra inside the popup. It is not where a visual comparison lives. Show the comparison inline first (see *Show visual comparisons inline*), then keep `preview` for a short text version of the same thing |
| Pass cap | **~3 calls, ~12 questions.** Ask the highest-impact questions first. The rest become the Phase 6 chip. A pass that empties the backlog of unknowns in one sitting has stopped being a conversation |

### Show visual comparisons inline, above the popup

A choice that is easier seen than described gets a picture in the chat. This covers two
layouts, two issue-body rewrites, two `Done when` lists, two config shapes, two diagrams, or
two before/after states. Never put the comparison only in a popup `preview`. The popup can
hide the chat, and a preview is small and text-only.

- **Render it inline in the session**, with `mcp__visualize__show_widget` (call
  `mcp__visualize__read_me` first, once per session, without narrating it). Show the options
  side by side. Label each one with the same letter and name as its popup option.
- **Put it immediately above the questions.** The visual is the last thing in the chat before
  the `AskUserQuestion` call. Send it in the same turn, directly before the call, with no
  other tool call or prose between them. If a batch holds several comparisons, show all of
  them, in question order, then ask.
- **Keep it to the comparison.** One line of context at most. The question text and option
  descriptions in the popup still carry the evidence and the consequence.
- **No widget tool?** Put a fenced text or table comparison in the message directly above the
  call. Do not skip the comparison.
- **A comparison that fits in one line** needs no visual. Describe it in the option.

### Post the question first

Before each popup, post its question as one comment on the issue it blocks. A question with
no issue goes on the pull request, or on a new issue (Phase 5). Write the body to a file in the
scratchpad, lint it, and send it with `forgejo-issue.sh comment <idx> --body-file <file>`.
Note the comment id that the script prints.

```markdown
❓ Question: What happens at a zero balance?
- A (recommended): refuse the next deploy. Running services stay up.
- B: let the balance go negative, and bill later.
Reply here, or edit a line into this comment that starts with `Answer:`.
```

The first line starts with `❓ Question:` and holds the recap. Each option has its cost. The
recommendation comes first, with its reason.

### Read the answer

After the post, open the popup. Then read the answer from the first place that holds one.

| Where | What counts |
|---|---|
| The popup | The option or the free text that the user gives |
| A reply | A new comment below the question comment |
| A marker line | A line that starts with `Answer:` in the question comment, with text after it. Read the comment again with `forgejo-comment.sh list <idx>`. An empty `Answer:` line is no answer |

**When two answers disagree, the newer one wins.** A reply has its creation time. The marker
line has the edit time of the question comment (`updated_at`). The popup has the time it
closed. Name both answers and the winner in the report. Never drop the loser.

**Close the question in the comment.** Edit the comment with `forgejo-comment.sh edit <id>
--body-file <file>`. Change the first line to `✅ Answered:` and keep the recap. Add one line,
`Answer: <the answer>`, and the date. A later pass then skips the comment, and the
[triage loop](../triage-loop/ROUND.md) (bead 1d) skips it too. The answer then follows Phase 5.

A popup can get no answer, because the user is away or dismisses it. Then leave the
`❓ Question:` comment open, and go on with the work that needs no answer. Bead 1d finds the
answer later, whether it arrives as a reply or as a marker line.

### Between batches

Don't fire all three calls back to back. After each one, write the answers down (Phase 5 can
run incrementally), then **re-read the remaining questions**. An answer routinely kills or
rewrites the ones behind it. Asking a question the user has already implicitly answered
is the same waste as asking one the code answers.

If an answer comes back as free text through "Other," treat it as the decision. Where it opens
a further fork, ask the follow-up in the next batch rather than guessing.

## Phase 4: Chase the answer to its consequences

An answer isn't always self-contained. Before writing it back, check what it just changed:

- **Does it unblock anything else?** A decided `blocked` issue loses the label.
- **Does it contradict a doc?** `docs/**` claiming otherwise is now wrong. File it (this pass
  doesn't edit code or docs).
- **Does it make a `Done when` item observable?** "Investigate the billing period" becomes "the
  code writes a debit per calendar month, and the test asserts one row per org per month."
- **Does it create new work?** File it in Phase 5.

## Phase 5: Write the answers back

**The write-back is the deliverable.** Every answer lands on the tracker before the pass ends.

| What you learned | Where it goes |
|---|---|
| A decision on a bullet under `## What stays open` | Move the bullet up into `## Known facts`, rewritten as the decision. Edit the body. Don't just comment, or the next reader still reads it as open |
| A `needs-scoping` issue now scoped | Rewrite the body to the full shape (below), then `forgejo-issue.sh label <idx> --rm needs-scoping` |
| A block that was a decision, now made | `forgejo-issue.sh label <idx> --rm blocked` |
| Scope the answers opened up | A new issue (`forgejo-issue.sh create`), labelled, milestoned, and on its story board at creation. See [Story-Boards.md](../../docs/Topics/Story-Boards.md) |
| A decision that doesn't belong to any existing issue | A new issue, so it isn't only in a chat log |

Issue bodies keep the house shape. The split is the point, so the next reader knows which
half to trust:

```markdown
## Known facts
- <the decision> — decided 2026-08-07, `#310`
- <verified fact> (`src/Service/Usage/UsageMeter.php:42`)

## What stays open
- <the unknown that is still open, and why it wasn't asked this pass>

## Done when
- [ ] <observable outcome>
- [ ] <the check that proves it: a test name, a command, a URL>
```

**Every decision carries provenance: the date, and the fact that it came from a
`/ask-me-questions` pass.** This way the next session reads it as settled rather than
re-litigating it:

```markdown
Decided 2026-08-07 (`/ask-me-questions`): debits are written per calendar month.
A zero balance refuses the *next deploy* and leaves running services up.
```

**Every multi-line body goes to a file first, then you pass it as `--body-file`.** Inline
heredocs and quoted `--body` strings break on apostrophes, backticks and `$(...)`, and
decision prose contains all three. Write to the session scratchpad, never into the repo.

```bash
forgejo-issue.sh comment <idx> --body-file "$SCRATCH/comment-<idx>.md"
forgejo-issue.sh edit <idx> --body-file "$SCRATCH/body-<idx>.md"   # replaces the whole body
```

`forgejo-issue.sh comment` and `forgejo-issue.sh edit --body-file` lint the file and send
nothing on a finding (exit 65). `edit --body-file` replaces the whole body, so write the full
new body, not a patch.

**Write each file in ASD-STE100 style, then lint it, before the script runs.**
Short sentences. One fact per sentence. Plain, active verbs.

```bash
php bin/lint-prose-quality.php --file "$SCRATCH/body-<idx>.md"    # or the project's own path to it
```

Fix every finding it reports. Zero-tolerance, no advisory tier. If this project has no linter
wired up, read the file once, using `docs/Topics/ASD-STE100.md`'s word table and "no
semicolons" rule instead. `docs/Topics/Prose-Primer.md` is the one-page form of both, to read
before you draft.

Re-read each issue afterwards with `forgejo-issue-view.sh <idx>`.
`forgejo-issue.sh label` prints `ok`, but only the re-read shows that a label came off.

## Phase 6: Offer the next pass

The cap means unknowns remain. Recount, and if any survived Phase 2 unasked, hand them
forward as a background-task chip rather than a sentence nobody can select:

| Field | Content |
|---|---|
| `title` | Imperative, ≤ 60 chars, such as `Answer the remaining 9 open decisions` |
| `tldr` | One or two plain sentences on what the next session will ask about. No paths, no indexes |
| `prompt` | Self-contained: it runs with none of this conversation. Name the repo, say to run `/ask-me-questions`, and list the surviving questions **with their sources and impact**, so Phases 1 and 2 don't run again. Carry the decisions this pass made so the next one doesn't contradict them. |

Don't spawn a chip when nothing survived unasked, or when everything left is on issues another
session holds with `⏳in-progress`. Say that instead. It's the more useful signal.

**A pass that a `/triage-loop` consult chip started spawns no chip.** Its prompt names the
nurse's worktree. After the write-back, send that session the report the prompt specifies:
the updated issue links, the issues now fit for admission, and the questions still open. The
nurse offers the next consult. A second chip from here is a consult the nurse can't see.
`spawn_task` before `dismiss_task` when superseding an earlier chip, never the reverse.

## Script cookbook

| Task | Command |
|---|---|
| Issues by label | `forgejo-issue-list.sh --label needs-scoping`. It prints index, title, state, labels, and milestone |
| Read one issue in full | `forgejo-issue-view.sh <idx>` |
| Its comments, with ids | `forgejo-comment.sh list <idx>` (id in column 1, body in column 4) |
| Rewrite a body | `forgejo-issue.sh edit <idx> --body-file "$SCRATCH/body-<idx>.md"` |
| Record a decision as a comment | `forgejo-issue.sh comment <idx> --body-file <file>` |
| Drop a label | `forgejo-issue.sh label <idx> --rm "needs-scoping"` |
| File what an answer opened up | `forgejo-issue.sh create "…" --body-file <file>` |
| Put a new issue in a milestone | `forgejo-issue.sh edit <idx> --milestone "<title>"` |
| Open PRs and their bodies | `forgejo-pr-list.sh`, then `forgejo-issue-view.sh <idx>` (it reads a pull request body too) |
| Today's date for provenance | `date -u +%F` |
| Timing and claims | VCS.md, *Tracking time* (a `time-ledger.md` row) and *Claiming work in flight* |

## Output

Lead with the decisions, not the process.

1. **Decided.** One line per answer: the question, what the user chose, and the issue it landed
   on. This is the report. Everything else is supporting detail.
2. **Unblocked.** Issues that lost `needs-scoping` or `blocked`, and are now startable.
3. **Filed.** New issues the answers opened up (index, title, wave).
4. **Answered without asking.** Unknowns Phase 2 killed because the code or the tracker
   already settled them, with the `file:line` or index that settled it. A pass that resolved
   unknowns without spending a popup on them did its best work here, and this is the only
   place it shows.
5. **Still open.** What survived unasked and why (cap, or it depends on an answer not given
   yet), and that the chip is there to pick it up.
6. **Skipped.** Issues held by another session's `⏳in-progress`.

No recap of the phases you just ran.
