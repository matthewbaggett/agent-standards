#!/usr/bin/env bash
# Render each Graphviz source in src/ to an SVG file in this directory.
#
# Edit the .dot file, never the .svg file. Graphviz sizes each box to fit its text. A
# hand-placed SVG does not, and its text runs out of the box.
#
# A source file whose first line holds "layout=neato" uses fixed node positions. All other
# files use dot.
#
# Usage: skills/triage-loop/images/render.sh
# Needs: Graphviz on PATH (brew install graphviz, or apt-get install graphviz).

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"

if ! command -v dot >/dev/null 2>&1; then
  echo "render: Graphviz (dot) is not on PATH." >&2
  exit 2
fi

for src in "$here"/src/*.dot; do
  name="$(basename "$src" .dot)"
  engine="dot"
  if head -n 1 "$src" | grep -q 'layout=neato'; then
    engine="neato"
  fi
  "$engine" -Tsvg "$src" -o "$here/$name.svg"
  echo "render: $name.svg ($engine)"
done
