# Session scripts: Run work at session start and end

Four scripts in `bin/` run when a session starts or ends. A person can also run each one by
hand. The installer wires them into a consuming project. This repo runs them on itself.

Someones.Computer wrote the first version. The ports work in any git repository. They carry no
project name, compose file name, or port.

## The scripts

| Script | Runs on | What it does |
|---|---|---|
| `bin/refresh-main.sh` | `SessionStart` | Fetches `origin`. Fast-forwards the default branch. Never rewrites history |
| `bin/reap-stacks.sh` | `SessionStart` | Calls the project's fleet script to reap stacks nobody uses. Does nothing with no fleet script |
| `bin/headroom.sh` | `SessionStart` | Warns when worktrees or running containers pile up. Never blocks |
| `bin/stop-stack.sh` | `SessionEnd` | Stops the docker compose containers of this session's worktree. Keeps volumes and files |

## Which scripts need a docker stack

| Script | Docker logic | In this port |
|---|---|---|
| `refresh-main.sh` | None | Git only. The composer and submodule repair steps stayed behind |
| `reap-stacks.sh` | In the project's fleet script | Calls `scripts/worktree/fleet.sh` or `$SESSION_FLEET_SCRIPT`. Exits 0 when neither exists |
| `headroom.sh` | Reads docker | Exits 0 when docker is absent or stopped. The slow `docker system df` reading stayed behind |
| `stop-stack.sh` | Stops containers | Finds containers by their compose `working_dir` label. Exits 0 when none match |

A project with no docker stack gets a silent exit 0 from the last three.

## Rules every script follows

- It reads the hook JSON from stdin and writes nothing to stdout.
- It exits 0 on every path. A hook must never block or fail a session.
- It stays silent when it has nothing to report.
- It runs inside the timeout that `templates/session.settings.json` sets.

## Settings

| Variable | Script | Default |
|---|---|---|
| `SESSION_DEFAULT_BRANCH` | `refresh-main.sh` | What `origin/HEAD` names, else `main` |
| `SESSION_FLEET_SCRIPT` | `reap-stacks.sh` | `<main checkout>/scripts/worktree/fleet.sh` |
| `HEADROOM_MAX_STACKS` | `headroom.sh` | 8 worktrees |
| `HEADROOM_MAX_CONTAINERS` | `headroom.sh` | 40 running containers |

## Wiring

`bin/install.sh` links each script into `.claude/hooks/` and merges
`templates/session.settings.json` into `.claude/settings.json`. `bin/install.sh --check`
reports a missing link or a missing entry. `/self-check` runs that check and tests that each
script exits 0.

## Test

Run `bin/session-scripts.test.sh`. It uses a fake `docker`, so it needs no daemon.

## Not in this port

The worktree scripts (`create.sh`, `remove.sh`, `fleet.sh`, and `common.sh`) stay in
Someones.Computer. A later issue covers them.
