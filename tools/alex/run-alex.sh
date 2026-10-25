#!/usr/bin/env bash
# Runs alex (github.com/get-alex/alex) over the files given, with the JSON reporter. The one
# place that decides where alex comes from. tools/vale/lint-prose-quality.php and
# tools/vale/lint-prose.sh both call it, so a tracked file and a tracker body get the same check.
#
# alex comes from the first of these that exists:
#   1. ALEX_ROOT, a directory that holds node_modules/. A CI job in the php8.5-tools image sets
#      ALEX_ROOT=/opt/alex.
#   2. tools/alex/node_modules/, from `npm --prefix tools/alex ci`.
#   3. The php8.5-tools image, through `docker run`. This needs no npm install on the host.
#      docs/Topics/Tooling.md prefers it over a local install. ALEX_IMAGE names another image.
#
# The report goes to STDERR, as vfile-reporter-json writes it. A relative path stays relative
# to the current directory.
#
# Usage: tools/alex/run-alex.sh <file>...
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

# NO_UPDATE_NOTIFIER skips alex's check for a newer release. NODE_NO_WARNINGS keeps a Node
# deprecation warning, which alex's dependencies raise, out of the JSON report on STDERR.
export NO_UPDATE_NOTIFIER=1 NODE_NO_WARNINGS=1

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
probe_image() {
    if ! docker image inspect "$image" >/dev/null 2>&1 && ! docker pull -q "$image" >/dev/null 2>&1; then
        echo "run-alex: Docker could not find or pull $image"
        return 3
    fi
    echo ok
}

# A Docker daemon on another host, as with a CI job that talks to a shared socket, can't see
# these paths. alex would then report each file as missing. Check first, and skip when it fails.
probe_files() {
    if ! docker run --rm "${mounts[@]}" "$image" test -e "$1" >/dev/null 2>&1; then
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


exec docker run --rm -e NO_UPDATE_NOTIFIER -e NODE_NO_WARNINGS "${mounts[@]}" "$image" \
    "$image_root/node_modules/.bin/alex" "--reporter=$image_root/node_modules/vfile-reporter-json/index.js" "$@"
