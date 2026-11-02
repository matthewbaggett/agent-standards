#!/usr/bin/env bash
# Print the clone address of a repo on the Forgejo host. SSH comes first when SSH works.
#
#   tools/clone-address.sh <host> <owner/repo> [port]
#
# It runs `ssh -T git@<host>` with a short timeout. When that succeeds, it prints the SSH
# address. When it fails, or `ssh` is missing, it prints the HTTPS address. The HTTPS address
# can ask for a password. The SSH address uses the key of the user and asks for nothing.
# The port defaults to CLONE_SSH_PORT, then 222 (the port of git.grey.ooo). Port 22 prints
# the short scp form. It exits 0 when it prints an address, and 2 on a usage fault.
set -uo pipefail

host=${1:-}
repo=${2:-}
port=${3:-${CLONE_SSH_PORT:-222}}
if [ -z "$host" ] || [ -z "$repo" ]; then
    echo "usage: clone-address.sh <host> <owner/repo> [port]" >&2
    exit 2
fi
repo=${repo%.git}

if command -v ssh >/dev/null 2>&1 &&
    ssh -T -p "$port" -o BatchMode=yes -o ConnectTimeout=5 "git@$host" >/dev/null 2>&1; then
    if [ "$port" = 22 ]; then
        printf 'git@%s:%s.git\n' "$host" "$repo"
    else
        printf 'ssh://git@%s:%s/%s.git\n' "$host" "$port" "$repo"
    fi
else
    printf 'https://%s/%s.git\n' "$host" "$repo"
fi
