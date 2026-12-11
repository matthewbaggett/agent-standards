# Bootstrap checklist: Start a new Symfony app on this tooling

This file lists the setup and tooling choices that make a Symfony app here work like the
others. It is not a Symfony tutorial. It holds no business logic from one project. It holds only
the choices a *new* project copies, so it starts in line with the rest of the fleet. Without
them, the new project drifts, and someone has to fix the gap later. Add to this list when a new
project makes one of these choices for the first time. Add to it also when a choice in one
project turns out to fit every project.

## Base image and runtime

- **Build on the shared PHP base images.** Pick one of two runtime types for each project:

  | Type | How it serves the app | Use it when |
  |---|---|---|
  | `*-php` | nginx and php-fpm, run by runit | The default. The app needs no live push |
  | `*-frankenphp` | FrankenPHP (Caddy and PHP in one process), run by runit | The app needs Mercure, for live push to the browser |

  Both types carry the extensions the apps need: `pdo_pgsql`, `intl`, `gd`, `ldap`, `sodium`,
  and `pcov`. See [the PHP layer](../../../languages/php/CLAUDE.md) for their shared opcache
  setup. It sets `validate_timestamps=0`, which suits production. Dev needs its own override.
- **Use the FrankenPHP type, not a separate Mercure hub, as soon as an app needs server push.**
  Set `ENV FRANKENPHP_MERCURE=On` in the runtime stage. Then the base image serves the hub at
  `/.well-known/mercure`, on the same origin as the app. The same origin matters. Symfony's
  Mercure code will not make the subscriber cookie for a hub on another second-level domain. A
  cross-origin `EventSource` would not send that cookie either.

  The recipe for `symfony/mercure-bundle` writes `MERCURE_PUBLISHER_JWT_KEY` and
  `MERCURE_SUBSCRIBER_JWT_KEY` into `compose.yaml`. Point both at the same
  `MERCURE_JWT_SECRET`. Then the hub accepts the tokens from both sides. A separate hub
  container behind a reverse proxy adds a second process. It adds a second thing to keep in
  step with each deploy of the app. It also adds a mount that can go missing on a deploy host
  that ships only compose files. The built-in hub has none of these costs.
  - Set `ENV PHP_ENABLE_XDEBUG=Off` in the runtime stage, for both types. The base image reads
    it at boot. When it is off, the image deletes the Xdebug ini file before the server starts.
    That lets the tracing compiler stay on. The base image turns that compiler off only while
    Xdebug runs, because the two can not run together. This pin keeps the setting apart
    from a debug flag, which could turn Xdebug back on in a container outside production.
- **Migrations run at container start.** They run once, in order, before the app server starts.
  A script under `/etc/sv-fixer.d/` does it. That is the base image's own place for such
  scripts. Copy the script in from the matching folder in the project. A new deploy then has a
  matching schema with no separate release step.
- **Build Tailwind when you build the image, not on each request.**
  `symfonycasts/tailwind-bundle` ships no built CSS. So `RUN php bin/console tailwind:build
  --minify` belongs in the `Dockerfile`. If you skip it, the app does not just carry on.
  `base.html.twig` throws an error on the first render. Local dev outside Docker needs the same
  command, because nothing else builds the CSS there. See the local dev section below.

## Container health: Three checks before the first deploy

Tick each box before the new app ships. [Container-Health.md](../../../docs/Topics/Container-Health.md)
gives the reason and the shape of each one. `bin/check-container-health.sh` checks the second
and the third by reading the `Dockerfile`.

- [ ] **The debug toolbar loads in dev and test only.** `symfony/web-profiler-bundle` is a dev
  dependency. The Content Security Policy (CSP) keeps its nonce and gains no `unsafe-inline`.
- [ ] **The `Dockerfile` has a `HEALTHCHECK` that runs the real self-test.** `/_health` is the
  liveness route. `/_health/deep` needs a secret header and answers `503` when a check fails. `compose.yaml` uses `condition: service_healthy`.
- [ ] **The container applies its migrations at boot.** The entrypoint takes a lock, and an
  environment variable turns the step off for a worker. A failed migration stops the container.
  This replaces a script under `/etc/sv-fixer.d/` when the app has its own entrypoint.

## Deploys: A deploy agent that reads `compose.yaml`

- Deploy with the shared deploy agent, not a custom deploy script. It reads `compose.yaml`. It
  also merges each file that you name with `-f`. See below for more. It packs each `build:`
  context, and it uploads the lot as a new deployment that can not change. Each project's own
  `DEPLOYING.md` gives the login and deploy steps. Copy that file. Do not work the steps out
  again.
