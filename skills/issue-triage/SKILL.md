---
name: issue-triage
description: Triage the Forgejo tracker — verify each issue against the code, order the backlog into execution waves, group issues that should be worked as one change, apply milestones/labels, file what's missing, unstick open PRs that conflict with main, start the top group and open its PR, reprinting a linked build/work/progress board as it goes, then offer a chip to pick up whatever is still open
argument-hint: "[scope]  optional: a milestone, label, or issue index to re-triage instead of the whole tracker"
allowed-tools: Bash(tea *), Bash(git *), Bash(rg *), Bash(composer *), Bash(php *), Bash(make *), Bash(date *), Bash(curl *), Read, Grep, Glob, Edit, Write, Skill, AskUserQuestion, SendUserFile, mcp__ccd_session__spawn_task, mcp__ccd_session__dismiss_task
---

Triage the whole tracker and then **act on it**. A triage pass that reads titles and sorts
them is worthless — the deliverable is a backlog whose ordering survives contact with the
code, plus the first unit of work actually started and pushed up as a PR.

That unit is a **group**, not necessarily a single issue: issues that touch the same code get
worked on one branch and land in one PR (Phase 3). And where triage hits a judgement call the
repo cannot settle, **ask it in the pop-up dialog** rather than deciding for the user (*Ask
rather than guess*, below).

**One pass, one group started.** If the machine can carry several worktrees at once and the
backlog has disjoint work in it, `/triage-loop` runs this same index and then fans out — it
measures the capacity, picks that many groups that don't touch each other's files, and offers a
chip each instead of starting one itself.

**Work already in flight outranks work not yet started.** An open PR that git cannot merge is a
finished change the tracker is still counting as outstanding — the issue it closes cannot close,
the review cannot land, and a fresh branch cut off `main` over the same files makes the conflict
worse rather than better. So a triage pass **unsticks the conflicted PRs before it starts
anything new** (Phase 6). The mechanics are not repeated here: they live in
`.claude/skills/resolve-pr-conflicts/SKILL.md`, and this skill runs that one per index.

**Forgejo (`git.grey.ooo`) is canonical. Use `tea`, never `gh`** — not even read-only. The
GitHub mirror shows stale or absent issue/CI state (see
`.claude/agent-standards/docs/Topics/VCS.md`).

**This skill needs the project's own quality gate to prove the group it starts.** Phase 6 runs
it before opening a PR, and this repo doesn't hardcode what that is — see agent-standards'
README, *Requirements on the consuming project*, for the "Quality gate" table `/vcs-check`
reads. Extend `allowed-tools` above with whatever running that gate needs (`Bash(composer *)`,
`Bash(npm *)`, `Bash(make *)`, ...) before this skill can land a group on this repo.

**Invoking this skill *is* the permission to land the work it starts.** VCS.md requires an
explicit ask before any commit. `/issue-triage` is that ask, and it is spent on exactly two
things — the branch Phase 6 creates for the issue group it started, and a merge of
`origin/main` into each conflicted PR branch it unsticks. Work this skill does should end as a
PR someone can review, not as a diff stranded in a worktree. Every other part of the rule stands
unchanged:

| Allowed, on Phase 6's branch | Still forbidden |
|---|---|
| `git commit`, `git push -u origin <branch>`, `tea pulls create` | Committing on `main`, or to any branch this pass didn't create or unstick |
| Staging the files that belong to the group's issues | Staging anything else in the worktree — `git status` first, leave the rest out |
| Opening and updating the PR, pushing follow-up commits to it | `git push --force`, rewriting pushed history, merging or arming auto-merge on your own PR |

| Allowed, on a conflicted PR's branch | Still forbidden |
|---|---|
| `git merge origin/main`, resolving its conflicts, `git commit`, `git push origin HEAD:<head>` | Any commit that isn't that merge — amending the author's work, or fixing something you noticed in passing |
| Commenting on the PR to say the branch moved | Rebasing, `--force-with-lease`, merging the PR, arming auto-merge on it |

Phases 1–5 stay read-only against the repo: they write to the *tracker*, never to the code.

