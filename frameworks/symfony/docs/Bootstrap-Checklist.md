# Bootstrapping a new Symfony app on this tooling

A running list of the infrastructure and tooling decisions that make a Symfony app here
behave like the others. Not a Symfony tutorial, and not project-specific business logic:
only the choices a *new* project should copy so it starts coherent with the rest of the
fleet instead of drifting and getting reconciled later. Add to this list whenever a new
project makes one of these decisions for the first time, or an existing project's decision
turns out to generalize.

## Base image and runtime

- **Build on the shared PHP base image family.** Two runtime flavours, pick per project:

  | Flavour | Serves the app via | Reach for it when |
  |---|---|---|
  | `*-php` | nginx + php-fpm, supervised by runit | The default — no push/real-time requirement |
  | `*-frankenphp` | FrankenPHP (Caddy + PHP in one process), supervised by runit | The app needs Mercure (SSE push, live updates) |

  Both carry the extension set our apps need (`pdo_pgsql`, `intl`, `gd`, `ldap`, `sodium`,
  `pcov`). See [the PHP CLAUDE.md](../../languages/php/CLAUDE.md) for their shared opcache
  behaviour (`validate_timestamps=0` — prod-tuned by default, dev needs its own override).
- **Prefer the FrankenPHP flavour over a bolted-on Mercure hub the moment an app needs
  server push.** Set `ENV FRANKENPHP_MERCURE=On` in the runtime stage and the base image
  serves the hub itself at `/.well-known/mercure` — same origin as the app, which is not
  cosmetic: Symfony's Mercure integration refuses to mint the subscriber cookie for a hub on
  a different second-level domain, and a cross-origin `EventSource` wouldn't carry that
  cookie anyway. `symfony/mercure-bundle`'s recipe writes `MERCURE_PUBLISHER_JWT_KEY` /
  `MERCURE_SUBSCRIBER_JWT_KEY` into `compose.yaml` — point both at the same
  `MERCURE_JWT_SECRET` so publisher and subscriber tokens verify against the same hub. A
  separate hub container reverse-proxied in only adds a second process, a second thing to
  keep in step with the app's deploy, and a mount that can go missing on a deploy host that
  only ships compose files — the embedded hub has neither.
  - Set `ENV PHP_ENABLE_XDEBUG=Off` explicitly in the runtime stage regardless of flavour:
    the base image reads this at boot and, when off, deletes Xdebug's ini before starting
    the server, which is what lets the tracing JIT survive (the base disables the JIT only
    while Xdebug is loaded — the two are mutually exclusive). Pinning it decouples this from
    a debug-display flag that might otherwise flip Xdebug back on in a non-prod container.
