---
name: ask-me-questions
description: Harvest the open decisions out of the Forgejo tracker and the codebase, put them to the user as multiple-choice questions, and write the answers back so the issues become buildable
argument-hint: "[scope]  optional: an issue/PR index, label, or milestone to mine instead of the whole tracker"
allowed-tools: AskUserQuestion, Bash(tea *), Bash(git *), Bash(rg *), Bash(date *), Read, Grep, Glob, Edit, Write, mcp__ccd_session__spawn_task, mcp__ccd_session__dismiss_task
---

Find the decisions nobody has made yet and get them made. The tracker is full of work that
cannot start — not because it's hard, but because a question in the middle of it has no
answer: what period a debit covers, what happens at a zero balance, whether the retention
window is 30 days or 90. Those are the user's to answer and nobody else's, and each one
blocks real work while it sits there.

The deliverable is **not** a list of questions. It is a tracker where the answers are written
down, `needs-scoping` has come off, and the next session can start building without asking
anything. A pass that asks eight good questions and writes none of them back has done nothing.

**Ask in popups, not in prose.** Every question goes through `AskUserQuestion` with concrete
options — a wall of open-ended prose asked in the chat is the failure mode this skill exists
to replace. Phase 3 is the craft.

**Forgejo (`git.grey.ooo`) is canonical. Use `tea`, never `gh`** — see
`.claude/agent-standards/docs/Topics/VCS.md`.

**This pass writes to the tracker, never to the code.** It needs no commit permission and
must not take any: no `git commit`, no `git push`, no branches. `Edit`/`Write` are for
scratchpad files (issue bodies staged for `tea`), not for repo source. A decision that
implies a code change becomes an issue, not a diff.

**Claiming and timing** follow `.claude/agent-standards/docs/Topics/VCS.md` (*Claiming work in
flight*, *Tracking time*) exactly — the `⏳in-progress` label with a claim line naming this
host and session, a row in `time-ledger.md` opened before the first edit, and
`tea times add <idx> <duration>` at the end. What applies here:

| Scope | Claim | Ledger row |
|---|---|---|
| A sweep of the whole tracker | **No** — a sweep is not work on one index | **No** (VCS.md, *What gets timed*) |
| `$1` narrowed to one index whose body you rewrite | **Yes**, before the first edit | **Yes**, the whole pass is owed to it |

**An issue carrying `⏳in-progress` is being worked right now — do not mine it and do not
touch its body.** Someone is editing it under you, and an unknown in an issue in flight is
theirs to raise, not yours to harvest. Skip it and say so.

Read `CLAUDE.md` and `.claude/agent-standards/CLAUDE.md` before writing any issue text — the
house style applies to issue bodies as much as to docs.

**Argument `$1` (optional):** an issue/PR index, label, or milestone to mine. Empty means the
whole tracker plus the code.

---

## Pre-flight checklist

Work through this before Phase 1. If a box does not hold, stop and resolve it — starting the
harvest on an unresolved box is how this skill spends a popup on something the repo already
answers, or writes to code it has no permission to touch.

- [ ] **Forgejo via `tea`, never `gh`.**
- [ ] **Scope is decided** — `$1` names an issue/PR/label/milestone, or the pass covers the
      whole tracker plus the code.
- [ ] **No commit permission is taken** — this pass writes to the tracker only: no `git commit`,
      no `git push`, no branches. A decision that implies a code change becomes an issue.
- [ ] **An issue already carrying `⏳in-progress` is skipped, body untouched** — someone is
      editing it right now.
- [ ] **Every question goes through `AskUserQuestion`, never as open-ended prose in chat.**
- [ ] **The claim/ledger rule is in hand** — a sweep of the whole tracker takes neither. `$1`
      narrowed to one index takes both, before the first edit.
- [ ] **Primed to write every issue body and comment in ASD-STE100 style** — short sentences,
      one fact each, plain words — and to lint each one with `bin/lint-prose-quality.php --file <path>`
      before it reaches `tea` (Phase 5).

## The pipeline

```mermaid
flowchart TD
    A["Phase 1 — Harvest the unknowns\n(issue bodies, needs-scoping, blocked,\nPRs, TODOs, code, contradictions)"] --> B["Phase 2 — Cut to what only\nthe user can answer"]
    B --> C["Phase 3 — Draft questions,\nask in batches of up to 4"]
    C --> D{"More batches queued?"}
    D -->|yes| E["Re-read the remaining questions —\nan answer can kill or reshape them"]
    E --> C
    D -->|no| F["Phase 4 — Chase each answer's\nconsequences"]
    F --> G["Phase 5 — Write the answers\nback to the tracker"]
    G --> H["Phase 6 — Offer the next pass\nas a chip, if unknowns remain"]
```

## Phase 1 — Harvest the unknowns

Sweep every source. The first is the richest: `/issue-triage` writes its open questions into
the issue body under a fixed heading, deliberately, for this skill to pick up.

