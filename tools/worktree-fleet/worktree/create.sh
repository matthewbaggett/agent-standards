#!/usr/bin/env bash
# Vendored reference implementation (PHP/Symfony + Docker Compose) — copy tools/worktree-fleet/
# into your project as scripts/worktree/ and scripts/session/, then adapt it. See
# docs/Topics/Worktree-Fleet.md's "Before you adapt this" checklist.
#
# WorktreeCreate hook — creates the worktree and makes it immediately workable:
# submodules initialised, vendor installed, local env copied, dev port assigned.
# See docs/worktrees.md.
#
# stdin:  {"name": "...", "session_id": "...", "cwd": "..."}
# stdout: the absolute worktree path, and nothing else.
set -euo pipefail

# shellcheck source=/dev/null
. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"

# stdin is readable exactly once; anything that needs it reads from $INPUT.
INPUT=$(cat)
NAME=$(printf '%s' "$INPUT" | jq -r '.name // empty')
HOOK_CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty')
[ -n "$NAME" ] || die "no worktree name on stdin"

ROOT=$(repo_root "${CLAUDE_PROJECT_DIR:-${HOOK_CWD:-$PWD}}")

# Branch names are an invariant here (CLAUDE.md): <type>/<short-description>.
# Claude's default `claude/<slug>` doesn't conform, so the hook derives a
# conforming name up front instead of leaving a rename as a manual chore.
infer_type() {
    case $1 in
        *fix*|*bug*|*broken*|*repair*|*regression*) printf 'fix' ;;
        *doc*|*readme*|*guide*)                     printf 'docs' ;;
        *chore*|*bump*|*upgrade*|*dep*|*lint*|*cleanup*|*tidy*) printf 'chore' ;;
        *)                                          printf 'feature' ;;
    esac
}

case $NAME in
    feature/*|fix/*|docs/*|chore/*) TYPE=${NAME%%/*}; DESC=${NAME#*/} ;;
    feature-*|fix-*|docs-*|chore-*) TYPE=${NAME%%-*}; DESC=${NAME#*-} ;;
    *)                              TYPE=$(infer_type "$(slugify "$NAME")"); DESC=$NAME ;;
esac
DESC=$(slugify "$DESC")
[ -n "$DESC" ] || die "worktree name '$NAME' slugifies to nothing"
BRANCH="$TYPE/$DESC"

# The directory is the slug alone — no random suffix, so the port stays stable and
# the compose project name is readable. Only disambiguate on a genuine collision.
WT="$ROOT/.claude/worktrees/$DESC"
SUFFIX=2
while [ -e "$WT" ]; do
    WT="$ROOT/.claude/worktrees/$DESC-$SUFFIX"
    SUFFIX=$(( SUFFIX + 1 ))
done

log ""
log "  worktree  $BRANCH"
log "  path      $WT"
log ""

step() { log "  → $1"; }

# `fetch_origin` / `fast_forward` live in common.sh — the SessionStart hook
# (scripts/session/refresh-main.sh) levels main the same way.
step "fetching from origin"
fetch_origin "$ROOT"

# Local main is the fallback base and what the next branch off the main checkout
# is cut from, so level it with origin/main here rather than letting it drift.
step "refreshing local main"
fast_forward "$ROOT" main

if git -C "$ROOT" rev-parse --verify --quiet origin/main >/dev/null; then
    BASE=origin/main
elif git -C "$ROOT" rev-parse --verify --quiet main >/dev/null; then
    BASE=main
else
    BASE=HEAD
fi

step "creating worktree"
if git -C "$ROOT" rev-parse --verify --quiet "refs/heads/$BRANCH" >/dev/null; then
    # Resuming a branch that outlived its worktree — check it out rather than
    # failing on "branch already exists", after catching it up to origin so the
    # worktree starts on the newest copy of its own branch.
    fast_forward "$ROOT" "$BRANCH"
    log "    base $BRANCH ($(git -C "$ROOT" rev-parse --short "$BRANCH"))"
    git -C "$ROOT" worktree add "$WT" "$BRANCH" >&3 2>&1 || die "git worktree add failed"
