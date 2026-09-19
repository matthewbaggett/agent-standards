<!--
  Grey.ooo shared agent-standards — Symfony-specific conventions and gotchas.
  Import only from Symfony projects: @.claude/agent-standards/frameworks/symfony/CLAUDE.md
  Only add facts confirmed against actual Symfony/ApiPlatform behaviour, not project opinion —
  a project-specific architectural choice belongs in that project's own docs/Topics/, not here.
-->

## API Platform: `routes.yaml` prefixes don't apply to it

A `prefix:` set on a `routes.yaml` import only affects routes loaded through that mechanism —
plain `#[Route]` attribute controllers. **API Platform has its own route loader and ignores
it.** Some projects prefix a group of endpoints by sub-project or module name. For those, an
ApiPlatform resource must embed that prefix directly in its own `uriTemplate` — there's no
config-level shortcut.

Confirmed in Interchange: `Shapeways\Deprecated\*Service` modules each bake their own
`/api/<module>` prefix into every operation's `uriTemplate`. Check for the same shape wherever
a project mixes plain-`#[Route]` controllers and ApiPlatform resources under a shared prefix
convention.
