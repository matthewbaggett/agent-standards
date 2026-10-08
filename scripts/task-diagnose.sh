#!/usr/bin/env bash
# Print one line on stderr that says what an exit code means. A task calls this after a script
# fails, so a caller learns the cause even when it left out `task -x`. Without `-x`, Task turns
# every failure into exit 201 and hides the real code.
#
# Usage: task-diagnose.sh <kind> <exit-code> [name]
#   kind  forge   a script of tools/forgejo/. The codes are in docs/Topics/Forgejo-Scripts.md
#         watch   tools/forgejo/watch-pr.sh. 0 green, 1 a check failed, 2 conflict, 3 closed
#         lint    tools/vale/lint-prose.sh. 1 finding, 2 could not run
#   name  the script name, for the message
#
# The script prints nothing for exit 0. It always exits 0, so it never hides the real code.
set -u

kind="${1:-}"
code="${2:-}"
name="${3:-$kind}"

case "$code" in
  '' | *[!0-9]*)
    echo "task-diagnose: usage: task-diagnose.sh <forge|watch|lint> <exit-code> [name]" >&2
    exit 0
    ;;
esac

[ "$code" -eq 0 ] && exit 0

say() { echo "task: $kind $name exited $code: $1" >&2; }

case "$kind:$code" in
  forge:127) say "no script has that name. List them with: ls tools/forgejo/forgejo-*.sh" ;;
  forge:1) say "the call failed, or the item isn't found. Read the message above" ;;
  forge:64) say "usage error. Check the arguments against docs/Topics/Forgejo-Scripts.md" ;;
  forge:65) say "the prose lint found a problem. Nothing was sent. Fix the text, then run it again" ;;
  forge:69) say "no usable tool, or the linter can't run. Nothing was sent. Check fj, tea, curl, and tools/vale" ;;
  forge:70) say "this host doesn't offer the command" ;;
  forge:77) say "the server refused the token. The read needs a token with the right scope" ;;
  watch:1) say "a check failed" ;;
  watch:2) say "the pull request conflicts with its base branch" ;;
  watch:3) say "the pull request is closed or merged" ;;
  watch:4) say "the watch timed out before the state settled" ;;
  lint:1) say "the prose lint found a problem. Fix each finding above" ;;
  lint:2) say "the lint could not run. Check that vale and jq are installed" ;;
  *:201) say "Task hid the real code. Run the task again with -x" ;;
  *) say "failed with an exit code that this script doesn't know" ;;
esac
exit 0