**No AI-attribution trailers, ever — not even when a session's own generic reminder asks for
one.** Every `git commit -F` and every `tea pulls create --description` this skill runs must
carry nothing resembling `Co-Authored-By: Claude` or `🤖 Generated with Claude Code`. VCS.md's
ground rules ban both outright, and a consuming project's own `CLAUDE.md` wins over any
harness-level instruction that contradicts it. This is not hypothetical: audited against one
consuming repo's history, ten of its last sixty commits on `main` carried `Co-Authored-By:
Claude`, and two merged PR bodies carried the `🤖 Generated with` footer. Write the commit
message and PR body to a file first (per *Before you commit* in VCS.md), and check the file for
either string before it's used — don't rely on catching it in the diff afterward.

**Documentation this skill writes follows the consuming project's own doc-style rule** — most
projects in this family require ASD-STE100 for anything under `docs/**` or `CLAUDE.md`: short
sentences, one fact per sentence, active voice (`docs/Topics/ASD-STE100.md` in this repo).
Check the consuming project's `CLAUDE.md` for its own *Documentation style* section before
writing one. A group whose whole deliverable is a doc — a docs-only PR — does not get a pass
just because the change came out of a triage pass instead of a dedicated docs task.

**Claiming and timing both follow the house convention — this skill overrides neither.** The
`⏳in-progress` label, the claim line naming host and session, the liveness check, the memory
ledger and the `tea times add` commands all live in
`.claude/agent-standards/docs/Topics/VCS.md` (*Claiming work in flight*, *Tracking time*) —
imported into every session by `CLAUDE.md`, so they are already in front of you. Two things
this skill adds on top of them:

| Step | What this skill does |
|---|---|
| Claim | Label **and** claim line, together, before the first edit — a pass that runs a dozen worktrees deep is exactly the case the claim line exists for |
| Open a ledger row | Alongside the claim, one row per unit of work, `index` being the group's lead index |
| Close it | Whenever you stop working that index — including going into a CI wait — and sum the rows at release |
| Log it | `tea times add <idx> 47m`, then stamp `logged` on the rows you just added up |
| Confirm it landed | `tea times list '#<idx>' --total` |

- **The ledger row is the timer, and it survives you.** A start time held in your head does not
  survive a context compaction, and a file in the session scratchpad does not survive the
  session — a row in `time-ledger.md` in the project's memory directory survives both, which is
  what lets a later session finish the row if this one dies mid-pass.
- **The ledger entry stays mandatory.** It is the deliverable. An index left reading zero is
  the failure this exists to prevent, not a saving.
- **A row you can't fill from the clock is estimated and said to be** — a pass resumed from a
  compaction with no open row gets an honest estimate, flagged as one, rather than a gap.

When timing applies at all:

| Scope | Timing and claim |
|---|---|
| A full sweep (Phases 1–5), the mergeability scan included | **Neither.** A sweep is not work on one index — VCS.md, *What gets timed*. Forty issues must not produce forty ledger entries. |
| A pass narrowed by `$1` to one index | **Both, from Phase 1** — the whole pass is owed to that issue, verification included. |
| Phase 6's group | **Both, for every member.** Each issue in the group is claimed and each gets a ledger entry (Phase 6, step 6). |
| A conflicted PR you commit to unsticking | **Both, against the PR index** — stamp before the first `git merge`, log when you push or hand it back. PRs and issues share one index space. |

An issue already carrying `⏳in-progress` belongs to another session: **skip it in Phase 6 and
pick the next one**, saying so in the report. Take it only if VCS.md's liveness check proves
the claiming session dead, or — for a claim from a host that isn't yours — its 24h stale-claim
test passes. Say which of the two you applied. In a group, a claimed member drops *out of the group* — work
the rest — unless it is the group's prerequisite, in which case the whole group waits. **The same
rule covers a PR** — one carrying the label is another session's resolution in progress. Leave it.

Read `CLAUDE.md` and `.claude/agent-standards/CLAUDE.md` before writing any issue text — the
house style (compact, information-dense, tables over prose, conclusion first) applies to
issue bodies and comments as much as to docs.

**Argument `$1` (optional):** narrow the pass to one milestone, label, or index. Empty means the
whole tracker, open *and* closed, plus every open PR. A **PR** index narrows the pass to
unsticking that one PR — Phase 6's first half and nothing else.

## Ask rather than guess — use the dialog

**When a call belongs to the user, put it in the `AskUserQuestion` pop-up.** Not in the final
report, where the pass has already ended and the answer arrives too late to use. Not silently
resolved by picking whichever reading of a title-only issue seemed likeliest. Triage is full of
judgement the repo cannot settle — what an underspecified issue is actually asking for, which
of two orderings matches what the user is doing this week, whether two issues are one job —
and those are the dialog's cases. Guessing them produces a well-formatted tracker about the
wrong work.

**Bank questions and fire them in batches at the phase boundary.** The dialog takes up to four
at once, and a sweep can raise a dozen. Forty issues must not produce forty pop-ups. Read on,
note what you'd ask, and ask at the end of the phase that raised it:

| Phase | What it typically raises |
|---|---|
| 2 — Verify | A premise the code neither confirms nor refutes: was this intended, is it still wanted |
| 3 — Order | Competing orderings. Every arguable **group** (see below) |
| 5 — Write back | Scoping — the questions that turn a title-only issue into a sized one |
| 6 — Unstick / start | A conflict where both sides were intentional and picking one is a product call. Implementation forks that diverge in cost, blast radius or reversibility |

If a phase raises more than four, ask the ones that change what you do next and carry the rest
into the issue body under `## What is *not* established` — that is what the section is for.

| Ask | Don't ask |
|---|---|
| Intent, priority, preference — "which of these matters this week" | Anything a grep, a `git log` or a file read answers. **Verify first.** The dialog is for what the code cannot know |
| Whether `#12` and `#19` are one PR, when the case is arguable | Permission to run the read-only phases, or to follow a rule this skill already states |
| Which reading of a title-only issue is the real one | Confirmation of a decision the skill makes for you — waves, labels, draft-first, one-chip-at-the-end |
| Which of two implementations to start | A yes/no you would act on identically either way |

Every question carries a real recommendation: put it first and mark it `(Recommended)`. "Other"
is always available to the user, so genuinely open questions are fine — a question you have no
opinion behind is not.

**An unanswered question doesn't stall the pass.** If the dialog is declined or dismissed, take
the option you recommended, say in the report that you did, and write the assumption into the
issue body so the next reader can overturn it cheaply.

**The batch-at-phase-boundary rule above is sized for nobody watching — a scheduled
`/triage-loop` firing with no human in the room, where a real answer costs a `/loop` interval and
a wrong default just gets corrected next round.** That is not the only way this runs. When a
human is actively present in the chat — this is a live session, not a cron/remote-dispatched
run with nobody attending — asking costs nothing but the time to read a short question, and a
real answer beats a recommended default every time one is available. In an attended session:

- **Don't wait for a phase boundary to ask.** Surface a question the moment it's found, rather
  than banking it and hoping the batch arrives before the pass ends. A pass that finds one
  needs-scoping question worth asking should ask it immediately, not carry it forward on the
  chance three more turn up to fill a batch of four.
- **Still batch when several land at once** — the four-per-call cap and the recommendation-first
  format don't change, only the *timing* does. Don't hold a ready question hostage waiting for
  siblings that may never come.
- **Prefer asking over defaulting whenever the user is right there.** The "take the recommended
  default" fallback above exists for when nobody can answer. If someone can, spending a question
  is cheaper than carrying an assumption the pass then has to flag and hope gets corrected later.
- **This does not relax what's worth asking.** The `Ask | Don't ask` table above still applies in
  full — presence is a reason to ask *sooner*, not a reason to ask *more of the wrong things*.

A background worker admitted by `/triage-loop auto` has no user in front of it regardless of
whether the nurse's own session is attended — *Auto — the background workers*' "ask nobody" rule
is unchanged. This section is about the nurse's own questions, not a worker's.

## Link everything you name

**Every issue, PR, milestone, commit, run and file you mention is a clickable link** — in the
board, in the report, in the plan table, in the chip, in issue bodies and PR bodies alike. A
bare `#190` is a string the reader has to go and look up. The whole point of the tracker is that
it is one click away. This costs nothing to write and is not optional, and it applies hardest to
the board, which is nothing *but* references.

| Thing | Form |
|---|---|
| Issue | `[#190](https://git.grey.ooo/<owner>/<repo>/issues/190)` |
| PR | `[#297](https://git.grey.ooo/<owner>/<repo>/pulls/297)` |
| Milestone | `[Wave 1](https://git.grey.ooo/<owner>/<repo>/milestone/3)` — the id, not the title. Or link the filtered issue list for it |
| Commit | `[f807cdf](https://git.grey.ooo/<owner>/<repo>/commit/f807cdf)` |
| Branch | `[fix/mailer-transport](https://git.grey.ooo/<owner>/<repo>/src/branch/fix/mailer-transport)` |
| CI run | Take `html_url` straight off the API. Never assemble one: the run's `id` (`15368`) is **not** the `#N` in its URL (`846`, the `index_in_repo`), so a link built from `id` 404s |
| File in the repo | `[src/Service/Mailer.php:42](src/Service/Mailer.php:42)` — repo-relative, with the line |

Two things to get right, both of which produce a link that 404s or lands on the wrong page:

- **The owner/repo is case-sensitive** and is not the directory name. Read it off
  `git remote -v` (`origin`, not a GitHub mirror). When in doubt, ask the API for the
  canonical URL rather than assembling one:

  ```bash
  tea api '/repos/{owner}/{repo}/issues/172' | python3 -c 'import sys,json; print(json.load(sys.stdin)["html_url"])'
  ```

- **Issues and PRs share one index space but not one path.** `#297` is a PR at `/pulls/297`.
  The same number under `/issues/` is a different page. `tea api` takes `/issues/<idx>` for
  both (that is the API's shape) — the *web* URL you link to does not.

Inside an *issue or PR body on Forgejo*, `#190` already autolinks — the full URL is for the
chat report, the chip prompt, and anywhere else that is not a Forgejo text field.

## The board — print it, keep printing it

**A triage pass is long, and a reader who looks away loses the thread entirely.** Prose progress
("still watching CI", "unsticking the next one") tells them the pass is alive but not where it
stands, and by the time the closing report arrives the decisions it describes are already made.
So the pass reports itself as a **board**: three short tables of *facts*, reprinted whole at
every point below, so any one of them can be read on its own without scrolling back.

**Reprint it entire, don't diff it in prose.** A board is cheap and a reader lands on exactly
one of them. The `Δ` column carries the movement — that is what makes a reprint informative
rather than noise.

### When

| Point | Why there |
|---|---|
| End of Phase 1 | The **baseline**. Everything later is movement against it. |
| End of Phase 5 | The tracker has changed. Milestone progress is now real. |
| Phase 6, after each PR you unstick | Build state moved, and it moved because of you. |
| Phase 6, after the group's PR opens | First run on new code. |
| Every CI poll while watching a run | Reprint instead of emitting a bare "still running" line. |
| End of the pass | The final board opens the report. |

Nothing else earns one. A board between two `tea issues edit` calls is noise. The cadence is
*state changed*, not *time passed*.

### What

Three tables, always in this order, always all three — an empty one says something ("no PR is
red") and a missing one reads as an oversight.

**Build** — one row per thing with a CI verdict. `main` first, then every open PR.

```markdown
| What | Head | CI | Merges | Δ since last board |
|---|---|---|---|---|
| [main](…/src/branch/main) | [f25030d](…/commit/f25030d) | ✅ [#412](…/actions/runs/412) | — | — |
| [#301](…/pulls/301) Extract the status pill | [a1b2c3d](…/commit/a1b2c3d) | ❌ Test, [#409](…/actions/runs/409) | ✖ conflict, 3 files | was ✔ — main moved under it |
| [#305](…/pulls/305) Rework the deploy list | [9f0e112](…/commit/9f0e112) | ⏳ running | ✔ | new this board |
```

**Work** — one row per index anyone is holding, this pass included. This is the table that
stops two sessions colliding, so it lists other people's claims as well as yours.

```markdown
| Index | Held by | For | State |
|---|---|---|---|
| [#12](…/issues/12) Mailer transport unset | this pass | 14m | [fix/mailer-transport](…/src/branch/fix/mailer-transport) cut, 2 commits |
| [#14](…/issues/14) Digest email never sends | this pass | 14m | same branch, not started |
| [#33](…/issues/33) Rate-limit the API | another session | 3h | `⏳in-progress` — skipped |
```

**Progress** — milestone counts straight off `tea`, plus what this pass has actually done.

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
tea pulls list --state open --limit 100 --fields index,title,mergeable,head,ci,labels
tea issues list --state open --fields index,title,labels
tea milestones list --state all --fields title,items_open,items_closed
tea times list --mine --total
```

`main`'s build state is the one the tracker won't give you. The Actions API answers, but not in
the shape GitHub's docs describe. `tea actions runs` (≥ 0.15.1) lists and reads runs. Older
`tea` has no runs verb at all, and `tea api` reaches the same list endpoint fine either way:

```bash
tea api "repos/{owner}/{repo}/actions/runs" | python3 -c '
import json,sys
r = next(r for r in json.load(sys.stdin)["workflow_runs"] if r["prettyref"] == "main")
print(r["status"], r["commit_sha"][:7], r["html_url"])'
```

Three things about that endpoint, each of which silently produces a wrong cell:

| | |
|---|---|
| **`?limit=` is ignored** | It can return hundreds of runs when asked for a handful. Filter and slice client-side. Never assume the first page is short. |
| **There is no `conclusion`, `run_number` or `head_branch`** | `status` *is* the verdict — `success`, `failure`, `cancelled`, `skipped`, `running`. Reaching for GitHub's key names gets `None` back, which renders as a confidently blank cell. |
| **`prettyref` is how you find the run you want** | `main` for a push to `main`, `#328` for a PR's run, a bare sha for a tag/merge build. Match on it rather than taking `[0]`. |

- **Every cell that names something is a link** (*Link everything you name*) — indexes, commits,
  branches, runs, milestones. The `…` in the examples above is elision for width **in this
  file**. A board that ships one is broken, not terse.
- **`Δ` is against the previous board, not against the start.** Blank where nothing moved. A
  phrase, not a symbol, where the movement needs a reason (`was ✔ — main moved under it` beats
  `✔→✖`).
- **State you could not read is `unknown`, never blank and never a guess.** The runs API is the
  weakest link here. If it does not answer, `main`'s CI cell says `unknown` and the board still
  prints. A blank cell reads as "fine".
- **The board describes. It does not decide.** No recommendations, no next steps, no narration
  of what you are about to do — those belong to the plan table (Phase 6) and the report. Facts
  and their `Δ` only.

## Show the work — screenshots and recordings, front and centre

**Anything visual gets a screenshot, and the screenshot goes at the top.** Not appended after
the prose, not linked at the bottom, not promised for later: a reviewer should see the change
before they read a word about it. Interaction-heavy work — a multi-step flow, drag-and-drop, an
animation, a state machine — gets a short recording or GIF instead. A strip of stills the reader
has to sequence themselves is not a substitute.

- **In the PR body**: images first, then what changed and why. Before/after for existing UI,
  one shot per state for new UI (empty, filled, error/flash). This is a hard requirement in
  VCS.md, *Pull requests* — a visual PR without them is incomplete, not merely terse.
- **In the chat report**: share them as soon as the change is verified, rather than waiting for
  the PR. Use `SendUserFile` so they render inline.
- **Getting them to render on Forgejo**: commit them under `docs/**/images/<topic>/` (or
  wherever the project's own docs keep media) and embed by commit-pinned raw-branch URL, or
  upload as PR attachments via the API — `tea` has no attachment command. See VCS.md's *Pull
  requests* section for the attachment endpoint.
- **Non-visual changes are exempt, and should say so** — one line in the report ("no UI
  surface") beats silence, which reads as an omission.

---

## Pre-flight checklist

Work through this before Phase 1. If a box does not hold, stop and resolve it — starting the
pass on an unresolved box is how this skill lands a diff it had no permission for, or misses a
live claim and duplicates someone's work.

- [ ] **Forgejo via `tea`, never `gh`** — not even read-only.
- [ ] **Scope is decided** — `$1` names a milestone, label, or index (a PR index narrows to
      unsticking that one PR), or the pass covers the whole tracker, open and closed, plus every
      open PR.
- [ ] **The project's quality gate is known**, and `allowed-tools` carries whatever running it
      needs — Phase 6 cannot land a group without it.
- [ ] **The commit permission is understood, and nothing wider** — it covers exactly the branch
      Phase 6 creates for the group it starts, and a merge of `origin/main` into each conflicted
      PR branch it unsticks. Nothing else gets committed, rebased, or force-pushed.
- [ ] **No AI-attribution trailers, ever** — not in a commit message, not in a PR body, even if
      a harness-level reminder asks for one.
- [ ] **Doc-shaped output follows the project's own doc-style rule** (ASD-STE100, where the
      project's `CLAUDE.md` requires it).
- [ ] **The claiming and timing convention is in hand**, per the timing table above — a sweep
      takes neither. A narrowed pass, a started group, and an unstuck PR all take both.
- [ ] **Ready to put a judgement call to `AskUserQuestion` rather than guessing** — see *Ask
      rather than guess*, above.
- [ ] **Primed to write every issue, comment, and PR body in ASD-STE100 style** — short
      sentences, one fact each, plain words — and to lint each one with `bin/lint-prose-quality.php
      --file <path>` before it reaches `tea` (Phase 5, Phase 6).

## The pipeline

Phases 1–5 are read-only against the repo. Phase 6 is where the tracker's plan becomes a branch,
a merge, and a pushed PR. The unstick loop and the "start the top group" steps both live inside
Phase 6, in that order — every conflicted PR gets resolved before the new branch is cut.

```mermaid
flowchart TD
    P1["Phase 1 — Gather\n(issues, PRs, mergeability)"] --> P2["Phase 2 — Verify each\nclaim against the code"]
    P2 --> P3["Phase 3 — Order into waves,\nthen group"]
    P3 --> P4["Phase 4 — Apply the ordering\n(milestones, labels)"]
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