elif git -C "$ROOT" rev-parse --verify --quiet "refs/remotes/origin/$BRANCH" >/dev/null; then
    # The branch exists only on origin (pushed from elsewhere, or its local ref
    # was pruned with the last worktree) — resume it there, not off main.
    log "    base origin/$BRANCH ($(git -C "$ROOT" rev-parse --short "origin/$BRANCH"))"
    git -C "$ROOT" worktree add -b "$BRANCH" "$WT" "origin/$BRANCH" >&3 2>&1 || die "git worktree add failed"
else
    log "    base $BASE ($(git -C "$ROOT" rev-parse --short "$BASE"))"
    git -C "$ROOT" worktree add -b "$BRANCH" "$WT" "$BASE" >&3 2>&1 || die "git worktree add failed"
fi

# phpunit.xml is untracked local config, not a secret — a worktree legitimately
# might want its own (a temporary XDEBUG toggle, say), so it stays a plain copy.
# Symfony app root, since #1083 moved this under app/ alongside vendor/,
# composer.lock and everything else the app itself owns.
step "copying local config"
[ -f "$ROOT/app/phpunit.xml" ] && cp "$ROOT/app/phpunit.xml" "$WT/app/phpunit.xml"

# Secrets are symlinked to the workroot, never copied — see docs/worktrees.md.
# A copy is a second, divergent, deletable location: edit one of these files in
# a worktree and the change never reaches its sibling worktrees, and it is gone
# for good the moment that worktree is torn down post-merge — which is exactly
# what happened to secrets.auto.tfvars on 2026-09-03. Symlinking instead means
# there is only ever one real file, at $ROOT, however many worktrees point at
# it; a write through any of them lands there directly, and removing a worktree
# only removes its symlink. The target need not exist yet — a dangling symlink
# reads as "not present" exactly like today's missing-file skip, and starts
# working the moment anything (in any worktree) first writes that path.
step "linking local secrets to the workroot"
for f in .env.local .env.dev.local .env.test.local .env.prod.local; do
    ln -sf "$ROOT/app/$f" "$WT/app/$f"
done
# infra/'s hand-delivered secrets file (state passphrase, Proxmox tokens, app
# secrets — infra/SECRETS.md's "the one exception," a var.secrets map with no
# clean env-var form). Lives at the repo root rather than under infra/apps/
# (see .gitignore's own comment on why that rule is unanchored).
ln -sf "$ROOT/secrets.auto.tfvars" "$WT/secrets.auto.tfvars"
[ -e "$ROOT/secrets.auto.tfvars" ] && chmod 600 "$ROOT/secrets.auto.tfvars"

# infra/* state used to need symlinking here too -- gitignored, and
# unpropagated to a new worktree at all until #1323 (2026-09-04/05) started
# doing it, because every fresh worktree started every infra root from empty
# state, with a plan that wanted to create every resource from scratch rather
# than recognising what's already live. That PR's own apply needed
# reconstructing infra/guests' whole state back from the live guests via
# `tofu import` to recover from exactly this, and infra/tofu itself carried
# the same gap, undiscovered, until 2026-09-08 (infra/TODO.md's "Host 2"
# entry) -- a plain `tofu plan` there proposed recreating 13 already-live
# resources, and came within one `prevent_destroy` lock of destroying
# sc-persistence as collateral.
#
# All four affected roots (tofu, guests, apps, persistence) now carry their
# own `backend "s3"` block pointed at Hetzner Object Storage instead
# (infra/tofu/main.tf's comment has the reasoning), so a fresh worktree
# reaches the one real state directly via `tofu init` and there is nothing
# left here to symlink. `dns`/`services` never had local state synced this
# way either, and remain unaffected exactly as before.

# The dev TLS keypair for *.someones.localhost, likewise gitignored.
#
# The edge is one shared, fixed-name compose project (`someones-edge`), but
# compose.traefik.yaml mounts `./docker/traefik/certs` — relative to whichever
# tree ran `scripts/edge/up.sh` first. Without this copy that tree has no certs,
# so up.sh's `certs.sh --if-missing` mints a fresh one; absent mkcert that is a
# self-signed leaf, and every browser has to trust it again. Seeding the
# workroot's keypair means a new worktree reuses the cert already trusted here
# instead of issuing a rival. See docs/edge.md.
if [ -d "$ROOT/docker/traefik/certs" ] && [ ! -d "$WT/docker/traefik/certs" ]; then
    step "copying the dev edge cert"
    mkdir -p "$WT/docker/traefik"
    cp -R "$ROOT/docker/traefik/certs" "$WT/docker/traefik/certs"
