#!/usr/bin/env bash
# Stop hook. It reminds the triage-loop nurse to walk the beads. A rule in
# skills/triage-loop/SKILL.md says the nurse re-reads skills/triage-loop/ROUND.md each round
# and walks every bead. The nurse skipped bead 0 in most rounds, because a rule in prose
# depends on memory. This hook is the enforcement point. See issue 224.
#
# Canonical copy: agent-standards/hooks/triage-loop-stop.sh. A consuming project symlinks it
# into .claude/hooks/ and registers it as a Stop hook. bin/install.sh does both, from
# templates/triage-loop.settings.json. Docs: docs/Topics/Triage-Loop-Stalls.md.
#
# The hook acts on two kinds of turn only: a turn that the /triage-loop command started, and
# a turn that /pr-patrol started. The /pr-patrol turn gets the timer check only. The rest of
# this header describes the /triage-loop turn. The hook reads transcript_path and finds the
# user message that began the current turn. That message must start with a <command-message> tag and hold <command-name>triage-loop</command-name>.
# The command name may carry a leading slash or a plugin prefix. Any other first message
# means the hook does nothing:
#
#   | Turn                                                    | Verdict            |
#   |---------------------------------------------------------|--------------------|
#   | Started by another skill or command                     | Pass               |
#   | A plain chat turn                                       | Pass               |
#   | A subagent (agent_id in the input, or a sidechain)      | Pass               |
#   | A session that never ran /triage-loop                   | Pass               |
#   | A worker heartbeat or handover, also after a triage run | Pass               |
#   | stop_hook_active is true (a repeat stop)                | Pass               |
#   | /triage-loop turn, last message is a bed table only     | Pass (heartbeat)   |
#   | /triage-loop turn, first line `Main CI: <sha> ...`,     | Pass               |
#   |   second line `Backlog: <counts> ...`, and last line    |                    |
#   |   `Beads walked: <beads>`                               |                    |
#   | /triage-loop or /pr-patrol turn, not in once mode, with | Block, once        |
#   |   no timer call (ScheduleWakeup, CronCreate, CronList,  |                    |
#   |   CronDelete, or the loop skill). See issue 349         |                    |
#   | /triage-loop turn, a bead 7, 7b, or 10 line that waits  | Block, once        |
#   |   on the user or asked the user                         |                    |
#   | /triage-loop turn, a line that says an item waits on a  | Block, once        |
#   |   decision, with fewer than two option lines under it   |                    |
#   | /triage-loop turn, a waiting-room entry that names no   | Block, once        |
#   |   blocking PR, no shared files, and no wait for a bed,  |                    |
#   |   or a line `no overlap test run yet`. See issue 352    |                    |
#   | /triage-loop turn, any other last message               | Block, once        |
#
# A worker heartbeat reaches the nurse as a new user message. That message starts its own
# turn, so the earlier /triage-loop message is not the start of that turn, and the hook
# passes it. A heartbeat turn that the command itself started ends in a bed table with none
# of the round report sections (Waiting room, The beads, Next round, Waiting on a human).
# That shape is exempt.
#
# The line checks read the last assistant message. Its first non-empty line must start with
# `Main CI:` and hold a head sha of at least 7 hex characters. This is the result of bead 5,
# and a recap request must never drop it. See issue 263. Its second non-empty line must start
# with `Backlog:` and hold some text after it. The text can say `not read`. This is the
# result of bead 1c. See issue 271. Its last non-empty line must start
# with `Beads walked:` and hold at least one digit, the number of a bead. Leading Markdown
# marks are fine on both. The input field last_assistant_message is the text when the harness
# sends it. The hook reads the transcript otherwise.
#
# The block reason tells the nurse to re-read skills/triage-loop/ROUND.md, walk the beads,
# and print the line. The hook never blocks twice in a row: stop_hook_active is true on the
# stop that follows a block, and the hook lets that one pass.
#
# It fails open on every fault: no jq, bad stdin, a missing or unreadable transcript, or any
# error in the checks. A Stop hook that blocks on its own fault can wedge a session.
#
# Cases the hook cannot see:
#   - A /triage-loop turn whose last message is a bed table in a round report that has none
#     of the section names above. The hook reads that as a heartbeat.
#   - A transcript that the harness has not flushed yet, with no last_assistant_message in
#     the input. The hook then reads the previous message of the turn.
#   - A line that names beads the nurse did not walk. The hook checks the line, not the walk.
#   - A turn that begins with a message of a different shape, such as a /triage-loop command
#     that arrives with the tag but not at the start of the message.
#
# Test table: hooks/triage-loop-stop.test.sh.
#
# stdin:  {"session_id":"...","transcript_path":"...","stop_hook_active":bool,...}
# stdout: {"decision":"block","reason":"..."} to hold the stop once, or nothing (exit 0).
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

