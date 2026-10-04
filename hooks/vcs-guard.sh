#!/usr/bin/env bash
# PreToolUse hook (Bash). It enforces the VCS and language rules in CLAUDE.md and
# docs/Topics/VCS.md before the command runs, in every permission mode, auto mode included.
#
# Canonical copy: agent-standards/hooks/vcs-guard.sh. A consuming project symlinks it into
# .claude/hooks/ and registers it in .claude/settings.json. See README.md § Version control
# guard hook, and templates/vcs-guard.settings.json for the fragment to merge.
#
# A `permissions.deny` pattern only matches the start of a command, so
# `git -C agent push --force` or `cd x && gh pr view` slips past it. This hook
# reads the whole command text instead. It refuses:
#
#   | Rule                                   | Source                         |
#   |----------------------------------------|--------------------------------|
#   | `gh`, anywhere in the command          | VCS.md: use fj, never gh       |
#   | `git push --force` / `-f` / `+refspec` | VCS.md: never force-push       |
#   | `--no-verify` (and `git commit -n`)    | VCS.md: no hook bypass         |
#   | `git commit` on `main` or `master`     | VCS.md: work on a branch       |
#   | `git commit` on a nonconforming branch | scripts/lint-branch-name.sh    |
#   | An AI-attribution trailer or line      | VCS.md: no AI attribution      |
#   | ASD-STE100 words, semicolons, dashes   | ASD-STE100.md, via Vale        |
#   | A `curl` write to git.grey.ooo         | Forgejo-Scripts.md: use a script |
#   | A forgejo script call that sets PATH   | Forgejo-Scripts.md: lint is forced |
#
# The two Forgejo rows are the second layer behind the write scripts' own forced lint (issue
# 165). A `curl` write is POST, PUT, PATCH, DELETE, or -d/--data/-F/-T/--json, and -G keeps -d
# a GET. A plain GET stays allowed. The hook sees only the Bash command text, so the curl a
# script runs inside its own file never reaches it. A direct `tea` or `fj` write still passes,
# with its text linted. A later change refuses it, after PRs 183 and 185 merge.
#
# Two checks read files from the consuming project, at $CLAUDE_PROJECT_DIR:
#
#   | File                        | When the project has no such file         |
#   |-----------------------------|-------------------------------------------|
#   | scripts/lint-branch-name.sh | Skip the branch-name check. main still    |
#   |                             | refuses                                   |
#   | .vale.ini                   | Skip the prose check. The attribution     |
#   |                             | check still runs                          |
#
# The prose check reads commit messages (`-m`, `-F`), tea bodies (`--title`,
# `--description`, and any `$(cat <file>)`), and fj text (every quoted string,
# `--body-file`, and any `$(cat <file>)`). It runs Vale with the
# project's .vale.ini, filtered to the ASD-STE100 style plus Microsoft.Dashes.
# The other Microsoft and Readability rules stay out on purpose: measured
# against the last 12 commits on Someones.Computer main, they refused 11. A
# grade-level score means nothing on a one-line subject. The docs lint in CI
# still runs all of them on docs/**.
#
# Fails open: no jq, unparseable input, no Vale. A guard that wedges every
# Bash call is worse than no guard.
#
# Test table: hooks/vcs-guard.test.sh.
#
# stdin:  {"tool_name":"Bash","tool_input":{"command":"..."},"cwd":"...",...}
# stdout: a PreToolUse "deny" decision with the reason, or nothing (exit 0).
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

INPUT=$(cat 2>/dev/null || true)
CMD=$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null) || exit 0
[ -n "$CMD" ] || exit 0
CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)
[ -n "$CWD" ] && [ -d "$CWD" ] || CWD=$PWD

# A linked worktree has a git dir that differs from the common git dir. In a worktree session,
# CLAUDE_PROJECT_DIR names the main checkout. That is the wrong tree to check. Use the
# worktree's own top level, and never CLAUDE_PROJECT_DIR.
worktree_top() {  # $1 = dir. Prints the top level when $1 is in a linked worktree.
    local gd cd
    gd=$(cd "$1" 2>/dev/null && cd "$(git rev-parse --git-dir 2>/dev/null)" 2>/dev/null && pwd -P) || return 1
    cd=$(cd "$1" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P) || return 1
    [ -n "$gd" ] && [ "$gd" != "$cd" ] || return 1
    git -C "$1" rev-parse --show-toplevel 2>/dev/null
}
PROJECT=$(worktree_top "$CWD") || PROJECT=${CLAUDE_PROJECT_DIR:-$CWD}

