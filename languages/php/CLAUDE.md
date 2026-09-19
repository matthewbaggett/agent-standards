<!--
  Grey.ooo shared agent-standards — PHP-specific conventions and gotchas, independent of
  any framework. Import only from PHP projects: @.claude/agent-standards/languages/php/CLAUDE.md
  Only add facts confirmed across two or more repos — a single project's quirk belongs in
  that project's own docs/Topics/, not here.
-->

## Quality gate: ParaTest + 100% coverage

The target for PHP projects on this stack is the test suite run under
[ParaTest](https://github.com/paratestphp/paratest) with a 100% coverage gate — treat a
coverage drop as a bug in the change, not a number to relax down. `composer test:coverage`
(ParaTest, under coverage) is the worked example; `composer test` is the faster no-coverage
run for the inner loop.

**The gate script is vendored here, not project-specific:** [`bin/coverage-gate.php`](bin/coverage-gate.php).
It reads a PHPUnit/ParaTest Clover XML report and fails if line coverage drops below a
threshold (100% by default; override with a second CLI arg or `$COVERAGE_GATE_MIN`). Wire it
into a project the same way as the shared slash commands — symlink it in, then point
`composer.json` at it:

```bash
mkdir -p bin
ln -s ../.claude/agent-standards/languages/php/bin/coverage-gate.php bin/coverage-gate.php
```

```json
"scripts": {
    "test": "paratest",
    "test:coverage": "paratest --coverage-clover=var/coverage.xml && php bin/coverage-gate.php var/coverage.xml"
}
```

A project without ParaTest/Clover output isn't held to this — it states its own gate in its
root `CLAUDE.md` (see `docs/Topics/VCS.md`, *Before you commit*).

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