INPUT=$(cat 2>/dev/null || true)
[ -n "$INPUT" ] || exit 0

# A repeat stop, or a subagent: let the turn end.
[ "$(printf '%s' "$INPUT" | jq -r '.stop_hook_active // false' 2>/dev/null)" = "false" ] || exit 0
[ -z "$(printf '%s' "$INPUT" | jq -r '.agent_id // empty' 2>/dev/null)" ] || exit 0

TRANSCRIPT=$(printf '%s' "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null) || exit 0
[ -n "$TRANSCRIPT" ] && [ -r "$TRANSCRIPT" ] || exit 0

# One read of the transcript. It finds the user message that began the current turn. A turn
# starter is a user entry outside a sidechain that is not a bare tool result. A meta entry
# counts only when it carries turnPosition, as a message from a peer session does. The skill
# body that a command injects is a meta entry with no turnPosition, so it does not count.
# jq prints {"cmd":bool,"text":"..."}: cmd says that the starter is a /triage-loop command,
# and text is the last assistant text after the starter.
# shellcheck disable=SC2016  # the $ names are jq variables
PROGRAM='
  def txt: if type == "string" then . else (map(select(.type == "text") | .text) | join("\n")) end;
  def toolonly: type == "array" and length > 0 and all(.[]; .type == "tool_result");
  [ .[] | select((.type == "user" or .type == "assistant") and .isSidechain != true) ] as $e
  | ([range(0; $e | length)] | map(select(
        $e[.] as $x | $x.type == "user"
        and ($x.message.content | toolonly | not)
        and (($x.isMeta != true) or ($x.turnPosition != null))
      )) | last) as $s
  | def timers: [ .message.content | if type == "array" then .[] else empty end
        | select(.type == "tool_use" and (
            (.name | IN("ScheduleWakeup", "CronCreate", "CronList", "CronDelete"))
            or (.name == "Skill" and ((.input.skill // "") | tostring | test("(^|:)loop$"))))) ] | length;
    def started($n): test("^\\s*<command-message>[^<]*</command-message>[\\s\\S]*<command-name>/?([A-Za-z0-9_-]+:)?" + $n + "</command-name>");
  if $s == null then {cmd: false, patrol: false, once: false, timer: 0, text: ""} else
      ($e[$s].message.content | txt) as $first
      | {cmd: ($first | started("triage-loop")),
         patrol: ($first | started("pr-patrol")),
         once: ($first | test("<command-args>[^<]*\\bonce\\b")),
         timer: ([$e[($s + 1):][] | select(.type == "assistant") | timers] | add // 0),
         text: ([$e[($s + 1):][] | select(.type == "assistant") | .message.content | txt | select(length > 0)] | last // "")}
    end
'
RESULT=$(jq -nR '[inputs | fromjson?] | '"$PROGRAM" "$TRANSCRIPT" 2>/dev/null) || exit 0
IS_NURSE=$(printf '%s' "$RESULT" | jq -r '.cmd' 2>/dev/null)
IS_PATROL=$(printf '%s' "$RESULT" | jq -r '.patrol' 2>/dev/null)
[ "$IS_NURSE" = "true" ] || [ "$IS_PATROL" = "true" ] || exit 0

# A loop turn that is not in once mode must arm or check its timer. A turn that makes no timer
# call lets the loop die with no wake-up. See issue 349. The check is a tool call in this
# turn: ScheduleWakeup, CronCreate, CronList, CronDelete, or the loop skill.
NO_TIMER=no
if [ "$(printf '%s' "$RESULT" | jq -r '.once' 2>/dev/null)" = "false" ] &&
    [ "$(printf '%s' "$RESULT" | jq -r '.timer' 2>/dev/null)" = "0" ]; then
    NO_TIMER=yes
fi
if [ "$IS_PATROL" = "true" ]; then
    if [ "$NO_TIMER" = "yes" ]; then
        PREASON='This turn ran /pr-patrol and made no timer call. A patrol with no timer ends when the turn ends. Before any other work, including a side task, arm the loop. Inside /loop, call ScheduleWakeup (or a one-shot CronCreate job, for a step over 1 hour) with the next back-off step and the prompt "/pr-patrol" and the same args. Outside /loop, invoke the loop skill with "/pr-patrol" and the args. See the Gate in skills/pr-patrol/SKILL.md. Then end the turn.'
        jq -cn --arg r "$PREASON" '{decision: "block", reason: $r}' 2>/dev/null || exit 0
    fi
    exit 0
fi

TEXT=$(printf '%s' "$INPUT" | jq -r '.last_assistant_message // empty' 2>/dev/null)
[ -n "$TEXT" ] || TEXT=$(printf '%s' "$RESULT" | jq -r '.text' 2>/dev/null) || exit 0
[ -n "$TEXT" ] || exit 0

# A heartbeat turn: a bed table and no round report section.
if printf '%s\n' "$TEXT" | grep -Eiq '^[[:space:]]*\|[[:space:]]*Bed[[:space:]]*\|' &&
    ! printf '%s\n' "$TEXT" | grep -Eiq '^[[:space:]#*_]*(Waiting room|The beads|Next round|Waiting on a human)'; then
    exit 0
fi

if [ "$NO_TIMER" = "yes" ]; then
    NREASON='This turn ran /triage-loop and made no timer call. A round with no timer ends the loop, and nothing wakes the session for the next round or for a side task. Arm the loop now, before any side task. Run CronList. If this skill has no job, or a dynamic /loop has no ScheduleWakeup this turn, start the timer at the interval that bead 13 picked, or at the base interval with /loop 6h /triage-loop. See "Arm the loop before a side task" in skills/triage-loop/ROUND.md. Then keep the report as it is, with "Beads walked: " as the last line.'
    jq -cn --arg r "$NREASON" '{decision: "block", reason: $r}' 2>/dev/null || exit 0
    exit 0
fi

# The line that the round report must end with, and the line that it must start with.
LAST=$(printf '%s\n' "$TEXT" | awk 'NF { l = $0 } END { print l }')
FIRST=$(printf '%s\n' "$TEXT" | awk 'NF { print; exit }')
SECOND=$(printf '%s\n' "$TEXT" | awk 'NF { c++; if (c == 2) { print; exit } }')
HAS_END=no HAS_START=no HAS_BACKLOG=no
printf '%s\n' "$LAST" | grep -Eq '^[[:space:]>*_]*Beads walked:.*[0-9]' && HAS_END=yes
printf '%s\n' "$FIRST" | grep -Eq '^[[:space:]>*_]*Main CI:.*[0-9a-fA-F]{7,}' && HAS_START=yes
printf '%s\n' "$SECOND" | grep -Eq '^[[:space:]>*_]*Backlog:[[:space:]*_]*[^[:space:]*_]' && HAS_BACKLOG=yes
# A bead 7, 7b, or 10 line that waits on the user. These beads act or name a machine event. A
# stale claim, a held PR, or an idle PR is never a question for the user. See ROUND.md, *Never
# ask about a stuck pull request*.
if printf '%s\n' "$TEXT" | grep -Eiq '^[[:space:]>*_-]*Bead (7|7b|10)[[:space:]]*[:.)-].*(waiting on (the user|a human)|waits on (the user|a human)|waiting for (the user|a human)|asked the user)'; then
    ASKED='This turn ran /triage-loop, and a bead 7, 7b, or 10 line says the round waits on the user or asked the user. Those beads never ask. A stale claim, a held PR, and an idle PR each have an action in skills/triage-loop/ROUND.md: release the claim, admit a worker, or hand the PR to /pr-patrol. A decision the nurse cannot make goes to a consult chip, and the round walks on. Re-read ROUND.md now, do the action, and print each bead line again, with the action taken or the single named event it waits on. End with "Beads walked: " and the bead numbers.'
    jq -cn --arg r "$ASKED" '{decision: "block", reason: $r}' 2>/dev/null || exit 0
    exit 0
fi


# A line that says an item waits on a decision must carry its options. The awk program reads
# each such line and the lines after it, up to the next Markdown heading or 8 lines. It needs
# at least two option lines in that window: list items, table rows, or "Option" lines. It
# prints the first line that fails. See issue 304.
BARE_DECISION=$(printf '%s\n' "$TEXT" | awk '
    function isopt(l) { return l ~ /^[[:space:]>]*([-*+][[:space:]]|[0-9]+[.)][[:space:]]|\||Option[[:space:]]+[A-Za-z0-9])/ && l !~ /^[[:space:]>]*\|[[:space:]:|-]*$/ }
    { line[NR] = $0 }
    END {
        for (i = 1; i <= NR; i++) {
            if (line[i] !~ /([Ww]ait(s|ing)?|[Aa]wait(s|ing)?|[Nn]eeds?|[Bb]locked)[[:space:]]+(on[[:space:]]+)?(a|an|the|your)?[[:space:]]*((human|owner|user)('"'"'s)?)?[[:space:]]*(decision|choice)/) continue
            if (line[i] ~ /[Nn]o[[:space:]]+(pending[[:space:]]+)?(decision|choice)/) continue
            c = 0
            for (j = i + 1; j <= NR && j <= i + 8; j++) {
                if (line[j] ~ /^[[:space:]]*#/) break
                if (isopt(line[j])) c++
            }
            if (c < 2) { print line[i]; exit }
        }
    }')
if [ -n "$BARE_DECISION" ] && [ "$HAS_END $HAS_START $HAS_BACKLOG" = "yes yes yes" ]; then
    DREASON='This turn ran /triage-loop, and the round report names a pending decision with no options under it. Follow "State a pending decision in place" in skills/triage-loop/SKILL.md, and re-read skills/triage-loop/ROUND.md, bead 12. Under each item that waits on a decision, state the decision in one sentence. List each option on its own line, with its cost and what it unblocks. Add a recommendation with a short reason, and a link to the issue. A link alone is not enough. Keep the first two lines and the "Beads walked: " last line. Then print the report again.'
    jq -cn --arg r "$DREASON" '{decision: "block", reason: $r}' 2>/dev/null || exit 0
    exit 0
fi

# Each waiting-room entry must carry the result of the overlap test: a blocking PR, the shared
# files, or a wait for a bed. The awk program reads the section that starts at a "Waiting room"
# line and ends at the next heading or the next report section. Each top-level list item or
# table row is one entry, with its indented lines. It prints the first entry that has none of
# the three, or the first line that says the test did not run. See issue 352.
WAITING_BAD=$(printf '%s\n' "$TEXT" | awk '
    function isitem(l) { return l ~ /^>?[[:space:]]?([-*+][[:space:]]|[0-9]+[.)][[:space:]]|\|)/ }
    function issep(l) { return l ~ /^[[:space:]>]*\|[[:space:]:|-]*$/ }
    function verdict(e,    t) {
        t = tolower(e)
        gsub(/https?:\/\/[^[:space:])>|]*/, "", t)
        if (t ~ /^[[:space:]>|*+-]*(nobody|none|no one|nothing|no patient|the waiting room is empty)/) return 1
        if (t ~ /(block(ed|ing|s)?|stack(ed)?|behind|overlaps?)[^|]*(pr[[:space:]]*#?[0-9]+|#[0-9]+|pulls\/[0-9]+)/) return 1
        if (t ~ /(^|[^a-z0-9])pr[[:space:]]*#?[0-9]+/ || t ~ /pulls\/[0-9]+/) return 1
        if (t ~ /[a-z0-9_.*-]+\/[a-z0-9_.*\/-]+/ || t ~ /[a-z0-9_-]+\.(md|sh|php|yml|yaml|json|go|js|ts|py|svg)([^a-z0-9]|$)/) return 1
        if (t ~ /(wait(s|ing)?|queued|next in line|no free)[^|]*bed/ || t ~ /no (free )?bed/) return 1
        return 0
    }
    function flush() { if (entry != "" && !verdict(entry) && bad == "") bad = entry; entry = "" }
    { line[NR] = $0 }
    END {
        in_wr = 0; entry = ""; bad = ""
        for (i = 1; i <= NR; i++) {
            l = line[i]
            if (l ~ /^[[:space:]>]*(#+[[:space:]]*)?([0-9]+[.)][[:space:]]*)?[*_]*[Ww]aiting room/) { flush(); in_wr = 1; continue }
            if (!in_wr) continue
            if (l ~ /^[[:space:]>]*#/ || l ~ /^[[:space:]>]*([0-9]+[.)][[:space:]]*)?[*_]*(Empty beds|The ward|Not fit for admission|Next round|The beads|Waiting on a human|Beads walked:)/) { flush(); in_wr = 0; continue }
            if (issep(l)) continue
            if (isitem(l)) {
                flush()
                if (l ~ /^[[:space:]>]*\|/ && issep(line[i + 1])) continue
                entry = l
            } else if (l ~ /^[[:space:]]*$/) {
                flush()
            } else if (entry != "") {
                entry = entry " " l
            }
        }
        flush()
        if (bad != "") { print substr(bad, 1, 160); exit }
        for (i = 1; i <= NR; i++) if (tolower(line[i]) ~ /(no overlap test (run|ran|yet)|overlap test (not|never|was not|has not|had not) (been )?(run|ran)|not tested for overlap)/) { print line[i]; exit }
    }')
if [ -n "$WAITING_BAD" ] && [ "$HAS_END $HAS_START $HAS_BACKLOG" = "yes yes yes" ]; then
    WREASON='This turn ran /triage-loop, and the waiting room holds an entry with no overlap result. Each entry must name the blocking PR, or name the shared files, or say it waits for a bed. The note "no overlap test run yet" is never a result. Re-read skills/triage-loop/ROUND.md, bead 4. Write the file set of each waiting patient, compare it with the taken set, and print the waiting room again with the result on each entry. Keep the first two lines and the "Beads walked: " last line.'
    jq -cn --arg r "$WREASON" '{decision: "block", reason: $r}' 2>/dev/null || exit 0
    exit 0
fi
[ -z "$BARE_DECISION" ] && [ -z "$WAITING_BAD" ] && [ "$HAS_END $HAS_START $HAS_BACKLOG" = "yes yes yes" ] && exit 0

REASON='This turn ran /triage-loop, and the round report lacks a required line. The first line must be "Main CI: <head sha of main> <CI state> <run link>", the result of bead 5. The second line must be "Backlog: <open> open, <n> no milestone, <n> blocked, <n> claimed, full read <time>", the result of bead 1c. The last line must be "Beads walked: " and the bead numbers you walked, such as "Beads walked: 0-13". Re-read skills/triage-loop/ROUND.md now, bead 0 first. Walk every bead in order, also when the ward looks quiet, and a request for a short recap never removes a bead line. Fix any bead you skipped. Then print both lines.'
jq -cn --arg r "$REASON" '{decision: "block", reason: $r}' 2>/dev/null || exit 0
exit 0