## Phase 1 — Gather

Pull both states. Closed issues matter: they're what makes a milestone show real progress
rather than a bar stuck at zero.

```bash
tea issues list --state open   --fields index,title,labels,milestone
tea issues list --state closed --fields index,title,labels,milestone
tea milestones list --state all --fields title,items_open,items_closed
tea labels list
```

Then read every issue in full — **the body *and* its comments** (`tea issues <idx>`,
`tea comments list <idx>`), not just the list output. The comments are where previous passes
left their verification, and Phase 2 skips work on the strength of them. Note as you go which
issues are **title-only or underspecified** — those get `needs-scoping` later, and their first
job is to be sized, not solved.

**Then pull the open PRs, with mergeability.** A backlog read without them is wrong in both
directions: it lists issues a PR has already fixed as outstanding, and it misses that a PR is
stuck.

```bash
tea pulls list --state open --limit 100 --fields index,title,mergeable,head,base,ci,labels
git fetch --prune origin
```

`mergeable ✖` is a *candidate*, not a verdict — Forgejo also reports it for "still computing"
and "empty diff". Confirm every candidate with git, which is read-only and touches no working
tree:

```bash
git merge-tree --write-tree --name-only origin/<base> origin/<head> >/dev/null 2>&1
# exit 1 → real conflict.   exit 0 → not this pass's problem.
```

