# Bootstrapping a new Symfony app on our tooling

A running list of the infrastructure and tooling decisions that make a Symfony app here
behave like the others — someones.computer first, FilingCabinet second. Not a Symfony
tutorial, and not project-specific business logic: only the choices a *new* project should
copy so it starts coherent with the rest of the fleet instead of drifting and getting
reconciled later. Add to this list whenever a new project makes one of these decisions for
the first time, or an existing project's decision turns out to generalize.

## Base image and runtime

- **Build on a `matthewbaggett/php*` base image.** It serves `/app/public` via nginx +
  php-fpm, supervised by runit, and already carries the extension set our apps need
  (`pdo_pgsql`, `intl`, `gd`, `ldap`, `sodium`, `pcov`). See
  [the PHP CLAUDE.md](../../languages/php/CLAUDE.md) for its opcache behaviour
  (`validate_timestamps=0` — prod-tuned by default, dev needs its own override).
- **Migrations run at container start**, once, synchronously, before nginx/php-fpm come up
  — a script under `/etc/sv-fixer.d/` (the base image's own convention), copied in from the
  project's `docker/sv-fixer.d/`. Keeps a fresh deploy schema-consistent without a separate
  release step.
- **Build Tailwind at image-build time**, not at request time —
  `symfonycasts/tailwind-bundle` ships no prebuilt CSS, so `RUN php bin/console
  tailwind:build --minify` belongs in the `Dockerfile`. Skipping it isn't a silent no-op:
  `base.html.twig` throws at first render. The same command has to run again for local dev
  outside Docker, since nothing else builds it there — see local dev below.

## Deploying: `sc` + `compose.yaml`

- Deploy with `sc` (`someones.computer_agent`), not a bespoke deploy script. It reads
  `compose.yaml` (merged with any file `-f` names — see below), packages every `build:`
  context, and uploads both as a new immutable `Deployment`. `DEPLOYING.md` in each project
  documents the `sc login` / `sc deploy` flow; copy it rather than re-deriving it.
- `.sc.yml` pins `endpoint` to `http://127.0.0.1:7500` (the local someones.computer stack)
  so an accidental `sc deploy` from a laptop can't reach the hosted platform.
- **`compose.yaml` is what ships.** Nothing dev-only belongs in it — no exposed database
  port, no `APP_ENV=dev`, no throwaway secrets. `sc` merges whichever compose files it's
  told to read, so a `compose.dev.yaml` sitting next to it is invisible to `sc deploy`
  unless someone passes `-f` for it; local dev tooling should pass `-f compose.yaml -f
  compose.dev.yaml` explicitly, and `sc deploy` should never be told about the dev file at
  all.

## Local development: two ways in, one `.claude/launch.json`

Every project exposes local dev through `.claude/launch.json` so a Claude Code session can
start it with `preview_start` by name, without the operator having to know the project's
particular commands. Two configurations show up repeatedly:

| Config | What it runs | When to reach for it |
|---|---|---|
| `symfony-serve` | The app on the host via the Symfony CLI, against a dockerized Postgres | Fast edit/reload loop — this is the one you use while writing code |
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
  up`, or `symfony serve --port="${PORT:-0}"` directly). This is the same mechanism
  someones.computer's `symfony-serve` config already used; `stack` gets it the same way by
  wrapping `docker compose up` in a script that maps `$PORT` onto whatever the project's
  compose file calls its own port variable.
- **A dependency's port** (Postgres, most often) — publish it with `"0:5432"` in the dev
  compose overlay and let the Docker engine pick a free ephemeral host port, looked up
  fresh each run with `docker compose … port db 5432`. This beats a fixed port *and* beats a
  hashed/deterministic-port scheme: it needs no registry file, no probing loop, and two
  worktrees started seconds apart can never race each other for the same number.

  Where someones.computer's own worktree tooling goes further (a `WorktreeCreate` hook that
  assigns and records a whole block of ports — app, ingress-http, ingress-https — up front
  because Traefik gives every worktree a stable *hostname* that has to be threaded through
  several places), that's solving a harder problem this simpler shape doesn't have yet. Only
  reach for a `WorktreeCreate` hook and a port registry when there's a stable-hostname (or
  similar) requirement forcing ports to be known before anything starts; otherwise the
  autoPort + ephemeral-port combination above is less code and cannot drift out of sync with
  what actually starts.

- `compose.dev.yaml` (or equivalent) documents in its own header comment that `sc deploy`
  never reads it — the fact is easy to get right once and easy to forget silently, so it's
  worth restating at the point someone is looking at the file.
- Local dev needs its own `tailwind:build` step (see above) and, if the app has any
  encrypted-secret-at-rest pattern, its own throwaway key — generate one, don't commit one.

## Toolchain: `mise`, and what it deliberately does not pin

- `mise.toml` pins the small stuff with a prebuilt binary available — `tea` (Forgejo's CLI,
  via the `http:` backend against `dl.gitea.com`, sha256-pinned per platform since it
  publishes no GitHub release for mise's registry to find), and similarly `act`, `jq`,
  `shellcheck`, `hadolint`, `actionlint` as a project grows into needing them.
- **`mise` does not pin PHP or Composer.** Its PHP backends compile from source — five extra
  brew packages and ~15 minutes on macOS, and the result still lacks `pcov`, `pdo_pgsql`,
  `intl`, `gd`, `ldap`, `sodium`. Pin PHP as the *base image* instead (the same image the
  `Dockerfile` builds on), and if a hermetic host-side PHP is ever needed (matching the
  quality gate to exactly what production runs), run it through a wrapper script that shells
  out to that image rather than fighting mise for a from-source build. Everyday `symfony
  serve` local dev can use whatever PHP is already on the host, same version family as the
  image; it doesn't need to be hermetic, only close.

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

- The actual data model, MCP surface (if any), and business logic — each project's own
  `docs/` as it grows, per that project's `CLAUDE.md` preamble.
- Auth shape (LDAP vs OAuth vs neither) — `AGENTS.md`'s "ask before generating" section
  already covers asking rather than assuming.
- Any encrypted-secret-at-rest design (FilingCabinet's `SecretBox` envelope encryption, key
  rotation via a `keyId` map) is that project's own crypto surface, not a pattern to copy
  verbatim into an app that doesn't need it.
