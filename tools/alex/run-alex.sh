#!/usr/bin/env bash
# Runs alex (github.com/get-alex/alex) over the files given, with the JSON reporter. The one
# place that decides where alex comes from. tools/vale/lint-prose-quality.php and
# tools/vale/lint-prose.sh both call it, so a tracked file and a tracker body get the same check.
#
# The checker comes from the first of these that exists:
#   0. lexi, the static Go port of alex (github.com/matthewbaggett/lexi). It is `vcs lexi` (vcs
#      v0.0.11 and later), else `lexi` on PATH. LEXI_BIN names one binary instead. The script calls it with
#      --reporter=json. ALEX_ENGINE picks the engine:
#      auto (the default) tries lexi first, then alex. alex skips lexi. lexi never falls back,
#      and exits 3 when lexi is missing.
#   1. ALEX_ROOT, a directory that holds node_modules/. A CI job in the php8.5-tools image sets
#      ALEX_ROOT=/opt/alex.
#   2. tools/alex/node_modules/, from `npm --prefix tools/alex ci`.
#   3. The php8.5-tools image, through `docker run`. This needs no npm install on the host.
#      docs/Topics/Tooling.md prefers it over a local install. ALEX_IMAGE names another image.
#
# The report goes to STDERR, as vfile-reporter-json writes it. A relative path stays relative
# to the current directory.
#
# The Docker route and a run scope. A caller that runs this script many times sets
# ALEX_PROBE_CACHE to a file path. That path names the run scope. The first Docker call in a
# scope starts one long-lived container from the image. Each later call in the scope runs
# `docker exec` in it. With no scope, each call runs one `docker run --rm` and leaves nothing
# behind. The container cleans up in four layers:
#   1. `run-alex.sh --stop` removes the scope's container and its state files. The caller runs it
#      from a trap on EXIT, INT, TERM, and HUP.
#   2. The container starts with --rm, a label with its scope and owner pid, and a sleep of ten
#      minutes. It exits on its own when every other layer fails.
#   3. A new start first removes each alex container whose owner pid is dead. The owner pid is
#      the first line of "$ALEX_PROBE_CACHE--owner" when the caller wrote that file. Else it is
#      the parent pid of the first call.
#   4. A failed start or a failed exec removes the container and falls back to one
#      `docker run --rm` for that call.
#
# Usage: tools/alex/run-alex.sh <file>...
#        tools/alex/run-alex.sh --stop
#
# Exit 0 or 1 = alex ran. The report is on STDERR. Exit 3 = no alex is available, and the
# reason is on STDERR. A caller skips the check then. It is not a failure to run it.
set -euo pipefail

if [ $# -eq 0 ]; then
    echo "run-alex: no files given" >&2
    exit 2
fi

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
image="${ALEX_IMAGE:-ghcr.io/matthewbaggett/act-runner:php8.5-tools}"
image_root=/opt/alex

scope="${ALEX_PROBE_CACHE:-}"
label_base=sw-agents.alex
label_owner=sw-agents.alex.owner
label_scope=sw-agents.alex.scope
container_file="$scope--container"
owner_file="$scope--owner"
max_life=600

# Removes the scope's container, found by label and by the state file, then the state files.
stop_scope() {
    [ -n "$scope" ] || return 0
    if command -v docker >/dev/null 2>&1; then
        local name
        for name in $(docker ps -aq --filter "label=$label_scope=$scope" 2>/dev/null || true); do
            docker rm -f "$name" >/dev/null 2>&1 || true
        done
        if [ -s "$container_file" ]; then
            docker rm -f "$(head -n1 "$container_file")" >/dev/null 2>&1 || true
        fi
    fi
    rm -f "$scope" "$scope".* "$scope"--*
}

if [ "$1" = --stop ]; then
    stop_scope
    exit 0
fi

# NO_UPDATE_NOTIFIER skips alex's check for a newer release. NODE_NO_WARNINGS keeps a Node
# deprecation warning, which alex's dependencies raise, out of the JSON report on STDERR.
export NO_UPDATE_NOTIFIER=1 NODE_NO_WARNINGS=1

engine="${ALEX_ENGINE:-auto}"
case "$engine" in
    auto | alex | lexi) ;;
    *)
        echo "run-alex: ALEX_ENGINE must be alex, lexi, or auto, not $engine" >&2
        exit 2
        ;;
esac

# lexi, the static Go port of alex, needs no Node and no Docker. It takes the report format from
# --reporter=json, the same JSON as vfile-reporter-json. The order is `vcs lexi`, then `lexi` on
# PATH, then alex. The vcs binary carries lexi (v0.0.11 and later), and a project pins vcs, so
# each machine and each CI job runs the same checker. An older vcs has no such verb, and the probe
# fails. LEXI_BIN names one binary, and then only that one runs. ALEX_ENGINE=alex skips lexi.
# ALEX_ENGINE=lexi never falls back to alex.
if [ "$engine" != alex ]; then
    if [ -z "${LEXI_BIN:-}" ]; then
        if command -v vcs >/dev/null 2>&1 && vcs lexi --version >/dev/null 2>&1; then
            exec vcs lexi --reporter=json "$@"
        fi
        lexi="$(command -v lexi 2>/dev/null || true)"
    else
        lexi="$LEXI_BIN"
    fi
    if [ -n "$lexi" ] && [ -x "$lexi" ]; then
        exec "$lexi" --reporter=json "$@"
    fi
    if [ "$engine" = lexi ]; then
        echo "run-alex: ALEX_ENGINE=lexi, but no lexi found. Use vcs v0.0.11 or later, put lexi on PATH, or set LEXI_BIN" >&2
        exit 3
    fi
