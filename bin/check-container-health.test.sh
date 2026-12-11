#!/usr/bin/env bash
# Test for bin/check-container-health.sh. Each case builds a throwaway project. Run from anywhere:
#   bin/check-container-health.test.sh
set -uo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
C=$REPO/bin/check-container-health.sh
TMP=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$TMP"' EXIT

pass=0 fail=0
check() { # <name> <want-exit> <cmd...>
    local name=$1 want=$2
    shift 2
    "$@" >/dev/null 2>&1
    local got=$?
    if [ "$got" -eq "$want" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $name (exit $got, want $want)"; fi
}
says() { # <name> <text the output must hold> <cmd...>
    local name=$1 text=$2
    shift 2
    local out
    out=$("$@" 2>&1)
    if printf '%s\n' "$out" | grep -qF -- "$text"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $name (output lacks: $text)"; fi
}

new_project() { rm -rf "$TMP/p"; mkdir -p "$TMP/p/docker"; }
good_dockerfile() {
    cat >"$TMP/p/Dockerfile" <<'EOF'
FROM php:8.5-cli
COPY docker/entrypoint.sh /usr/local/bin/entrypoint.sh
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 CMD ["php", "bin/healthcheck.php"]
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["php", "-S", "0.0.0.0:80"]
EOF
}
good_entrypoint() { printf '#!/bin/sh\nphp bin/console doctrine:migrations:migrate --no-interaction\nexec "$@"\n' >"$TMP/p/docker/entrypoint.sh"; }

new_project; good_dockerfile; good_entrypoint
check "a project with both rules passes" 0 "$C" --dir "$TMP/p"
says "the pass prints ok" "ok" "$C" --dir "$TMP/p"

new_project; good_dockerfile; good_entrypoint
sed -i '/^HEALTHCHECK/d' "$TMP/p/Dockerfile"
check "no HEALTHCHECK fails" 1 "$C" --dir "$TMP/p"
says "the fault names HEALTHCHECK" "no HEALTHCHECK" "$C" --dir "$TMP/p"

new_project; good_dockerfile; good_entrypoint
sed -i 's/^HEALTHCHECK .*/HEALTHCHECK NONE/' "$TMP/p/Dockerfile"
check "HEALTHCHECK NONE fails" 1 "$C" --dir "$TMP/p"

new_project; good_dockerfile; good_entrypoint
sed -i 's/^HEALTHCHECK/# HEALTHCHECK/' "$TMP/p/Dockerfile"
check "a commented HEALTHCHECK fails" 1 "$C" --dir "$TMP/p"

new_project; good_dockerfile; good_entrypoint
printf '#!/bin/sh\nexec "$@"\n' >"$TMP/p/docker/entrypoint.sh"
check "an entrypoint without migrations fails" 1 "$C" --dir "$TMP/p"
says "the fault names the entrypoint" "does not run the migrations" "$C" --dir "$TMP/p"

new_project; good_dockerfile; good_entrypoint
sed -i '/^ENTRYPOINT/d' "$TMP/p/Dockerfile"
check "no entrypoint fails" 1 "$C" --dir "$TMP/p"

new_project; good_dockerfile
check "an entrypoint that is not in the project fails" 1 "$C" --dir "$TMP/p"

new_project; good_dockerfile
printf '#!/bin/sh\nexec "$@"\n' >"$TMP/p/docker/entrypoint.sh"
sed -i '1i # no-boot-migrations: the schema comes from a release job' "$TMP/p/Dockerfile"
check "a stated reason passes" 0 "$C" --dir "$TMP/p"

new_project; good_dockerfile
printf '#!/bin/sh\nexec "$@"\n' >"$TMP/p/docker/entrypoint.sh"
sed -i '1i # no-boot-migrations:' "$TMP/p/Dockerfile"
check "a reason that is empty fails" 1 "$C" --dir "$TMP/p"

new_project; good_dockerfile; good_entrypoint
mv "$TMP/p/Dockerfile" "$TMP/p/Dockerfile.prod"
check "a named Dockerfile passes" 0 "$C" --dir "$TMP/p" --dockerfile Dockerfile.prod
check "a missing Dockerfile is a usage error" 64 "$C" --dir "$TMP/p"
check "a missing folder is a usage error" 64 "$C" --dir "$TMP/none"
check "an unknown option is a usage error" 64 "$C" --bogus

echo "check-container-health: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