fi

# Nothing is done here for mise or hk on purpose, and both omissions are checked
# rather than assumed (docs/toolchain.md):
#
#   * mise.toml needs no `mise trust` in a new worktree. Trust gates config that
#     can execute code at load time; a file that is only `[tools]` with plain
#     version strings is exempt, and this one is. Verified by untrusting this
#     directory and watching `mise exec -- go version` still resolve 1.26.7.
#   * `hk install` is not run for you. Git hooks are repository config, which a
#     worktree *shares* with the main checkout, so installing them from here
#     would silently turn them on everywhere. `make hooks` is the opt-in, once.

# Enough memory for the cache warm, for every PHP this script starts and every
# PHP those start in turn.
#
# `composer install` ends in Flex's `@auto-scripts`, which runs
# `bin/console cache:clear`, which warms every Twig template — and that needs
# more than PHP's stock 128M. On a host left at the default it dies with
# "Allowed memory size of 134217728 bytes exhausted" partway through warming the
# brand-kit layout, and because it dies in a *post-install script* the vendor
# tree is already complete: the worktree looks fully built and is not, which is
# a worse failure than not building it at all.
#
# `php -d` would not do it. The limit has to reach a grandchild process —
# composer starts the console, not this script — and `-d` applies to the one
# process it is passed to. `PHP_INI_SCAN_DIR` is inherited through the whole
# tree, so an ini dropped here governs every PHP underneath. The leading colon
# means "the compiled-in scan dir *as well as* this one", so the host's own ini
# files still load; drop it and extensions configured there disappear, which
# breaks the install in a far more confusing way than a memory limit does.
#
# Only for the commands below — nothing is written to the host's PHP config.
WT_PHP_INI="$(mktemp -d)"
printf 'memory_limit = 512M\n' > "$WT_PHP_INI/zz-worktree.ini"
export PHP_INI_SCAN_DIR=":$WT_PHP_INI"

# ── parallel build ───────────────────────────────────────────────────────────
#
# After `git worktree add` the three slow jobs left — submodule init, the
# vendor-clone → composer install → tailwind chain, and starting the shared edge
# — touch disjoint resources (git submodules, PHP/vendor, docker) and none reads
# another's output, so they run concurrently instead of end to end. Port
# assignment (below) runs in the foreground while they work, filling the wait.
#
# The run_branch/join_branch/branch_status harness lives in common.sh — the
# remove hook parallelises its teardown the same way.
bg_start
trap 'rm -rf "$WT_PHP_INI" "$WORKTREE_BG_DIR"' EXIT

# Without this the .claude/agent-standards submodule is an empty directory, which
# silently breaks CLAUDE.md's @import and the /vcs-check and /ci-local symlinks.
#
# `--jobs` because a linked worktree gets its *own* submodule git directories
# under $ROOT/.git/worktrees/<name>/modules — none of the main checkout's clones
# are reused — so every worktree created here re-clones all ten of them from
# git.grey.ooo. Serially that measured 18.2s wall for 0.7s of CPU: the whole cost
# is round trips, and it was the longest of the three parallel branches below, so
# it set the floor for the entire hook. At --jobs 8 the same work takes 3.0s.
#
# Alternates were tried first and do nothing here:
# `submodule.alternateLocation=superproject` derives the borrow path from the
# superproject's own alternates, and this repo has none, so every clone still
# went to the network. Parallelism is the whole of the win.
# A submodule clone can finish with no files checked out: the index then lists every file
# as staged for deletion, `git submodule update` sees the pinned commit as present and does
# nothing, and the directory stays empty. The import of CLAUDE.md and every bin/ symlink then
# dangle. This fills such a submodule from its own HEAD. It touches no submodule that has files.
repair_empty_submodules() {
    local wt=$1 path
    [ -f "$wt/.gitmodules" ] || return 0
    while IFS= read -r path; do
        [ -n "$path" ] && [ -e "$wt/$path/.git" ] || continue
        [ -z "$(find "$wt/$path" -mindepth 1 -maxdepth 1 ! -name .git -print -quit)" ] || continue
        git -C "$wt/$path" rev-parse --verify -q HEAD >/dev/null 2>&1 || continue
        git -C "$wt/$path" reset -q --hard HEAD >/dev/null 2>&1
    done < <(git config -f "$wt/.gitmodules" --get-regexp '^submodule\..*\.path$' | awk '{print $2}')
}

