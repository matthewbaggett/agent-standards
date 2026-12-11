# Container health: Debug toolbar, health endpoint, migrations at boot

Three habits keep a web app in a container honest. Each one has a cheap form and a form that
costs a lot of time later. This page gives the cheap form. Read it before you write the
`Dockerfile` of a new app, and before you add a service to `compose.yaml`.

| Habit | What it gives you |
|---|---|
| A debug toolbar in dev and test only | A fast look at each request, with no hole in production |
| A health endpoint with two levels | An orchestrator that knows when the app is up and when it is sound |
| Migrations that run when the container starts | A schema that matches the code, with no release step |

The rules here fit any web framework. Symfony names are examples. The Symfony rules are in
[the Symfony layer](../../frameworks/symfony/CLAUDE.md).

## The debug toolbar: Dev and test only, under a strict script policy

A debug toolbar shows the time, the queries, the logs, and the exceptions of each request. It
saves hours of guessing. It also exposes internals. Treat it as a dev tool.

- **Load the toolbar in the dev and test environments only.** Install the package as a dev
  dependency. Register the bundle for `dev` and `test`. Register its routes for `dev` only. A
  production image then carries no toolbar code at all.
- **Keep the Content Security Policy (CSP) strict.** The policy runs a script only when it
  carries the nonce of the request. Do not add `unsafe-inline` to the policy of the app to make
  the toolbar work. The toolbar of Symfony adds its own nonce to its own scripts. The nonce of
  the app stays in place.
- **Test it.** One test shows the toolbar in the dev environment. One test shows that the
  production environment has none of it. One test shows that the CSP header still has the
  nonce and no `unsafe-inline` for scripts.
- **Hide the toolbar in a full-page screenshot.** See [the Symfony layer](../../frameworks/symfony/CLAUDE.md).

## The health endpoint: Two levels, one guarded

A health check that only returns 200 tells you the web server runs. It does not tell you that
the database answers. Use two levels.

| Level | Route (example) | Who may call it | What it checks | Answer |
|---|---|---|---|---|
| Liveness | `GET /_health` | Anyone | The process answers. It touches no other service | `200` and a short body |
| Deep self-test | `GET /_health/deep` | A caller with the secret header | Each dependency the app needs | `200` when every check passes, `503` when any check fails |

Rules for the deep self-test:

1. **Guard it with a secret header.** Read the token from the environment. Compare it with a
   constant-time function, such as `hash_equals`. When the token is empty, the route must not
   exist: answer `404`. When the header is wrong, answer `404` too. A caller then learns
   nothing about the route.
2. **Answer in JSON, one entry for each check.** Each entry has a name, a status (`ok`,
   `warn` or `fail`), and a short message. Add the time each check took.
3. **Answer `503` when any check fails.** A status that is `200` with an error in the body
   fools every tool that reads only the status code.
4. **Check what the app needs.** The usual list has six checks. The database answers a query.
   The message transport answers. The cache reads and writes. The writable folders are
   writable. The settings that sign-in needs are present. The schema is in place.
5. **Print no secret.** A message names a missing setting by its name. It never prints the
   value.
6. **Offer the same check from the command line.** A console command that runs the same
   checks lets a worker container use it. A worker has no web server.
7. **Test each check.** Test the guard too. Check that a test fails when you remove the empty-token line from the guard.

## The container health check: Call the real self-test

The `Dockerfile` carries a `HEALTHCHECK`. It runs a command that runs the real self-test. It
does not call a page that always answers.

```dockerfile
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
  CMD ["php", "bin/healthcheck.php"]
```

| Option | Value | Why |
|---|---|---|
| `--interval` | `30s` | Often enough to see a fault. Rare enough to cost nothing |
| `--timeout` | `5s` | A check that takes longer is a fault |
| `--start-period` | `60s` | The first boot can run migrations. Failures in this window do not count |
| `--retries` | `3` | One slow answer does not mark the container unhealthy |

The command exits `0` when the app is sound, and `1` when it is not. It does not need the
secret header, because it runs inside the container.

In `compose.yaml`, make each service wait for the health of what it needs:

```yaml
services:
  web:
    depends_on:
      database:
        condition: service_healthy
  worker:
    depends_on:
      web:
        condition: service_healthy
    healthcheck:
      test: ["CMD", "php", "bin/console", "app:health:check"]
```

A worker has no web server. Give it a `healthcheck` that runs the console command.

## Migrations at boot: A lock, a switch, a clear failure

A stateful app applies its schema when the container starts. It then needs no release step,
and a new container never uses an old schema. When an app can not do this, it says why
in a comment in the `Dockerfile`. See [the check script](#the-check-script) for the exact
words.

The entrypoint script runs the migration, then starts the server (`exec "$@"`).

1. **Take a lock.** Two containers can start at the same time. Without a lock they run the
   same migration twice. With MySQL, use `GET_LOCK` with a name for the app and a timeout. With
   PostgreSQL, use an advisory lock. Accept the lock only when the answer is exactly `1`. A
   `NULL` or `0` is not a lock.
2. **Give a worker a switch.** An environment variable, such as `RUN_MIGRATIONS_AT_BOOT`, turns
   the step off. The default is on. Set it to `0` for a worker. Make the worker wait for the
   health of the web container.
3. **Fail in a clear way.** When the migration fails, the entrypoint exits with `1` and prints
   the reason. The container stops. It does not start a server on a half-migrated schema.
4. **Write each migration so that the old code still runs.** During a rolling deploy, the old
   container uses the new schema for a short time. Add a column before the code uses
   it. Drop a column after the code stops using it.
5. **Test the runner.** Test the lock answer with `1`, `0`, `NULL` and `false`. Test that a
   failed migration gives exit code `1`. Test the switch.

## The check script

[`bin/check-container-health.sh`](../../bin/check-container-health.sh) checks the two parts
of this page that a script can see. Run it in a project:

```bash
.claude/agent-standards/bin/check-container-health.sh --dir .
```

| Check | Passes when |
|---|---|
| Health check | The `Dockerfile` has a `HEALTHCHECK` line that is not `HEALTHCHECK NONE` |
| Migrations at boot | The entrypoint script that the `Dockerfile` names mentions `migrat`, or the `Dockerfile` has a comment line that starts with `# no-boot-migrations:` and gives a reason |

The script exits `0` when both checks pass, `1` when one fails, and `64` for a usage error. It
prints one line for each fault. It does not read the app. A project that wants more adds its
own tests.
