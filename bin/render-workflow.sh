#!/usr/bin/env bash
# Print a workflow template with the actions address of the project.
#
#   bin/render-workflow.sh <template> [actions-url]
#
# A template names each action in the short form, `uses: actions/checkout@v7`. A runner resolves
# that form through its default actions address, which is often github.com. A project whose runner
# can not reach github.com keeps mirrors of the actions on its own forge. It writes the address of
# that forge in `.claude/actions-url`, for example `https://git.grey.ooo`. This script then writes
# `uses: https://git.grey.ooo/actions/checkout@v7` in place of each short form.
#
# With no address, or an empty one, the script prints the template unchanged. bin/install.sh copies
# the printed form and compares a copy with it. tools/consumers/consumers-sweep.sh does the same.
#
# Exit codes: 0 printed, 64 usage error, 65 the address is not a plain https address.
set -euo pipefail

template=${1:-}
url=${2:-}
if [ -z "$template" ] || [ ! -f "$template" ]; then
    echo "usage: bin/render-workflow.sh <template> [actions-url]" >&2
    exit 64
fi

url=${url%/}
if [ -z "$url" ]; then
    cat "$template"
    exit 0
fi

# Only a plain https address: a host name, an optional port, and an optional path. No query, no
# fragment, no space and no character that the sed expression below would read as syntax.
if ! [[ $url =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~-]+)*$ ]]; then
    echo "render-workflow: '$url' is not a plain https address, for example https://git.example.com" >&2
    exit 65
fi

sed -E "s#^([[:space:]]*-?[[:space:]]*uses:[[:space:]]*)actions/#\1${url}/actions/#" "$template"