Read `base` per PR rather than assuming `main` — stacked PRs exist. Record, per confirmed
conflict: the index, the conflicting paths (drop the `>/dev/null` to see them), and which issues
its body says it closes. Phase 3 orders on that. Phase 6 acts on it.

This scan is the *only* PR work in Phases 1–5, and it stays read-only like the rest of them.

**Print the first board here** (*The board*). Everything this pass reports later is movement
against it, so it is worth getting right before anything changes.

## Phase 2 — Verify each claim against the code

This is the phase that makes the pass worth running. Issue bodies are snapshots of what
someone believed at filing time. The repo has moved since.

**Verify a premise a previous pass already verified only if `main` has moved under it.** A
verification is *current* when a comment states the commit it was made against and nothing has
touched the paths it cites since. A current verification is trusted, and re-checking it is
waste, not diligence. This is the skill's rule, not a judgement call left to the operator —
an issue that survives several passes must accumulate progress, not one near-identical comment
per pass.

```bash
git log --oneline <sha-from-the-comment>..origin/main -- <paths the comment cites>
```

| Comment on the issue | Do |
|---|---|
| Names a commit, and the `git log` above is **empty** | **Trust it.** Add no comment saying the same thing. Carry its findings into Phases 3–6 as if you had derived them. |
| Names a commit, and the paths **have** moved | Re-verify only what moved, and comment on the *delta* — not the whole premise again. |
| Names no commit | Re-verify. Comment with provenance this time (Phase 5), so the next pass doesn't have to. |
| No comments at all | Verify from scratch — the normal case below. |

For everything that reaches this point, check the parts that are falsifiable:

| Claim in the issue | How to verify |
|---|---|
| A named file / line number | Read it. Line numbers drift — cite the *current* `file:line`. |
| "X is not happening at all" | Grep for X. A premise that has gone stale silently reverses the issue's priority — say so in a comment rather than leaving it to rot. |
| "The `<cmd>` command should…" | Confirm the command exists (build scripts, a CLI entry point, a `Makefile`), and `git log -S'<cmd>'` / `git log --diff-filter=A -- <path>` for **when** it landed. An issue filed before the feature shipped may already be done. |
| A config key / env var | Read the config file that actually sets it. |
| "This breaks in CI" | `.github/workflows/*.yml` is the definition, but the *runs* live on Forgejo Actions — see the `blocked` rule below. |
| A size estimate ("small change") | Grep the blast radius. Sizing that disagrees with the code goes in a comment. |

**An issue an open PR already closes is not a candidate for anything.** Match Phase 1's PR list
against the tracker by the `Closes #<idx>` lines in each PR body. Such an issue is neither
verified again nor started again — its state is "answered, awaiting merge", and the only thing
this pass can do for it is unstick the PR (Phase 6). Say so in the plan table rather than
silently dropping it. An issue that looks ready and is quietly skipped reads as an oversight.

Record, per issue: **still valid / stale premise / already fixed / underspecified**, and the
evidence. Note also which files each issue touches — Phase 3 groups on that. Anything that
changed goes back to the tracker in Phase 5 — verification you don't write down is verification
the next person repeats, and verification you write down *without its commit* is verification
the next person cannot trust.

**Bank what the code couldn't settle and ask it at the end of the phase.** Verification splits
questions in two: the ones the repo answers, which you answer yourself, and the ones it can't —
*was this behaviour intended*, *is this still wanted now that the surrounding feature shipped*,
*which of two contradictory statements in the body is the current one*. The second kind goes
into one `AskUserQuestion` call once Phase 2 is done, not into a comment reading "unclear".

**Do not fix anything yet.** Verification is read-only. Phase 6 is where work starts.

## Phase 3 — Order into execution waves, then group

Ordering says what comes first. Grouping says what gets worked *together*. Both come out of the
same read of Phase 2's notes, so do them in one pass.

### Order into waves

By *dependency and signal quality*, not by severity alone.

0. **Ahead of all of it: the PRs that cannot merge.** They aren't a wave — they're work that is
   already done and merely stuck, so they come before the first wave rather than inside it. Order
   them among themselves worst-first: a PR blocking an issue in an early wave, or one whose
   conflict grows every time `main` moves (a lockfile, a widely-edited template), before one
   sitting on a quiet corner of the tree.
1. **Anything that lies to you comes first.** A broken signal — a flaky check, a metric that
   under-reports, a log that swallows the error — invalidates every conclusion drawn while
   it's broken, including conclusions drawn during this triage.
2. **Then dev-environment friction**, which taxes every task after it.
3. **Then real dependencies.** A prerequisite must land before anything built on top of it can
   be verified — a migration before the feature reading the column, auth before anything gated
   behind it, a shared service before whatever calls it. State the dependency explicitly — "B
   needs A" is the reason B is in a later wave, and a reviewer should not have to re-derive it.
4. **Deferred and gated goes to `Wave X`, not to the last number.** Postponed work sits
   *outside* the sequence, not at the end of it. Numbering it — `Wave 4` when there are four
   waves — reads fine until the backlog earns a fifth, and then every wave added afterwards
   appears to come *after* the parking lot. `X` never collides, so the numbered waves stay a
   contiguous run and new ones append without a renumber.

The wave shape is generic. The *names* below are illustrative, not a fixed taxonomy — a repo's
actual backlog domains should replace "dependencies and infra" and "feature work" with whatever
it's actually building. What's load-bearing is the ordering principle, not the label text.
Detect milestones already in use with `tea milestones list` and **extend, never duplicate** (a
second milestone with a near-identical title splits the progress bar):

| Wave (illustrative) | Holds |
|---|---|
| Wave 1: Signals and dev environment | Broken/misleading signals, CI and local-stack friction |
| Wave 2: Dependencies and infra | Real prerequisites — auth, migrations, shared services — that later waves build on |
| Wave 3: Feature work | Everything gated behind Waves 1–2 |
| Wave X: Deferred and gated | Blocked on something external, or deliberately postponed |

**A milestone is an ordering, never a subject.** The temptation, once a programme of work grows
past a handful of issues, is to give it its own milestone — `Managed services`, `Billing`,
`Mobile`. Don't: an issue gets exactly one milestone, so a topic-milestone buys visibility for
the topic by spending the issue's place in the queue, and the whole programme drops out of the
ordering. someones.computer did this and had to unpick it (2026-08-15) — a third of the tracker
sat in a `Managed services` milestone, outside every wave, while `--fields labels` said nothing
about what those issues were.

Subject belongs on a **label**, where it costs nothing and stacks: an issue is then both *what
it is about* and *when it happens*. So when a cluster feels big enough to deserve its own
milestone, that is the signal to give it a label and split it across waves by dependency —
which is what that retirement turned into, three waves deep rather than one bucket wide.

Starting fresh on a repo with no milestones? Create the numbered waves plus the parking lot,
named for what this repo is actually building, and add waves as the backlog earns them:

```bash
tea milestones create -t "Wave 1: Signals and dev environment" -d "Broken signals and dev-env friction — everything that invalidates or slows the work around it"
tea milestones create -t "Wave X: Deferred and gated" -d "Blocked on something external, or deliberately postponed"
```

