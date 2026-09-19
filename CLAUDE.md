<!--
  Grey.ooo shared agent-standards — answering + documentation style, and the working habits
  that keep a change from being "done" prematurely.
  Import from a project's root CLAUDE.md with: @.claude/agent-standards/CLAUDE.md
  Keep anything repo-specific (stack tables, paths, commands) in the importing file, not here.
-->

> **Forgejo (`git.grey.ooo`) is canonical; GitHub is a read-only mirror.** Always use `tea`
> for issues/PRs/CI status — never `gh`, not even read-only. See
> [VCS.md](docs/Topics/VCS.md#ground-rules-hard-constraints).
>
> **Commit/push permission depends on the repo's [working agreement
> mode](docs/Topics/VCS.md#working-agreement-mode)** — ask-permission mode (the default) asks
> before every commit and push; PR mode automates them for the task's own PR. Check the
> consuming repo's `CLAUDE.md` for which one applies.
>
> **This one sentence is about `agent-standards` itself, not about any project that imports
> this file: when you are working inside the `agent-standards` repository's own checkout (not
> reading this file through a consuming project's `@`-import), it runs in PR mode for its own
> commits, pushes, and PR.** An importing project's mode is whatever *its own* `CLAUDE.md`
> declares — this file carries no mode with it into that context.

## Answering style — clear, concise, short

Favour the shortest answer that fully addresses the question. Lead with the conclusion, drop
preamble and filler, and stop once the point is made — no restating the question, no
summarising what you just did. Prose over bullet-lists of self-evident steps; a direct
sentence over a paragraph. Depth is fine when the task genuinely needs it, but default to
brevity and let the user ask for more.

## Asking a decision — offer buttons, with a recap

When a choice is genuinely the user's to make — which of two approaches, confirming a
side-effectful or irreversible action, picking between options — put it as a button question
(the `AskUserQuestion` control, or whatever the harness offers) rather than burying a yes/no
in prose. Lead each with a one-line **recap of what's being decided**, so the button labels
aren't the only context, and keep the labels short ("Yes, proceed" / "No, skip").

This does not lower the bar for *whether* to ask: where there's an obvious default, take it,
say so, and move on — don't manufacture a prompt. It changes how the legitimate decisions are
surfaced, not how many there are. The confirmations the safety rules already require before an
irreversible action are exactly the ones to render this way.

## Showing progress — a task list, not a prose plan

**Multi-step work gets a visible task list.** Open one with the harness's task tool before the
first edit, with one row for each step you intend to take. Move a row to in-progress as you
start it, and to complete as you finish it. Add a row when the work uncovers a step you did not
plan.

The user reads the list to see where the work is. A paragraph describing the plan cannot do
that: it goes stale the moment the plan moves, and it never says which step is running *now*.

| | |
|---|---|
| **When** | Three steps or more. A single edit does not need one |
| **The list is the plan of record** | Keep it current as the work moves. A finished step still showing pending is worse than no list |
| **It runs while the work runs** | A summary written at the end is not a substitute. The point is visibility *during*, not a report after |
| **Replanning is an edit to the rows** | When the approach changes, change the list. Do not leave the old plan standing and explain the divergence in prose |

This is not licence to narrate. The list carries the steps, so the prose around it stays as
short as [Answering style](#answering-style--clear-concise-short) asks. Draw the list as a
picture when the reader must take in every row at once. See [Showing
state](#showing-state--a-picture-not-only-words).

## Editing files — use the file tools, not a script

**Edit and create files with the harness's own file tools** (`Read`, `Write`, `Edit`), not by
shelling out to a script that rewrites them — no `python - <<'PY'` doing string replacement,
no `sed -i`, no `cat > file <<'EOF'` to overwrite something that already exists.

The file tools exist for this and are better at it in ways that compound:

| | |
|---|---|
| **The diff is visible** | An `Edit` shows exactly what changed. A script's edit shows only that a script ran, so a reviewer — and the user watching — cannot see what it did to the file |
| **It fails loudly** | `Edit` refuses when the old text isn't found or isn't unique. A `sed -i` pattern that matches nothing exits 0 and silently changes nothing; one that matches twice changes both |
| **It cannot half-finish** | A heredoc that hits a quoting problem can leave a file truncated. Apostrophes, backticks, `$(...)` and `${}` in the content all bite, and the content here is usually prose or code full of them |
| **Read-before-write is enforced** | `Edit` requires the file to have been read first, which is the check that stops a confident edit to something whose current contents were assumed |

**What is still shell work:** files on another host or inside a container (the file tools only
reach the local filesystem), and genuinely generated artefacts a script owns end to end. Say so
when that's why. Everything in the repo you're working in is a file-tool job.

## Documentation style — Simplified Technical English, and dense

Write `CLAUDE.md` and `docs/**` in ASD-STE100 Simplified Technical English — and code comments
and docblocks, and any PR body, issue body, or comment a skill drafts, to the same rule. Use
short sentences. Put one instruction, or one fact, in each sentence. Use active voice. Use
plain, consistent words. See [ASD-STE100.md](docs/Topics/ASD-STE100.md) for the full rules, a
word-substitution table, and worked before/after examples — its Scope section names exactly
what is covered, including the mandatory write-scratch-file-then-`bin/lint-ste100.php --file`
step for tracker prose that never lands as a tracked file.

Still reach for tables and lists wherever facts are enumerable (endpoints, env vars, commands,
mappings) — information density beats prose volume, and Simplified Technical English agrees: a
list is easier to scan than a paragraph. Cut filler and history that doesn't change what the
reader does next; keep the *why* only where it prevents a repeat mistake. State exact paths,
class names, and config values on purpose — keep claims concrete and verifiable, and update
them when the code moves (see `/audit-docs`).

## Seeing changes through — don't stop at "looks done"

Two habits that catch a change being reported done before it actually is:

- **Watch CI to completion, not just "PR opened."** Opening a PR is not the finish line — the
  checks are. A clean local run doesn't guarantee a healthy PR: CI runs against the freshly
  merged result and can surface integration problems with what's landed on `main` since,
  environment differences, or checks that don't run locally. After pushing, check the run
  rather than assuming (`tea pulls <index> --fields state,ci`) and watch it through to green,
  fixing anything red, before handing the work off. **Reproduce it locally with `/ci-local`
  first** — the pipeline defined in `.github/workflows/*.yml` runs on Forgejo Actions via
  `act`, so a local `act` run catches most failures before you ever push, instead of relying
  on a push-and-watch loop.
- **Green CI isn't the same as mergeable.** Whenever you're watching a PR for a check to
  resolve, watch its merge state alongside it (`tea pulls <index> --fields state,mergeable`,
  or the PR page for conflicts/required-review/protection status) — `main` can move underneath
  the branch while CI runs, turning a clean run into a conflicted PR. Keep watching both until
  they hold *at the same time*: if either regresses (new commits on `main` cause a conflict, a
  review gets requested, CI goes red again), that's not done, it's back to in-progress.
- **Actually run the app.** When a change affects anything runnable, run it and say how to
  view it (a URL, a command). Don't stop at "tests pass" — tests prove behaviour, but a human
  wants to see the result. Leave whatever you started running (or say how to start it) rather
  than asking the user to take your word for it.

## Show, don't just tell — screenshots, playthroughs, diagrams

Visual proof beats a description of visual work every time. Reach for these by default, not
only when asked:

- **Screenshot any visual or UI change** — a new component, a layout tweak, a template edit,
  a Stimulus/Turbo behaviour change. Before/after for existing UI, one shot per new page/state
  (empty, filled, error/flash) for new UI. This is a **hard requirement on PR bodies** that
  touch anything visual, and the evidence has to be attached **durably** — committed into the
  repo with a commit-pinned link, or a Forgejo PR attachment, not just shown in chat — see
  [VCS.md § Pull requests](docs/Topics/VCS.md#pull-requests) for the full checklist. Don't wait
  for the PR to show it, though; share it as soon as the change is verified.
- **Record a playthrough for anything interaction-heavy** — a multi-step flow, drag-and-drop,
  an animation, a state machine a single frame can't convey. A short screen recording or GIF
  beats a string of screenshots the reader has to sequence themselves, and it's held to the
  same durable-attachment bar as a screenshot — same section of VCS.md.
- **Diagram non-trivial structure** — architecture, a request/data flow, a sequence of
  services talking to each other, a state machine. If a design would take a paragraph of
  prose to trace correctly, draw it instead: a Mermaid diagram in a doc/PR body, or an
  Artifact for something interactive. This applies to explaining existing code just as much
  as to proposing new structure.

These three rules cover proof of one change. The state of a whole system is a different job.
See [Showing state](#showing-state--a-picture-not-only-words).

## Showing state — a picture, not only words

**A system with many parts gets a rendered picture.** A reader learns the state of many parts
faster from a picture than from a paragraph. Render the picture with the harness's visual tool,
or with whatever the harness offers. Keep the reply short.

This rule is about state. The [rule above](#show-dont-just-tell--screenshots-playthroughs-diagrams)
is about proof. Proof is evidence of one change. State is the condition of a whole system. The
two rules do not replace each other.

Draw a picture when the content has a shape:

- A list of tasks, with the state of each task and what blocks it.
- A status sweep across many hosts, stacks, or services.
- A graph of what depends on what.
- A value before a change, beside the same value after it.

| | |
|---|---|
| **The picture holds the shape. The reply holds the words** | A picture full of paragraphs is a document, not a picture |
| **Open with the counts that matter** | How many items are done. How many items are blocked |
| **Let the reader act from the picture** | Make each item start the next step |
| **Name the date and time of the state** | A picture is a snapshot. It is not a live view |
| **Draw the picture again when the state changes** | Do not leave an old picture on screen |
| **Do not draw a picture for one fact** | One fact is a sentence |

The last two rules come from a real fault. A tracking document said that six build steps were
not started. The platform had run for days. Nobody saw the drift.

The task list is the state of record. Keep it current first. See [Showing
progress](#showing-progress--a-task-list-not-a-prose-plan). The picture is how a person reads
that state.
