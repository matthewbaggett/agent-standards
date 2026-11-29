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
#   | A direct `tea` or `fj` tracker write   | Forgejo-Scripts.md: use a script |
#   | A script call whose text fails the lint| Forgejo-Scripts.md: lint is forced |
#   | `git commit` with another step         | VCS.md: run the commit alone (363) |
#   | Any row above, as `vcs git <verb>`     | The vcs binary counts as the scripts |
#   | A bare `git commit`, `push`, `merge`,  | Controlled-Scripts.md: use the     |
#   | `rebase`, or a `git branch` write      | vcs-*.sh script instead (364)      |
#
# The last row has an off switch: AGENT_STANDARDS_BARE_GIT=allow in the settings `env` block.
# The read-only commands (status, log, diff, show, fetch) always pass.
#
# The Forgejo rows are the second layer behind the write scripts' own forced lint (issues 165
# and 240). A `curl` write is POST, PUT, PATCH, DELETE, or -d/--data/-F/-T/--json, and -G keeps
# -d a GET. A plain GET stays allowed. The hook sees only the Bash command text, so the `curl`,
# `fj`, and `tea` that a script runs inside its own file never reach it. A script call is a Bash
# command. Its inner calls are not.
#
# A direct `fj` or `tea` write to an issue or a pull request is refused, and the refusal names
# the script. The write is create, edit, close, comment, label, milestone, `times add`, merge,
# and a `tea api` write to /issues, /pulls, /comments, /labels, /milestones, or /times. Every
# read passes. So does each write that no script covers yet: `tea actions` and `fj actions`
# (a workflow dispatch), an upload to /assets, a reopen, a review (approve, reject, reply), a
# label or milestone delete or close, `times delete` and `times reset`, and a `tea api` write to
# anything else. The full list is in docs/Topics/VCS.md § Direct tea and fj writes. The hook
# finds a command word the way curl_write_to_forgejo does: it splits at each unquoted ; & | ( )
# and backtick, skips `sudo`, `env`, `time`, `do`, and the like, and looks inside `bash -c`,
# `eval`, and $(...). Prose that only names `fj pr create`, such as a commit message, an `echo`,
# or a heredoc body, is not a command word, so it passes.
#
# A call to a forgejo-issue.sh, forgejo-pr.sh, forgejo-comment.sh, forgejo-label.sh, or
# forgejo-milestone.sh script gets the lint that the script runs: tools/vale/lint-prose.sh, one
# run for each title, description, and --body-file. A finding refuses the call, as the script's
# exit 65 would. A body file that does not exist yet is the script's to lint. A `--body-file` of
# a comment verb (`comment`, and `forgejo-comment.sh edit`) that holds one exact claim line skips
# the lint. The test is `forgejo_is_claim_line` in tools/forgejo/vcs-lib.sh, called from the
# hook, so the shape cannot drift. A title and a body never skip.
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
# The prose check reads commit messages (`-m`, `-F`) and the text of the one tea command that
# still carries text and has no script: `tea pulls approve`, `reject`, and `reply` (`--comment`,
# `--description`, every quoted string, and any `$(cat <file>)`). It runs Vale with the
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

