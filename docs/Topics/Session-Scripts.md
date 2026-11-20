# Session scripts: Run work at session start and end

Five scripts in `bin/` run when a session starts or ends. A person can also run each one by
hand. The installer wires them into a consuming project. This repo runs them on itself.

Someones.Computer wrote the first version. The ports work in any git repository. They carry no
project name, compose file name, or port.

## The scripts

| Script | Runs on | What it does |
|---|---|---|
| `bin/heal-main.sh` | `SessionStart` | Returns the main checkout to the default branch when its branch landed or its pull request closed. See [Healing a stale main checkout](#healing-a-stale-main-checkout) |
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

## Healing a stale main checkout

A main checkout can stay on a feature branch after its pull request merges. Each new worktree
then starts from the wrong branch. `heal-main.sh` fixes the safe cases and says why in the rest.
It runs before `refresh-main.sh`, so `refresh-main.sh` then levels the default branch.

| State of the main checkout | What `heal-main.sh` does |
|---|---|
| On the default branch | Nothing. Silent |
| On a branch that landed, clean, no other live session | Switches to the default branch. Fast-forwards it. Prints one line |
| On a branch whose upstream no longer exists on `origin` (closed pull request), clean, no other live session | The same. The branch stays, so every commit stays |
| On a branch with local changes | Leaves it. Prints one line that says why |
| On a live branch with a commit that `origin` lacks | Leaves it. Prints one line that says why |
| On a live branch with every commit on `origin` | Leaves it. Silent |
| A transcript for the checkout changed in the last 30 minutes, from a session other than this one | Leaves it. Prints one line that says why |
| Another worktree has the default branch | Leaves it. Prints one line that says why |

It finds a live session from `$CLAUDE_CONFIG_DIR/projects/<path of the checkout>/*.jsonl`. It
never deletes a branch. `worktree-fleet.sh reap` removes landed branches.

### A pin bump with a stale stamp

A pull request that moves the `.claude/agent-standards` pin leaves `.claude/agent-standards.stamp`
behind. The wiring guard then fails every session. `templates/workflows/restamp-agent-standards.yml`
fixes this in CI. `bin/install.sh` copies it to `.github/workflows/` when the project has that
folder, and `--check` reports a missing or stale copy. On a pull request that changes
the pin, it runs `bin/install.sh`, commits what the installer changed to the pull request branch,
then runs `bin/install.sh --check`. The stamp lands in the same pull request as the bump.

The job clones only the `.claude/agent-standards` submodule. A project's other submodules stay
unfetched, because the job token can fail to read them.

Set `RESTAMP_TOKEN` as an **org-level secret** of the `Grey.ooo` organisation. Its value is a
token that can push to the branch. A push with the job token doesn't start CI, so without the
secret the healed commit has no checks. An org-level secret reaches each consumer at once, so a
consumer needs no setup of its own. Share it with the consumers' repos in the org's Actions
secret settings. A consumer outside the org sets a repo-level secret of the same name.

The installer also copies `templates/workflows/check-agent-standards-wiring.yml` when the project
has a workflow and none checks out with `submodules: true` and runs `check-wiring.sh --ci`.
`tools/consumers/consumers-sweep.sh` reports a consumer that lacks either file. See
[Consumers.md](Consumers.md#give-a-consumer-the-restamp-job).

A consumer with a private submodule needs no edit of the copied wiring workflow. The copy must
stay byte-identical to the template. Add the repo variable `PRIVATE_SUBMODULE_URL` (the address
of the private repo, with no scheme, for example `git.grey.ooo/Grey.ooo/image-studio`) and the repo
secret `PRIVATE_SUBMODULE_TOKEN` (a token that can read it). The checkout step then rewrites
that address with the token. With the variable unset, the step does nothing extra.

## Rules every script follows

- It reads the hook JSON from stdin and writes nothing to stdout. `heal-main.sh` is the one
  exception. It writes one line to stdout when it switches a branch or leaves a wrong one
  alone, so the session says so.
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

`bin/install.sh` links each script, and the four worktree scripts, into `.claude/hooks/`. It
merges
`templates/session.settings.json` into `.claude/settings.json`. `bin/install.sh --check`
reports a missing link or a missing entry. `/self-check` runs that check and tests that each
script exits 0.

## Test

Run `bin/session-scripts.test.sh` for the session scripts. Run `bin/worktree-scripts.test.sh`
for the worktree scripts. Both use a fake `docker`, so they need no daemon.

## The worktree scripts

Four more scripts in `bin/` manage worktrees. A person runs them by hand. No hook runs them,
except that `reap-stacks.sh` runs the fleet script on `SessionStart`. They sit in `bin/` next to
the session scripts, because the installer already links `bin/` scripts.

| Script | What it does |
|---|---|
| `bin/worktree-create.sh <name>` | Fetches `origin`. Cuts `<type>/<description>` from the default branch. Adds the worktree under `.claude/worktrees/`. Prints the path on stdout |
| `bin/worktree-pr.sh <branch>` | Adds a worktree of a branch that `origin` already holds, under its exact name, for a pull request push. Initialises each submodule with `--reference` to the main checkout. Runs the setup script. Prints the path on stdout |
| `bin/worktree-remove.sh <path>` | Tears down the compose project, frees the port, removes the worktree, and deletes the branch if it landed |
| `bin/worktree-fleet.sh list` | Prints every worktree stack: kind, state, port, idle days, branch, landed |
| `bin/worktree-fleet.sh reap` | Collects stacks that nobody will come back to. Takes `--dry-run`, `--quiet`, and `--keep <path>` |
| `bin/worktree-common.sh` | Shared helpers. A script sources it. Nobody runs it |

`create` and `remove` also accept the hook JSON on stdin. A project can wire them to
`WorktreeCreate` and `WorktreeRemove` on purpose. The installer doesn't, because that hook
replaces Claude Code's own worktree creation.

### A pull request push needs a full worktree

A scratch worktree can't push a pull request branch until it has the full setup. The `pre-push`
step fails in three ways, one after the other:

1. The `.claude/agent-standards` submodule is missing, so the `bin/` links break.
2. The other submodules are missing, so the tree-sync check fails.
3. No warm dev container exists, so PHPStan refuses to run. A symlinked `app/vendor` doesn't fix this.

Run `bin/worktree-pr.sh <branch>` to get a worktree that covers the first two. It keeps the branch
name as `origin` holds it. It clones each submodule with `--reference` to the main checkout, so
the clone shares objects and downloads little.

**PHPStan needs one of two things.** Run it in the primary worktree, or run a real `composer
install` plus the project's warm step in the new worktree. The script doesn't do either one.
A project that needs more puts it in its setup script (`WORKTREE_SETUP_SCRIPT`).

### Which parts need a docker stack

| Step | Needs docker | Without docker |
|---|---|---|
| Fetch, fast-forward, branch, `git worktree add` | No | Runs |
| Submodule init, link files, setup script | No | Runs |
| Port and compose project name | A compose file in the worktree | Skipped |
| Compose teardown in `remove` | Docker running, and a stack | Skipped. Git work still runs |
| `reap` | Docker running | Silent exit 0 |
| `list` | No | Lists worktrees. Container columns stay empty |

### How reap decides

| Case | Action |
|---|---|
| Branch landed, tree clean, idle for `WORKTREE_IDLE_DAYS` or more | Remove the worktree |
| Branch not landed, or tree dirty, and containers run | Stop the containers. Keep the files |
| Orphan: containers remain, the worktree no longer exists | Destroy the containers, networks, volumes, and images |
| Stack of another checkout, or a project named `*-edge` | Never touched |
| The worktree the session works in | Never touched |

An age that the script can't read counts as young. A branch counts as landed when its work is in the
default branch, even after a squash merge.

### Wiring and settings

`reap-stacks.sh` looks for the fleet script in this order: `$SESSION_FLEET_SCRIPT`,
`<main checkout>/scripts/worktree/fleet.sh`, then `<main checkout>/.claude/hooks/worktree-fleet.sh`.
The installer links the last one. A project that wants its own fleet script keeps its own
`scripts/worktree/fleet.sh`, and that one wins.

| Variable | Script | Default |
|---|---|---|
| `WORKTREE_IDLE_DAYS` | `worktree-fleet.sh` | 7 days |
| `WORKTREE_PORT_MIN`, `WORKTREE_PORT_MAX` | `worktree-create.sh` | 7510 to 7899 |
| `WORKTREE_PORT_VAR` | `worktree-create.sh`, `worktree-remove.sh` | `APP_PORT` |
| `WORKTREE_SETUP_SCRIPT` | `worktree-create.sh` | `<main checkout>/.claude/worktree-setup.sh`, if executable |
| `WORKTREE_LINK_FILES` | `worktree-create.sh` | None. Space-separated paths to link from the main checkout |
| `WORKTREE_EDGE_PROJECTS` | `worktree-fleet.sh` | None. Compose projects that serve every worktree |

`create` writes the port and `COMPOSE_PROJECT_NAME` into the worktree's
`.claude/settings.local.json`. The setup script gets `WORKTREE_PATH`, `WORKTREE_ROOT`, and
`WORKTREE_BRANCH`. Use it for the install steps that are specific to a project.

### What stayed behind

| Left out | Why |
|---|---|
| The `composer install`, Tailwind cache, and `vendor/` clone | Specific to one PHP project. Put them in the setup script |
| The shared edge start, the dev certificate copy, and the `.localhost` names | Specific to one project |
| The fixed secret file list | Replaced by `WORKTREE_LINK_FILES` |
| The parallel build harness | Only needed for the slow steps in the rows before it |
| The second and third port | A project with more ports reads the first and derives the rest |

`tools/worktree-fleet/` still holds the original reference. See
[Worktree-Fleet.md](Worktree-Fleet.md).