branch_submodules() {
    step "initialising submodules"
    git -C "$WT" submodule update --init --recursive --jobs 8 >&3 2>&1 \
        || log "    ! submodule init failed — CLAUDE.md's agent-standards import will be empty"
    repair_empty_submodules "$WT"
}

# Copy one file, copy-on-write where the filesystem and cp support it. The flag
# is not portable — GNU coreutils (Linux) wants `--reflink=auto`, APFS (macOS)
# wants `-c`, and each rejects the other's outright rather than ignoring it — so
# try both and land on a plain copy when neither is available. Same ladder as
# the vendor/ clone below, which does it for a whole tree.
cow_copy() {
    cp --reflink=auto "$1" "$2" 2>/dev/null \
        || cp -c "$1" "$2" 2>/dev/null \
        || cp "$1" "$2" 2>/dev/null
}

# The workroot's own app/var/tailwind doubles as the machine's cache of the
# tailwind standalone binary. See warm_tailwind below.
TAILWIND_CACHE="$ROOT/app/var/tailwind"

branch_vendor() {
    # Seed vendor/ from the main checkout when the lockfiles agree, so the install
    # below has nothing left to resolve or download. Copy-on-write when the
    # filesystem supports it: near instant, and no disk until a file is written.
    # The flag for that isn't portable — APFS (macOS) wants `cp -c`; GNU coreutils
    # (Linux) wants `--reflink=auto`, and rejects `-c` outright rather than
    # ignoring it, so a hardcoded `-c` fails on every Linux host before the
    # fallback even gets a chance to run to make it moot. Try both, oldest cp
    # flag last, so a system with neither still lands on it.
    #
    # **Copy, never symlink.** Composer's generated autoloader derives its base
    # directory from its own location — `$vendorDir = dirname(__DIR__); $baseDir =
    # dirname($vendorDir)` in vendor/composer/autoload_psr4.php — and PHP resolves
    # __DIR__ through symlinks. A symlinked vendor/ therefore maps `App\` to the
    # *source* checkout, and the worktree silently runs and tests the other tree's
    # code while every path in the output looks plausible. Same trap for a shared
    # node_modules and its .bin shims.
    # Symfony app root moved to app/ in #1083 — vendor/, composer.lock, bin/
    # and everything composer/tailwind touch below live there now, not at $ROOT.
    if [ -d "$ROOT/app/vendor" ] && [ ! -e "$WT/app/vendor" ] && cmp -s "$ROOT/app/composer.lock" "$WT/app/composer.lock"; then
        # The first two attempts are expected to fail on whichever platform doesn't
        # understand their flag (that's the whole point of trying both) — silencing
        # them keeps a normal, successful worktree creation free of a scary-looking
        # "cp: illegal option" line that isn't actually a problem.
        step "cloning vendor/ from the main checkout (lockfiles match)"
        { cp -R --reflink=auto "$ROOT/app/vendor" "$WT/app/vendor" 2>/dev/null \
            || { rm -rf "$WT/app/vendor"; cp -Rc "$ROOT/app/vendor" "$WT/app/vendor" 2>/dev/null; } \
            || { rm -rf "$WT/app/vendor"; cp -R "$ROOT/app/vendor" "$WT/app/vendor" >&3 2>&1; }; } \
            || { rm -rf "$WT/app/vendor"; log "    ! clone failed — falling back to a full install"; }
    fi

    # Still run it: it is what regenerates the autoloader against *this* directory,
    # verifies the clone against the lockfile, and runs the auto-scripts that
    # populate public/assets/ and assets/vendor/. After a clone it is a no-op plus
    # those scripts.
    step "composer install (vendor/ is not shared between worktrees)"
    ( cd "$WT/app" && composer install --no-interaction --no-progress ) >&3 2>&1 \
        || return 1

    warm_tailwind
}

