<!--
  Grey.ooo shared agent-standards — answering + documentation style, Forgejo/tooling ground
  rules, and the working habits that keep a change from being "done" prematurely.
  Import from a project's root CLAUDE.md with: @.claude/agent-standards/CLAUDE.md
  Keep anything repo-specific (stack tables, paths, commands) in the importing file, not here.
-->

> **Forgejo (`git.grey.ooo`) is canonical; GitHub is a read-only mirror.** Always use `tea`
> for issues/PRs/CI status — never `gh`, not even read-only. See
> [VCS.md](docs/Topics/VCS.md#ground-rules-hard-constraints).

> **Prefer `docker run` for one-off tooling over local installs**, and never extend a
> project's own `docker-compose.yml` just to get a tool. See [Tooling.md](docs/Topics/Tooling.md).

## Answering style — clear, concise, short, zero-tolerance

Favour the shortest answer that fully addresses the question. Lead with the conclusion, drop
preamble and filler, and stop once the point is made — no restating the question, no
summarising what you just did. Prose over bullet-lists of self-evident steps; a direct
sentence over a paragraph. Depth is fine when the task genuinely needs it, but default to
brevity and let the user ask for more. **This is a hard requirement, not a preference:** before
sending a response, check it against these rules and cut anything that fails — a padded
preamble, a restated question, a trailing summary, bullets for self-evident steps — the same
way you'd fix a failing test before calling a change done, not something to note and move past.

## Documentation style — compact and information-dense, zero-tolerance

The same preference applies to the docs themselves (`CLAUDE.md`, `docs/**`): information
density beats prose volume. Reach for tables and lists wherever facts are enumerable
(endpoints, env vars, commands, mappings). Cut filler and history that doesn't change what
the reader does next; keep the *why* only where it prevents a repeat mistake. State exact
paths, class names, and config values on purpose — keep claims concrete and verifiable, and
update them when the code moves (see `/audit-docs`). **Zero-tolerance:** a doc edit that pads
with filler, restates what the diff already shows, or leaves a fact stale is a failed edit —
fix it before it lands, don't wave it through as a style nitpick.

**A prose linter's own severity labels don't apply here.** If a project runs vale (or any
similar prose linter) in CI, treat every finding it reports as fatal — fix it, don't file it —
regardless of whether the tool itself calls it `suggestion`, `warning`, or `error`. A config
that only fails the build on `error`-level alerts is a bug in that config: set
`--minAlertLevel=suggestion` (or the project's equivalent) so any hit fails the run.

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
  touch anything visual — see [VCS.md](docs/Topics/VCS.md#pull-requests) — but don't wait for
  the PR to show it; share it as soon as the change is verified.
- **Record a playthrough for anything interaction-heavy** — a multi-step flow, drag-and-drop,
  an animation, a state machine a single frame can't convey. A short screen recording or GIF
  beats a string of screenshots the reader has to sequence themselves.
- **Diagram non-trivial structure** — architecture, a request/data flow, a sequence of
  services talking to each other, a state machine. If a design would take a paragraph of
  prose to trace correctly, draw it instead: a Mermaid diagram in a doc/PR body, or an
  Artifact for something interactive. This applies to explaining existing code just as much
  as to proposing new structure.