deny() {
    jq -cn --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse",
        permissionDecision: "deny", permissionDecisionReason: $r}}'
    exit 0
}

# A command boundary: start of a line, or after ; & | ( or a backtick.
B='(^|[;&|(`])[[:space:]]*'
# `git` plus any global options before the subcommand.
GIT='git([[:space:]]+-[Cc][[:space:]]+[^[:space:]]+|[[:space:]]+--[a-z-]+(=[^[:space:]]+)?)*[[:space:]]+'
# The rest of one simple command.
REST='[^;&|]*'

has() { printf '%s' "$CMD" | grep -Eq -- "$1"; }

# --- fj (or tea), never gh ---------------------------------------------------------
if has "${B}(sudo[[:space:]]+)?gh[[:space:]]"; then
    deny "gh talks to the GitHub mirror. Forgejo (git.grey.ooo) is canonical: use fj (fj pr, fj issue, fj repo labels), or tea where fj has no command (tea api, tea actions runs logs, tea times). VCS.md § Ground rules."
fi

# --- the Forgejo write scripts are the one way to write to the tracker -------
# The scripts in tools/forgejo/forgejo-*.sh force the ASD-STE100 lint on every title, body, and
# comment before they send it. This guard is the second layer behind that lint. It closes two
# ways round it. It sees only the command text of the Bash call. A `curl` that runs inside a
# script file is not a Bash command, so the scripts' own curl fallback never reaches this check.
#
# 1. A direct `curl` write aimed at git.grey.ooo. A plain GET stays allowed.
# 2. A call to a forgejo script whose command line sets PATH. The scripts find the linter by a
#    path from their own folder. A PATH override could still put a fake `vale`, `curl`, `fj`, or
#    `tea` ahead of the real one.
#
# What the guard cannot see: a curl URL built in a variable set in an earlier Bash call, a curl
# `-K` config file that names the host, and a script that another script writes and runs.