# First tailwind:build downloads the standalone binary; do it now so the first
# `symfony serve` doesn't stall on it.
#
# The binary is ~107MB, and it lands in app/var/tailwind/v<version>/, which is
# gitignored and so private to each worktree — 28 worktrees is ~3GB of identical
# bytes, re-downloaded one worktree at a time. So the workroot's copy is treated
# as a cache, on the same seed-from-$ROOT idiom as the vendor/ clone above and
# the edge certs: copy it in before the build, and the build has nothing left to
# fetch.
#
# Unlike those two, the cache primes itself. The main checkout never runs
# `tailwind:build`, so $ROOT/app/var/tailwind normally holds only the
# app.built.css stub tests/bootstrap.php writes — a plain seed would miss every
# time. Whichever worktree downloads a binary therefore copies it back, and the
# next one is seeded from it. app/var/ is gitignored, so a cache the main
# checkout itself never asked for is safe to leave there.
#
# Both directions are keyed by the v<version> directory, so a worktree pinned to
# a different tailwind version misses the cache and downloads its own, rather
# than being handed the wrong binary.
warm_tailwind() {
    local wt_cache="$WT/app/var/tailwind" bin ver name tmp stale

    for bin in "$TAILWIND_CACHE"/v*/tailwindcss-*; do
        [ -f "$bin" ] || continue
        ver=$(basename "$(dirname "$bin")")
        name=$(basename "$bin")
        [ -e "$wt_cache/$ver/$name" ] && continue
        step "seeding the tailwind binary from the workroot cache ($ver)"
        mkdir -p "$wt_cache/$ver"
        cow_copy "$bin" "$wt_cache/$ver/$name" \
            || { rm -f "$wt_cache/$ver/$name"; log "    ! seed failed — tailwind:build will download its own"; }
    done

    step "warming the tailwind binary"
    if ! ( cd "$WT/app" && php bin/console tailwind:build ) >&3 2>&1; then
        log "    ! tailwind:build failed — it will retry on first serve"
        return 0
    fi

    for bin in "$wt_cache"/v*/tailwindcss-*; do
        [ -f "$bin" ] || continue
        ver=$(basename "$(dirname "$bin")")
        name=$(basename "$bin")
        [ -e "$TAILWIND_CACHE/$ver/$name" ] && continue
        step "caching the tailwind binary at the workroot ($ver)"
        mkdir -p "$TAILWIND_CACHE/$ver"
        # Written under a temporary name and renamed into place. Several
        # worktrees can be created at once, and rename(2) within one directory
        # is atomic, so a half-written binary is never visible at the path the
        # seed above reads — the cache entry only ever appears complete.
        tmp="$TAILWIND_CACHE/$ver/.$name.$$"
        if cow_copy "$bin" "$tmp" && mv -f "$tmp" "$TAILWIND_CACHE/$ver/$name"; then
            # The cache holds one version: whatever the newest worktree built.
            # Left unpruned it would accumulate a directory per version the
            # project has ever pinned, and the seed above copies every one of
            # them — so a single tailwind bump would hand each new worktree two
            # binaries instead of none. A worktree that does want a pruned
            # version misses the cache and downloads its own, which is the
            # behaviour before any of this existed.
            for stale in "$TAILWIND_CACHE"/v*/; do
                [ -d "$stale" ] && [ "$(basename "$stale")" != "$ver" ] || continue
                step "dropping the stale $(basename "$stale") binary from the cache"
                rm -rf "$stale"
            done
        else
            rm -f "$tmp"
            log "    ! could not cache it — the next worktree will download its own"
        fi
    done
}

# compose.override.yaml declares the edge's network as external, so a stack in
# this worktree won't start at all until the edge is running. Idempotent — it
# adopts an already-running edge rather than colliding with it.
branch_edge() {
    step "starting the shared edge (traefik)"
    "$ROOT/scripts/edge/up.sh" >&3 2>&1 \
        || log "    ! edge did not start — run ./scripts/edge/up.sh yourself (docs/edge.md)"
}

step "building in parallel: submodules, composer install, edge"
run_branch submodules branch_submodules
run_branch vendor     branch_vendor
run_branch edge       branch_edge

