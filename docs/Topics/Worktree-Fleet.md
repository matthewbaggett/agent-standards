# Worktree fleet management (reference, optional)

A worktree-per-task workflow grows a fleet: one checkout, one dev stack, one port claim, per
branch. Nothing frees any of that on its own. `tools/worktree-fleet/` is a vendored reference
implementation of the four Claude Code hooks that keep the fleet in check, extracted from a
PHP/Symfony project on Docker Compose. Copy it, adapt it, then wire it in. It's not a drop-in
like `tools/vale/`. Read "Before you adapt this" below first.

## What it does

| Hook | Script | Job |
|---|---|---|
| `WorktreeCreate` | `worktree/create.sh` | Cuts the branch, adds the worktree, initialises submodules, installs dependencies, assigns a dev port, prints the worktree path |
| `WorktreeRemove` | `worktree/remove.sh` | Tears the stack down (containers, volumes, networks, images), frees the port, deletes the branch if it has landed |
| `SessionStart` | `session/refresh-main.sh` | Fast-forwards local `main` to `origin/main`, repairs a worktree whose create hook never finished |
| `SessionStart` | `session/reap-stacks.sh` | Sweeps every worktree stack for one that has landed, gone idle, and stayed clean, and removes it |
| `SessionStart` | `session/headroom.sh` | Warns when the fleet is close to the Docker VM's container or disk budget, and names what `make reap` would collect |
| `SessionEnd` | `session/stop-stack.sh` | Stops (never destroys) the stack for the worktree the session was in |
| n/a | `worktree/fleet.sh` | The shared engine behind `reap-stacks.sh` and `headroom.sh`. Also a `list`/`reap` CLI for a `make stacks` / `make reap` pair |
| n/a | `worktree/common.sh` | Shared helpers: git fast-forwarding, port allocation, idle-day detection, Docker Compose project inventory. Sourced, not run |

`settings.snippet.json` has the hook wiring. Merge it into your project's `.claude/settings.json`
after copying the scripts into place (see below), adjusting the command paths if you copy the
scripts somewhere other than `scripts/worktree/` and `scripts/session/`.

## Why a reference, not a drop-in

`tools/vale/` works unmodified in any project because Markdown and a word list carry no stack
assumptions. This does. It assumes:

- **Docker Compose**, with one project per worktree, each identified by the
  `com.docker.compose.project` container label Compose sets on its own.
- **A `composer.lock`-driven PHP install**, seeded by a copy-on-write clone of the main
  checkout's `vendor/` when the lockfile matches (`branch_vendor` in `create.sh`).
- **A Tailwind standalone binary**, cached at the workroot and reused across worktrees
  (`warm_tailwind` in `create.sh`).
- **A shared reverse proxy** (`scripts/edge/up.sh`, not vendored here) that every worktree stack
  joins as an external network.
- **A fixed local secrets list** (`.env.local`, `.env.dev.local`, `secrets.auto.tfvars`)
  symlinked from the workroot into each new worktree.

None of that generalises to a Node app on Vite, a Go binary with no runtime dependencies, or a
project with no shared reverse proxy at all. Copy the scripts, then adapt.

## Before you adapt this

Work through this list once, in `worktree/create.sh`, `worktree/remove.sh`, and
`worktree/common.sh`:

1. **State directory name.** `STATE_DIR` in `session/headroom.sh` reads
   `${XDG_STATE_HOME:-$HOME/.local/state}/someones-worktrees`. Rename `someones-worktrees` to
   your own project.
2. **Dependency install.** Replace `branch_vendor` and `warm_tailwind` (`create.sh`) with your
   own install step: `npm ci`, `go mod download`, `bundle install`, whatever the project uses.
   Keep the shape if it fits: seed from the main checkout when a lockfile matches, install in
   the background, and fail the whole hook only when the install itself fails.
3. **The shared edge.** `branch_edge` (`create.sh`) starts a Traefik reverse proxy this
   repository doesn't vendor. Remove the branch, or point it at your own equivalent, or drop it
   entirely if each worktree's stack stands alone.
4. **Port range and services.** `WORKTREE_PORT_MIN`/`WORKTREE_PORT_MAX` (`common.sh`) and the
   `app`/`ingress-http`/`ingress-https` service names `create.sh` passes to `worktree_port()`
   are this project's own choices. Pick your own range and service list.
5. **The secrets list.** The `for f in .env.local .env.dev.local ...` loop in `create.sh`
   symlinks a fixed set of files from the workroot. Replace it with your own project's local,
   untracked config.
6. **App root path.** Every `$ROOT/app/...` path assumes the app lives under `app/`. Adjust to
   your project's layout, or drop the prefix if the app lives at the repo root.
7. **Idle threshold and headroom limits.** `WORKTREE_IDLE_DAYS` (`common.sh`) and
   `HEADROOM_MAX_STACKS` / `HEADROOM_MAX_DISK_PCT` / `HEADROOM_VM_DISK_GB` (`headroom.sh`) are
   machine-class judgement calls, not derived values. Pick numbers that fit your own fleet size
   and hardware.

What needs no change: the git-level mechanism (fast-forwarding, branch-landed detection,
idle-day measurement), the Docker Compose project inventory and teardown (`common.sh`'s
`docker_worktree_projects`, `nuke_project`, `remove_project_networks`), and `fleet.sh`'s
`list`/`reap` engine. Those read Docker's own labels and git's own refs, not this project's
choices.

## Installing

```bash
mkdir -p scripts/worktree scripts/session
cp .claude/agent-standards/tools/worktree-fleet/worktree/*.sh scripts/worktree/
cp .claude/agent-standards/tools/worktree-fleet/session/*.sh scripts/session/
chmod +x scripts/worktree/*.sh scripts/session/*.sh
```

Copy, not symlink. Every step in "Before you adapt this" edits the file itself. A symlink back
into the submodule would edit the shared reference instead of your own copy. Work through that
list, then merge `settings.snippet.json` into your project's `.claude/settings.json`.

Add `make stacks` (→ `scripts/worktree/fleet.sh list`) and `make reap` (→
`scripts/worktree/fleet.sh reap`) to your own `Makefile` once you adapt the scripts, so the
fleet stays inspectable outside a Claude Code session too.
