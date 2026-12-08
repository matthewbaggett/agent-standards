<!--
  Grey.ooo shared agent-standards: PHP rules and known traps, for any framework.
  Import only from PHP projects: @.claude/agent-standards/languages/php/CLAUDE.md
  Add only facts you confirmed in two or more repos. A quirk of one project belongs in that
  project's own docs/Topics/, not here.
-->

## Standing priorities for agents on this language

- **The latest stable versions.** Use the current stable PHP version, and the current stable
  version of each dependency. Don't stop at the lowest version that `composer.json` lets
  through. When you touch a file, name any old PHP version, deprecated extension, deprecated
  call, or stale version rule in it.
- **Tests, as a strong default.** Each change comes with tests for the new or changed
  behaviour. Use PHPUnit, or the test tool the project already has. Name any code path that has
  no test. Don't let it slide.
- **PHPStan.** Static checks catch bugs early. Run PHPStan at the highest level the code can
  pass. A new PHPStan error from a change blocks that change.
- **No new dead code.** A change that leaves a method, constant, or property with no caller
  blocks that change. See [Quality gate: Dead code](#quality-gate-dead-code).

## Quality gate: Dead code

[`shipmonk/dead-code-detector`](https://github.com/shipmonk-rnd/dead-code-detector) is a PHPStan
extension. It finds each class member that nothing uses: a method, a constant, a property, or
an enum case. It runs inside the PHPStan gate, so it needs no new CI job. It knows the entry
points of Symfony, Doctrine, Twig, PHPUnit, and Laravel, so a controller or an event listener
isn't reported as dead.

```bash
composer require --dev shipmonk/dead-code-detector
```

```neon
includes:
    - vendor/shipmonk/dead-code-detector/rules.neon

parameters:
    shipmonkDeadCode:
        usageExcluders:
            tests:
                enabled: true
                devPaths:
                    - %currentWorkingDirectory%/tests
```

Turn on the `tests` excluder. With it, the detector reports a method that only a test calls. A
test that calls it doesn't make it live code.

**An existing project starts from a baseline.** The first run on old code finds much dead
code. Put it in the PHPStan baseline, so the gate blocks new dead code only:

```bash
vendor/bin/phpstan analyse --generate-baseline
```

Then make the baseline smaller over time. The `/dead-code` skill does this. Don't add a new
finding to the baseline to make a change pass. Delete the code, or state why it stays.

| Identifier | What it reports |
|---|---|
| `shipmonk.deadMethod` | A method that nothing calls |
| `shipmonk.deadConstant` | A constant that nothing reads |
| `shipmonk.deadProperty` | A property that nothing reads, or that nothing writes |
| `shipmonk.deadEnumCase` | An enum case that nothing uses |

### When the detector is wrong

PHP can call code in ways that static analysis can't see. These cases look dead, but aren't:

| Case | Fix |
|---|---|
| A public API that another package calls | Add `@api` to the method or the class |
| A call through a string, `__call`, or a callable in config | Write a usage provider. Tag it `shipmonk.deadCode.memberUsageProvider` |
| A framework entry point that the detector doesn't know | Write a usage provider for it. Don't add each member to the baseline |
| A template or a serializer that reads a property by name | Search the templates for the name first. Then write a usage provider |

The detector can delete dead code itself. Run `vendor/bin/phpstan analyse --error-format
removeDeadCode`, then read the diff before you commit it. Use it on one finding type at a time,
so the review stays small.

### Unused packages

[`shipmonk/composer-dependency-analyser`](https://github.com/shipmonk-rnd/composer-dependency-analyser)
finds a package in `composer.json` that no code uses. It also finds a class that the code uses
from a package that `composer.json` doesn't list. Add it to the gate:

```bash
composer require --dev shipmonk/composer-dependency-analyser
vendor/bin/composer-dependency-analyser
```

## Quality gate: ParaTest and full coverage

On this stack, the target is the test suite under
[ParaTest](https://github.com/paratestphp/paratest), with a gate at 100% coverage. A drop in
coverage is a bug in the change. It isn't a number to lower. `composer test:coverage` runs
ParaTest with coverage, and it's the worked example. `composer test` skips coverage, so it's
faster while you work.

**This repo holds the gate script, so a project doesn't write its own:**
[`bin/coverage-gate.php`](bin/coverage-gate.php). It reads a Clover XML report from PHPUnit or
ParaTest. It fails when line coverage drops below a limit. The limit is 100% by default. To
change it, pass a second argument or set `$COVERAGE_GATE_MIN`. Wire it in the same way as the
shared slash commands. Make a symlink, then point `composer.json` at it:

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

A project with no ParaTest or Clover output doesn't have to meet this gate. It states its own
gate in its root `CLAUDE.md`. See *Before you commit* in `docs/Topics/VCS.md`.

### When 100% isn't reachable: Module floors and a patch rule

A large legacy codebase can't reach 100% at once. Such a project may run two gates on the same
Clover report, in place of the single 100% gate. It states this choice in its root `CLAUDE.md`.

| Gate | It fails when | Where the limit lives |
|---|---|---|
| Module floors | A module sits below its line coverage floor | `modules` and `total` in a JSON file the project owns, for example `coverage-minimums.json` |
| Patch rule | A line this branch changed has no covering test | `patch` in the same file |

A red gate is a fault in the change. Add the missing test. Never lower a floor to make a change
pass. Raise a floor when coverage goes up, so coverage only moves one way. The project keeps its
own gate scripts and names them in its `docs/Topics/Testing.md`. Prefer the 100% gate for a new
project.

## Speed of the test suite

A slow suite is usually a suite that waits on a disk, a network, or a rebuild for each test.
[Test-Performance.md](../../docs/Topics/Test-Performance.md) holds the method and the fixes for
PHPUnit, ParaTest, Playwright, and Panther. Read it before a speed pass.

## Base images from `git.grey.ooo/grey.ooo/docker`

The source is [git.grey.ooo/Grey.ooo/docker](https://git.grey.ooo/Grey.ooo/docker). It builds
`git.grey.ooo/grey.ooo/docker/php*`, `php-node*`, `php-ubuntu*`, `magento*`, and
`frankenphp*`. Docker Hub has a copy of each as `matthewbaggett/*`. The images build on
Alpine, and an Ubuntu type exists too. runit runs the services in each one. Each image builds
for `linux/amd64` and `linux/arm64`. `:latest` tracks PHP 8.5 now. Tags for 8.4, 8.3, 8.2,
8.1, and 7.4 exist too. The README table in that repo gives the Alpine version for each tag.

Each image runs nginx and the PHP FastCGI Process Manager (FPM). `frankenphp` is the one change.
It runs FrankenPHP on its own, with no nginx. Its PHP comes from the static-PHP apk repo at
`pkg.henderkes.com`. It leaves out `redis` and `igbinary` on purpose, because they crash on
native `arm64`. The repo README gives each of these environment variables:

| Variable | What it sets |
|---|---|
| `PHP_MEMORY_LIMIT` | The memory limit for web requests. Default `256M` |
| `PHP_CLI_MEMORY_LIMIT` | The memory limit for the command line. Default `4G` |
| `PHP_DEBUG_MODE` | Debug mode. See the opcache notes below |
| `PHP_ERROR_REPORTING`, `PHP_DISPLAY_ERRORS` | Error output |
| `PHP_ENABLE_XDEBUG` | Loads Xdebug |
| `PHP_FPM_*` | The matching `pm.*` setting in `php-fpm.d/www.conf` |

### Opcache: Tuned for production, and debug mode only partly changes that

The image ships `00_opcache.ini` at `fs/php-nginx/etc/php/conf.d/00_opcache.ini`:

```ini
opcache.enable = On
opcache.enable_cli = On
opcache.file_cache = "/tmp"
opcache.validate_timestamps = 0
opcache.jit = tracing
opcache.jit_buffer_size = 512M
```

With `validate_timestamps=0`, opcache keeps its bytecode for good. It never checks a source
file's time stamp for a change. This holds for the command line too, because
`opcache.enable_cli=On`. Every project on these images has hit the same fault. Old bytecode
lives on after a change that should clear it. The usual cause is a `composer require` or
`composer update` on the host, which rewrites `vendor/composer/autoload_*.php`. A plain
container restart can cause it too. The signs:

- `class_exists()` is false for a package you just installed.
- The kernel lacks a new bundle.
- A test fails because it runs old code.
- Less often, a property hook throws a `TypeError` with the wrong line numbers.

The image's `php` service, at `fs/php-nginx/etc/services.d/php/run`, has a built-in way to
relax this. It's easy to trust too far. `PHP_DEBUG_MODE=on` also sets
`PHP_DISABLE_OPCACHE_FILE_CACHE=on`, which comments out the `opcache.file_cache*` lines. It
also sets `PHP_ENABLE_XDEBUG=on`. That forces `PHP_DISABLE_OPCACHE_JIT=on`, because the
Just In Time (JIT) compiler and Xdebug can't run together. **But debug mode never changes
`opcache.validate_timestamps`.** So in debug mode, opcache still keeps bytecode for good and
never checks time stamps. Only the file cache on disk goes away. You can set
`PHP_DISABLE_OPCACHE_FILE_CACHE`, `PHP_DISABLE_OPCACHE_JIT`, and `PHP_ENABLE_XDEBUG` on their
own too.

A failure right after a dependency change, a restart, or a new deploy on these images often
has no clear cause. **Suspect old opcache before you suspect the code:**

| Sign | Try |
|---|---|
| The command line or the tests run old code after `composer` runs on the host | Run `rm -rf /tmp/*` in the container to clear `opcache.file_cache`, or restart the container |
| A container restart doesn't pick up a new deploy | A restart isn't enough with `validate_timestamps=0`. Rebuild the image, make a new container, or call `opcache_reset()` |
| Edits to a bind-mounted source don't show in dev, even with `PHP_DEBUG_MODE=on` | Debug mode turns off the file cache and the JIT, but keeps `validate_timestamps=0`. Add a dev-only ini file that sets `opcache.validate_timestamps=1`. Add `opcache.revalidate_freq=0` for an instant effect |

Each project has its own fix. It can be a dev opcache ini file, a `sed` in the Dockerfile, or a
written `rm -rf /tmp/*` step. Read that project's `docs/Topics/Errata.md` to find which one
it uses. Do this before you change anything about opcache.
