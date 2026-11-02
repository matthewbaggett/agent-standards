#!/usr/bin/env bash
# Keep each CI pipeline doc true. See docs/Topics/CI-Pipelines.md.
#
# A workflow `.github/workflows/<name>.yml` has a doc in one of two places:
#   docs/ci/<name>.md      one file for this workflow
#   docs/CI-Pipelines.md   one file for every workflow of the project
#
# Modes:
#   diff [<base> [<head>]]   Fail when the change touches a workflow and touches no doc for it.
#                            Base defaults to origin/main, head to HEAD. With no argument and
#                            input on stdin, read the changed file names from stdin.
#   drift [<root>]           Compare each doc with its workflow. Print one line for each pair
#                            that drifted: <workflow><TAB><doc><TAB><reason>. Root defaults to
#                            the git root of the current directory. A consuming project runs
#                            this script as bin/check-pipeline-docs.sh, a link the installer makes.
#
# A drift reason is one of: "no doc", "doc does not name the workflow file", "doc lacks job
# `<id>`", or "doc names a workflow file that does not exist".
#
# Exit 0 = nothing to report. 1 = the change check or the drift check found a problem.
# Exit 64 = usage error.

set -euo pipefail

mode=${1:-}
[ "$#" -gt 0 ] && shift

doc_candidates() { # <workflow base name>
  printf 'docs/ci/%s.md\ndocs/CI-Pipelines.md\n' "$1"
}

wf_name() { # <path> -> base name without the extension
  local b=${1##*/}
  printf '%s' "${b%.*}"
}

is_workflow() {
  case $1 in
    .github/workflows/*.yml | .github/workflows/*.yaml) return 0 ;;
    *) return 1 ;;
  esac
}

mode_diff() {
  local files
  if [ "$#" -eq 0 ] && [ ! -t 0 ]; then
    files=$(cat)
  else
    files=$(git diff --name-only "${1:-origin/main}...${2:-HEAD}")
  fi
  local bad=0 wf name cand ok
  while IFS= read -r wf; do
    is_workflow "$wf" || continue
    name=$(wf_name "$wf")
    ok=0
    while IFS= read -r cand; do
      if grep -qxF "$cand" <<<"$files"; then ok=1; fi
    done < <(doc_candidates "$name")
    if [ "$ok" -eq 0 ]; then
      echo "check-pipeline-docs: $wf changed, and no doc for it changed. Change docs/ci/$name.md or docs/CI-Pipelines.md in the same pull request."
      bad=1
    fi
  done <<<"$files"
  [ "$bad" -eq 0 ] && echo "check-pipeline-docs: every changed workflow has a changed doc."
  return "$bad"
}

job_ids() { # <workflow file> -> one job id for each line
  awk '
    /^jobs:[[:space:]]*$/ { in_jobs = 1; next }
    in_jobs && /^[^[:space:]#]/ { in_jobs = 0 }
    in_jobs && /^  [A-Za-z0-9_-]+:[[:space:]]*(#.*)?$/ { id = $1; sub(/:$/, "", id); print id }
  ' "$1"
}

mode_drift() {
  local root=${1:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}
  cd "$root"
  local bad=0 wf name doc cand id ref
  shopt -s nullglob
  for wf in .github/workflows/*.yml .github/workflows/*.yaml; do
    name=$(wf_name "$wf")
    doc=""
    while IFS= read -r cand; do
      if [ -z "$doc" ] && [ -f "$cand" ]; then doc=$cand; fi
    done < <(doc_candidates "$name")
    if [ -z "$doc" ]; then
      printf '%s\t%s\t%s\n' "$wf" "-" "no doc"
      bad=1
      continue
    fi
    if ! grep -qF "$wf" "$doc"; then
      printf '%s\t%s\t%s\n' "$wf" "$doc" "doc does not name the workflow file"
      bad=1
      continue
    fi
    while IFS= read -r id; do
      [ -n "$id" ] || continue
      if ! grep -qF "\`$id\`" "$doc"; then
        printf '%s\t%s\t%s\n' "$wf" "$doc" "doc lacks job \`$id\`"
        bad=1
      fi
    done < <(job_ids "$wf")
  done
  # A per-workflow doc that names a workflow file which is gone.
  for doc in docs/ci/*.md docs/CI-Pipelines.md; do
    [ -f "$doc" ] || continue
    while IFS= read -r ref; do
      [ -n "$ref" ] || continue
      if [ ! -f "$ref" ]; then
        printf '%s\t%s\t%s\n' "$ref" "$doc" "doc names a workflow file that does not exist"
        bad=1
      fi
    done < <(grep -oE '\.github/workflows/[A-Za-z0-9_.-]+\.ya?ml' "$doc" | sort -u)
  done
  [ "$bad" -eq 0 ] && echo "check-pipeline-docs: no workflow doc drifted." >&2
  return "$bad"
}

case $mode in
  diff) mode_diff "$@" ;;
  drift) mode_drift "$@" ;;
  *)
    echo "usage: scripts/check-pipeline-docs.sh diff [<base> [<head>]] | drift [<root>]" >&2
    exit 64
    ;;
esac