# compose.override.yaml publishes one *fixed* port — ${APP_PORT:-7500} — so it
# has to move per worktree or the second stack up fails to bind ("port is already
# allocated"). Every other published port in the dev stack (database, mailpit,
# garage, registry) is ephemeral and needs nothing here. The Mercure hub used to
# need one of its own; it is now embedded in the app container and reached at
# $APP_PORT/.well-known/mercure, so there is nothing separate to publish.
#
# Compose only interpolates from the real environment or the tracked .env, so it
# is injected through settings.local.json's env block — that reaches every Bash
# call Claude makes in this worktree without dirtying a tracked file.
PORT=$(worktree_port "$BRANCH" "$ROOT" app)
# And two for the platform's own ingress, which is a *swarm* edge rather than a
# compose service: it publishes host ports for :80/:443, and 80/443 belong to
# whichever edge on this machine got there first — `app:ingress:install` refuses
# rather than fight for them. Without a pair of its own, a dev stack has no
# ingress, so every address it assigns a deployed application answers nowhere.
# Passed in the same $extra list so the three never land on each other.
INGRESS_HTTP_PORT=$(worktree_port "$BRANCH" "$ROOT" ingress-http "$PORT")
INGRESS_HTTPS_PORT=$(worktree_port "$BRANCH" "$ROOT" ingress-https "$PORT $INGRESS_HTTP_PORT")
PROJECT=$(slugify "$(basename "$WT")")
SETTINGS="$WT/.claude/settings.local.json"

# HOST_SUFFIX is what makes this stack a distinct tenant of the shared edge
# Traefik: hostnames and Traefik router names both carry it, so parallel
# worktrees don't collide on either (docs/edge.md).
SUFFIX="-$PROJECT"

step "assigning dev ports $PORT (app), $INGRESS_HTTP_PORT/$INGRESS_HTTPS_PORT (ingress) and host app$SUFFIX.someones.localhost"
mkdir -p "$(dirname "$SETTINGS")"
[ -f "$SETTINGS" ] || cp "$ROOT/.claude/settings.local.json" "$SETTINGS" 2>/dev/null || printf '{}\n' > "$SETTINGS"
TMP=$(mktemp)
jq --arg port "$PORT" --arg project "$PROJECT" --arg suffix "$SUFFIX" \
    --arg ingressHttp "$INGRESS_HTTP_PORT" --arg ingressHttps "$INGRESS_HTTPS_PORT" \
    '.env = ((.env // {}) + {APP_PORT: $port, COMPOSE_PROJECT_NAME: $project, HOST_SUFFIX: $suffix,
                             INGRESS_HTTP_PORT: $ingressHttp, INGRESS_HTTPS_PORT: $ingressHttps} | del(.MERCURE_PORT))' \
    "$SETTINGS" > "$TMP" && mv "$TMP" "$SETTINGS"

# direnv users get the ports in their own shell too; everyone else gets the
# export line printed below.
if command -v direnv >/dev/null 2>&1; then
    printf 'export APP_PORT=%s\nexport COMPOSE_PROJECT_NAME=%s\nexport HOST_SUFFIX=%s\nexport INGRESS_HTTP_PORT=%s\nexport INGRESS_HTTPS_PORT=%s\n' \
        "$PORT" "$PROJECT" "$SUFFIX" "$INGRESS_HTTP_PORT" "$INGRESS_HTTPS_PORT" > "$WT/.envrc"
    direnv allow "$WT" >&3 2>&1 || true
fi

# Join the parallel branches now the foreground port work is done, flushing each
# branch's buffered output in turn. composer failing is still fatal — the vendor
# tree would be half-built — so check its status and abort exactly as before.
for name in submodules vendor edge; do
    join_branch "$name"
done
[ "$(branch_status vendor)" = 0 ] \
    || die "composer install failed — worktree left in place at $WT"

log ""
log "  ready — branch $BRANCH"
log "  https://app$SUFFIX.someones.localhost   (shared edge)"
log "  http://localhost:$PORT                  (direct, edge not required)"
log "  outside Claude, export the env first:  export APP_PORT=$PORT HOST_SUFFIX=$SUFFIX INGRESS_HTTP_PORT=$INGRESS_HTTP_PORT INGRESS_HTTPS_PORT=$INGRESS_HTTPS_PORT"
log ""

printf '%s\n' "$WT"
