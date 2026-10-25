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

## The project state file

The workroot holds one hidden file with the state of the project, as `agent-standards` defines
it. The workroot is the main checkout. The file is YAML. Git never tracks it.

| | |
|---|---|
| **Name** | `.agent-standards-state.yml`. Set `AGENT_STANDARDS_STATE_NAME` to use another name |
| **Place** | The workroot. Never inside a worktree |
| **Git** | `bin/project-state.sh init` adds `/.agent-standards-state.yml` to `.git/info/exclude`. All worktrees share that file. No tracked `.gitignore` changes |
| **Worktrees** | `bin/worktree-create.sh` runs `init`, then links the file into the new worktree. Every worktree reads and writes the one file |
| **Access** | Always through `bin/project-state.sh`. Skills, hooks, and startup scripts never edit the file by hand |

### How the script works

```bash
bin/project-state.sh init                      # create the file, exclude it from git
bin/project-state.sh get working_agreement.mode
bin/project-state.sh set self_check.result ok
bin/project-state.sh unset x.note
bin/project-state.sh list                      # key, TAB, value
bin/project-state.sh validate                  # exit code says what is wrong
bin/project-state.sh schema                    # the known keys
bin/project-state.sh claim checklist.daily.lock_until 7200   # take a lock. Exit 1 when held
bin/project-state.sh checklist-finish daily ok # end a checklist run. See Checklists.md
```

| Rule | Detail |
|---|---|
| **Format** | One flat key on each line: `dotted.key: "value"`. A dotted key is a plain YAML key, so any YAML reader loads the file |
| **Values** | A one-line double-quoted string. `schema_version` is a bare integer |
| **Keys** | `set` accepts a key from the schema and checks its value. Keys under `x.` are free for a project's own use |
| **Lock** | A write takes a lock directory next to the file. It retries for 30 seconds, then exits 5. It takes over a lock whose process died |
| **Atomic write** | The script writes a temporary file, then renames it. A reader never sees half a file |
| **Run from** | Any path in the project, or any worktree. The script finds the workroot itself |

`validate` exit codes:

| Code | Meaning |
|---|---|
| 0 | The file is valid |
| 1 | The file has a malformed line, or lacks `schema_version` |
| 3 | The file is missing |
| 4 | The schema is stale. The file is older than the script |

### Schema

Schema version 1. `get` exits 1 for a key that nobody set. A time has the form
`2026-10-24T09:00:00Z`. It always ends in `Z`, so every host reads it the same way.

| Key | Type | Writer | Meaning |
|---|---|---|---|
| `schema_version` | integer | `project-state.sh` | Version of this schema. `init` writes it |
| `created` | time | `project-state.sh` | When `init` made the file |
| `updated` | time | `project-state.sh` | Last write. Every `set` and `unset` stamps it |
| `working_agreement.mode` | `ask-permission` or `pr` | install, `self-check` | The working agreement mode of the project |
| `agent_standards.version_read` | string | startup check | The `agent-standards` version that a session last read |
| `self_check.last_run` | time | `self-check` | When the last `self-check` ran |
| `self_check.result` | `ok` or `faults` | `self-check` | The outcome of the last `self-check` |
| `checklist.<cadence>.last_run` | time | checklist run | When the checklist last finished with `ok` or `findings`. The cadence is `hourly`, `daily`, `weekly`, or `monthly` |
| `checklist.<cadence>.last_finished` | time | checklist run | When a run last ended, even a failed run |
| `checklist.<cadence>.last_result` | `ok`, `findings`, or `failed` | checklist run | The outcome of the last run. A failed run leaves `last_run` alone |
| `checklist.<cadence>.lock_until` | time | startup check | A run holds the lock until this time. `project-state.sh claim` writes it, and `checklist-finish` removes it |

A new key needs a row in this table and a row in `schema_rows` of `bin/project-state.sh`. A
change that breaks old files raises `SCHEMA_VERSION`. `validate` then reports the old file as
stale.

The startup checklist is in [Checklists.md](Checklists.md). The changelog marks and the
`self-check` report are separate work. This page names their keys so that their writers agree on
the names.

### What belongs in the file

Put state in the file when three things hold. The state is local to this machine and workroot.
A new session reads it at startup. Losing it costs one re-run. Keep state elsewhere when another
host or a person must see it. The tracker holds that state.

| Candidate | Decision | Reason |
|---|---|---|
| Version last read, changelog marks | In now (`agent_standards.version_read`) | Local, read at startup. The changelog marks get a key when that work lands |
| Checklist last-run times | In now (`checklist.*.last_run`) | Local, read at startup |
| Last `self-check` result | In now (`self_check.*`) | Local, read at startup |
| Working agreement mode | In now (`working_agreement.mode`) | Local, read at startup |
| Quality gate table | Out | The tracked `CLAUDE.md` holds it. A copy goes stale |
| Pipeline document hashes | Later | Wait for the pipeline document work to name its keys |
| Decisions that wait on the user | Out | The tracker holds them. Other hosts and the user must see them |
| Triage-loop ward and heartbeats | Later | Many writers and fast churn. First prove the lock under load |
| Time ledger and claims | Out | A claim must show to other hosts. The tracker holds it |
| Flaky test list, dead-code baseline date | Later | Low value now. Add keys when a skill needs them |
| Known CI faults | Out | The tracker and the memory notes hold them |

A copy of `worktree-create.sh` that a project links into `.claude/hooks/` needs
`project-state.sh` linked beside it. Without it, the create script logs a warning and skips the
state file.