# Prints the first curl write to git.grey.ooo, or nothing. It splits the command at every
# unquoted ; & | ( ) and backtick, then reads the curl words. It looks inside `bash -c`,
# `eval`, and $(...) too. A command that runs `curl` with -G sends its -d data as a query, so
# that stays a GET.
curl_write_to_forgejo() {
    perl -0777 -ne '
        our $ALL = $_;
        sub segs {
            my ($s) = @_; my (@o, $cur, $q, $esc); $cur = ""; $q = ""; $esc = 0;
            for my $c (split //, $s) {
                if ($esc) { $cur .= $c; $esc = 0; next }
                if ($c eq "\\" && $q ne "\x27") { $cur .= $c; $esc = 1; next }
                if ($q) { $cur .= $c; $q = "" if $c eq $q; next }
                if ($c eq q(") || $c eq "\x27") { $q = $c; $cur .= $c; next }
                if ($c =~ /[;&|()`\n]/) { push @o, $cur; $cur = ""; next }
                $cur .= $c;
            }
            push @o, $cur; return @o;
        }
        sub toks {
            my @t = $_[0] =~ /((?:"(?:[^"\\]|\\.)*"|\x27[^\x27]*\x27|\\.|[^\s"\x27\\])+)/g;
            return @t;
        }
        sub bare { my $t = shift; $t =~ s/^\\//; $t =~ s/["\x27]//g; return $t }
        sub check {
            my ($s) = @_;
            for my $seg (segs($s)) {
                for my $in ($seg =~ /\$\(([^()]*)\)/g, $seg =~ /`([^`]*)`/g) { my $r = check($in); return $r if $r }
                my @raw = toks($seg); my @t = map { bare($_) } @raw;
                my $i = 0;
                while ($i < @t && ($t[$i] =~ /^(sudo|env|command|exec|time|nohup|xargs|builtin|nice)$/
                        || $t[$i] =~ /^-/ || $t[$i] =~ /=/ || $t[$i] eq "{}")) { $i++ }
                next if $i >= @t;
                my $base = $t[$i]; $base =~ s{.*/}{};
                if ($base =~ /^(sh|bash|zsh|dash|ksh|eval)$/) {
                    for my $j ($i + 1 .. $#raw) {
                        my $r = $raw[$j]; $r =~ s/^(["\x27])(.*)\1$/$2/s;
                        my $got = check($r); return $got if $got;
                    }
                    next;
                }
                next unless $base =~ /^curl(\.exe)?$/;
                my ($write, $data, $get) = (0, 0, 0);
                for my $k ($i + 1 .. $#t) {
                    my $a = $t[$k]; my $n = $k < $#t ? $t[$k + 1] : "";
                    if ($a =~ /^--request=(.+)$/ || $a =~ /^-[a-zA-Z]*X(.+)$/) {
                        $write = 1 if $1 =~ /^(POST|PUT|PATCH|DELETE)$/i;
                    }
                    elsif ($a =~ /^(?:--request|-[a-zA-Z]*X)$/) {
                        $write = 1 if $n =~ /^(POST|PUT|PATCH|DELETE)$/i;
                    }
                    elsif ($a =~ /^(?:--get$|-[a-zA-Z]*G)/) { $get = 1 }
                    elsif ($a =~ /^--(?:data(?:-[a-z]+)*)(?:=|$)/ || $a =~ /^-[a-zA-Z]*d/) { $data = 1 }
                    elsif ($a =~ /^--(?:form(?:-string)?|upload-file|json)(?:=|$)/ || $a =~ /^-[a-zA-Z]*[FT]/) { $write = 1 }
                }
                $write = 1 if $data && !$get;
                next unless $write;
                next unless $seg =~ /git\.grey\.ooo/i || ($seg =~ /\$/ && $ALL =~ /git\.grey\.ooo/i);
                return $seg;
            }
            return "";
        }
        my $found = check($_); print "$found\n" if $found;
    ' <<<"$CMD"
}

if CURLW=$(curl_write_to_forgejo) && [ -n "$CURLW" ]; then
    case $CURLW in
        */comments*)   USE="tools/forgejo/forgejo-comment.sh" ;;
        */labels*)     USE="tools/forgejo/forgejo-label.sh" ;;
        */milestones*) USE="tools/forgejo/forgejo-milestone.sh" ;;
        */times*)      USE="tools/forgejo/forgejo-time.sh" ;;
        */pulls*)      USE="tools/forgejo/forgejo-pr.sh" ;;
        */issues*)     USE="tools/forgejo/forgejo-issue.sh" ;;
        *)             USE="tools/forgejo/forgejo-*.sh (forgejo-issue.sh, forgejo-pr.sh, forgejo-comment.sh, forgejo-label.sh, forgejo-milestone.sh, forgejo-time.sh)" ;;
    esac
    deny "A direct curl write to git.grey.ooo skips the prose lint that the Forgejo scripts force. Use $USE instead. It lints the text, then sends it. A curl GET stays allowed. See docs/Topics/Forgejo-Scripts.md."
fi

# A forgejo script call that sets PATH in the same command. \`env -i` empties PATH, so it counts.
SCRIPT_RE='(tools/forgejo/[A-Za-z0-9_-]+|forgejo-[A-Za-z0-9_-]+)\.sh'
if has "$SCRIPT_RE" && has "(^|[^A-Za-z0-9_./-])PATH\+?=|(^|[;&|(\`[:space:]])env[[:space:]]+(-[a-zA-Z]*i|--ignore-environment)([[:space:]]|$)"; then
    deny "This command sets PATH in the same line as a Forgejo script. The scripts find the prose linter by a path from their own folder, and a PATH override is the last way to swap in a fake tool. Run the script with no PATH change. If a tool is missing, fix the real PATH in your shell setup. See docs/Topics/Forgejo-Scripts.md."
fi

# --- no force-push, no hook bypass -----------------------------------------
if has "${GIT}push${REST}[[:space:]](--force|--force-with-lease|--force-if-includes|-[a-zA-Z]*f[a-zA-Z]*)([[:space:]=]|$)" \
    || has "${GIT}push${REST}[[:space:]]\+[^[:space:]]+"; then
    deny "Force-push is off the table in both modes. Update the PR with new commits on top. To fix a conflict, merge origin/main and push. VCS.md § Working agreement mode."
fi
if has "${GIT}(commit|push|merge|rebase|am)${REST}[[:space:]]--no-verify" \
    || has "${GIT}commit${REST}[[:space:]]-[a-zA-Z]*n[a-zA-Z]*([[:space:]]|$)"; then
    deny "--no-verify skips the git hooks, which run the same steps as CI. Fix what the hook reports. VCS.md § Before you commit."
fi

