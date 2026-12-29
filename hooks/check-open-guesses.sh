#!/usr/bin/env bash
# Stop hook. A session sometimes states a guess, or says that it did not check a fact, and no
# later message settles it. This hook reads the recent transcript, finds each open guess, and
# holds the stop once so the session confirms it, rules it out, or says why it cannot.
# See issue 761. Docs: docs/Topics/Open-Guesses.md.
#
# Canonical copy: agent-standards/hooks/check-open-guesses.sh. A consuming project symlinks it
# into .claude/hooks/ and registers it as a Stop hook.
#
# It differs from check-named-work.sh. That hook reads the last message only, for work that is
# left to do. This one reads many messages, for claims that are not yet facts.
#
# Window: the assistant messages after the last block from this hook, at most 40 of them. So the
# hook flags each guess one time only, and it keeps no state file.
#
# A guess is settled when a later sentence confirms or rules out, and shares two content words
# with it. A sentence that says why the session cannot check is never a guess.
#
# The hook calls no model. It runs one tail and one jq. It blocks one time for each turn. It
# fails open on every fault. A subagent stop and a coordinator session pass.
#
# Test table: hooks/check-open-guesses.test.sh.
#
# stdin:  {"transcript_path":"...","stop_hook_active":bool,"last_assistant_message":"..."}
# stdout: {"decision":"block","reason":"..."} to hold the stop once, or nothing (exit 0).
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

INPUT=$(cat 2>/dev/null || true)
[ -n "$INPUT" ] || exit 0
[ "${AGENT_STANDARDS_COORDINATOR:-0}" != 1 ] || exit 0
[ "$(printf '%s' "$INPUT" | jq -r '.stop_hook_active // false' 2>/dev/null)" = "false" ] || exit 0
[ -z "$(printf '%s' "$INPUT" | jq -r '.agent_id // empty' 2>/dev/null)" ] || exit 0

TRANSCRIPT=$(printf '%s' "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)
LAST=$(printf '%s' "$INPUT" | jq -r '.last_assistant_message // empty' 2>/dev/null)
[ -r "$TRANSCRIPT" ] || TRANSCRIPT=/dev/null

# The jq program. The text is single-quoted, so each apostrophe in a pattern is written as \u0027.
# shellcheck disable=SC2016  # the $ names are jq variables
PROGRAM='
def text: .message.content
  | if type == "string" then . elif type == "array" then map(select(.type? == "text") | .text) | join("\n") else "" end;

def hedge: "\\b(probably|presumably|likely|i think|i suspect|i believe|i assume|i am assuming|assumed|assuming|this assumes|my (best )?guess|not sure|unsure|unclear (why|whether|if)|(may|might|could) be (what|why|the|a|an|because)|suggests that|appears to|seems to|should (fix|work|solve)|unconfirmed|unverified|untested|unchecked|(haven\u0027t|have not|didn\u0027t|did not) (yet )?(verif|check|confirm|test|trace|reproduc|measur|look|opened|rul|read|see)[a-z]*|(not|never) (yet )?(been )?(verified|checked|confirmed|tested|reproduced|measured|ruled out))\\b";

def cannot: "\\b(can\u0027t|cannot|can not|couldn\u0027t|could not|no way to)\\b.*\\b(because|without|since|until|as)\\b|\\b(because|since|without)\\b.*\\b(can\u0027t|cannot|can not|couldn\u0027t|could not)\\b";

# A statement about the user, a decision for the user, or a phrase that only looks like a guess.
def other: "\\byou (haven\u0027t|have not|didn\u0027t|did not)\\b|needs? (a |your )?decision|your (call|decision)|up to you|you (decide|choose)|likely (reply|to ask)";

def settle: "\\b(confirmed|confirms|verified|verifies|ruled out|rules out|i (have |\u0027ve )?checked|checked and|turns out|turned out|measured|reproduced|proved|proven|was wrong|the cause (is|was)|tests? (pass|passes|passed|show|shows|showed))\\b";

def stop: ["the","and","that","this","with","for","from","was","were","has","have","had","not","yet","but","its","are","been","being","will","would","should","could","might","may","can","cannot","because","since","probably","likely","think","suspect","believe","assume","assumed","assuming","guess","sure","unsure","unclear","seems","appears","suggests","confirmed","unconfirmed","verified","unverified","checked","unchecked","tested","untested","ruled","out","one","thing","which","what","why","when","then","than","also","only","just","into","onto","they","them","their","there","here","did","didn","haven","some","any","all","now","still","cause","caused"];

def words: [ascii_downcase | scan("[a-z0-9_]{3,}") | select(. as $w | stop | index($w) | not) | .[0:5]] | unique;

# One entry for each sentence. Fenced blocks, quoted lines, and quoted spans are not the voice of
# the session, so the hook drops them.
def sentences:
  gsub("\u2019"; "\u0027")
  | reduce split("\n")[] as $l ({fence: false, out: []};
      if ($l | test("^\\s*```")) then .fence |= not
      elif .fence or ($l | test("^\\s*>")) then .
      else .out += [$l] end)
  | .out[] | splits("(?<=[.!?])[ \t]+")
  | gsub("^[ \t|*#-]+|[ \t|]+$"; "")
  | select(length >= 12);

def bare: ascii_downcase | gsub("`[^`]*`|\"[^\"]*\""; " ");

[inputs | fromjson?] as $rows
| ([$rows | to_entries[] | select(.value.type == "user" and .value.isMeta == true)
    | select(.value | text | startswith("Stop hook feedback") and contains("[open-guesses]")) | .key] | last // -1) as $mark
| [$rows[($mark + 1):][] | select(.type == "assistant" and .isSidechain != true) | text | select(length > 0)] as $seen
| (if $last != "" and ([$seen[-3:][] | contains($last)] | any | not) then $seen + [$last] else $seen end)[-40:]
| [.[] | sentences] as $all
| [range(0; $all | length) as $i
    | $all[$i] as $s | ($s | bare) as $b
    | select(($b | test(hedge)) and ($s | endswith("?") | not) and ($b | test(cannot) | not) and ($b | test(other) | not))
    | ($s | words) as $w
    | select([$all[($i + 1):][]
        | (bare) as $t
        | select((($t | test(settle)) and ($t | test(hedge) | not)) or ($t | test(cannot)))
        | words as $v
        | select(($w - ($w - $v) | length) >= ([2, ($w | length)] | min))] | length == 0)
    | $s[0:180]]
| reduce .[] as $s ([]; if index($s) then . else . + [$s] end)
| .[-6:][]
'

FOUND=$(tail -c 3000000 "$TRANSCRIPT" 2>/dev/null | jq -nRr --arg last "$LAST" "$PROGRAM" 2>/dev/null) || exit 0
[ -n "$FOUND" ] || exit 0

LIST=""
while IFS= read -r line; do LIST="$LIST
- $line"; done <<<"$FOUND"
REASON="[open-guesses] This session states these as guesses or as unchecked, and no later message settles them:${LIST}

For each one, confirm it, rule it out, or say why you cannot. Run a command or read a file where that settles it. Name the evidence. Name each item again in your answer. Ask the user nothing. If an item is already settled, say so in one line."
jq -cn --arg r "$REASON" '{decision: "block", reason: $r}' 2>/dev/null || exit 0
exit 0