fi

has_alex() { # dir
    [ -x "$1/node_modules/.bin/alex" ] && [ -f "$1/node_modules/vfile-reporter-json/index.js" ]
}

run_local() { # dir, files...
    local dir="$1"
    shift
    # alex resolves a bare reporter name against the current directory, not its own. An
    # absolute path to the reporter's entry file avoids that.
    exec "$dir/node_modules/.bin/alex" "--reporter=$dir/node_modules/vfile-reporter-json/index.js" "$@"
}

if [ -n "${ALEX_ROOT:-}" ]; then
    if has_alex "$ALEX_ROOT"; then
        run_local "$ALEX_ROOT" "$@"
    fi
    echo "run-alex: ALEX_ROOT=$ALEX_ROOT holds no alex and no vfile-reporter-json" >&2
    exit 3
fi

if has_alex "$here"; then
    run_local "$here" "$@"
fi

if ! command -v docker >/dev/null 2>&1; then
    echo "run-alex: no alex found. Run npm --prefix $here ci, set ALEX_ROOT, or install Docker" >&2
    exit 3
fi

# The container sees the current directory at the same path, so a relative path and the
# report's own paths read the same inside and outside. A file outside it, such as a scratch
# file in the temp directory, gets its own read-only mount at its own path.
mounts=(-v "$PWD:$PWD" -w "$PWD")

# The image has an arm64 manifest and an amd64 manifest. A stale local image of the other
# platform makes Docker print a platform warning on STDERR, before the report, and run it under
# emulation. Pin --platform to the platform of the daemon, so each `docker run` takes the matching
# image. ALEX_PLATFORM overrides it. Anything the daemon reports that is not known leaves the flag off.
docker_platform() {
    if [ -n "${ALEX_PLATFORM:-}" ]; then
        echo "$ALEX_PLATFORM"
        return
    fi
    case "$(docker info --format '{{.Architecture}}' 2>/dev/null || true)" in
        aarch64 | arm64) echo linux/arm64 ;;
        x86_64 | amd64) echo linux/amd64 ;;
    esac
}
platform="$(docker_platform)"
platform_args=()
[ -z "$platform" ] || platform_args=(--platform "$platform")

# Docker's own notices go to STDERR next to the report, and a caller parses STDERR as JSON. Drop
# the platform warning, so a mismatch that still happens never puts a line before the report.
drop_docker_noise() { # stdin to stdout
    grep -vE "^WARNING: The requested image's platform" || true
}