# --- helpers for the message checks ----------------------------------------
TRAILER_RE='Co-Authored-By:.*(Claude|Anthropic)|noreply@anthropic\.com|Generated with \[?Claude|🤖'

# Quoted values of the given flags: -m "x", --title='y', -d 'z'.
quoted_args() {
    FLAGS="$1" perl -0777 -ne '
        my $f = $ENV{FLAGS};
        while (/(?:^|\s)(?:$f)(?:=|\s+)(?:"((?:[^"\\]|\\.)*)"|\x27([^\x27]*)\x27)/g) {
            print((defined $1 ? $1 : $2), "\n\n");
        }' <<<"$CMD"
}

# Files named as $(cat <f>) or $(< <f>), plus the value of the given flags.
file_args() {
    FLAGS="$1" perl -0777 -ne '
        my $f = $ENV{FLAGS};
        print "$1\n" while /\$\(\s*(?:cat\s+|<\s*)["\x27]?([^"\x27)\s]+)/g;
        if ($f ne "") {
            print "$1\n" while /(?:^|\s)(?:$f)(?:=|\s+)["\x27]?([^"\x27\s;&|]+)/g;
        }' <<<"$CMD"
}

# Collects every message body into one scratch .md file. Vale reads only the
# extensions .vale.ini names, and a .txt passes with no check at all.
MSG=""
trap '[ -n "$MSG" ] && rm -f "$MSG"' EXIT
collect() {  # $1 = flags carrying inline text, $2 = flags carrying a file path
    MSG=$(mktemp "${TMPDIR:-/tmp}/vcs-guard.XXXXXX") || exit 0
    mv "$MSG" "$MSG.md" && MSG="$MSG.md"
    quoted_args "$1" >>"$MSG"
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        case $f in /*) ;; *) f="$CWD/$f" ;; esac
        [ -f "$f" ] && { cat "$f"; printf '\n\n'; } >>"$MSG"
    done < <(file_args "$2")
}

check_message() {  # $1 = what the text is for, in the deny reason
    if grep -Eiq -- "$TRAILER_RE" "$MSG" || printf '%s' "$CMD" | grep -Eiq -- "$TRAILER_RE"; then
        deny "The $1 carries an AI-attribution line (Co-Authored-By: Claude, Generated with Claude Code, or similar). The user's rules forbid it, and they override the platform default. Remove it."
    fi
    [ -s "$MSG" ] || return 0
    command -v vale >/dev/null 2>&1 || return 0
    [ -f "$PROJECT/.vale.ini" ] || return 0
    local found
    found=$(cd "$PROJECT" && vale --config .vale.ini --output=line \
        --filter='.Name matches "^ASD-STE100\\." or .Name == "Microsoft.Dashes"' \
        "$MSG" 2>/dev/null | sed 's|^[^:]*:|line |')
    if [ -n "$found" ]; then
        deny "The $1 breaks ASD-STE100 (CLAUDE.md § Documentation style). Rewrite it, then run the command again:
$found"
    fi
}

# --- the wiring must hold before a commit or a push -------------------------
# check-wiring.sh --ci lists a broken submodule, a dangling symlink, a missing import or quality
# gate, and any difference from bin/install.sh's install (a stale copy, a missing settings
# entry, a submodule bump with no install run since). A warning at session start is easy to read
# past. A refusal here is not. It fails open when the project has no such script. Set
# AGENT_STANDARDS_WIRING_GUARD=off in the settings `env` block to turn it off on purpose.
#
# It checks the tree the command acts on: the `git -C` target, else the hook's own cwd. That's
# the tree CI checks when the commit becomes a pull request. A background worker in an isolated
# worktree runs with its own cwd, but $CLAUDE_PROJECT_DIR can still name the session's project
# (observed: the nurse's worktree, then the main checkout). Reading that one checked the wrong
# tree, so an install run in the worker's own tree fixed nothing. $CLAUDE_PROJECT_DIR is the
# fallback, for a tree with no check-wiring.sh of its own. A linked worktree never takes that
# fallback, because there $CLAUDE_PROJECT_DIR names the main checkout. The refusal names the
# directory it checked.
DIR=$(perl -ne 'print "$1\n" if /git\s+-C\s+["\x27]?([^"\x27\s]+)/' <<<"$CMD" | head -1)
case $DIR in "") DIR=$CWD ;; /*) ;; *) DIR="$CWD/$DIR" ;; esac

if [ "${AGENT_STANDARDS_WIRING_GUARD:-on}" != off ] && has "${GIT}(commit|push)([[:space:]]|$)"; then
    wiring_of() { if [ -f "$1/.claude/agent-standards/hooks/check-wiring.sh" ]; then printf "%s" "$1/.claude/agent-standards/hooks/check-wiring.sh"; elif [ ! -e "$1/.claude/agent-standards" ] && [ -f "$1/bin/install.sh" ] && [ -f "$1/hooks/check-wiring.sh" ]; then printf "%s" "$1/hooks/check-wiring.sh"; fi; }
    TREE=$(git -C "$DIR" rev-parse --show-toplevel 2>/dev/null || true)
    WHICH="the checkout this command runs in"
    # A linked worktree never falls back to the project directory. That names the main checkout.
    if { [ -z "$TREE" ] || [ -z "$(wiring_of "$TREE")" ]; } && ! worktree_top "${TREE:-$DIR}" >/dev/null; then
        TREE=$PROJECT
        WHICH="the project directory (CLAUDE_PROJECT_DIR), because the checkout this command runs in has no check-wiring.sh"
    fi
    WIRING=$(wiring_of "$TREE")
    if [ -n "$WIRING" ] && [ -f "$WIRING" ] && ! out=$(cd "$TREE" && CLAUDE_PROJECT_DIR="$TREE" bash "$WIRING" --ci 2>&1); then
        deny "$out
Checked: $TREE ($WHICH).
Fix the wiring in that directory first: run $TREE/.claude/agent-standards/bin/install.sh, read what it changed, and commit .claude/ with any submodule bump. If the message names a missing import or quality gate, fix the root CLAUDE.md instead. A hook refusal is a stop, so quote this message and that directory in your report. README.md § Session-start wiring check."
    fi
fi

# --- git commit ------------------------------------------------------------
if has "${GIT}commit([[:space:]]|$)"; then
    BRANCH=$(git -C "$DIR" symbolic-ref --quiet --short HEAD 2>/dev/null || true)
    if [ "$BRANCH" = main ] || [ "$BRANCH" = master ]; then
        deny "This commit would land on $BRANCH. Work on a <type>/<short-description> branch: git switch -c feature/<desc> main. VCS.md § Branching."
    fi
    if [ -n "$BRANCH" ] && [ -x "$PROJECT/scripts/lint-branch-name.sh" ]; then
        if ! out=$("$PROJECT/scripts/lint-branch-name.sh" "$BRANCH" 2>&1); then
            deny "$out"
        fi
    fi
    collect '-m|--message' '-F|--file'
    check_message "commit message"
fi

# --- tea writes: PRs, issues, comments -------------------------------------
# LATER, NOT YET (issue 165, plan decision 3): refuse a direct `tea` or `fj` tracker write here and
# in the fj block below, and name the matching tools/forgejo/forgejo-*.sh script. That refusal
# waits until PRs 183 and 185 (skills and docs moved onto the scripts) merge. Until then, a
# direct write passes this guard and gets the text lint below.
if has "${B}tea([[:space:]]+--?[a-z-]+([[:space:]=][^[:space:]-][^[:space:]]*)?)*[[:space:]]+((pulls?|pr|issues?|i)[[:space:]]+(create|c|edit|e)|comments?[[:space:]]+(add|create|c)|comment)([[:space:]]|$)"; then
    collect '-t|--title|-d|--description|--body' ''
    check_message "Forgejo text"
fi

# --- fj writes: PRs, issues, comments --------------------------------------
# fj takes the title and the comment as positional arguments. So this check reads every quoted
# string in the command, plus --body-file and any $(cat <file>).
FJ_OPTS='([[:space:]]+(-[HC]|--(host|cwd|style))[[:space:]]+[^[:space:]]+|[[:space:]]+--[a-z-]+)*'
if has "${B}fj${FJ_OPTS}[[:space:]]+((pr|issue)[[:space:]]+(create|comment|close)|(pr|issue)[[:space:]]+edit[[:space:]]+([^[:space:]]+[[:space:]]+)?(title|body|comment))([[:space:]]|$)"; then
    collect '--body' '--body-file'
    perl -0777 -ne '
        while (/"((?:[^"\\]|\\.)*)"|\x27([^\x27]*)\x27/g) { print((defined $1 ? $1 : $2), "\n\n"); }' <<<"$CMD" >>"$MSG"
    check_message "Forgejo text"
fi

exit 0