- A config file in the project pins the deploy `endpoint` to the local dev platform stack. Then
  a deploy from a laptop by mistake can not reach the hosted platform.
- **`compose.yaml` is what ships.** Put nothing dev-only in it. Keep out an open database port,
  `APP_ENV=dev`, and throwaway secrets. The deploy agent merges only the compose files you
  name to it. So a deploy can not see a `compose.dev.yaml` next to it, unless someone passes
  `-f` for it. Local dev tools pass `-f compose.yaml -f compose.dev.yaml` in full. Never name
  the dev file to a deploy.

## Local dev: Two ways in, one `.claude/launch.json`

Each project sets up local dev in `.claude/launch.json`. Then a Claude Code session can start it
by name with `preview_start`. The person at the keyboard does not need to know the project's
own commands. Two configs show up in most projects:

| Config | What it runs | When to use it |
|---|---|---|
| `symfony-serve` | The app on the host through the Symfony CLI, with the database in Docker | A fast loop of edit and reload. Use this one while you write code |
| `stack` | The whole app in Docker (`compose.yaml` and `compose.dev.yaml`) | Closest to production. Use it to check the image, not only the code |

```json
{
  "version": "0.0.1",
  "configurations": [
    { "name": "symfony-serve", "runtimeExecutable": "scripts/dev-serve.sh", "runtimeArgs": [], "autoPort": true },
    { "name": "stack",         "runtimeExecutable": "scripts/dev-stack.sh", "runtimeArgs": [], "autoPort": true }
  ]
}
```

Each config runs its own script at `scripts/dev-*.sh`, not a command inside the JSON. A shell
string on one line in `runtimeArgs` gets hard to read fast. A dev start does many things. It
starts a dependency, installs packages, runs migrations, and builds assets. Then it starts the
server. A real script is something `shellcheck` and a person can both read.

**Port clashes between worktrees have a known fix. Do not write a new script for each
project.** Clashes come from two places, and each has its own fix. Neither needs a
hand-made port list:

- **The app's own port.** Ask the harness for one with `"autoPort": true`. Pass it on as `$PORT`
  in the script. For example, set `export WEB_PORT="${PORT:-8080}"` before `docker compose up`.
  Or run `symfony serve --port="${PORT:-0}"`. `stack` works the same way. Its script wraps
  `docker compose up`, and maps `$PORT` to the port variable in the project's compose file.
- **A dependency's port**, most often the database. Publish it as `"0:5432"` in the dev compose
  file. Use the port the dependency listens on in place of 5432. Docker then picks a free
  host port. Look the port up again on each run with `docker compose … port <service> <port>`.
  This is better than a fixed port. It is also better than a port made from a hash. It needs no
  list on disk and no loop that probes ports. Two worktrees that start seconds apart can not race
  for the same number.

  Some projects' worktree tools go further. A `WorktreeCreate` hook sets and records a block of
  ports up front. They do this because an ingress layer gives each worktree a fixed *host
  name*, and several places need it. That solves a harder problem, which most projects do not
  have yet. Use a `WorktreeCreate` hook and a port list only when you must know ports before
  anything starts. A fixed host name is the usual reason. In all other cases, use `autoPort`
  and a free Docker port, as the first two items say. That is less code, and it can not drift
  from what starts.

- The header comment of `compose.dev.yaml`, or the file that does its job, says that a deploy
  never reads it. That fact is easy to get right once and easy to forget later. So state it
  again where people look at the file.
- Local dev needs its own `tailwind:build` step. See the base image section. If the app keeps encrypted secrets
  at rest, local dev also needs its own throwaway key. Make one. Do not commit one.

## Pipelines: Tests and dev must not clash either

A database service in a continuous integration (CI) job can clash on a host port, just like
two worktrees can. `services: postgres: ports: ["5432:5432"]` publishes a *fixed* host port on
the runner. Another job can do the same thing on the same shared runner at the same time. For
example, the CI run for a different pull request (PR). Then the container that starts second
fails at once with `Bind for 0.0.0.0:5432 failed: port is already allocated`. It fails before
any line of the job's own code runs. It looks like a random fault in the platform, so people
run it again. But it is a bug in the workflow, and a new run does not fix it. The next job that
runs at the same time hits it too.

