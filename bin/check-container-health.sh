#!/usr/bin/env bash
# Check that a project's container reports its own health and applies its schema at boot.
#
# A cheap check of two rules. See docs/Topics/Container-Health.md.
#   1. The Dockerfile has a HEALTHCHECK line, and the line is not `HEALTHCHECK NONE`.
#   2. The entrypoint script that the Dockerfile names mentions `migrat`. Or the Dockerfile has a
#      comment line `# no-boot-migrations: <reason>` that gives a reason.
#
# The script reads text. It does not run Docker and it does not read the app.
#
# Usage: check-container-health.sh [--dir <project>] [--dockerfile <path>]
#   --dir         The project folder. Default: the current folder.
#   --dockerfile  The Dockerfile, relative to --dir. Default: Dockerfile.
# Exit 0  = both rules pass. Prints one `ok` line.
# Exit 1  = a rule fails. Prints one line for each fault, and the fix.
# Exit 64 = usage error, or no Dockerfile.

set -uo pipefail

dir=.
dockerfile=Dockerfile
while [ $# -gt 0 ]; do
    case "$1" in
        --dir) dir=${2:-}; shift 2 || exit 64 ;;
        --dockerfile) dockerfile=${2:-}; shift 2 || exit 64 ;;
        *) echo "usage: check-container-health.sh [--dir <project>] [--dockerfile <path>]" >&2; exit 64 ;;
    esac
done
cd "$dir" 2>/dev/null || { echo "check-container-health: no such directory: $dir" >&2; exit 64; }
[ -f "$dockerfile" ] || { echo "check-container-health: no Dockerfile at $dir/$dockerfile" >&2; exit 64; }

faults=()

# Rule 1: a HEALTHCHECK instruction that is not NONE. A comment line does not count.
if ! grep -Eiq '^[[:space:]]*HEALTHCHECK[[:space:]]+' "$dockerfile" \
    || ! grep -Ei '^[[:space:]]*HEALTHCHECK[[:space:]]+' "$dockerfile" | grep -Eviq '^[[:space:]]*HEALTHCHECK[[:space:]]+NONE[[:space:]]*$'; then
    faults+=("The Dockerfile has no HEALTHCHECK. Add one that runs the real self-test of the app, for example: HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 CMD [\"php\", \"bin/healthcheck.php\"]")
fi

# Rule 2: the entrypoint runs the migrations, or the Dockerfile says why it does not.
if grep -Eq '^[[:space:]]*#[[:space:]]*no-boot-migrations:[[:space:]]*[^[:space:]]' "$dockerfile"; then
    :
else
    # The script of the last ENTRYPOINT line, in exec form or in shell form.
    entry=$(grep -Ei '^[[:space:]]*ENTRYPOINT[[:space:]]' "$dockerfile" | tail -n 1 \
        | grep -Eo '[A-Za-z0-9_./-]+\.sh' | head -n 1 || true)
    if [ -z "$entry" ]; then
        faults+=("The Dockerfile names no entrypoint script (ENTRYPOINT [\"...sh\"]), so nothing runs the migrations at boot. Add one, or add the comment line: # no-boot-migrations: <reason>")
    else
        # A path in the image maps to a path in the project, by its file name.
        found=$(find . -path ./node_modules -prune -o -path ./vendor -prune -o -type f -name "$(basename "$entry")" -print 2>/dev/null | head -n 1)
        if [ -z "$found" ]; then
            faults+=("The entrypoint $entry is not in the project, so this check can not read it. Add the script, or add the comment line: # no-boot-migrations: <reason>")
        elif ! grep -Eiq 'migrat' "$found"; then
            faults+=("The entrypoint $found does not run the migrations. Run them before the server starts, or add the comment line to the Dockerfile: # no-boot-migrations: <reason>")
        fi
    fi
fi

if [ "${#faults[@]}" -gt 0 ]; then
    for f in "${faults[@]}"; do echo "check-container-health: $f"; done
    exit 1
fi
echo "check-container-health: ok"
