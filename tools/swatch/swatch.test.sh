#!/usr/bin/env bash
# Test of the swatch kit. Run it from anywhere:  tools/swatch/swatch.test.sh
# It tests the server (serve.test.py), the round filter (decide.test.js), and the panel in a
# headless browser (panel.test.js). Needs python3 and node. The panel test skips with no browser.
set -uo pipefail

for tool in python3 node; do
    command -v "$tool" >/dev/null 2>&1 || { echo "swatch.test: $tool is not installed" >&2; exit 2; }
done

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
fail=0
python3 "$HERE/serve.test.py" || fail=1
node "$HERE/decide.test.js" || fail=1
node "$HERE/panel.test.js" || fail=1
exit "$fail"