The fix is the same idea as the dev fix: **do not publish a host port for the database at
all.** Run the job's steps inside a `container:`, not on the bare runner. Use the same base
image that the app ships on. Then nothing needs a separate install. You need no `setup-php`,
and no list of extensions to keep in step. The job then shares a private Docker network with
its `services:` for that run. It reaches each one by name, as `postgres:5432`. Neither side
needs a host port. So no job can clash with it, on this runner or on any other:

```yaml
jobs:
  lint:
    runs-on: ubuntu-latest
    container:
      image: matthewbaggett/php:8.5    # or the frankenphp type, which works the same way
    services:
      postgres:
        image: postgres:18
        env: { POSTGRES_DB: app_test, POSTGRES_USER: app, POSTGRES_PASSWORD: app }
        # no ports: nothing outside this network needs to reach it
    env:
      DATABASE_URL: postgresql://app:app@postgres:5432/app?serverVersion=18&charset=utf8
```

Check two more things once the job gets this far. Both hit a project the first time it set this
up. The port clash hid them until the fix made it go away:

- **The database name in `DATABASE_URL` must not carry the test suffix already.** The app's
  Doctrine config adds a suffix under `when@test`:
  `dbname_suffix: '_test%env(default::TEST_TOKEN)%'`. It turns `app` into `app_test`. Give it
  `app_test`, and you get `app_test_test`. With the wrong base name, each step that uses the
  database fails with `database does not exist`. That looks like a network fault, but it is not
  one.
- **A test runner that works in parallel needs one database for each worker.** This applies to
  ParaTest with `--processes=N`. One shared database is not enough. Each worker sets its own
  `TEST_TOKEN`, and the suffix turns that into `app_test1`, `app_test2`, and up. Nothing
  makes those databases for you. A single migration step with no token reaches only the name
  with no number. Run it once for each worker, before the test step:

  ```yaml
  - run: |
      for token in 1 2 3 4; do
        TEST_TOKEN="$token" php bin/console doctrine:database:create --if-not-exists --env=test
        TEST_TOKEN="$token" php bin/console doctrine:migrations:migrate --no-interaction --env=test
      done
  ```

- **Check each of these with `act` before you trust a green run.** `actionlint` only parses the
  YAML. It can not tell you whether the network inside a `container:` job works. It can not tell
  you that a database name is wrong. A local `act` run runs the real job. It would have caught
  both of these bugs at once. The runner caught them later, on someone else's PR.

## Toolchain: What `mise` pins, and what it does not

- `mise.toml` pins the small tools that have a built binary. One is a Forgejo command-line
  tool. It uses the `http:` source type and a release host, with a sha256 pin for each platform.
  A tool needs this when it has no GitHub release for the mise registry to find. Add a local
  runner for CI, `jq`, `shellcheck`, `hadolint`, and `actionlint` in the same way, as a project
  needs them.
- **`mise` does not pin PHP or Composer.** Its PHP backends build from source. That needs
  several extra system packages, and about 15 minutes on macOS. The result still lacks `pcov`,
  `pdo_pgsql`, `intl`, `gd`, `ldap`, and `sodium`. Pin PHP through the *base image* instead,
  the same image the `Dockerfile` builds on. You may need a PHP on the host that matches
  production exactly, for the quality gate. Then run it through a wrapper script that calls
  that image. Do not fight mise for a build from source. Daily `symfony serve` dev can use the
  PHP that is already on the host, from the same version family as the image. It needs to be
  close, not exact.

## Quality gate shape

- PHPStan at level 8, with **no baseline**. Each finding fails the build. There is no list of
  exceptions that grows.
- Rector in `--dry-run`, with only the dead-code and code-quality sets. It is not a tool that
  rewrites code with no one watching.
- ParaTest for the suite. Each project picks its coverage gate: 100%, or a lower number on
  purpose. Whatever the number, a script in the gate enforces it. Nobody checks it by eye.
- One row for each check in the quality gate table of the project's own `CLAUDE.md`. Give the
  command and what it reads. Then `/vcs-check` and `/ci-local` can read the table. A person
  does not have to work out what "the gate" means each time.

## What stays in each project

Do not add these to this list:

- The data model, any Model Context Protocol (MCP) surface, and the business logic. Each one
  goes in that project's own `docs/` as it grows, as that project's `CLAUDE.md` says.
- The login design: Lightweight Directory Access Protocol (LDAP), OAuth, or neither. The "ask
  before you generate" section of `AGENTS.md` already says to ask, not guess.
- Any design for encrypted secrets at rest, such as envelope encryption, or key rotation
  through a `keyId` map. That is the project's own crypto code. Do not copy it, unchanged, into an
  app that does not need it.
