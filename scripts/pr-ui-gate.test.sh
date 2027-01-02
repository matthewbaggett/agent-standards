#!/usr/bin/env bash
# Test for scripts/pr-ui-gate.sh, with a curl stub that serves files as the forge would.
set -euo pipefail
here=$(cd -P -- "$(dirname -- "$0")" && pwd)
gate="$here/pr-ui-gate.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export GIT_CONFIG_GLOBAL=/dev/null
unset VISUAL_PATHS_RE UI_PATHS_FILE UI_PATHS_REQUIRED

mkdir bin api
cat > bin/curl <<'STUB'
#!/usr/bin/env bash
url=${!#}
case "$url" in
  */pulls/7) f=pr ;;
  */issues/7/assets) f=assets ;;
  */issues/7/comments) f=comments ;;
  *) exit 22 ;;
esac
cat "$STUB_API/$f.json" 2>/dev/null || exit 22
STUB
chmod +x bin/curl
export PATH="$tmp/bin:$PATH" STUB_API="$tmp/api"
export API_URL=https://forge.invalid/api/v1 REPO=o/r PR_NUMBER=7 TOKEN=t

git init -q -b main repo && cd repo && git config user.email t@t && git config user.name t
echo a > README && git add . && git commit -qm base
git checkout -q -b topic && mkdir templates && echo x > templates/a.twig && git add . && git commit -qm c
fail=0
# run <name> <exit> <pr json> <assets json> <comments json>; "-" means the call fails.
run() {
  local got=0 f i=3
  rm -f "$STUB_API"/*.json
  for f in pr assets comments; do
    [ "${!i}" = - ] || printf '%s' "${!i}" > "$STUB_API/$f.json"
    i=$((i + 1))
  done
  "$gate" main topic >../out 2>&1 || got=$?
  if [ "$got" != "$2" ]; then echo "FAIL $1: want $2 got $got"; sed 's/^/    /' ../out; fail=1; fi
}

bare='{"body":"text","draft":false,"labels":[]}'
draft='{"body":"text","title":"WIP: x","draft":true,"labels":[]}'
run 'no proof' 1 "$bare" '[]' '[]'
run 'draft, no proof' 1 "$draft" '[]' '[]'
run 'null body' 1 '{"body":null}' '[]' '[]'
run 'reason in body' 0 '{"body":"No visual change: comment text only"}' '[]' '[]'
run 'image on the description' 0 "$bare" '[{"name":"shot.PNG"}]' '[]'
run 'image on a comment' 0 "$bare" '[]' '[{"body":"x"},{"assets":[{"name":"after.webm"}]}]'
run 'swatch on a comment' 0 "$bare" '[]' '[{"assets":[{"name":"menu-swatches.html"}]}]'
run 'log on a comment' 1 "$bare" '[{"name":"build.log"}]' '[{"assets":[{"name":"report.html"}]}]'
run 'asset lists unreadable' 1 "$bare" - -
run 'pull request unreadable' 1 - '[{"name":"a.png"}]' '[]'

[ "$fail" = 0 ] && echo "pr-ui-gate: all rows pass"
exit "$fail"