### Group what should be worked together

A wave is a batch of *ordering*. A group is a batch of *work*. **Issues that touch the same
code get one branch, one commit series and one PR** — worked apart they conflict with each
other, get reviewed twice against the same context, and the second one ends up rebased onto the
first anyway. VCS.md's *one compact PR per distinct task* is not being overridden here: a group
**is** the distinct task, and the ceiling stays the diff a reviewer can hold in their head, not
the issue count.

Group when at least one of these holds:

| Test | Example |
|---|---|
| **Same files, overlapping edits** — working them apart guarantees a conflict | Two issues both rewriting the same service directory |
| **One is a strict prerequisite, too small to be its own PR** | "Add the column" + "show the column in admin" |
| **Neither is verifiable alone** — the check that proves one is the check that proves the other | A migration and the query that reads it |
| **Same root cause, filed more than once** — one change closes all of them | Three reports of the same swallowed exception |

Don't group on:

- **Shared wave, milestone, label or area alone.** "Both are Wave 1" is not a reason. Wave 1 is
  where unrelated urgent things go.
- **"Both are small."** Two small unrelated changes are two small PRs, and they review faster
  that way.
- **A mixed group** where one member is `blocked` or `needs-scoping` — it drags the rest to its
  speed. Split it out and work the others.
- **A diff that stops being reviewable.** If a group grows past that mid-implementation, split
  it: land what's coherent, and name the issue the follow-up branch takes in `## What's left`.

**Arguable groups go to the dialog.** Whether two issues are one job often turns on intent the
tracker doesn't record, and a wrong call is expensive in both directions — a bad merge produces
an unreviewable PR, a bad split produces two PRs that conflict. Batch the candidates into the
Phase 3 `AskUserQuestion` call, one question per candidate group, options along the lines of
*one PR* / *keep separate*, recommendation first. Clear-cut cases (the same root cause filed
twice) don't need asking.

**A group that overlaps a conflicted PR's files loses.** Phase 1 recorded the conflicting paths.
If the group you were about to start edits any of them, it is the next-best candidate, not the
top one — starting it would add a third version of those lines to a merge that already has two.
Either unstick that PR first and then start the group against the moved `main`, or take the
next group. Say which you did and why.

Each group gets a **lead index** — the one whose outcome names the branch and the PR title.
Prefer the prerequisite, or the one a reader would recognise the work by.

## Phase 4 — Apply the ordering to the tracker

Label taxonomy — three orthogonal axes are a reasonable default, so an issue normally carries
one type, one area, and optionally a status. Adapt the area column to what this repo is
actually made of. The type and status columns are project-agnostic:

| Axis | Labels |
|---|---|
| Type | `bug`, `feature`, `docs`, `chore`, `security` |
| Area | Whatever domains this repo's code is organised into — check `tea labels list` for what's already in use before minting new ones |
| Status | `needs-scoping` (title-only/underspecified), `blocked` (waiting on something external), `⏳in-progress` (claimed by a live session — never apply it in bulk here, only to the issues of the group you start in Phase 6) |

`tea labels list` first. Create only what's genuinely missing. Reusing a near-match beats
minting a synonym — but a cluster of four or more issues that no existing area describes has
earned its own label, and leaving it under a vaguer one is how a whole programme of work
becomes findable only by reading titles.

```bash
tea labels create --name observability --color 1D76DB --description "Logging, metrics, health and anything that reports state"
tea issues edit 12 14 19 -m "Wave 1: Signals and dev environment"    # multiple indexes at once
tea issues edit 12 -L "bug,observability"                            # -L *adds*, never replaces
tea issues edit 12 --remove-labels blocked                           # the only way to take one off
```

**`-L` takes a comma list, and is not repeatable.** `-L "bug,observability"` applies both.
`-L bug -L observability` applies only `observability`, silently dropping the rest and exiting
0 either way. Across many issues the labels API is easier to get right, and is additive the
same way:

```bash
tea api -X POST '/repos/{owner}/{repo}/issues/<n>/labels' -d '{"labels":["bug","observability"]}'
```

**`tea api` expands `{owner}`/`{repo}` from `$PWD`.** Run it from anywhere outside the repo —
a scratch directory you `cd`'d to because that's where the output was going — and every call
returns a bare `404 page not found` on *stdout*, which then surfaces downstream as a parse
error rather than as "you are in the wrong directory". Stay in the repo and redirect the output
out instead.

**`-L` is `--add-labels`.** It does not replace the set, whatever the label list you pass —
so listing an issue's intended final labels leaves any extras in place, and the edit reports
success while silently doing nothing you wanted. Dropping a label (`blocked` once an issue
becomes actionable, `needs-scoping` once it's scoped) needs `--remove-labels`, and there is
no combined form: an issue that gains one label and loses another takes two commands.
Re-read the issue afterwards — `tea issues edit` prints the issue body, not the label set,
so its output is not confirmation.

Assign **every** issue a milestone, closed ones included — that is what makes
`items_open`/`items_closed` reflect reality. Verify with
`tea milestones list --state all --fields title,items_open,items_closed` when you're done.

**A group shares one milestone.** Where the grouping crosses waves, the whole group takes the
*earliest* wave of any member — that is when it will actually be worked, and leaving a member
behind in a later wave makes the backlog claim work is outstanding when its PR already closed
it. Say in the report that you pulled it forward.

**Record the group on each member**, or the next pass re-derives it from scratch. There is no
label for this — it goes in the first line of the member's Phase 5 comment:

```markdown
Grouped with #14, #19 — one branch, lead #12.
```

Don't mint a `group-<n>` label. A label set that grows one entry per grouping decision is
unreadable within a month, and the grouping is a fact about *this* triage's plan, which the
next pass is entitled to redraw.

**Reading a failing run's log needs no browser, on `tea` ≥ 0.15.1** — `tea actions runs logs
--job <job-id> <run-id>` reads it directly (see VCS.md's *Pull requests* section for the
id-discovery steps). Check `tea --version` before labelling an issue `blocked` for this reason.
Reserve `blocked` for a genuine external decision, or for a `tea` version that predates this
command. Say which reason applies in a comment, so the next reader doesn't burn a cycle
rediscovering the boundary.

## Phase 5 — Write back what you learned

Two outputs, both mandatory when the phase found anything:

- **New issues** for problems discovered during verification that nothing tracks yet. File
  them into the wave they belong to, labelled, at the same time you create them.
- **Comments on existing issues** carrying what Phase 2 turned up: a narrowed root cause, a
  stale premise, corrected `file:line` references, sizing that contradicts the body. One
  comment per issue, not a running commentary — and **only where this pass learned something a
  comment already there does not say**. Restating a current verification is the failure Phase 2
  exists to prevent. A pass that adds no comment to an issue it trusted is working correctly.
  A **grouping is something learned**: an issue whose premise was already verified still gets a
  one-line comment if this pass put it in a group, because that is new and nothing else records
  it.

**Every verification comment opens with its provenance**, because that line is what lets the
next pass skip the work instead of repeating it:

```markdown
Verified against `f807cdf` (2026-08-06), paths: `src/Service/Health/`, `config/services.yaml`.
```

Name the commit you checked (`git rev-parse --short origin/main`) and the paths you read. A
comment without it is re-verified from scratch next pass — see the Phase 2 table.

```bash
tea comments add 17 "$(cat "$SCRATCH/comment-17.md")"
tea comments list 17 --output json         # entries have no `user` key — don't index into one
tea comments edit <comment-id> "$(cat "$SCRATCH/comment-17.md")"
```

**Every multi-line body goes to a file first and is passed as `"$(cat <file>)"`.** Inline
heredocs and quoted `--description` strings break on apostrophes, backticks and `$(...)` —
this is a hard rule in the working agreement, and issue prose is exactly the text that
contains all three. Write the files to the session scratchpad, not into the repo.

**Write every issue body and comment in ASD-STE100 style, then lint it before it reaches
`tea`.** Short sentences. One fact per sentence. Plain, active verbs. This is the same style
`CLAUDE.md`'s own "Documentation style" section already asks for in `docs/**`, and a tracker
entry an agent must act on later deserves the same clarity a doc does. Check the file before
the `tea` call, if this project has the linter wired up (agent-standards README, *Vale-based
ASD-STE100 linting*):

```bash
php bin/lint-prose-quality.php --file "$SCRATCH/comment-17.md"    # or the project's own path to it
```

Fix every blocking finding it reports — a word from the avoid-list, or a semicolon. An
advisory note (from the vendored Microsoft/Readability styles) is a judgement call, not a
blocker. No linter wired up on this project? Read the file once against
`docs/Topics/ASD-STE100.md`'s word table and "no semicolons" rule before it ships.

Issue-body shape when the analysis is partly inferred — the split is the point, so a reader
knows which half to trust:

```markdown
## What is established
- <verified fact> (`src/Foo/Bar.php:42`)
- <verified fact> (landed in `abc1234`, 2026-05-01)

## What is *not* established
- <the inference> — not checked because <reason>
- <the unknown that changes the approach if it goes the other way>

## Done when
- [ ] <observable outcome, not "investigate X">
- [ ] <the check that proves it: a test name, a command, a URL>
```

Keep `Done when` items observable. "Investigate the mailer" is not a completion criterion.
"A queued message is delivered to the test mailbox and the E2E test asserts it" is.

**Scoping is the dialog's clearest case.** A title-only issue has an answer that exists nowhere
but in the head of whoever filed it, and no amount of reading the code recovers it — a
confidently-written body about the wrong feature is worse than the title was. Collect the
questions across *all* the `needs-scoping` issues, ask the four that most change the approach
in one `AskUserQuestion` call, and write the answers into `## What is established`, attributed
so a reader knows they came from the author rather than from the code:

```markdown
- Digest emails are per-organisation, not per-user (confirmed during triage, 2026-08-07)
```

What you didn't get to ask goes under `## What is *not* established` as an open question, not
as a guess — and `needs-scoping` stays on until it's answered.

**Board here too.** The write-back is the point at which milestone counts stop being whatever a
previous pass left and start reflecting this one, so Progress finally has a `Δ` worth reading.

## Phase 6 — Show the plan, unstick the PRs, start the top group

Triage ends with work started and reviewable, not with a report. Two kinds of work come out of
it, in this order: **the conflicted PRs Phase 1 confirmed**, then **the top group from Phase 3**
— often one issue, sometimes three. One branch, one PR, however many issues it closes.

### Post the plan before you touch anything

The tracker now holds the analysis, but nobody has *seen* it. Before the first edit, print one
compact table of the outstanding issues, what happens to each, and which you're taking:

**Conflicted PRs go in the same table, above the issues** — they are the first thing this pass
does, so they are the first thing the reader sees:

```markdown
| Index | Wave | Status | This pass |
|---|---|---|---|
| [#301](…/pulls/301) Extract the status pill | — | **conflict** (3 files) | **Unsticking first** — closes [#28](…/issues/28) |
| [#305](…/pulls/305) Rework the deploy list | — | **conflict** (1 file) | **Unsticking** — lockfile only |
| [#12](…/issues/12) Mailer transport unset | 1 | ready | **Starting** — lead of the group below |
| [#14](…/issues/14) Digest email never sends | 1 | ready | **Starting** — same transport, one PR |
| [#19](…/issues/19) Mailpit missing from compose | 1 | ready | **Starting** — the check that proves both |
| [#22](…/issues/22) Admin pagination | 3 | ready | Next pass — depends on nothing here, just lower |
| [#27](…/issues/27) CI flake in E2E | 1 | `blocked` | Needs a CI log; browser-session task |
| [#28](…/issues/28) Status pill wraps on mobile | 1 | ready | Nothing — [#301](…/pulls/301) closes it once it merges |
| [#31](…/issues/31) "Improve onboarding" | 2 | `needs-scoping` | Scoped this pass, awaiting an answer on … |
| [#33](…/issues/33) Rate-limit the API | 2 | `⏳in-progress` | Held by another session |
```

Then **one or two sentences on why that group and not another** — the reason is the deliverable,
not the table. Name the dependency or the shared file that makes them one job, and the reason
the next-highest candidate lost. If a conflicted PR's files pushed a group down the order
(Phase 3), say that here. A reader who disagrees should be able to say so *now*, which is
the whole point of showing it before the work rather than in the closing report.

Keep it to the issues that are actually open and in scope. A table of forty rows communicates
nothing. Every index is a clickable link with the URL written out in full — the `…` above is
elision for width in this file, not a form to copy (*Link everything you name*).

### Then unstick the PRs that cannot merge

Every conflict Phase 1 confirmed with `git merge-tree` gets resolved, worst-first per Phase 3,
**before the new branch is cut**. Do not reimplement the resolution here — run
`/resolve-pr-conflicts <index>` for each, or read
`.claude/skills/resolve-pr-conflicts/SKILL.md` and follow it. Everything that is easy to get
wrong is already written down there and must not be re-derived: reading the author's body and
comments before merging into their branch, finding or creating a working tree, merge-never-rebase,
resolving on the merits rather than defaulting to `--ours`/`--theirs`, the marker sweep, proving
it with the gate the changed files earn, the merge-commit message shape, and the comment telling
the author their branch moved.

What this pass narrows:

| | |
|---|---|
| Scope | **Textual conflicts only** — the PRs `git merge-tree` exited 1 on. `resolve-pr-conflicts` also chases *stale red CI* (clean merge, red run, failure already fixed on `main`). That half needs Actions logs and a before/after test run per PR, and it is not triage. Leave it, and say in the report that a `/resolve-pr-conflicts` sweep would pick it up. |
| Budget | If there are more conflicted PRs than the pass can carry, resolve in Phase 3's order and stop when the next one would crowd out starting a group. Unstuck PRs and a started group is the deliverable. A pass that resolved eight merges and started nothing has quietly become a different skill. Whatever is left goes in the Phase 7 chip, named. |
| Both sides intentional | `/resolve-pr-conflicts` hands these back because it has no dialog. **This skill does** — a conflict whose resolution is a product decision is exactly what `AskUserQuestion` is for. Resolve everything mechanical across *all* the in-scope PRs first and bank the judgement calls. Then fire one dialog, recommendation first. Then commit and push. Leaving several merges open at once while you do is the normal state (they are separate worktrees), not a mistake. Only if the dialog is declined does it become a hand-back: leave the merge unmade rather than guessing at semantics. |
| Hand back | A dirty worktree, a diverged branch, a `⏳in-progress` label, or a resolution nobody answered: leave it unmerged, say what the question is, and move on to the next PR. |
| Claim and time | Per PR index, as the table at the top of this file says — claim and open a ledger row before the first `git merge`, log and release when you push or hand back. PRs and issues share one index space, so these are the same commands. |
| Board | **One after each PR, pushed or handed back**, not one at the end of them all. Its Build row is the whole result — `✖ conflict, 3 files` becoming `✔` with a run against your merge commit is what "unstuck" means, and a reader watching a sweep of four wants to see it happen three times. |
| Not yours | Merging the PR, or arming auto-merge on it. You unblocked the review. You are not the review. |

### Then start it

1. Pick the highest-priority **group** in Wave 1 whose members are none of `blocked`,
   `needs-scoping`, or already claimed with `⏳in-progress`. A single ungrouped issue is a
   group of one and competes on the same footing. If the top item *is* `needs-scoping`, scoping
   it — rewriting the body to the shape above, with the answers from Phase 5's dialog — **is**
   the work.
2. **Claim every member and open the ledger row** — on each index the `⏳in-progress` label
   *and* the claim line naming this host and session (VCS.md, *Claiming work in flight*), plus
   one row in `time-ledger.md` for the group, under its lead index. Both before the branch and
   before the first edit: a claim staked after the fact prevents nothing, a start time written
   down when you remember it is a guess rather than a measurement, and an unclaimed member is
   exactly what another session will pick up and duplicate.
3. Branch off `main` with a conforming name — `<type>/<short-description>` per VCS.md's
   *Branching* section. **Name it for the outcome, not for the indexes** —
   `fix/mailer-transport-missing`, never `fix/issues-12-14-19`:

   ```bash
   git switch -c fix/mailer-transport-missing main
   ```

4. Begin the implementation. **Commit per issue within the group** where the diff separates
   cleanly — one branch does not mean one commit, and a reviewer reading `Add the column` then
   `Show the column in admin` gets the change in the order it was reasoned about.

   **The group is a plan, not a contract.** If the work shows the members are less related than
   they looked — the shared file turns out to be touched in unrelated ways, or one member opens
   into something far larger — split it there: finish and land what is coherent, drop the claim
   and the milestone pull-forward on the rest, and say so in the report. Discovering that in the
   code is the grouping working. Carrying an unreviewable PR to the end to honour a Phase 3
   decision is not.
5. **Land it as a PR before you hand back** — a branch nobody can see is not delivered work,
   and this worktree is not a place to leave it. Run [`/all-good`](../all-good/SKILL.md) before
   staging: it catches what a plain `git status` doesn't — a gitignored `.env.local` picked up
   while reproducing an issue, a stash from an earlier false start — so nothing is still sitting
   in the worktree once this group's PR is open. Gate, commit, push, open:

   ```bash
   git status                      # stage only what belongs to this group's issues
   <your quality gate>              # see README, Requirements on the consuming project
   git commit -F "$SCRATCH/commit-msg.txt"
   git push -u origin <branch>

   # Which of these you run is decided by the diff, not by how done it feels:
   git diff --name-only main...HEAD | ./scripts/docs-only-change.sh   # if the repo ships one; else apply VCS.md's rule by hand
   tea pulls create --base main --draft --title '…' --description "$(cat "$SCRATCH/pr-body.md")"
   tea pulls create --base main         --title '…' --description "$(cat "$SCRATCH/pr-body.md")"   # docs-only
   ```

   | | |
   |---|---|
   | Draft | `--draft` prepends `WIP:`. A branch is WIP until local *and* CI are green on the same commit (VCS.md, *Work in progress*) — so it opens as a draft and stops being one when you promote it, not when you feel done. |
   | **Unless the diff is pure docs** | Then it opens **ready, no `--draft`** — VCS.md, *Pure-docs PRs skip the draft*. The whole gate is a markdown lint, you ran it before pushing, and CI's docs-only path runs that same lint and nothing else, so nothing is still unknown for a `WIP:` to advertise. Classify the diff with the repo's own script where it has one, don't eyeball the file list — and **never pair it with `[skip ci]`**, which leaves the PR with no run, no green, and no way out of draft even if you wanted one. A scoping decision mid-implementation can turn a code PR into a docs-only one. Re-run the classifier rather than trusting the shape you started with. |
   | Title | The outcome the change delivers, in one imperative line — it becomes the squash-merge subject. Not a list of the issues it closes. The body has those. |
   | Body | **Screenshots or a recording first** if anything visual changed — top of the body, above the prose (*Show the work*). Then what changed and why, how it was verified, and **a `Closes #<idx>` line for every issue in the group** (one per line — Forgejo closes only what it can parse). A grouped PR opens with one sentence on *why these landed together*, so a reviewer doesn't read the extra scope as scope creep. Written in ASD-STE100 style and linted before the `tea pulls create` call, same as a comment (Phase 5). |
   | Then | Watch the run (`tea pulls <index> --fields state,ci`) and fix what's red — **each poll reprints the board** rather than emitting a bare "still running", so the wait is legible instead of silent. **A draft cannot go all-green if the CI config gates expensive checks on `draft != true`** — get the cheap checks green first, then drop the `WIP:` prefix (`tea pulls edit <index> --title '…'`) and watch whichever checks only start once you have. A leftover `WIP:` also becomes the squash-merge subject. |
   | Not yours | **Merging.** Don't merge it, don't arm auto-merge, don't ask CI to do either. Review is someone else's job and the PR is where they do it. |

   **Unfinished work still gets the PR.** Running out of scope, hitting a blocker, or being
   handed back mid-implementation are the cases this exists for: push what there is, leave it
   draft, and give the body a `## What's left` section naming the next concrete step. That
   applies to a docs-only PR too — *unfinished* beats *pure docs*, because there the `WIP:` is
   telling the truth about something the lint cannot see. The only pass that opens nothing is
   one where no group was started at all — because everything was `blocked`, or because
   unsticking the conflicted PRs took the whole pass. Say which in the report rather than
   silently skipping it. The unstuck merges are that pass's deliverable.
6. **Log the summed minutes and release every claim when you stop working** — handing back,
   running out of scope, or hitting a blocker all count. Close the open ledger row at the
   current clock, add up every unlogged row for the group, and write the total. Discovering the
   work is blocked *is* work, so it gets logged. The only pass that logs nothing is one where
   you opened a row and then did nothing behind it.

   | Group of | Ledger |
   |---|---|
   | One issue | The whole summed time to that index — `tea times add <idx> 47m`, then stamp `logged` on the rows. |
   | Several | **Apportion the one measured total across the members** by the share of the work each accounts for, floor `1m` so no member reads zero, and make the split add up to the total. Say in the report that the figures are apportioned from a single measured total rather than measured individually — a group is worked as one thing, so per-member rows would be fiction either way. An apportioned figure you flagged is honest, an unflagged one is not. |

   The `⏳in-progress` label **and its claim line** come off **every** member on every one of
   those paths — a released lead with a still-claimed sibling is the exact dead claim the
   convention exists to prevent — and `tea times list '#<idx>' --total` showing the entry on
   each, with no ledger row left open, is what closes the pass.

## Phase 7 — Offer the next pass

One pass starts **one group** and leaves the rest sitting there. Recount after the write-back,
and if anything actionable is still open, hand it forward as a background-task chip rather than
as a sentence in the report that nobody can click:

```bash
tea issues list --state open --fields index,title,labels,milestone
tea pulls list --state open --limit 100 --fields index,title,mergeable,ci
```

Spawn **one** chip (`spawn_task`) when at least one open issue remains that this pass did not
start, **or a conflicted PR is still unmerged**:

| Field | Content |
|---|---|
| `title` | Imperative, ≤ 60 chars — `Triage the next wave (7 issues open)`, or `Unstick 3 conflicted PRs, then triage` when the conflicts are what is left |
| `tldr` | One or two plain sentences: what the next session will pick up. No paths, no indexes. |
| `prompt` | Self-contained — it runs with none of this conversation. Name the repo, say to run `/issue-triage`, link indexes as full URLs (nothing resolves `#12` outside a Forgejo field), and carry forward what this pass established so the next one re-verifies rather than re-derives: the wave assignment, **the groups Phase 3 drew and why**, the group this pass started (indexes, branch, **and the PR it opened**), **every conflicted PR left unresolved with its conflicting paths and the reason it was left** (out of budget vs. needs the author — the second is not a `/issue-triage` job and should say `/resolve-pr-conflicts` or a human instead), and the indexes it skipped as `blocked` or `⏳in-progress`. A group or a confirmed conflict the next pass would have to rediscover from the code is the most expensive thing to leave out. |

Don't spawn a chip when:

- nothing is open and every open PR merges clean, or
- every remaining open issue is `blocked` or held by another session's `⏳in-progress`, and
  every remaining conflict needs the author — a re-triage would only re-read them. Say that in
  the report instead. That is the useful signal.

The chip is an **offer**: it appears for the user and does nothing until they click it, so it
starts no second triage on its own and needs no permission. Superseding an earlier chip from
this session means `spawn_task` first, then `dismiss_task` the old id — never the reverse, or a
click lands on nothing in between.

## `tea` cookbook

| Task | Command |
|---|---|
| List issues | `tea issues list --state open --fields index,title,labels,milestone` |
| Read one issue | `tea issues <idx>` |
| Set milestone (n issues) | `tea issues edit <idx> [<idx>...] -m "<milestone>"` |
| Add labels (**never** replaces) | `tea issues edit <idx> -L "bug,observability"` |
| Remove labels | `tea issues edit <idx> --remove-labels "blocked"` |
| Create issue | `tea issues create --title "…" --description "$(cat <file>)"` |
| Create milestone | `tea milestones create -t "…" -d "…"` |
| Milestone progress | `tea milestones list --state all --fields title,items_open,items_closed` |
| Create label | `tea labels create --name X --color RRGGBB --description "…"` |
| List labels | `tea labels list` — **no `--fields` support** |
| Add comment | `tea comments add <idx> "$(cat <file>)"` |
| List comments | `tea comments list <idx> --output json` — no `user` key on entries |
| Edit comment | `tea comments edit <id> "$(cat <file>)"` |
| Is a previous verification still current? | `git log --oneline <sha-from-comment>..origin/main -- <cited paths>` — empty means trust it, don't re-verify (Phase 2) |
| The commit to stamp a comment with | `git rev-parse --short origin/main` |
| Open PRs + mergeability + claims | `tea pulls list --state open --limit 100 --fields index,title,mergeable,head,base,ci,labels` |
| Confirm a conflict (no checkout) | `git merge-tree --write-tree --name-only origin/<base> origin/<head>` → exit 1 = real conflict |
| The conflicting paths | same, without `>/dev/null` — names print above the blank line |
| Resolve one | `/resolve-pr-conflicts <index>` — mechanics live in `.claude/skills/resolve-pr-conflicts/SKILL.md`, not here |
| Open the issue's PR (draft) | `tea pulls create --base main --draft --title "…" --description "$(cat <file>)"` |
| Is the diff pure docs? | `git diff --name-only main...HEAD \| ./scripts/docs-only-change.sh` (where the repo ships one) → `true` means open it **ready**, no `--draft` (VCS.md, *Pure-docs PRs skip the draft*) |
| Promote it once green | `tea pulls edit <index> --title '<title without WIP:>'` |
| PR CI state | `tea pulls <index> --fields state,ci` |
| Actions runs | `tea api "repos/{owner}/{repo}/actions/runs"` — the list works, `?limit=` is ignored, `status` is the verdict, match on `prettyref` |
| A run's log | `tea actions runs logs --job <job-id> <run-id>` (`tea` ≥ 0.15.1) — get `<run-id>` and `<job-id>` from `tea api .../actions/runs` and `.../actions/runs/<run-id>/jobs` first, see VCS.md's *Pull requests* section |
| Start timing a group | Open a `time-ledger.md` row under the lead index, `started` = `date -u +%FT%TZ` |
| Log the elapsed time | `tea times add <idx> 47m`, then `tea times list '#<idx>' --total` — one entry per group member (Phase 6) |
| Claims, the claim line, the liveness check | VCS.md, *Claiming work in flight* — not repeated here |
| Board — build state of every PR | `tea pulls list --state open --limit 100 --fields index,title,mergeable,head,ci,labels` |
| Board — build state of `main` | `tea api "repos/{owner}/{repo}/actions/runs?limit=20"` — `unknown` if it doesn't answer, never blank |
| Board — progress | `tea milestones list --state all --fields title,items_open,items_closed`, `tea times list --mine --total` |
| Owner/repo for links | `git remote -v` → `origin` — case-sensitive, and not necessarily the directory name |
| Canonical web URL for an index | `tea api '/repos/{owner}/{repo}/issues/<idx>'` → `.html_url` — resolves `/issues/` vs `/pulls/` for you |
| Attach a screenshot to a PR | `curl` multipart to `/repos/{owner}/{repo}/issues/<idx>/assets`. `tea` has no attachment command |

## Output

**Screenshots and recordings first** if the pass touched anything visual — before the tables,
not after them. **Then the final board** (*The board*), with its `Δ` column measured against the
*first* board rather than the previous one — this is the only board that answers "what did the
whole pass move", and a reader who skips everything below it should still get that. Then the
wave table: milestone, issue count, and the one-line reason that wave is ordered where it is.
Then, in order:

1. **Corrections** — issues whose premise was stale or already fixed, with the evidence.
2. **Filed** — new issues created (index, title, wave).
3. **Commented** — issues that gained information, one line each on what was added. Say also
   how many issues carried a **current** verification you trusted instead of re-checking
   (Phase 2). A pass that re-verified nothing because nothing had moved is a good pass, and the
   count is the only evidence of it.
4. **Grouped** — every group drawn, its members and lead, the test from Phase 3 that put them
   together, and which groupings the dialog decided rather than you. Note any group you pulled
   forward a wave, and any you split mid-implementation and why.
5. **Unstuck** — every PR that conflicted, and per PR: one line per conflict saying which side
   won and why (the only thing a reviewer cannot reconstruct from the diff), what you ran to
   prove it, the CI state where you stopped watching, and the time logged. Then the ones you
   left: index, conflicting paths, and whether it was budget or a decision that needed the
   author. If nothing conflicted, one line saying every open PR merges clean — that is a result,
   not an empty section. Note separately if any PR merges clean but is red, since that is
   `/resolve-pr-conflicts`'s other half and out of scope here.
6. **Blocked** — what's waiting, and on what.
7. **Started** — the group (every index), the branch name, what the change is, **the PR and
   whether it is still draft with what is left before it isn't**, that every member is claimed
   with `⏳in-progress` **and a claim line**, and the time logged — say whether it was summed
   from ledger rows or estimated, and whether it was apportioned across members.
8. **Asked** — the questions put to the dialog and the answers taken, including any you had to
   answer yourself because the dialog was dismissed. Short: one line each.
9. **Already claimed** — issues and PRs you passed over because another session holds them, and
   any claim you judged stale and took anyway.
10. **Next pass** — how many issues are still open, how many conflicts are still unresolved, and
    that the chip is there to pick them up. If no chip was spawned, say which of the two reasons
    in Phase 7 applies.

Every index, PR, commit and path in that report is a link (*Link everything you name*).

**The board is reprinted. The plan table is not.** They fail in opposite directions, which is
why the rule differs:

- **The board repeats on purpose** — it is the pass's state, and a reader who lands on the last
  message must be able to read it there without scrolling. Reprint it whole, every time.
- **Phase 6's plan table doesn't** — it is a one-off statement of intent, already on screen a
  few messages up. Report the *delta* against it: a group you split, a candidate you took
  instead, a conflict that turned out to need the author, an issue that turned out blocked. If
  nothing diverged from the plan, say that in a line.

**The numbered sections carry reasoning the board cannot.** The board says a PR went `✖ → ✔`.
*Unstuck* says which side of each conflict won and why. Don't restate a cell in prose — if a
section has nothing to add beyond what the board already shows, it is one line pointing at it.

No summary of the steps you just performed. The tracker is the artefact. The report is the
diff against what a reader already knew.