IFS= read -r -d '' INPUT 2>/dev/null || true
# One jq run reads both fields. The unit separator (0x1f) splits them.
FIELDS=$(printf '%s' "$INPUT" | jq -r '((.cwd // "") | tostring) + "\u001f" + ((.tool_input.command // "") | tostring)' 2>/dev/null) || exit 0
CWD=${FIELDS%%$'\x1f'*}
CMD=${FIELDS#*$'\x1f'}
[ -n "$CMD" ] || exit 0
[ -n "$CWD" ] && [ -d "$CWD" ] || CWD=$PWD

# Start-cost gate (issue 376). Every check below acts on a command word: gh, git, curl, tea, fj,
# a forgejo-*.sh script, or a vcs-*.sh script. The perl splitter strips quotes and a leading
# backslash from a word, so this gate strips them too before it looks for the name. It matches
# the name anywhere in the text, so it can only keep more commands than the checks need, never
# fewer. A command with none of the names passes with no further process. Each later check
# runs only when its own names appear.
STRIPPED=${CMD//[\"\'\\]/}
mentions() {  # $@ = glob patterns. True when the stripped command holds one of them.
    local p
    for p in "$@"; do
        # shellcheck disable=SC2254
        case $STRIPPED in *$p*) return 0 ;; esac
    done
    return 1
}
mentions gh git curl tea fj forgejo vcs || exit 0

# A linked worktree has a git dir that differs from the common git dir. In a worktree session,
# CLAUDE_PROJECT_DIR names the main checkout. That is the wrong tree to check. Use the
# worktree's own top level, and never CLAUDE_PROJECT_DIR.
# top_of prints the nearest ancestor of $1 that holds a .git entry. It is not `git rev-parse
# --show-toplevel`. A submodule keeps a relative core.worktree in its shared config. A linked
# worktree of that submodule resolves the path against its own git dir, and --show-toplevel then
# names the .git/modules directory, which holds no wiring. Every commit was refused for it.
top_of() {
    local d
    d=$(cd "$1" 2>/dev/null && pwd -P) || return 1
    while [ -n "$d" ] && [ "$d" != / ]; do
        [ -e "$d/.git" ] && { printf '%s\n' "$d"; return 0; }
        d=${d%/*}
    done
    return 1
}
worktree_top() {  # $1 = dir. Prints the top level when $1 is in a linked worktree.
    local gd cd
    gd=$(cd "$1" 2>/dev/null && cd "$(git rev-parse --git-dir 2>/dev/null)" 2>/dev/null && pwd -P) || return 1
    cd=$(cd "$1" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P) || return 1
    [ -n "$gd" ] && [ "$gd" != "$cd" ] || return 1
    top_of "$1"
}
PROJECT=""
need_project() {  # Set PROJECT on first use. It costs two git runs, so a plain command skips it.
    [ -n "$PROJECT" ] || PROJECT=$(worktree_top "$CWD") || PROJECT=${CLAUDE_PROJECT_DIR:-$CWD}
}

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

# grep matches line by line, so a command with a newline keeps grep. A one-line command uses the
# shell's own ERE match, which runs no process. Both read the same POSIX regex.
NL=$'\n'
has() {
    if [[ $CMD == *"$NL"* ]]; then
        printf '%s' "$CMD" | grep -Eq -- "$1"
    else
        [[ $CMD =~ $1 ]]
    fi
}

# --- the direct vcs binary counts as the scripts ----------------------------------
# The owner prefers `vcs <noun> <verb>` to the tools/forgejo/vcs-*.sh scripts. The two forms get
# the same checks. ORIG_CMD keeps the command as written. CMD gets each `vcs git <verb>` read as
# `git <verb>`, so the commit, push, force-push, --no-verify, branch, wiring, and chain checks
# below see a direct `vcs git commit` as they see vcs-commit.sh. Only bare_git_write reads
# ORIG_CMD, because a real `vcs git ...` call is the checked form, never a bare git write.
ORIG_CMD=$CMD
if mentions vcs && has "${B}(sudo[[:space:]]+)?([^[:space:];&|(\`]*/)?vcs[[:space:]]+git[[:space:]]"; then
    # The trailing x keeps the final newline of the command through $(...).
    NEWCMD=$(printf '%s' "$CMD" | perl -0777 -pe 's/(^|[;&|(`])(\s*(?:sudo\s+)?)(?:[^\s;&|(`]*\/)?vcs\s+git(\s)/$1$2git$3/gm'; printf x) && CMD=${NEWCMD%x}
fi

# --- fj (or tea), never gh ---------------------------------------------------------
if mentions gh && has "${B}(sudo[[:space:]]+)?gh[[:space:]]"; then
    deny "gh talks to the GitHub mirror. Forgejo (git.grey.ooo) is canonical: run the vcs binary directly, as vcs <noun> <verb> (vcs issue, vcs pr, vcs comment, vcs ci, and so on). VCS.md § Ground rules, and docs/Topics/Forgejo-Scripts.md."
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
# Shared by curl_write_to_forgejo and tracker_calls: split a command into simple commands.
# shellcheck disable=SC2016
PERL_SPLIT='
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
'

curl_write_to_forgejo() {
    perl -0777 -ne "$PERL_SPLIT"'
        our $ALL = $_;
        sub check {
            my ($s) = @_;
            for my $seg (segs($s)) {
                for my $in ($seg =~ /\$\(([^()]*)\)/g, $seg =~ /`([^`]*)`/g) { my $r = check($in); return $r if $r }
                my @raw = toks($seg); my @t = map { bare($_) } @raw;
                my $i = 0;
                while ($i < @t && ($t[$i] =~ /^(sudo|env|command|exec|time|nohup|xargs|builtin|nice|do|then|else|elif|if|while|until|!|\{)$/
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

if mentions curl && CURLW=$(curl_write_to_forgejo) && [ -n "$CURLW" ]; then
    case $CURLW in
        */comments*)   USE="vcs comment add|edit|delete" ;;
        */actions/secrets*) USE="vcs secret set|delete" ;;
        */api/packages/*) USE="vcs package upload (it scopes the owner, the type, and the file name, and lists old versions)" ;;
        */labels*)    USE="vcs label create|rename" ;;
        */milestones*) USE="vcs milestone create" ;;
        */times*)      USE="vcs time add" ;;
        */pulls*)      USE="vcs pr create|edit|merge|close" ;;
        */issues*)     USE="vcs issue create|edit" ;;
        *)             USE="the matching vcs command (vcs issue, vcs pr, vcs comment, vcs label, vcs milestone, or vcs time)" ;;
    esac
    deny "A direct curl write to git.grey.ooo skips the prose lint that the Forgejo scripts force. Use $USE instead. It lints the text, then sends it. A curl GET stays allowed. See docs/Topics/Forgejo-Scripts.md."
fi

# A forgejo script call that sets PATH in the same command. \`env -i` empties PATH, so it counts.
SCRIPT_RE='(tools/forgejo/[A-Za-z0-9_-]+|bin/vcs-[A-Za-z0-9_-]+|forgejo-[A-Za-z0-9_-]+)\.sh|(^|[;&|(`[:space:]/])vcs[[:space:]]+(git|pr|issue|comment|label|milestone|time|attach|package|secret|board|ci|workflow)([[:space:]]|$)'
if mentions forgejo vcs && has "$SCRIPT_RE" && has "(^|[^A-Za-z0-9_./-])PATH\+?=|(^|[;&|(\`[:space:]])env[[:space:]]+(-[a-zA-Z]*i|--ignore-environment)([[:space:]]|$)"; then
    deny "This command sets PATH in the same line as a vcs command or a Forgejo script. The tools find the prose linter by a path from their own folder, and a PATH override is the last way to swap in a fake tool. Run the command with no PATH change. If a tool is missing, fix the real PATH in your shell setup. See docs/Topics/Forgejo-Scripts.md."
fi

# --- a direct tea or fj tracker write, and the text of a script call ---------
# Issue 240. The scripts of tools/forgejo/ cover every write to an issue or a pull request. So a
# direct `tea` or `fj` write has no reason left, and it skips the forced lint. This function
# splits the command as curl_write_to_forgejo does, finds each command word, and prints one
# record for each thing it found. A record ends with the byte 0x1e. Its fields split at 0x1f:
#
#   deny  <what>  <use>         a direct tea or fj write, and the script that replaces it
#   lint                        a tea command that still carries text (a review comment)
#   text  <kind>  <value>       the text of a forgejo script call: title, desc, file, or cfile
#
# A `cfile` is a --body-file of a comment verb. Only a comment may be one exact claim line.
# A heredoc body is not a command, so the function drops it first. A command word is the first
# word after the prefixes `sudo`, `env`, `time`, and the like. The text of a `git commit -m`
# message or an `echo` argument is never a command word, so naming `fj pr create` in prose is safe.
# shellcheck disable=SC2016
tracker_calls() {
    perl -0777 -ne "$PERL_SPLIT"'
        our @out;
        sub rec { push @out, join("\x1f", @_) . "\x1e" }
        sub deny { rec("deny", @_) }

        # The first non-flag word of a list. A flag in $skip takes the word after it.
        sub verb_of {
            my ($skip, @a) = @_;
            while (@a) {
                my $x = shift @a;
                if ($x =~ /^-/) { shift @a if $x !~ /=/ && $x =~ $skip; next }
                return ($x, @a);
            }
            return ();
        }

        sub tea {
            my @a = @_;
            shift @a while @a && $a[0] =~ /^-/;
            my $ent = shift @a; return unless defined $ent;
            my $skip = qr/^(?:-r|--repo|-R|--remote|-l|--login|-o|--output)$/;
            if ($ent eq "api") { return tea_api(@a) }
            my ($v, @rest) = verb_of($skip, @a);
            $v = "" unless defined $v;
            my $w = "tea $ent $v"; $w =~ s/ $//;
            if ($ent =~ /^(?:issues?|i)$/) {
                deny($w, "vcs issue create <title> --body-file <file>") if $v =~ /^(?:create|c)$/;
                deny($w, "vcs issue edit <n> [--title <title>] [--milestone <title|none>] [--body-file <file>] [--add-label <a,b>] [--rm-label <a,b>]") if $v =~ /^(?:edit|e)$/;
                deny($w, "vcs issue edit <n> --state closed") if $v eq "close";
            }
            elsif ($ent =~ /^(?:pulls?|pr)$/) {
                deny($w, "vcs pr create <title> --head <branch> --body-file <file> [--draft]") if $v =~ /^(?:create|c)$/;
                deny($w, "vcs pr edit <n> [--title <title>] [--body-file <file>], vcs pr ready <n>, or vcs pr draft <n>") if $v =~ /^(?:edit|e)$/;
                deny($w, "vcs pr close <n>") if $v eq "close";
                deny($w, "vcs pr merge <n> [--method <m>] [--delete-branch]") if $v =~ /^(?:merge|m)$/;
                rec("lint") if $v =~ /^(?:approve|lgtm|a|reject|reply|review)$/;
            }
            elsif ($ent =~ /^(?:comments?|c)$/) {
                return if $v eq "" || $v =~ /^(?:list|ls)$/;
                deny($w, "vcs comment edit <comment-id> --body-file <file>") if $v =~ /^(?:edit|e)$/;
                deny($w, "vcs comment delete <comment-id>") if $v =~ /^(?:delete|rm)$/;
                deny($w, "vcs comment add <n> --body-file <file> (it works for an issue and for a pull request)");
            }
            elsif ($ent =~ /^labels?$/) {
                deny($w, "vcs label create <name> <color> [--desc <text>]") if $v =~ /^(?:create|c)$/;
                deny($w, "vcs label rename <id> <name>") if $v eq "update";
            }
            elsif ($ent =~ /^(?:milestones?|ms)$/) {
                deny($w, "vcs milestone create <title> [--due <date>] [--desc <text>]") if $v =~ /^(?:create|c)$/;
                if ($v =~ /^(?:issues|i)$/) {
                    my ($v2) = verb_of($skip, @rest);
                    deny("$w $v2", "vcs issue edit <n> --milestone <title|none>") if defined $v2 && $v2 =~ /^(?:add|a|remove|r)$/;
                }
            }
            elsif ($ent =~ /^(?:times?|t)$/) {
                deny($w, "vcs time add <n> <duration>") if $v =~ /^(?:add|a)$/;
            }
        }

        # tea api: a GET passes. A write to an issue, a pull request, a comment, a label, a
        # milestone, or a time entry is refused. An upload (assets), a workflow dispatch, and a
        # write to anything else stay allowed.
        sub tea_api {
            my @a = @_; my ($method, $body, $ep) = ("", 0, undef);
            while (@a) {
                my $x = shift @a;
                if ($x =~ /^--(?:method)=(.*)$/ || $x =~ /^-X(.+)$/) { $method = $1; next }
                if ($x =~ /^(?:--method|-X)$/) { $method = shift(@a) // ""; next }
                if ($x =~ /^--(?:field|Field|data)=/ || $x =~ /^-[fFd]./) { $body = 1; next }
                if ($x =~ /^(?:--field|--Field|--data|-f|-F|-d)$/) { $body = 1; shift @a; next }
                if ($x =~ /^(?:--header|-H|--output|-o|--login|-l|--repo|-r|--remote|-R)$/) { shift @a; next }
                next if $x =~ /^-/;
                $ep = $x unless defined $ep;
            }
            $method = uc($method || ($body ? "POST" : "GET"));
            return unless $method =~ /^(?:POST|PUT|PATCH|DELETE)$/ && defined $ep;
            return if $ep =~ m{/(?:assets|attachments)(?:[/?]|$)} || $ep =~ m{/actions/workflows/[^/]+/dispatches};
            my $u;
            if    ($ep =~ m{/actions/secrets(?:[/?]|$)}) { $u = "vcs secret set or vcs secret delete (the value comes from a file, stdin, or the environment, never from an argument)" }
            elsif ($ep =~ m{/comments(?:[/?]|$)})   { $u ="vcs comment add, vcs comment edit, or vcs comment delete" }
            elsif ($ep =~ m{/labels(?:[/?]|$)})     { $u = "vcs label create or vcs label rename (a label of the repo), or vcs issue edit --add-label (a label on an issue)" }
            elsif ($ep =~ m{/milestones(?:[/?]|$)}) { $u = "vcs milestone create, or vcs issue edit --milestone" }
            elsif ($ep =~ m{/times(?:[/?]|$)})      { $u = "vcs time add" }
            elsif ($ep =~ m{/pulls(?:[/?]|$)})      { $u = "vcs pr create, edit, ready, draft, merge, or close" }
            elsif ($ep =~ m{/issues(?:[/?]|$)})     { $u = "vcs issue create or vcs issue edit" }
            deny("tea api -X $method $ep", $u) if defined $u;
        }

        sub fj {
            my @a = @_;
            my $gskip = qr/^(?:-H|--host|-C|--cwd|-R|--remote|--style)$/;
            my ($grp, @r) = verb_of($gskip, @a);
            return unless defined $grp;
            my ($v, @rest) = verb_of($gskip, @r);
            $v = "" unless defined $v;
            my $w = "fj $grp $v"; $w =~ s/ $//;
            my %sub = map { $_ => 1 } grep { !/^-/ } @rest;
            if ($grp eq "issue") {
                deny($w, "vcs issue create <title> --body-file <file>") if $v eq "create";
                deny($w, "vcs comment add <n> --body-file <file>") if $v eq "comment";
                deny($w, "vcs issue edit <n> --state closed") if $v eq "close";
                if ($v eq "edit") {
                    deny("$w comment", "vcs comment edit <comment-id> --body-file <file>") if $sub{comment};
                    deny("$w labels", "vcs issue edit <n> --add-label <a,b> --rm-label <a,b>") if $sub{labels};
                    deny($w, "vcs issue edit <n> [--title <title>] [--body-file <file>]");
                }
            }
            elsif ($grp eq "pr") {
                deny($w, "vcs pr create <title> --head <branch> --body-file <file> [--draft]") if $v eq "create";
                deny($w, "vcs comment add <n> --body-file <file>") if $v eq "comment";
                deny($w, "vcs pr close <n>") if $v eq "close";
                deny($w, "vcs pr merge <n> [--method <m>] [--delete-branch]") if $v eq "merge";
                if ($v eq "edit") {
                    deny("$w comment", "vcs comment edit <comment-id> --body-file <file>") if $sub{comment};
                    deny("$w labels", "vcs issue edit <n> --add-label <a,b> --rm-label <a,b> (a pull request takes labels as an issue does)") if $sub{labels};
                    deny($w, "vcs pr edit <n> [--title <title>] [--body-file <file>]");
                }
            }
            elsif ($grp eq "repo" && $v eq "labels") {
                deny("$w create", "vcs label create <name> <color> [--desc <text>]") if $sub{create};
                deny("$w edit", "vcs label rename <id> <name>") if $sub{edit};
            }
        }

        # The text of a forgejo script call. It names the same texts the script lints.
        sub script {
            my ($name, @t) = @_;
            my ($sc) = $name =~ /^(?:forgejo|vcs)-(\w+)\.sh$/;
            my ($v, @rest) = verb_of(qr/^$/, @t); return unless defined $v;
            texts($sc, $v, @rest);
        }

        # The direct vcs binary: vcs <noun> <verb> [args]. It maps to the script it replaces, so
        # the same texts get the same lint. Read verbs (list, view, status, ci) record nothing.
        sub vcs {
            my @a = @_;
            my $gskip = qr/^(?:-C|--cwd|-R|--repo|--remote|-H|--host)$/;
            my ($noun, @r) = verb_of($gskip, @a); return unless defined $noun;
            my ($v, @rest) = verb_of($gskip, @r); return unless defined $v;
            if    ($noun =~ /^(?:issue|pr|label|milestone)$/) { texts($noun, $v, @rest) }
            elsif ($noun eq "comment" && $v =~ /^(?:add|edit)$/) { texts("comment", "edit", @rest) }
        }

        sub texts {
            my ($sc, $v, @rest) = @_;
            my $texty =($sc =~ /^(?:issue|pr)$/ && $v =~ /^(?:create|edit|comment)$/)
                     || ($sc eq "comment" && $v eq "edit")
                     || ($sc =~ /^(?:label|milestone)$/ && $v eq "create");
            return unless $texty;
            my $comment = ($sc =~ /^(?:issue|pr)$/ && $v eq "comment") || $sc eq "comment";
            my $valued = qr/^--(?:body-file|title|desc|base|head|repo|milestone|due|method|add|rm|add-label|rm-label|state)$/;
            my $pos = 0;
            while (@rest) {
                my $x = shift @rest; my $val;
                if ($x =~ /^--(body-file|title|desc|body)=(.*)$/s) { ($x, $val) = ("--$1", $2) }
                elsif ($x =~ /^--(?:body-file|title|desc|body)$/) { $val = shift(@rest) }
                elsif ($x =~ $valued) { shift @rest; next }
                elsif ($x =~ /^-/) { next }
                else {
                    # The first positional word of a create is the title, except a label name.
                    rec("text", $sc eq "pr" ? "ptitle" : "title", $x) if $pos++ == 0 && $v eq "create" && $sc =~ /^(?:issue|pr|milestone)$/;
                    next;
                }
                next unless defined $val;
                rec("text", $sc eq "pr" ? "ptitle" : "title", $val) if $x eq "--title";
                rec("text", "desc", $val) if $x eq "--desc";
                rec("text", $comment ? "cfile" : "file", $val) if $x eq "--body-file";
                rec("text", "ibody", $val) if $x eq "--body";
            }
        }

        sub check {
            my ($s) = @_;
            for my $seg (segs($s)) {
                for my $in ($seg =~ /\$\(([^()]*)\)/g, $seg =~ /`([^`]*)`/g) { check($in) }
                my @raw = toks($seg); my @t = map { bare($_) } @raw;
                my $i = 0;
                while ($i < @t && ($t[$i] =~ /^(sudo|env|command|exec|time|nohup|xargs|builtin|nice|do|then|else|elif|if|while|until|!|\{)$/
                        || $t[$i] =~ /^-/ || $t[$i] =~ /=/ || $t[$i] eq "{}")) { $i++ }
                next if $i >= @t;
                my $base = $t[$i]; $base =~ s{.*/}{};
                if ($base =~ /^(sh|bash|zsh|dash|ksh|eval)$/) {
                    # `bash <script> args` runs a forgejo script. Anything else is `-c <text>`.
                    my $k = $i + 1; $k++ while $k <= $#t && $t[$k] =~ /^-/;
                    if ($k <= $#t && $base ne "eval" && $t[$k] =~ m{(?:^|/)((?:forgejo|vcs)-\w+\.sh)$}) {
                        script($1, @t[$k + 1 .. $#t]); next;
                    }
                    for my $j ($i + 1 .. $#raw) {
                        my $r = $raw[$j]; $r =~ s/^(["\x27])(.*)\1$/$2/s;
                        check($r);
                    }
                    next;
                }
                if    ($base eq "tea") { tea(@t[$i + 1 .. $#t]) }
                elsif ($base eq "fj")  { fj(@t[$i + 1 .. $#t]) }
                elsif ($base eq "vcs") { vcs(@t[$i + 1 .. $#t]) }
                elsif ($base =~ /^(?:forgejo|vcs)-\w+\.sh$/) { script($base, @t[$i + 1 .. $#t]) }
            }
        }

        # A heredoc body is text, not commands. Drop it before the split.
        my (@keep, $tag);
        for my $line (split /\n/, $_, -1) {
            if (defined $tag) { undef $tag if $line =~ /^\s*\Q$tag\E\s*$/; next }
            push @keep, $line;
            $tag = $2 if $line =~ /(?<!<)<<(?!<)-?\s*(["\x27]?)([A-Za-z_]\w*)\1/;
        }
        check(join("\n", @keep));
        print @out;
    ' <<<"$CMD"
}

# --- a commit runs alone ----------------------------------------------------
# Issue 363. A command that holds `git commit` (or vcs-commit.sh) and any other step is refused.
# A `&&` chain can skip the commit and still run a later `;` step, such as a push. The agent
# then reads the tail of the output and misses the failure. The command splits as in
# curl_write_to_forgejo, after the heredoc bodies, the `$(...)` substitutions, and the redirects
# such as `2>&1` leave the text. A `git commit` with a `-m "..."` message is one segment, because
# the quotes keep the message whole. This prints the word `chain` when the commit shares the
# command with another step.
# shellcheck disable=SC2016
commit_chain() {
    perl -0777 -ne "$PERL_SPLIT"'
        my (@keep, $tag);
        for my $line (split /\n/, $_, -1) {
            if (defined $tag) { undef $tag if $line =~ /^\s*\Q$tag\E\s*$/; next }
            push @keep, $line;
            $tag = $2 if $line =~ /(?<!<)<<(?!<)-?\s*(["\x27]?)([A-Za-z_]\w*)\1/;
        }
        my $text = join("\n", @keep);
        $text =~ s/\$\([^()]*\)//g;
        $text =~ s/\d*[<>]&\d*-?//g;
        $text =~ s/&>>?//g;
        my ($commit, $steps) = (0, 0);
        for my $seg (segs($text)) {
            next if $seg =~ /^\s*$/;
            $steps++;
            my @t = map { bare($_) } toks($seg);
            my $i = 0;
            while ($i < @t && ($t[$i] =~ /^(sudo|env|command|exec|time|nohup|builtin|nice)$/
                    || $t[$i] =~ /^-/ || $t[$i] =~ /=/)) { $i++ }
            next if $i >= @t;
            my $base = $t[$i]; $base =~ s{.*/}{};
            if ($base eq "git") {
                my $k = $i + 1;
                while ($k < @t && $t[$k] =~ /^-/) { $k += ($t[$k] =~ /^-[Cc]$/ ? 2 : 1) }
                $commit = 1 if $k < @t && $t[$k] eq "commit";
            }
            elsif ($base eq "vcs-commit.sh") { $commit = 1 }
        }
        print "chain\n" if $commit && $steps > 1;
    ' <<<"$CMD"
}

if mentions git vcs-commit.sh && [ "$(commit_chain)" = chain ]; then
    deny "A commit must run alone. This command holds \`git commit\` (or \`vcs git commit\`, or vcs-commit.sh) together with another step. A chain can skip the commit and still run a later step, such as a push. Run the commit as its own Bash call, read its full exit status and output, then run the next step in a new call. A \`tail\` of the output is not a read of the result. VCS.md § Run the commit alone."
fi

# --- a write command of git goes through its checked script ------------------
# Issue 364. A bare `git commit`, `git push`, `git merge`, `git rebase`, a `git branch` that
# writes, `git switch -c`, or `git checkout -b` skips the checks that tools/forgejo/vcs-*.sh run
# and the full result they print. The refusal names the script that replaces the command. The
# read-only commands (status, log, diff, show, fetch, and a `git branch` that only lists) stay
# open. The script runs `git` inside its own file, so the call never reaches this check. This
# splits the command as commit_chain does. It looks inside `bash -c`, `eval`, and $(...) too. It
# prints the word for the script: commit, push, merge, rebase, or branch.
# AGENT_STANDARDS_BARE_GIT=allow in the settings `env` block turns the refusal off on purpose.
# shellcheck disable=SC2016
bare_git_write() {
    perl -0777 -ne "$PERL_SPLIT"'
        sub check {
            my ($s) = @_;
            for my $seg (segs($s)) {
                for my $in ($seg =~ /\$\(([^()]*)\)/g, $seg =~ /`([^`]*)`/g) { my $r = check($in); return $r if $r }
                my @raw = toks($seg); my @t = map { bare($_) } @raw;
                my $i = 0;
                while ($i < @t && ($t[$i] =~ /^(sudo|env|command|exec|time|nohup|xargs|builtin|nice|do|then|else|elif|if|while|until|!|\{)$/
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
                next unless $base eq "git";
                my $k = $i + 1;
                while ($k < @t && $t[$k] =~ /^-/) { $k += ($t[$k] =~ /^-[Cc]$/ ? 2 : 1) }
                next unless $k < @t;
                my $sub = $t[$k]; my @a = @t[$k + 1 .. $#t];
                return $sub if $sub =~ /^(commit|push|merge|rebase)$/;
                if ($sub eq "switch") { return "branch" if grep { /^(-c|-C|--create|--force-create)$/ || /^--(create|force-create)=/ } @a }
                if ($sub eq "checkout") { return "branch" if grep { /^(-b|-B)$/ } @a }
                if ($sub eq "branch") {
                    return "branch" if grep { /^(-[dDmMcCu]+|--delete|--move|--copy|--set-upstream-to|--set-upstream|--unset-upstream|-f|--force|--edit-description|--track|--no-track)(=.*)?$/ } @a;
                    next if grep { /^(-l|--list|-a|--all|-r|--remotes|-v|-vv|--verbose|--show-current|--contains|--no-contains|--merged|--no-merged|--points-at|--sort|--format|--column|--no-column|--omit-empty)(=.*)?$/ } @a;
                    return "branch" if grep { !/^-/ } @a;
                }
            }
            return "";
        }
        my (@keep, $tag);
        for my $line (split /\n/, $_, -1) {
            if (defined $tag) { undef $tag if $line =~ /^\s*\Q$tag\E\s*$/; next }
            push @keep, $line;
            $tag = $2 if $line =~ /(?<!<)<<(?!<)-?\s*(["\x27]?)([A-Za-z_]\w*)\1/;
        }
        my $found = check(join("\n", @keep)); print "$found\n" if $found;
    ' <<<"$ORIG_CMD"
}

# --- no force-push, no hook bypass -----------------------------------------
if mentions git && { has "${GIT}push${REST}[[:space:]](--force|--force-with-lease|--force-if-includes|-[a-zA-Z]*f[a-zA-Z]*)([[:space:]=]|$)" \
    || has "${GIT}push${REST}[[:space:]]\+[^[:space:]]+"; }; then
    deny "Force-push is off the table in both modes. Update the PR with new commits on top. To fix a conflict, merge origin/main and push. VCS.md § Working agreement mode."
fi
if mentions git && { has "${GIT}(commit|push|merge|rebase|am)${REST}[[:space:]]--no-verify" \
    || has "${GIT}commit${REST}[[:space:]]-[a-zA-Z]*n[a-zA-Z]*([[:space:]]|$)"; }; then
    deny "--no-verify skips the git hooks, which run the same steps as CI. Fix what the hook reports. VCS.md § Before you commit."
fi

# A bare write command of git. The two refusals above name the force flag and the bypass flag
# first, because those say more than "use the script".
if [ "${AGENT_STANDARDS_BARE_GIT:-deny}" != allow ] && mentions git && BARE=$(bare_git_write) && [ -n "$BARE" ]; then
    case $BARE in
        commit) USE="vcs git [-C <dir>] commit <git commit arguments>. It checks the branch, the message, and the wiring, then commits" ;;
        push)   USE="vcs git [-C <dir>] push [<git push arguments>]. It refuses a force-push, checks the wiring, then pushes" ;;
        merge)  USE="vcs git [-C <dir>] merge <git merge arguments>. It refuses a merge on main, checks the message, then merges" ;;
        rebase) USE="vcs git [-C <dir>] rebase <git rebase arguments>. It refuses a rebase of a pushed branch, then rebases" ;;
        *)      USE="vcs git [-C <dir>] branch create|switch|rename|delete|list. It checks the branch name, then runs the git command" ;;
    esac
    deny "A bare git $BARE skips the checks of the vcs binary and the full result it prints. Use $USE. Read-only git commands (status, log, diff, show, fetch) stay open. See docs/Topics/Controlled-Scripts.md. To turn this refusal off on purpose, set AGENT_STANDARDS_BARE_GIT=allow in the settings env block."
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
    need_project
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
DIR=""
if mentions git; then
    if [[ $CMD != *"$NL"* ]]; then
        # shellcheck disable=SC1003
        [[ $CMD =~ git[[:space:]]+-C[[:space:]]+[\"\']?([^\"\'[:space:]]+) ]] && DIR=${BASH_REMATCH[1]}
    else
        DIR=$(perl -ne 'print "$1\n" if /git\s+-C\s+["\x27]?([^"\x27\s]+)/' <<<"$CMD" | head -1)
    fi
fi
case $DIR in "") DIR=$CWD ;; /*) ;; *) DIR="$CWD/$DIR" ;; esac

if [ "${AGENT_STANDARDS_WIRING_GUARD:-on}" != off ] && mentions git && has "${GIT}(commit|push)([[:space:]]|$)"; then
    need_project
    wiring_of() { if [ -f "$1/.claude/agent-standards/hooks/check-wiring.sh" ]; then printf "%s" "$1/.claude/agent-standards/hooks/check-wiring.sh"; elif [ ! -e "$1/.claude/agent-standards" ] && [ -f "$1/bin/install.sh" ] && [ -f "$1/hooks/check-wiring.sh" ]; then printf "%s" "$1/hooks/check-wiring.sh"; fi; }
    TREE=$(top_of "$DIR" || true)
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
if mentions git && has "${GIT}commit([[:space:]]|$)"; then
    need_project
    BRANCH=$(git -C "$DIR" symbolic-ref --quiet --short HEAD 2>/dev/null || true)
    if [ "$BRANCH" = main ] || [ "$BRANCH" = master ]; then
        deny "This commit would land on $BRANCH. Work on a <type>/<short-description> branch: git switch -c feature/<desc> main. VCS.md § Branching."
    fi
    if [ -n "$BRANCH" ] && [ -x "$PROJECT/scripts/lint-branch-name.sh" ]; then
        if ! out=$("$PROJECT/scripts/lint-branch-name.sh" "$BRANCH" 2>&1); then
            deny "$out
Rename the branch first: vcs git branch rename <type>/<short-description>. It checks the new name, then renames. VCS.md § Branching."
        fi
    fi
    collect '-m|--message' '-F|--file'
    check_message "commit message"
fi

# --- tea and fj: refuse a tracker write, lint what text is left -------------
# Issue 240. See tracker_calls above for what it finds. A refusal names the script. Every read
# passes, and so does each write that no script covers yet: the list is in docs/Topics/VCS.md.
DENY_WHAT="" DENY_USE="" LINT_TEA=0 TEXTS=()
while IFS= read -r -d $'\x1e' rec; do
    kind=${rec%%$'\x1f'*}
    rest=${rec#*$'\x1f'}
    case $kind in
        deny)
            [ -n "$DENY_WHAT" ] || { DENY_WHAT=${rest%%$'\x1f'*}; DENY_USE=${rest#*$'\x1f'}; } ;;
        lint) LINT_TEA=1 ;;
        text) TEXTS+=("$rest") ;;
    esac
done < <(mentions tea fj forgejo vcs && tracker_calls)

if [ -n "$DENY_WHAT" ]; then
    deny "A direct \`$DENY_WHAT\` writes to the tracker without the prose lint that the Forgejo scripts force. Use $DENY_USE instead. It lints the text, then sends it. A read stays allowed. See docs/Topics/Forgejo-Scripts.md and docs/Topics/VCS.md § Direct tea and fj writes."
fi

# A tea command that still carries text and has no script (a review comment): the old text lint.
if [ "$LINT_TEA" = 1 ]; then
    collect '-t|--title|-d|--description|--body|--comment' '--body-file'
    perl -0777 -ne '
        while (/"((?:[^"\\]|\\.)*)"|\x27([^\x27]*)\x27/g) { print((defined $1 ? $1 : $2), "\n\n"); }' <<<"$CMD" >>"$MSG"
    check_message "Forgejo text"
fi

# The text of a forgejo script call gets the lint that the script runs: tools/vale/lint-prose.sh,
# one run for each text. A file that does not exist yet (the same command writes it) is for the
# script to lint. The claim line check is the library's own function, so the shape cannot drift.
if [ "${#TEXTS[@]}" -gt 0 ]; then
    # A body that the same command writes (a heredoc, printf, or stdin) is not a file yet, so the
    # file read below skips it. The command text holds it, so check that too.
    if printf '%s' "$CMD" | grep -Eiq -- "$TRAILER_RE"; then
        deny "The Forgejo script call carries an AI-attribution line (Co-Authored-By: Claude, Generated with Claude Code, or similar). The user's rules forbid it, and they override the platform default. Remove it."
    fi
    need_project
    AS_DIR=""
    for d in "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || printf '%s' "$0")")/.." \
             "$PROJECT/.claude/agent-standards" "$PROJECT"; do
        [ -x "$d/tools/vale/lint-prose.sh" ] && { AS_DIR=$d; break; }
    done
    is_claim_line() {  # $1 = file
        [ -n "$AS_DIR" ] && [ -f "$AS_DIR/tools/forgejo/vcs-lib.sh" ] || return 1
        bash -c '. "$1" && forgejo_is_claim_line "$2"' _ "$AS_DIR/tools/forgejo/vcs-lib.sh" "$1" 2>/dev/null
    }
    lint_script_text() {  # $1 = file, $2 = what the text is. The attribution check, then the script's own lint.
        if grep -Eiq -- "$TRAILER_RE" "$1"; then
            deny "The Forgejo script text carries an AI-attribution line (Co-Authored-By: Claude, Generated with Claude Code, or similar). The user's rules forbid it, and they override the platform default. Remove it."
        fi
        [ -n "$AS_DIR" ] && [ -f "$PROJECT/.vale.ini" ] || return 0
        command -v vale >/dev/null 2>&1 || return 0
        local rc=0 out
        out=$(cd "$PROJECT" && "$AS_DIR/tools/vale/lint-prose.sh" "$1" 2>&1) || rc=$?
        if [ "$rc" = 1 ]; then
            deny "The $2 of this Forgejo script call breaks the prose lint. The script would exit 65 and send nothing. Rewrite the $2, then run the command again:
In the $2:
$out"
        fi
    }
    for item in "${TEXTS[@]}"; do
        tkind=${item%%$'\x1f'*}
        tval=${item#*$'\x1f'}
        case $tkind in
            file | cfile)
                case $tval in
                    \$* | '' | -) continue ;;
                    /*) ;;
                    *) tval="$CWD/$tval" ;;
                esac
                [ -f "$tval" ] || continue
                if [ "$tkind" = cfile ] && is_claim_line "$tval"; then continue; fi
                case $tkind in cfile) tname=comment ;; *) tname=body ;; esac
                lint_script_text "$tval" "$tname" ;;
            *)
                MSG=$(mktemp "${TMPDIR:-/tmp}/vcs-guard.XXXXXX") || exit 0
                case $tkind in
                    ptitle)
                        # A leading draft marker is not prose (issue 406). The script drops it too.
                        printf '%s\n' "$tval" | perl -pe 's/^\s*(?:WIP:|\[WIP\])\s*//i' >"$MSG"
                        tname=title ;;
                    desc) printf '%s\n' "$tval" >"$MSG"; tname=description ;;
                    ibody) printf '%s\n' "$tval" >"$MSG"; tname=body ;;
                    *) printf '%s\n' "$tval" >"$MSG"; tname=title ;;
                esac
                lint_script_text "$MSG" "$tname"
                rm -f "$MSG"
                MSG="" ;;
        esac
    done
fi

exit 0
