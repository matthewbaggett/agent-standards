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

## Standing priorities for PHP agents

- **Latest stable.** Target the current stable PHP version and current stable versions of
  dependencies, not just whatever floor `composer.json` allows. Flag outdated PHP versions,
  deprecated extensions/APIs, and stale dependency constraints when touching a file.
- **Testing is a strong preference.** Every change should ship with tests (PHPUnit or the
  project's equivalent) covering the new/changed behaviour — flag untested code paths rather
  than letting them slide.
- **PHPStan.** We're fans of static analysis — prefer projects run PHPStan (as high a level as
  the codebase tolerates), and treat new PHPStan errors introduced by a change as blocking.

## Our PHP base images (`git.grey.ooo/grey.ooo/docker`)

Source: [git.grey.ooo/Grey.ooo/docker](https://git.grey.ooo/Grey.ooo/docker) — the canonical
build for `git.grey.ooo/grey.ooo/docker/php*`, `php-node*`, `php-ubuntu*`, `magento*` and
`frankenphp*`, mirrored to Docker Hub as `matthewbaggett/*`. Alpine-based (Ubuntu variant also
available), runit-supervised, multi-arch (`linux/amd64` + `linux/arm64`). `:latest` currently
tracks PHP 8.5; 8.4/8.3/8.2/8.1/7.4 are also published, each pinned to the Alpine version noted
in the repo's README table.

Each image runs nginx + PHP-FPM (or, for `frankenphp`, FrankenPHP standalone — no nginx, PHP
from the `pkg.henderkes.com` static-PHP apk repo, `redis`/`igbinary` intentionally omitted
because they crash on native `arm64`). Relevant env vars, all documented in the repo README:
`PHP_MEMORY_LIMIT` (default `256M`), `PHP_CLI_MEMORY_LIMIT` (default `4G`), `PHP_DEBUG_MODE`,
`PHP_ERROR_REPORTING`, `PHP_DISPLAY_ERRORS`, `PHP_ENABLE_XDEBUG`, and any `PHP_FPM_*` var maps
to the matching `pm.*` directive in `php-fpm.d/www.conf`.

### opcache is prod-tuned by default — and `PHP_DEBUG_MODE` only partly relaxes it

The baked-in `00_opcache.ini` (`fs/php-nginx/etc/php/conf.d/00_opcache.ini`) ships:

```
opcache.enable = On
opcache.enable_cli = On
opcache.file_cache = "/tmp"
opcache.validate_timestamps = 0
opcache.jit = tracing
opcache.jit_buffer_size = 512M
```

`validate_timestamps=0` means bytecode is cached permanently and **never** revalidated against
the source file's mtime — for CLI too, since `opcache.enable_cli=On`. Every project on this
image family has independently hit the same failure class: **stale bytecode survives a change
that should have invalidated it**, most often after a host-side `composer require`/`update`
rewrites `vendor/composer/autoload_*.php`, or after a plain container restart. Symptoms:
`class_exists()` false for a freshly-installed package, a kernel missing a new bundle, a
"failing test" that's actually running old code, or (rarer) property-hook `TypeError`s with
wrong line numbers.

The image's own `php` service (`fs/php-nginx/etc/services.d/php/run`) has a **documented,
built-in** way to relax this, but it's easy to over-trust: setting `PHP_DEBUG_MODE=on` also
sets `PHP_DISABLE_OPCACHE_FILE_CACHE=on` (which comments out the `opcache.file_cache*` lines)
and `PHP_ENABLE_XDEBUG=on` (which forces `PHP_DISABLE_OPCACHE_JIT=on` too, since JIT + Xdebug
don't mix) — **but it never touches `opcache.validate_timestamps`.** So even in debug mode,
bytecode is still cached forever and never revalidated by timestamp; only the on-disk
`file_cache` layer goes away. Each of these is also settable independently
(`PHP_DISABLE_OPCACHE_FILE_CACHE`, `PHP_DISABLE_OPCACHE_JIT`, `PHP_ENABLE_XDEBUG`).

If you hit an inexplicable failure right after a dependency change or container
restart/redeploy on this base image, **suspect stale opcache before the code**:

| Symptom | Try |
|---|---|
| CLI/tests behave stale after a host `composer` run | `rm -rf /tmp/*` inside the container (clears `opcache.file_cache`), or restart it |
| Prod container restart doesn't pick up a new deploy | A restart is not enough with `validate_timestamps=0` — rebuild the image / recreate the container, or call `opcache_reset()` |
| Dev bind-mounted source edits aren't live, even with `PHP_DEBUG_MODE=on` | `PHP_DEBUG_MODE=on` disables `file_cache` and JIT but leaves `validate_timestamps=0` — add a dev-only ini override setting `opcache.validate_timestamps=1` (and `opcache.revalidate_freq=0` for immediate effect) |

Each project has landed on its own concrete fix (a dev opcache ini override, a Dockerfile sed,
a documented `rm -rf /tmp/*` recipe) — check that project's `docs/Topics/Errata.md` for the
specific mechanism in play there before changing anything opcache-related.
