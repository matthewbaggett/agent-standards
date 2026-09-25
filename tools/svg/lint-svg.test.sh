#!/usr/bin/env bash
# Test table for tools/svg/lint-svg.sh.
#
# Each case writes its fixtures into a new, temporary git repo and runs the lint there. The
# fixtures are not tracked files in agent-standards, because the lint of this repo would then
# find the bad fixture.
#
# Usage: tools/svg/lint-svg.test.sh
# Exit 0 = every case passed. 1 = at least one case failed.

set -euo pipefail

# A git hook or a worktree session can set these. They would point each temporary repo at the
# wrong place.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

lint="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lint-svg.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pass=0
fail=0

good_svg() {
  cat <<'SVG'
<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN"
 "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
<svg width="62pt" height="44pt"
 viewBox="0.00 0.00 62.00 44.00" xmlns="http://www.w3.org/2000/svg">
<style>
  @media (prefers-color-scheme: dark) { text { fill: #eee; } }
</style>
<text x="10" y="20">ok</text>
</svg>
SVG
}

# The Minimum-Infra fault: Graphviz 16.1 writes the open tag over two lines, and an awk step
# put the <style> block after the first one. The <style> line (line 5) is inside the tag.
style_in_open_tag_svg() {
  cat <<'SVG'
<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN"
 "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
<svg width="62pt" height="44pt"
<style>
  @media (prefers-color-scheme: dark) { text { fill: #eee; } }
</style>
 viewBox="0.00 0.00 62.00 44.00" xmlns="http://www.w3.org/2000/svg">
<text x="10" y="20">broken</text>
</svg>
SVG
}

no_viewbox_svg() {
  echo '<svg width="10" height="10" xmlns="http://www.w3.org/2000/svg"><rect width="10" height="10"/></svg>'
}

no_namespace_svg() {
  echo '<svg viewBox="0 0 10 10"><rect width="10" height="10"/></svg>'
}

fixed_colour_svg() {
  cat <<'SVG'
<svg viewBox="0 0 10 10" xmlns="http://www.w3.org/2000/svg">
<style>@media (prefers-color-scheme: dark) { rect { fill: #eee; } }</style>
<rect width="10" height="10" fill="#000000"/>
</svg>
SVG
}

# new_repo <name>: make an empty git repo and cd into it.
new_repo() {
  cd "$work"
  mkdir "$1"
  cd "$1"
  git init -q .
}

track() {
  git add -A
}

# expect <case name> <expected exit> <text the output must contain, or ""> [lint args...]
expect() {
  local name="$1" want_exit="$2" want_text="$3"
  shift 3
  local out got_exit=0
  out="$("$lint" "$@" 2>&1)" || got_exit=$?
  if [ "$got_exit" -ne "$want_exit" ]; then
    echo "FAIL $name: exit $got_exit, expected $want_exit"
    printf '    %s\n' "${out//$'\n'/$'\n'    }"
    fail=$((fail + 1))
    return
  fi
  if [ -n "$want_text" ] && ! grep -qF -- "$want_text" <<<"$out"; then
    echo "FAIL $name: output does not contain '$want_text'"
    printf '    %s\n' "${out//$'\n'/$'\n'    }"
    fail=$((fail + 1))
    return
  fi
  echo "ok   $name"
  pass=$((pass + 1))
}

new_repo good
good_svg >good.svg
track
expect "a good SVG passes" 0 "1 SVG file(s) are well-formed"

new_repo style-in-open-tag
good_svg >good.svg
style_in_open_tag_svg >broken.svg
track
expect "a <style> block inside the open tag fails, with file:line" 1 \
  "broken.svg:5:1: error: the XML parser stopped: not well-formed (invalid token)"
expect "the good file beside it does not fail" 1 "1 blocking fault(s) in 2 SVG file(s)"

new_repo no-viewbox
no_viewbox_svg >icon.svg
track
expect "a root <svg> with no viewBox fails" 1 "icon.svg:1:1: error: the root <svg> has no viewBox"

new_repo no-namespace
no_namespace_svg >icon.svg
track
expect "a root <svg> outside the SVG namespace fails" 1 \
  "icon.svg:1:1: error: the root element is <svg> in no namespace"

new_repo fixed-colour
fixed_colour_svg >themed.svg
track
expect "a fixed colour in a themed file is advisory only" 0 \
  "themed.svg:3:1: advisory: the <style> block supports light and dark themes"

new_repo skipped-paths
good_svg >good.svg
mkdir -p vendor/lib node_modules/pkg docs
style_in_open_tag_svg >vendor/lib/broken.svg
style_in_open_tag_svg >node_modules/pkg/broken.svg
git add -f vendor node_modules
ln -s ../vendor/lib/broken.svg docs/link.svg
style_in_open_tag_svg >untracked.svg
git add good.svg docs/link.svg
expect "vendor/, node_modules/, symlinks and untracked files are out of scope" 0 \
  "1 SVG file(s) are well-formed"

new_repo explicit-args
style_in_open_tag_svg >broken.svg
expect "a file given as an argument is checked, tracked or not" 1 "broken.svg:5:1: error" broken.svg

new_repo empty
expect "a repo with no SVG files passes" 0 "no SVG files to check"

echo
echo "lint-svg.test: $pass passed, $fail failed."
[ "$fail" -eq 0 ]