- **Migrations run at container start**, once, synchronously, before the app server comes up
  — a script under `/etc/sv-fixer.d/` (the base image's own convention), copied in from the
  project's own equivalent directory. Keeps a fresh deploy schema-consistent without a
  separate release step.
- **Build Tailwind at image-build time**, not at request time —
  `symfonycasts/tailwind-bundle` ships no prebuilt CSS, so `RUN php bin/console
  tailwind:build --minify` belongs in the `Dockerfile`. Skipping it isn't a silent no-op:
  `base.html.twig` throws at first render. The same command has to run again for local dev
  outside Docker, since nothing else builds it there — see local dev below.

## Deploying: a compose-reading deploy agent + `compose.yaml`

- Deploy with the shared deploy agent, not a bespoke deploy script. It reads
  `compose.yaml` (merged with any file `-f` names — see below), packages every `build:`
  context, and uploads both as a new immutable deployment. Each project's own `DEPLOYING.md`
  documents the login/deploy flow; copy it rather than re-deriving it.
- A project config file pins the deploy `endpoint` to the local dev platform stack so an
  accidental deploy from a laptop can't reach the hosted platform.
- **`compose.yaml` is what ships.** Nothing dev-only belongs in it — no exposed database
  port, no `APP_ENV=dev`, no throwaway secrets. The deploy agent merges whichever compose
  files it's told to read, so a `compose.dev.yaml` sitting next to it is invisible to a
  deploy unless someone passes `-f` for it; local dev tooling should pass `-f compose.yaml
  -f compose.dev.yaml` explicitly, and a deploy should never be told about the dev file at
  all.

## Local development: two ways in, one `.claude/launch.json`

Every project exposes local dev through `.claude/launch.json` so a Claude Code session can
start it with `preview_start` by name, without the operator having to know the project's
particular commands. Two configurations show up repeatedly:

| Config | What it runs | When to reach for it |
|---|---|---|
| `symfony-serve` | The app on the host via the Symfony CLI, against a dockerized database | Fast edit/reload loop — this is the one you use while writing code |
| `stack` | The whole app in Docker (`compose.yaml` + `compose.dev.yaml`) | Closest to production; verifying the image itself, not just the code |

```json
{
  "version": "0.0.1",
  "configurations": [
    { "name": "symfony-serve", "runtimeExecutable": "scripts/dev-serve.sh", "runtimeArgs": [], "autoPort": true },
    { "name": "stack",         "runtimeExecutable": "scripts/dev-stack.sh", "runtimeArgs": [], "autoPort": true }
  ]
}
```

Each config's own script lives at `scripts/dev-*.sh` rather than inline in the JSON — a
one-line `runtimeArgs` shell string stops being readable the moment it has to do three or
four things (bring up a dependency, install, migrate, build assets, then exec the server),
and a real script is something `shellcheck`/`actionlint` and a human can both read.

**Worktree port collisions are a solved problem, not a script you write per project.** Two
sources of collision, two mechanisms, neither needs a hand-rolled port registry:

- **The app's own port** — ask the harness for one via `"autoPort": true` and thread it
  through as `$PORT` in the script (`export WEB_PORT="${PORT:-8080}"` before `docker compose
  up`, or `symfony serve --port="${PORT:-0}"` directly). `stack` gets the same treatment by
  wrapping `docker compose up` in a script that maps `$PORT` onto whatever the project's
  compose file calls its own port variable.
- **A dependency's port** (a database, most often) — publish it with `"0:5432"` (or
  whichever port the dependency listens on) in the dev compose overlay and let the Docker
  engine pick a free ephemeral host port, looked up fresh each run with `docker compose …
  port <service> <port>`. This beats a fixed port *and* beats a hashed/deterministic-port
  scheme: it needs no registry file, no probing loop, and two worktrees started seconds
  apart can never race each other for the same number.

  Some projects' worktree tooling goes further — a `WorktreeCreate` hook that assigns and
  records a whole block of ports up front, because an edge/ingress layer gives every
  worktree a stable *hostname* that has to be threaded through several places. That solves a
  harder problem most projects don't have yet. Only reach for a `WorktreeCreate` hook and a
  port registry when there's a stable-hostname (or similar) requirement forcing ports to be
  known before anything starts; otherwise the autoPort + ephemeral-port combination above is
  less code and cannot drift out of sync with what actually starts.

- `compose.dev.yaml` (or equivalent) documents in its own header comment that a deploy never
  reads it — the fact is easy to get right once and easy to forget silently, so it's worth
  restating at the point someone is looking at the file.
- Local dev needs its own `tailwind:build` step (see above) and, if the app has any
  encrypted-secret-at-rest pattern, its own throwaway key — generate one, don't commit one.

## The same rule applies to CI: tests and dev environments must not collide either

A CI job's own database service is just as capable of colliding on a host port as two
worktrees are — a `services: postgres: ports: ["5432:5432"]` publishes a *fixed* host port
on the runner, and any other job (a different PR's CI run, landing on the same shared
runner at the same time) that does the same thing loses: whichever container starts second
fails outright (`Bind for 0.0.0.0:5432 failed: port is already allocated`), instantly, before
a single line of the job's own code runs. It reads like an infrastructure flake and invites a
reflexive re-run; it is actually a workflow bug, and re-running doesn't fix it — the next
concurrent job hits it just as hard.

The fix generalizes the dev-side one: **don't publish a host port for the database at all.**
Run the job's own steps inside a `container:` (the same base image the app ships on, so
nothing has to be separately installed — no `setup-php`, no extension list to keep in sync)
rather than directly on the bare runner. That puts the job on the same private, per-run
Docker network as its `services:`, reachable by service name (`postgres:5432`) with no host
port for either side — there is no shared resource left to collide over, on this runner or
any other job's:

```yaml
jobs:
  lint:
    runs-on: ubuntu-latest
    container:
      image: matthewbaggett/php:8.5    # or the frankenphp flavour — same idea either way
    services:
      postgres:
        image: postgres:18
        env: { POSTGRES_DB: app_test, POSTGRES_USER: app, POSTGRES_PASSWORD: app }
        # no ports: — nothing to publish to a host nothing else needs to reach
    env:
      DATABASE_URL: postgresql://app:app@postgres:5432/app?serverVersion=18&charset=utf8
```

Two things worth checking once the job actually reaches this far (both bit a project the
first time this was set up, hidden until the port collision above stopped masking them):

- **The dbname in `DATABASE_URL` must not already carry a `when@test` suffix the app's own
  Doctrine config is going to add again** (`dbname_suffix: '_test%env(default::TEST_TOKEN)%'`
  turns a configured `app` into `app_test`, not `app_test` into `app_test_test`) — get the
  base name wrong and every DB-touching step fails with "database does not exist", which
  reads like a connectivity problem but isn't one.
- **A parallel test runner (ParaTest, `--processes=N`) needs one database per worker**, not
  one shared database — each worker sets its own `TEST_TOKEN`, which the suffix above turns
  into `app_test1`, `app_test2`, … Nothing creates those on its own; a single unsuffixed
  migration step only reaches the `TEST_TOKEN`-unset name. Loop it once per worker ahead of
  the actual test step:

  ```yaml
  - run: |
      for token in 1 2 3 4; do
        TEST_TOKEN="$token" php bin/console doctrine:database:create --if-not-exists --env=test
        TEST_TOKEN="$token" php bin/console doctrine:migrations:migrate --no-interaction --env=test
      done
  ```

- **Verify all of this with `act` before trusting a green run.** `actionlint` only parses the
  YAML — it can't tell you the network topology inside a `container:` job actually resolves,
  or that a dbname is wrong. A local `act` run executes the real thing and would have caught
  both bugs above immediately, instead of on the runner, later, on someone else's PR.

## Toolchain: `mise`, and what it deliberately does not pin

- `mise.toml` pins the small stuff with a prebuilt binary available — a Forgejo CLI (via the
  `http:` backend against a release host, sha256-pinned per platform when it publishes no
  GitHub release for mise's registry to find), and similarly a CI-runner emulator, `jq`,
  `shellcheck`, `hadolint`, `actionlint` as a project grows into needing them.
- **`mise` does not pin PHP or Composer.** Its PHP backends compile from source — several
  extra system packages and roughly 15 minutes on macOS, and the result still lacks `pcov`,
  `pdo_pgsql`, `intl`, `gd`, `ldap`, `sodium`. Pin PHP as the *base image* instead (the same
  image the `Dockerfile` builds on), and if a hermetic host-side PHP is ever needed (matching
  the quality gate to exactly what production runs), run it through a wrapper script that
  shells out to that image rather than fighting mise for a from-source build. Everyday
  `symfony serve` local dev can use whatever PHP is already on the host, same version family
  as the image; it doesn't need to be hermetic, only close.

## Quality gate shape

- PHPStan at level 8, **no baseline** — any finding fails the build, not a growing exemption
  list.
- Rector in `--dry-run`, dead-code + code-quality sets only (not a rewrite tool run
  unattended).
- ParaTest for the suite; a coverage gate (100%, or a lower deliberate number) is a project
  choice, but whichever it is, it's enforced by a script the gate calls, not eyeballed.
- One row per check in the project's own `CLAUDE.md` quality-gate table (command + what it
  reads), so `/vcs-check` and `/ci-local` can read it mechanically instead of a human
  re-deriving what "the gate" means each time.

## What's still project-specific (don't generalize these here)

- The actual data model, any MCP surface, and business logic — each project's own `docs/` as
  it grows, per that project's `CLAUDE.md` preamble.
- Auth shape (LDAP vs OAuth vs neither) — `AGENTS.md`'s "ask before generating" section
  already covers asking rather than assuming.
- Any encrypted-secret-at-rest design (envelope encryption, key rotation via a `keyId` map)
  is that project's own crypto surface, not a pattern to copy verbatim into an app that
  doesn't need it.