for file in "$@"; do
    case "$file" in
        "$PWD"/*) ;;
        /*)
            dir="$(dirname "$file")"
            mounts+=(-v "$dir:$dir:ro")
            ;;
    esac
done

# The Docker probe asks two questions. Does the image exist, or can Docker pull it? Can the
# daemon see the first file? A caller that runs this script many times sets ALEX_PROBE_CACHE to
# a file path. The image answer goes to that file. The visibility answer goes to a file with the
# top directory of the first file as a suffix, because a scratch file in /tmp can differ from the
# current directory. The first call writes each answer. Each later call reads it. With no
# ALEX_PROBE_CACHE, every call probes.
# shellcheck disable=SC2329 # cached calls it by name
probe_image() {
    if ! docker image inspect "$image" >/dev/null 2>&1 && ! docker pull -q "$image" >/dev/null 2>&1; then
        echo "run-alex: Docker could not find or pull $image"
        return 3
    fi
    echo ok
}

# A Docker daemon on another host, as with a CI job that talks to a shared socket, can't see
# these paths. alex would then report each file as missing. Check first, and skip when it fails.
# shellcheck disable=SC2329 # cached calls it by name
probe_files() {
    if ! docker run --rm ${platform_args[@]+"${platform_args[@]}"} "${mounts[@]}" "$image" test -e "$1" >/dev/null 2>&1; then
        echo "run-alex: the Docker daemon can't see the files to check"
        return 3
    fi
    echo ok
}

cached() { # cache file or empty, probe function, argument
    local cache="$1" fn="$2" answer
    if [ -n "$cache" ] && [ -s "$cache" ]; then
        cat "$cache"
        return
    fi
    answer="$("$fn" "$3")" || true
    [ -z "$cache" ] || printf '%s\n' "$answer" >"$cache"
    echo "$answer"
}

image_cache="" files_cache=""
if [ -n "${ALEX_PROBE_CACHE:-}" ]; then
    case "$1" in
        /*) area="$1" ;;
        *) area="$PWD/$1" ;;
    esac
    area="$(printf '%s' "$area" | cut -d/ -f2 | tr -c 'A-Za-z0-9' _)"
    image_cache="$ALEX_PROBE_CACHE"
    files_cache="$ALEX_PROBE_CACHE.$area"
fi
probe="$(cached "$image_cache" probe_image "")"
if [ "$probe" = ok ]; then
    probe="$(cached "$files_cache" probe_files "$1")"
fi
if [ "$probe" != ok ]; then
    echo "$probe" >&2
    exit 3
fi

alex_cmd=("$image_root/node_modules/.bin/alex" "--reporter=$image_root/node_modules/vfile-reporter-json/index.js")

# `kill -0` fails on a live process of another user, so `ps -p` backs it up. The runner image
# has no `ps`, and `kill -0` covers it there.
pid_alive() {
    kill -0 "$1" 2>/dev/null || ps -p "$1" >/dev/null 2>&1
}

# Removes each alex container whose owner pid is dead.
sweep_stale() {
    local name pid
    docker ps -a --filter "label=$label_base" --format "{{.Names}} {{.Label \"$label_owner\"}}" 2>/dev/null |
        while read -r name pid; do
            [ -n "$name" ] || continue
            if [ -z "$pid" ] || ! pid_alive "$pid"; then
                docker rm -f "$name" >/dev/null 2>&1 || true
            fi
        done
}

drop_container() {
    if [ -s "$container_file" ]; then
        docker rm -f "$(head -n1 "$container_file")" >/dev/null 2>&1 || true
    fi
    rm -f "$container_file"
}

# Starts the scope's container. The state file holds the name, the directory it started in, and
# the top directory of the first file when that file lies outside the current directory. A
# scratch file in the temp directory needs that mount. Returns 1 with no container left behind.
start_container() { # first file
    local name="alex-$$-$RANDOM" file="$1" top="" owner
    case "$file" in
        /*) ;;
        *) file="$PWD/$file" ;;
    esac
    case "$file" in
        */../* | */..) return 1 ;;
        "$PWD"/*) ;;
        *)
            [ "$(dirname "$file")" != / ] || return 1
            top="/$(printf '%s' "$file" | cut -d/ -f2)"
            ;;
    esac
    owner="$(head -n1 "$owner_file" 2>/dev/null || true)"
    [ -n "$owner" ] || owner="$PPID"
    sweep_stale
    local run_mounts=(-v "$PWD:$PWD")
    [ -z "$top" ] || run_mounts+=(-v "$top:$top:ro")
    if ! docker run -d --rm --name "$name" ${platform_args[@]+"${platform_args[@]}"} \
        --label "$label_base=1" --label "$label_owner=$owner" --label "$label_scope=$scope" \
        -e NO_UPDATE_NOTIFIER -e NODE_NO_WARNINGS "${run_mounts[@]}" -w "$PWD" \
        --entrypoint sleep "$image" "$max_life" >/dev/null 2>&1; then
        docker rm -f "$name" >/dev/null 2>&1 || true
        return 1
    fi
    printf '%s\n%s\n%s\n' "$name" "$PWD" "$top" >"$container_file"
}

# Prints the name of the scope's container, and starts it on the first call. Returns 1 when a
# file or the current directory lies outside what the container mounts.
ensure_container() { # files...
    [ -s "$container_file" ] || start_container "$1" || return 1
    local name start top file
    {
        read -r name
        read -r start
        read -r top
    } <"$container_file"
    case "$PWD" in
        "$start" | "$start"/*) ;;
        *) return 1 ;;
    esac
    for file in "$@"; do
        case "$file" in
            /*) ;;
            *) file="$PWD/$file" ;;
        esac
        case "$file" in
            */../* | */..) return 1 ;;
            "$start"/*) ;;
            *)
                [ -n "$top" ] || return 1
                case "$file" in
                    "$top"/*) ;;
                    *) return 1 ;;
                esac
                ;;
        esac
    done
    echo "$name"
}

if [ -n "$scope" ]; then
    cname="$(ensure_container "$@")" || cname=""
    if [ -n "$cname" ]; then
        errfile="$scope--err.$$"
        status=0
        docker exec -e NO_UPDATE_NOTIFIER -e NODE_NO_WARNINGS -w "$PWD" "$cname" \
            "${alex_cmd[@]}" "$@" 2>"$errfile" || status=$?
        # A daemon error or a status of 125 or more means the exec itself failed, not alex.
        if [ "$status" -lt 125 ] && ! grep -qE '^(Error response from daemon|Error: No such container)' "$errfile"; then
            drop_docker_noise <"$errfile" >&2
            rm -f "$errfile"
            exit "$status"
        fi
        rm -f "$errfile"
        drop_container
    fi
fi

run_err="$(mktemp)"
status=0
docker run --rm -e NO_UPDATE_NOTIFIER -e NODE_NO_WARNINGS ${platform_args[@]+"${platform_args[@]}"} \
    "${mounts[@]}" "$image" "${alex_cmd[@]}" "$@" 2>"$run_err" || status=$?
drop_docker_noise <"$run_err" >&2
rm -f "$run_err"
exit "$status"
