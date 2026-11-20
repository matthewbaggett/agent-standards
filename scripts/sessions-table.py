#!/usr/bin/env python3
"""Format the sessions table of the /dev-session tick.

The MCP session tools can't run from a shell. The skill reads the sessions and the live status
of each pull request, then writes one JSON file. This script checks that file and prints the
table. It reads no network and no session.

Usage: scripts/sessions-table.py [FILE]      FILE defaults to standard input.
       scripts/sessions-table.py --help

Input (see scripts/sessions-table.sample.json):

  now        ISO 8601 time of the read, UTC.
  load       {"one_minute": <number>, "cores": <number>} from `uptime`.
  sessions   A list. One entry for each session, archived ones included. Fields:
    id            The `local_...` id.
    title         The session title.
    name          The short name. Optional.
    state         running | idle | needs-user | waiting. Or archived, which drops the row.
    doing         One line from the last report. The script cuts it to 100 characters.
    last_activity ISO 8601 time of the last activity.
    cause         you | classifier | tablet | host load | CI | PR | another session | none
    detail        The one-line detail of the cause. Required unless the cause is none.
    question      The exact question. Required when the cause is you.
    pr            {"number": <n>, "head": "<sha7>", "ci": "success|pending|failure"}, read live.
                  Required when the cause is CI or PR. A green claim needs a head sha.
    script_offered true when the session gave the user a ready-to-run script for its blocked
                  step (a git or permission step). Default false.
    nudged        true when the clearinghouse sent this session a nudge and no new report came.

Exit 0: the table printed. Exit 1: the input broke a rule (each error on STDERR). Exit 2: usage.
"""
import json
import re
import sys
from datetime import datetime, timezone

CAUSES = ["you", "classifier", "tablet", "host load", "CI", "PR", "another session", "none"]
STATES = ["running", "idle", "needs-user", "waiting", "archived"]
CI_WORDS = ["success", "pending", "failure"]
DOING_MAX = 100
SHA_RE = re.compile(r"^[0-9a-f]{7}$")
ID_RE = re.compile(r"^local_[0-9a-f-]+$")


def parse_time(text, label, errors):
    try:
        value = datetime.fromisoformat(str(text).replace("Z", "+00:00"))
    except ValueError:
        errors.append(f"{label}: not an ISO 8601 time: {text!r}")
        return None
    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)
    return value


def since(seconds):
    seconds = max(0, int(seconds))
    if seconds < 90:
        return f"{seconds}s"
    minutes = seconds // 60
    if minutes < 120:
        return f"{minutes}m"
    hours = minutes // 60
    if hours < 48:
        return f"{hours}h{minutes % 60:02d}m"
    return f"{hours // 24}d{hours % 24}h"


def cell(text):
    return str(text).replace("|", "/").replace("\n", " ").strip()


def one_line(text):
    text = " ".join(str(text).split())
    return text if len(text) <= DOING_MAX else text[: DOING_MAX - 1].rstrip() + "…"


def rank(session):
    """The sort key: you, classifier, other blocked, running, idle."""
    cause = session["cause"]
    if cause == "you":
        return 0
    if cause == "classifier":
        return 1
    if cause != "none":
        return 2
    return 3 if session["state"] != "idle" else 4


def blocked_text(session, load):
    cause, detail, pr = session["cause"], session.get("detail", ""), session.get("pr")
    if cause == "none":
        return "none"
    if cause in ("CI", "PR"):
        word = {"success": "green", "pending": "pending", "failure": "red"}[pr["ci"]]
        head = f", head {pr['head']}" if pr.get("head") else ""
        return f"{cause} #{pr['number']} ({word}{head}): {detail}"
    if cause == "host load" and load:
        return f"host load ({load['one_minute']:g} on {load['cores']:g} cores): {detail}"
    return f"{cause}: {detail}"


def next_step(session):
    cause = session["cause"]
    if cause == "you":
        return "ask the user: " + one_line(session["question"])
    if cause == "classifier":
        return "report to the user, no nudge, no retry"
    if cause == "none" and session["state"] == "idle":
        return "leave, nudged" if session.get("nudged") else "nudge: take work or /all-good"
    if cause == "none":
        return "leave"
    return "leave, watch the cause"