| Source | How to find it |
|---|---|
| **`## What is *not* established`** sections in issue bodies | `tea issues <idx>` across the tracker — the direct handoff from `/issue-triage`, already stated as decisions |
| `needs-scoping` issues | `tea issues list --state open --labels needs-scoping` — title-only. The unknown is the whole body |
| `blocked` issues | The label says "waiting on something external". Read the comment: sometimes the block is a **decision**, and this pass unblocks it |
| Open PRs | `tea pulls list --state open --fields index,title,labels`, plus `## What's left` sections and review comments whose question was never answered |
| A TODO/backlog doc, where the repo keeps one | Unchecked items whose text carries an open design choice ("still open for BYO endpoints: per-swarm credentials, timeouts, circuit-breaking") |
| Code | `rg -n 'TODO\|FIXME\|@todo\|for now\|anticipated\|assume' <src dirs>` — docblocks hedging a design are unknowns someone wrote down and walked away from |
| Dead-end abstractions | An enum case nothing writes, a nullable column nothing sets, an interface with one implementation and a comment about the second. The shape says a decision was deferred |
| Contradictions | Docs say X, code does Y. The unknown is which one is meant to be true |

Record each as: **the question, where it came from (`file:line` or `#<idx>`), and what is
blocked while it has no answer.** That last column drives Phase 2.

## Phase 2 — Cut the list to what only the user can answer

Most harvested unknowns are not questions for the user. Asking them anyway is the failure this
phase prevents: a popup that the repo already answers spends the user's attention on something
you were supposed to go and read.

| Kill it when | Instead |
|---|---|
| **The code answers it.** "Does the meter clip to a window?" | Go read the code. Grep it, cite the `file:line`, move on |
| **The tracker answers it.** A comment or a merged PR already decided it | Trust it. If the body still lists it as unknown, that is a **write-back** in Phase 5, not a question |
| **The house style answers it.** Naming, table-vs-prose, branch naming, test layout | `CLAUDE.md` and the surrounding code decide it. Follow the convention and say you did |
| **Nothing changes on either answer.** Both branches produce the same work | Not a decision. Drop it |
| **It's a preference with an obvious default** and a cheap reversal | Pick the default, state the assumption in the write-back, and let the user correct it |

What survives is a question that is **(a)** answerable only by the person who owns the
product, **(b)** changes what gets built, and **(c)** is currently blocking or mis-aiming
real work.

Rank survivors by **blast radius** — how much work is blocked, or would be built wrong. An
issue changing the scheduler outranks one changing which colour a banner is. You will not ask
all of them (Phase 3 caps the pass), so the ranking decides what makes the cut.

**Sequence what depends on what.** If answer A changes what question B should even be, they
are not askable in the same batch — ask A, then draft B against the answer.

## Phase 3 — Draft the questions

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
- **Recommend, and earn it.** Put your recommendation first with `(Recommended)` in the label,
  and make it follow from evidence in the repo — an existing pattern, a doc, the cheaper
  reversal. A recommendation with no reason behind it is noise. A question with no
  recommendation makes the user do your analysis.
- **Mutually exclusive**, unless you set `multiSelect: true` — which is right for "which of
  these are in scope" and wrong for "which one of these".
- **Never add your own "Other".** The tool appends one and takes free text through it.

### Mechanics

| | |
|---|---|
| Per call | **1–4 questions**, each with **2–4 options**. Batch what belongs to one decision area so the user answers a topic in one sitting |
| `header` | **≤ 12 chars**, a noun — `Zero balance`, `Retention`, `Debit period` |
| `multiSelect` | Use it for "pick all that apply" only, and phrase the question to match |
| `preview` | Use it when the choice is easier seen than described — the two competing issue-body rewrites, the two `Done when` lists, two shapes of a config block |
| Pass cap | **~3 calls, ~12 questions.** Ask the highest-blast-radius questions first. The rest become the Phase 6 chip. A pass that empties the backlog of unknowns in one sitting has stopped being a conversation |

### Between batches

Do not fire all three calls back to back. After each one: write the answers down (Phase 5 can
run incrementally), then **re-read the remaining questions** — an answer routinely kills or
rewrites the ones behind it, and asking a question the user has already implicitly answered
is the same waste as asking one the code answers.

If an answer comes back as free text through "Other", treat it as the decision and, where it
opens a further fork, ask the follow-up in the next batch rather than guessing.

## Phase 4 — Chase the answer to its consequences

An answer is rarely self-contained. Before writing it back, check what it just changed:

