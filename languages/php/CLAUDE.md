<!--
  Grey.ooo shared agent-standards — PHP-specific conventions and gotchas, independent of
  any framework. Import only from PHP projects: @.claude/agent-standards/languages/php/CLAUDE.md
  Only add facts confirmed across two or more repos — a single project's quirk belongs in
  that project's own docs/Topics/, not here.
-->

## Our PHP base images: opcache is prod-tuned by default

`matthewbaggett/php*` (and `matthewbaggett/php-node*`) ship **prod-tuned opcache**:
`opcache.validate_timestamps=0` (bytecode cached permanently, never revalidated) plus
`opcache.file_cache=/tmp` (a second, on-disk bytecode cache). Every project built on this base
image family has independently hit some variant of the same failure class: **stale bytecode
survives a change that should have invalidated it**, most often after a host-side `composer
require`/`update` rewrites `vendor/composer/autoload_*.php`, or after a plain container
restart. Symptoms: `class_exists()` false for a freshly-installed package, a kernel missing a
new bundle, a "failing test" that's actually running old code, or (rarer) property-hook
`TypeError`s with wrong line numbers.

If you hit an inexplicable failure right after a dependency change or container
restart/redeploy on this base image, **suspect stale opcache before the code**:

| Symptom | Try |
|---|---|
| CLI/tests behave stale after a host `composer` run | `rm -rf /tmp/*` (or the specific opcache dir) inside the container, or restart it |
| Prod container restart doesn't pick up a new deploy | A restart is not enough with `validate_timestamps=0` + `file_cache=/tmp` — rebuild the image / recreate the container, or call `opcache_reset()` |
| Dev bind-mounted source edits aren't live | Check for (or add) a dev-only ini override setting `validate_timestamps=1`, `revalidate_freq=0` — the base image doesn't do this by default |

Each project has landed on its own concrete fix (a dev opcache ini override, a Dockerfile sed,
a documented `rm -rf /tmp/*` recipe) — check that project's `docs/Topics/Errata.md` for the
specific mechanism in play there before changing anything opcache-related.