def validate(data):
    errors = []
    if not isinstance(data, dict):
        return ["the input is not a JSON object"], None, [], None
    now = parse_time(data.get("now", ""), "now", errors)
    load = data.get("load")
    if load is not None and not (
        isinstance(load, dict)
        and isinstance(load.get("one_minute"), (int, float))
        and isinstance(load.get("cores"), (int, float))
        and load["cores"] > 0
    ):
        errors.append("load: needs numbers one_minute and cores (cores above 0)")
        load = None
    sessions = data.get("sessions")
    if not isinstance(sessions, list):
        return errors + ["sessions: needs a list"], now, [], load
    kept = []
    for index, session in enumerate(sessions):
        where = f"sessions[{index}]"
        if not isinstance(session, dict):
            errors.append(f"{where}: not an object")
            continue
        where = f"{where} ({session.get('id', '?')})"
        if not ID_RE.match(str(session.get("id", ""))):
            errors.append(f"{where}: id must look like local_<hex>")
        if not session.get("title"):
            errors.append(f"{where}: title is missing")
        state = session.get("state")
        if state not in STATES:
            errors.append(f"{where}: state must be one of {', '.join(STATES)}")
            continue
        if state == "archived":
            continue
        cause = session.get("cause")
        if cause not in CAUSES:
            errors.append(f"{where}: cause must be one of {', '.join(CAUSES)}")
            continue
        if cause != "none" and not str(session.get("detail", "")).strip():
            errors.append(f"{where}: cause {cause} needs a detail")
        if cause == "you" and not str(session.get("question", "")).strip():
            errors.append(f"{where}: cause you needs the exact question")
        if cause in ("CI", "PR"):
            pr = session.get("pr")
            if not isinstance(pr, dict) or not isinstance(pr.get("number"), int):
                errors.append(f"{where}: cause {cause} needs the live pr number")
            elif pr.get("ci") not in CI_WORDS:
                errors.append(f"{where}: pr.ci must be one of {', '.join(CI_WORDS)}")
            elif pr["ci"] == "success" and not SHA_RE.match(str(pr.get("head", ""))):
                errors.append(f"{where}: a green claim needs the 7 character head sha")
        if cause == "host load":
            if not load:
                errors.append(f"{where}: cause host load needs the load field")
            elif load["one_minute"] <= load["cores"]:
                errors.append(
                    f"{where}: host load claimed, but the load {load['one_minute']:g} is "
                    f"not above {load['cores']:g} cores"
                )
        if state == "needs-user" and cause != "you":
            errors.append(f"{where}: state needs-user must have cause you")
        activity = parse_time(session.get("last_activity", ""), f"{where} last_activity", errors)
        if activity is None:
            continue
        session["_activity"] = activity
        kept.append(session)
    return errors, now, kept, load


def render(now, load, sessions):
    for session in sessions:
        session["_age"] = (now - session["_activity"]).total_seconds()
    # Sort: rank first, then the longest quiet first inside a rank.
    ordered = sorted(sessions, key=lambda s: (rank(s), -s["_age"], s["title"]))
    counts = {}
    for session in ordered:
        counts[session["cause"]] = counts.get(session["cause"], 0) + 1
    parts = [f"{cause} {counts[cause]}" for cause in CAUSES if counts.get(cause)]
    out = [f"{len(ordered)} open: " + (", ".join(parts) if parts else "none"), ""]
    out.append("| Session | State | Doing | Blocked by | Script offered | Since | Next |")
    out.append("|---|---|---|---|---|---|---|")
    for session in ordered:
        name = f" ({cell(session['name'])})" if session.get("name") else ""
        link = f"[{cell(session['title'])}](#{session['id']}){name}"
        out.append(
            "| "
            + " | ".join(
                [
                    link,
                    cell(session["state"]),
                    cell(one_line(session.get("doing", "")) or "no report"),
                    cell(blocked_text(session, load)),
                    "yes" if session.get("script_offered") else "no",
                    since(session["_age"]),
                    cell(next_step(session)),
                ]
            )
            + " |"
        )
    asks = [s for s in ordered if s["cause"] == "you"]
    if asks:
        out += ["", "Questions for you:"]
        out += [f"- [{cell(s['title'])}](#{s['id']}): {cell(s['question'])}" for s in asks]
    return "\n".join(out) + "\n"


def main(argv):
    if len(argv) > 1 or (argv and argv[0] in ("-h", "--help")):
        print(__doc__)
        return 2 if argv and argv[0] not in ("-h", "--help") else 0
    try:
        text = open(argv[0]).read() if argv else sys.stdin.read()
        data = json.loads(text)
    except (OSError, json.JSONDecodeError) as error:
        print(f"sessions-table: cannot read the input: {error}", file=sys.stderr)
        return 1
    errors, now, sessions, load = validate(data)
    if errors or now is None:
        for error in errors:
            print(f"sessions-table: {error}", file=sys.stderr)
        return 1
    sys.stdout.write(render(now, load, sessions))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