- **Does it unblock anything else?** A decided `blocked` issue loses the label.
- **Does it contradict a doc?** `docs/**` claiming otherwise is now wrong — file it (this pass
  doesn't edit code or docs).
- **Does it make a `Done when` item observable?** "Investigate the billing period" becomes "a
  debit is written per calendar month and the test asserts one row per org per month".
- **Does it create new work?** File it in Phase 5.

## Phase 5 — Write the answers back

**The write-back is the deliverable.** Every answer lands on the tracker before the pass ends.

| What you learned | Where it goes |
|---|---|
| A decision on a bullet under `## What is *not* established` | Move the bullet up into `## What is established`, rewritten as the decision. Edit the body — don't just comment, or the next reader still reads it as open |
| A `needs-scoping` issue that is now scoped | Rewrite the body to the full shape (below), then `tea issues edit <idx> --remove-labels needs-scoping` |
| A block that was a decision, now made | `tea issues edit <idx> --remove-labels blocked` |
| Scope the answers opened up | A new issue, labelled and milestoned at creation |
| A decision that doesn't belong to any existing issue | A new issue, so it isn't only in a chat log |

Issue bodies keep the house shape — the split is the point, so the next reader knows which
half to trust:

```markdown
## What is established
- <the decision> — decided 2026-08-07, `#310`
- <verified fact> (`src/Service/Usage/UsageMeter.php:42`)

## What is *not* established
- <the unknown that is still open, and why it wasn't asked this pass>

## Done when
- [ ] <observable outcome>
- [ ] <the check that proves it: a test name, a command, a URL>
```

**Every decision carries provenance — the date and that it came from a `/ask-me-questions`
pass** — so the next session reads it as settled rather than re-litigating it:

```markdown
Decided 2026-08-07 (`/ask-me-questions`): debits are written per calendar month.
A zero balance refuses the *next deploy* and leaves running services up.
```

**Every multi-line body goes to a file first and is passed as `"$(cat <file>)"`.** Inline
heredocs and quoted `--description` strings break on apostrophes, backticks and `$(...)`, and
decision prose contains all three. Write to the session scratchpad, never into the repo.

```bash
tea issues edit <idx> --description "$(cat "$SCRATCH/body-<idx>.md")"
tea comments add <idx> "$(cat "$SCRATCH/comment-<idx>.md")"
```

**Write each file in ASD-STE100 style, then lint it, before either `tea` call runs.** Short
sentences. One fact per sentence. Plain, active verbs.

```bash
php bin/lint-prose-quality.php --file "$SCRATCH/body-<idx>.md"    # or the project's own path to it
```

Fix every blocking finding — a word from the avoid-list, or a semicolon. An advisory note is a
judgement call, not a blocker. No linter wired up on this project? Read the file once against
`docs/Topics/ASD-STE100.md`'s word table and "no semicolons" rule instead.

Re-read each issue afterwards. `tea issues edit` prints the body, not the label set, so its
output is not confirmation that a label came off.

## Phase 6 — Offer the next pass

The cap means unknowns are left. Recount, and if any survived Phase 2 unasked, hand them
forward as a background-task chip rather than a sentence nobody can click:

| Field | Content |
|---|---|
| `title` | Imperative, ≤ 60 chars — `Answer the remaining 9 open decisions` |
| `tldr` | One or two plain sentences on what the next session will ask about. No paths, no indexes |
| `prompt` | Self-contained — it runs with none of this conversation. Name the repo, say to run `/ask-me-questions`, list the surviving questions **with their sources and blast radius** so Phases 1–2 don't run again, and carry the decisions this pass made so the next one doesn't contradict them |

Don't spawn a chip when nothing survived unasked, or when everything left is on issues another
session holds with `⏳in-progress`. Say that instead — it's the more useful signal.
`spawn_task` before `dismiss_task` when superseding an earlier chip, never the reverse.

## `tea` cookbook

| Task | Command |
|---|---|
| Issues by label | `tea issues list --state open --labels needs-scoping --fields index,title,labels` |
| Read one issue in full | `tea issues <idx>` |
| Its comments | `tea comments list <idx> --output json` — entries have no `user` key |
| Rewrite a body | `tea issues edit <idx> --description "$(cat "$SCRATCH/body-<idx>.md")"` |
| Record a decision as a comment | `tea comments add <idx> "$(cat <file>)"` |
| Drop a label | `tea issues edit <idx> --remove-labels "needs-scoping"` — `-L` only *adds*. No combined form exists |
| File what an answer opened up | `tea issues create --title "…" --description "$(cat <file>)"` |
| Open PRs and their bodies | `tea pulls list --state open --fields index,title,labels`, then `tea pulls <idx>` |
| Today's date for provenance | `date -u +%F` |
| Timing and claims | VCS.md, *Tracking time* / *Claiming work in flight* — with the scratchpad-timer override above |

## Output

Lead with the decisions, not the process.

1. **Decided** — one line per answer: the question, what was chosen, and the issue it landed
   on. This is the report. Everything else is supporting detail.
2. **Unblocked** — issues that lost `needs-scoping` or `blocked`, and are now startable.
3. **Filed** — new issues the answers opened up (index, title, wave).
4. **Answered without asking** — unknowns Phase 2 killed because the code or the tracker
   already settled them, with the `file:line` or index that settled it. A pass that resolved
   unknowns without spending a popup on them did its best work here, and this is the only
   place it shows.
5. **Still open** — what survived unasked and why (cap, or it depends on an answer not given
   yet), and that the chip is there to pick it up.
6. **Skipped** — issues held by another session's `⏳in-progress`.

No recap of the phases you just ran.
