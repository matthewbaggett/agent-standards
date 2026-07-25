<!--
  Grey.ooo shared agent-standards — answering + documentation style, and the working habits
  that keep a change from being "done" prematurely.
  Import from a project's root CLAUDE.md with: @.claude/agent-standards/CLAUDE.md
  Keep anything repo-specific (stack tables, paths, commands) in the importing file, not here.
-->

> **Forgejo (`git.grey.ooo`) is canonical; GitHub is a read-only mirror.** Always use `tea`
> for issues/PRs/CI status — never `gh`, not even read-only. See
> [VCS.md](docs/Topics/VCS.md#ground-rules-hard-constraints).

## Answering style — clear, concise, short

Favour the shortest answer that fully addresses the question. Lead with the conclusion, drop
preamble and filler, and stop once the point is made — no restating the question, no
summarising what you just did. Prose over bullet-lists of self-evident steps; a direct
sentence over a paragraph. Depth is fine when the task genuinely needs it, but default to
brevity and let the user ask for more.

## Documentation style — compact and information-dense

The same preference applies to the docs themselves (`CLAUDE.md`, `docs/**`): information
density beats prose volume. Reach for tables and lists wherever facts are enumerable
(endpoints, env vars, commands, mappings). Cut filler and history that doesn't change what
the reader does next; keep the *why* only where it prevents a repeat mistake. State exact
paths, class names, and config values on purpose — keep claims concrete and verifiable, and
update them when the code moves (see `/audit-docs`).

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
