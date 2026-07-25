<!--
  Grey.ooo shared agent-standards — answering + documentation style.
  Import from a project's root CLAUDE.md with: @.claude/agent-standards/CLAUDE.md
  Keep anything repo-specific (stack tables, paths, commands) in the importing file, not here.
-->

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
