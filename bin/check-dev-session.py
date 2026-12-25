#!/usr/bin/env python3
"""Check the dev-session room file and its briefs, and print a dry run.

Usage: bin/check-dev-session.py [--room FILE] [--briefs FILE]
                                    [--dry-run [--only a,b] [--spike key] [--no-patrol]]

Exit 0 only when every check passes. Each failure prints on its own line.

PyYAML is not in the Python standard library, so this file carries a small parser for the
subset of YAML that .claude/dev-session.yaml uses: `key: value` pairs, nested maps, lists of
maps (`- key: value`), lists of plain strings, `key: |` literal blocks, quoted strings, `true`
and `false`, integers, and `#` comments. Anchors, flow style (`{}` and `[]`), multi-document
files and folded blocks are not supported, and the parser rejects what it cannot read.
"""
import argparse
import re
import sys
from pathlib import Path

# The core roles, in start order. A project may add its own role: give a session `role: <name>`
# and write a `## Role <name>` section in briefs.md. A custom role starts after the spikes.
ROLES = ["metatron", "lead", "validator", "service", "spike", "(custom)", "merge-queue", "janitor", "patrol"]
CUSTOM_AT = ROLES.index("(custom)")


def role_order(role):
    return ROLES.index(role) if role in ROLES else CUSTOM_AT

DEFAULT_JUNIORS_MAX = 3
MAX_JUNIORS_LIMIT = 8
DEFAULT_WATCH_INTERVAL = "10m"
DEFAULT_IDLE_LIMIT = "15m"
STATE_RE = re.compile(r"^STATE (idle|ci-wait) (\d+|-) ([0-9a-f]{7}|-) next=\S.*$")
STATE_FORMAT = "STATE idle|ci-wait <pr#> <sha7> next=<what you do next, or none>"
# The common block of briefs.md must name these duties, so every session sees them.
COMMON_PHRASES = [
    ("Owner: <session name>", "the pull request owner line"),
    ("WIP", "the work-in-progress ownership duty"),
    ("git merge-base --is-ancestor", "the no stacked pull requests rule and the check that a merge landed"),
    ("{{project_rules}}", "the place for the project's own rules"),
    ("{{limits}}", "the place for the machine limits"),
]

DURATION_RE = re.compile(r"^([1-9]\d{0,2})([mh])$")
START = ("always", "on-request")
NAME_RE = re.compile(r"^[a-z0-9-]{1,24}$")


# ---- the YAML subset ----------------------------------------------------------------------


class YamlError(Exception):
    pass


def _indent(line):
    return len(line) - len(line.lstrip(" "))


def _strip_comment(text):
    quote = None
    for i, c in enumerate(text):
        if quote:
            if c == quote:
                quote = None
        elif c in "\"'":
            quote = c
        elif c == "#" and (i == 0 or text[i - 1] in " \t"):
            return text[:i].rstrip()
    return text.rstrip()


def _scalar(val):
    if len(val) >= 2 and val[0] == val[-1] and val[0] in "\"'":
        return val[1:-1]
    if val in ("true", "false"):
        return val == "true"
    if re.fullmatch(r"-?\d+", val):
        return int(val)
    if val[:1] in "{[&*!|>%@`":
        raise YamlError(f"unsupported YAML value: {val!r}")
    return val


class _Parser:
    def __init__(self, text):
        self.lines = text.split("\n")
        self.i = 0

    def _skip(self):
        while self.i < len(self.lines) and (
            not self.lines[self.i].strip() or self.lines[self.i].lstrip().startswith("#")
        ):
            self.i += 1

    def node(self, min_indent):
        self._skip()
        if self.i >= len(self.lines):
            return None
        line = self.lines[self.i]
        ind = _indent(line)
        if ind < min_indent:
            return None
        if line.lstrip().startswith("- ") or line.strip() == "-":
            return self.seq(ind)
        return self.map(ind)

    def map(self, ind):
        out = {}
        while True:
            self._skip()
            if self.i >= len(self.lines):
                break
            line = self.lines[self.i]
            if _indent(line) < ind:
                break
            if _indent(line) > ind:
                raise YamlError(f"line {self.i + 1}: unexpected indent")
            text = _strip_comment(line.strip())
            if text.startswith("- "):
                break
            m = re.match(r"^([A-Za-z_][\w.-]*):(?:\s+(.*))?$", text)
            if not m:
                raise YamlError(f"line {self.i + 1}: cannot read {text!r}")
            key, val = m.group(1), (m.group(2) or "").strip()
            if key in out:
                raise YamlError(f"line {self.i + 1}: duplicate key {key!r}")
            self.i += 1
            if val in ("|", "|-"):
                out[key] = self.literal(ind, strip_end=(val == "|-"))
            elif val == "":
                self._skip()
                nxt = self.lines[self.i] if self.i < len(self.lines) else ""
                is_seq = nxt.lstrip().startswith("- ") and _indent(nxt) >= ind
                out[key] = self.node(ind if is_seq else ind + 1)
            else:
                out[key] = _scalar(val)
        return out

    def literal(self, ind, strip_end):
        body = []
        while self.i < len(self.lines):
            line = self.lines[self.i]
            if line.strip() and _indent(line) <= ind:
                break
            body.append(line)
            self.i += 1
        while body and not body[-1].strip():
            body.pop()
        pad = min((_indent(x) for x in body if x.strip()), default=0)
        text = "\n".join(x[pad:] for x in body)
        return text if strip_end else text + "\n"

    def seq(self, ind):
        items = []
        while True:
            self._skip()
            if self.i >= len(self.lines):
                break
            line = self.lines[self.i]
            if _indent(line) != ind or not line.lstrip().startswith("-"):
                break
            content = _strip_comment(line.strip()[1:].strip())
            if not content:
                self.i += 1
                items.append(self.node(ind + 1))
            elif re.match(r"^[A-Za-z_][\w.-]*:(\s|$)", content):
                # "- key: value" starts a map whose keys sit two columns in.
                self.lines[self.i] = " " * (ind + 2) + line.strip()[1:].strip()
                items.append(self.map(ind + 2))
            else:
                self.i += 1
                items.append(_scalar(content))
        return items


def parse_yaml(text):
    p = _Parser(text)
    value = p.node(0)
    p._skip()
    if p.i < len(p.lines):
        raise YamlError(f"line {p.i + 1}: cannot read the rest of the file")
    if not isinstance(value, dict):
        raise YamlError("the file must be a map at the top level")
    return value


# ---- briefs.md ----------------------------------------------------------------------------


def read_briefs(path):
    """Return (listed placeholders, used placeholders, section names, section texts)."""
    text = Path(path).read_text()
    m = re.search(r"^Placeholders:(.*?)\n\s*\n", text, re.S | re.M)
    listed = set(re.findall(r"\{\{(\w+)\}\}", m.group(1))) if m else set()
    body = text[m.end():] if m else text
    used = set(re.findall(r"\{\{(\w+)\}\}", body))
    sections = {}
    name = None
    for line in body.split("\n"):
        if line.startswith("## "):
            name = line[3:].strip()
            sections[name] = []
        elif name is not None:
            sections[name].append(line)
    return listed, used, {k: "\n".join(v).strip("\n") for k, v in sections.items()}


# ---- checks -------------------------------------------------------------------------------


def check_juniors(room, sections, err):
    """Check `work_host` and `juniors`. Both are optional. Juniors need a host and a brief."""
    work_host = room.get("work_host")
    if "work_host" in room and not (isinstance(work_host, str) and work_host.strip()):
        err("`work_host` is empty; name the session preset, or leave it out")
    if "places" in room:
        pl = room["places"]
        if not isinstance(pl, dict):
            err("`places` must be a map with `display` and `compute`")
        else:
            for k, v in pl.items():
                if k not in ("display", "compute"):
                    err(f"`places` has an unknown field {k!r}; allowed: display, compute")
                elif not (isinstance(v, str) and v.strip()):
                    err(f"`places.{k}` is empty; name a preset or this-computer")
            if pl.get("compute") and work_host and pl["compute"] != work_host:
                err("`work_host` must equal `places.compute`; it is the stored answer for it")
    if "juniors" not in room:
        return
    j = room["juniors"]
    if not isinstance(j, dict):
        err("`juniors` must be a map with `max` and an optional `host`")
        return
    for k in j:
        if k not in ("max", "host"):
            err(f"`juniors` has an unknown field {k!r}; allowed: max, host")
    m = j.get("max", DEFAULT_JUNIORS_MAX)
    if isinstance(m, bool) or not isinstance(m, int) or not 1 <= m <= MAX_JUNIORS_LIMIT:
        err(f"`juniors.max` must be a whole number from 1 to {MAX_JUNIORS_LIMIT}")
    if "host" in j and not (isinstance(j["host"], str) and j["host"].strip()):
        err("`juniors.host` is empty; name the session preset, or leave it out")
    if not (j.get("host") or work_host):
        err("`juniors` needs a host: set `juniors.host` or `work_host`")
    if "Role junior" not in sections:
        err("`juniors` is set, but briefs.md has no '## Role junior' section")


def minutes(value):
    """Return a duration such as `10m` or `2h` as whole minutes. Return None when it is not valid."""
    m = DURATION_RE.match(value) if isinstance(value, str) else None
    return int(m.group(1)) * (60 if m.group(2) == "h" else 1) if m else None


def check_watch(room, err):
    """Check `watch_interval` and `idle_limit`. Both are optional and have defaults."""
    for field in ("watch_interval", "idle_limit"):
        if field in room and minutes(room[field]) is None:
            err(f"`{field}` must be a whole number and m or h, such as 10m or 2h; got {room[field]!r}")
    watch = minutes(room.get("watch_interval", DEFAULT_WATCH_INTERVAL))
    idle = minutes(room.get("idle_limit", DEFAULT_IDLE_LIMIT))
    if watch and idle and idle < watch:
        err("`idle_limit` must be at least `watch_interval`, or every tick flags every session")


def watch_interval(room):
    return room.get("watch_interval", DEFAULT_WATCH_INTERVAL)


def idle_limit(room):
    return room.get("idle_limit", DEFAULT_IDLE_LIMIT)


def juniors_host(room):
    j = room.get("juniors") or {}
    return j.get("host") or room.get("work_host") or ""


def squash(text):
    """Collapse every run of white space, so a phrase may wrap across lines."""
    return " ".join(text.split())


# The skill /status-of-the-room must hold these sentences, and the tick of SKILL.md must call it.
STATUS_PHRASES = [
    ("If you have open work, take the next one now", "the nudge text"),
    ("run /all-good", "the /all-good step of the nudge"),
    ("never merges", "the rule that the skill never merges"),
    ("MERGING STOPPED", "the red main flag"),
    ("is not nudged","the rule for one nudge only"),
]
# The merge-queue brief must hold these sentences.
MERGE_QUEUE_PHRASES = [
    ("/dev-merger", "the call of the dev-merger skill"),
    ("{{merge_grant}}", "the place for the user's merge grant"),
    ("Without a grant, merge nothing", "the rule that no grant means no merge"),
    ("exceptions", "the exceptions that stay with the user"),
    ("Never ask for leave", "the rule that a merge under the grant needs no ask"),
]
# The janitor brief must hold these sentences. Each one has its rule beside it.
JANITOR_BRIEF_PHRASES = [
    ("/dev-janitor", "It calls the dev-janitor skill."),
    ("{{sweep_grant}}", "It holds the user's sweep grant."),
    ("Without a grant, report only", "No grant means no archive."),
    ("Never ask the user yourself", "Questions go through the metatron."),
    ("Never answer for the user", "The janitor decides nothing for the user."),
    ("Save uncommitted and unpushed work before you archive", "Save work first."),
]
# The skill /dev-janitor must hold these sentences. Each one has its rule beside it.
JANITOR_PHRASES = [
    ("What it never touches", "It lists what it leaves alone."),
    ("Never answer for the user, and never nudge it for an answer", "The janitor decides nothing for the user."),
    ("first tell it once to use the metatron", "A pending question goes to the metatron."),
    ("The janitor shows the user nothing itself", "Each message goes through the metatron."),
    ("--not --remotes", "It checks for unpushed commits."),
    ("choose Salvage", "Doubt saves the work."),
    ("Never call `delete_session`", "It deletes nothing."),
]
# The skill /dev-merger must hold these sentences.
MERGER_PHRASES = [
    ("MERGING STOPPED", "the red main flag"),
    ("every workflow", "the rule that every workflow on main must be green"),
    ("covers only the pull request it names", "the rule that an exception covers one pull request"),
    ("live head", "the rule to read CI on the live head"),
    ("git merge-base --is-ancestor", "the check that a merge landed"),
    ("Review them twice", "the rule that migrations and security paths get a second review"),
    ("Never ask the user", "the rule that the merger runs in full auto"),
    ("never marks a draft ready", "the rule that a draft is never marked ready"),
]
# The merge rules.
MERGE_PHRASES = [
    ("Do not wait for CI of `main` between merges","the rule not to wait for main CI between merges"),
    ("Red `main` stops all merging", "the rule that a red main stops merging"),
    ("Hold on the pull request", "the rule that a hold is a draft with a comment"),
    ("The lifter marks the pull request ready again", "the rule that the lifter marks it ready again"),
]


def check_merger(briefs_path, err):
    """When the merge-queue brief calls /dev-merger, the skill must exist and hold its rules."""
    if not (Path(briefs_path).parent / "SKILL.md").exists():
        return
    brief_text = squash(Path(briefs_path).read_text())
    if "Role merge-queue" not in brief_text or "/dev-merger" not in brief_text:
        return
    skill = Path(briefs_path).parent.parent / "dev-merger" / "SKILL.md"
    if not skill.exists():
        err("the merge-queue brief calls /dev-merger, but .claude/skills/dev-merger/SKILL.md is missing")
        return
    body = squash(skill.read_text())
    for phrase, what in MERGER_PHRASES:
        if phrase.lower() not in body.lower():
            err(f"the skill dev-merger must hold {what}: {phrase!r}")


def check_janitor(briefs_path, err):
    """When the janitor brief calls /dev-janitor, the skill must exist and hold its rules."""
    skill = Path(briefs_path).parent.parent / "dev-janitor" / "SKILL.md"  # Beside the room skill.
    if not (Path(briefs_path).parent / "SKILL.md").exists():  # No room skill, no check.
        return
    brief = squash(Path(briefs_path).read_text())  # Read the brief.
    if "Role janitor" not in brief or "/dev-janitor" not in brief:  # No janitor here.
        return
    if not skill.exists():
        err("the janitor brief calls /dev-janitor, but .claude/skills/dev-janitor/SKILL.md is missing.")
        return
    body = squash(skill.read_text())  # Read the skill.
    for phrase, what in JANITOR_PHRASES:
        if phrase not in body:
            err(f"the skill dev-janitor must hold {phrase!r}. {what}")


def current_names(room):
    """A room file written before the rename says `sweeper`. Read it as `janitor`."""
    for s in room.get("sessions") or []:
        for field in ("role", "brief"):
            if s.get(field) == "sweeper":
                s[field] = "janitor"


def check_status(briefs_path, err):
    """When SKILL.md next to briefs.md calls /status-of-the-room, the skill and the merge rules must exist."""
    skill_md = Path(briefs_path).parent / "SKILL.md"
    if not skill_md.exists():
        return
    text = squash(skill_md.read_text())
    if "/status-of-the-room" not in text:
        return
    status = Path(briefs_path).parent.parent / "status-of-the-room" / "SKILL.md"
    if not status.exists():
        err("SKILL.md calls /status-of-the-room, but .claude/skills/status-of-the-room/SKILL.md is missing")
    else:
        body = squash(status.read_text())
        for phrase, what in STATUS_PHRASES:
            if phrase not in body:
                err(f"the skill status-of-the-room must hold {what}: {phrase!r}")
    for phrase, what in MERGE_PHRASES:
        if phrase not in text:
            err(f"SKILL.md must hold {what}: {phrase!r}")


DEFAULT_LIMITS = "None set. Check `uptime` before a heavy job, and run one heavy job at a time."
DEFAULT_RULES = "None beyond the rules above."
GRANT_KEYS = ("juniors", "merge", "merge_queue", "push", "sweep")
DEFAULT_STOPPED_AFTER = "60m"


def text_or(room, key, default):
    value = room.get(key)
    return value.strip() if isinstance(value, str) and value.strip() else default


def read_first(room):
    """The files a new session reads first: the `read_first` list, then the hand-off page and the rules."""
    files = [f for f in room.get("read_first") or [] if isinstance(f, str)]
    for f in (room.get("handoff"), room.get("rules_file")):
        if f and f not in files:
            files.append(f)
    return ", ".join(f"`{f}`" for f in files)


def grant_text(room, key):
    """The user's own words for a grant, or the plain statement that the room has none."""
    g = (room.get("grants") or {}).get(key)
    if isinstance(g, dict) and g.get("quote"):
        return f"The user's grant ({g.get('date', 'undated')}): \"{g['quote'].strip()}\""
    return "No grant is recorded in the room file. Ask the user first."


def check_text_fields(room, err):
    """`limits` and `project_rules` are free text. `read_first` is a list of file names."""
    for field in ("limits", "project_rules"):
        if field in room and not (isinstance(room[field], str) and room[field].strip()):
            err(f"`{field}` is empty; write the text, or leave it out")
    rf = room.get("read_first")
    if "read_first" in room and not (isinstance(rf, list) and rf and all(isinstance(f, str) and f for f in rf)):
        err("`read_first` must be a list of file names")


def check_grants(room, err):
    """A grant holds the user's own words and the date. Only a grant lets a session act on its own."""
    grants = room.get("grants")
    if grants is not None and not isinstance(grants, dict):
        err("`grants` must be a map")
        grants = {}
    grants = grants or {}
    for k, g in grants.items():
        if k not in GRANT_KEYS:
            err(f"`grants` has an unknown field {k!r}; allowed: {', '.join(GRANT_KEYS)}")
        elif not (isinstance(g, dict) and g.get("quote") and g.get("date")):
            err(f"`grants.{k}` needs `quote` (the user's own words) and `date`")
    if "juniors" in room and "juniors" not in grants:
        err("`juniors` is set, but `grants.juniors` holds no quote from the user; only the user starts extra sessions")
    if merger_enabled(room) and "merge_queue" not in grants:
        err("`merger.enabled` is true, but `grants.merge_queue` holds no quote from the user; only the user adds the merge queue")


def merger_enabled(room):
    """The merger is off unless the room file sets `merger.enabled: true`."""
    m = room.get("merger")
    return isinstance(m, dict) and m.get("enabled") is True


def check_merger_switch(room, err):
    """`merger` is a map with one boolean field, `enabled`. A merge-queue session needs the switch on to start."""
    if "merger" not in room:
        return
    m = room["merger"]
    if not isinstance(m, dict):
        err("`merger` must be a map with the field `enabled`")
        return
    for k, v in m.items():
        if k != "enabled":
            err(f"`merger` has an unknown field {k!r}; allowed: enabled")
        elif not isinstance(v, bool):
            err("`merger.enabled` must be true or false")
    if m.get("enabled") is True and not any(
        s.get("role") == "merge-queue" for s in room.get("sessions") or []
    ):
        err("`merger.enabled` is true, but the room has no session with `role: merge-queue` to start")


def check(room, briefs_path):
    errors = []

    def err(msg):
        errors.append(msg)

    current_names(room)
    listed, used, sections = read_briefs(briefs_path)
    check_status(briefs_path, err)
    check_merger(briefs_path, err)
    check_janitor(briefs_path, err)
    for p in sorted(used - listed):
        err(f"briefs.md uses {{{{{p}}}}}, which its Placeholders list does not define")
    for p in sorted(listed - used):
        err(f"briefs.md lists {{{{{p}}}}} in Placeholders but never uses it")
    if "Common block" not in sections:
        err("briefs.md has no '## Common block' section")
    else:
        common = sections["Common block"]
        if STATE_FORMAT not in common:
            err(f"the common block of briefs.md must hold the report format: {STATE_FORMAT}")
        for phrase, what in COMMON_PHRASES:
            if phrase not in squash(common):
                err(f"the common block of briefs.md must name {what}: {phrase!r}")
        examples = [x.strip() for x in common.split("\n") if x.strip().startswith("STATE ")]
        examples = [x for x in examples if x != STATE_FORMAT]
        if not examples:
            err("the common block of briefs.md has no worked STATE example")
        for x in examples:
            if not STATE_RE.match(x):
                err(f"the STATE example {x!r} in briefs.md does not match the report format")
    brief_roles = {k[len("Role "):] for k in sections if k.startswith("Role ")}
    if "Role merge-queue" in sections:
        body = squash(sections["Role merge-queue"])
        for phrase, what in MERGE_QUEUE_PHRASES:
            if phrase not in body:
                err(f"the merge-queue brief of briefs.md must hold {what}: {phrase!r}")
    if "Role janitor" in sections:
        body = squash(sections["Role janitor"])
        for phrase, what in JANITOR_BRIEF_PHRASES:
            if phrase not in body:
                err(f"the janitor brief of briefs.md must hold {what}: {phrase!r}")
    workspace = room.get("workspace")
    if not isinstance(workspace, str) or not workspace:
        err("the room file has no `workspace`")
        workspace = None
    for key in ("project", "gate", "handoff", "rules_file", "main_checkout"):
        if not room.get(key):
            err(f"the room file has no `{key}`")

    def derived(label, path):
        if workspace and not (isinstance(path, str) and path.startswith("<workspace>/")):
            err(f"{label} is {path!r}; it must start with <workspace>/")

    if "heavy_wrapper" in room:
        derived("heavy_wrapper", room["heavy_wrapper"])
    check_text_fields(room, err)
    check_grants(room, err)
    check_merger_switch(room, err)
    derived("main_checkout", room.get("main_checkout"))

    check_juniors(room, sections, err)
    check_watch(room, err)

    repos = room.get("repos") or []
    names = set()
    for r in repos:
        n = r.get("name")
        if not n:
            err("a repo has no `name`")
            continue
        if n in names:
            err(f"repo {n!r} is declared twice")
        names.add(n)
        if not r.get("short"):
            err(f"repo {n!r} has no `short`")
        derived(f"repo {n!r} path", r.get("path"))
        if r.get("short") and r.get("path") != f"<workspace>/{r['short']}":
            err(f"repo {n!r}: path must be <workspace>/{r.get('short')}")

    seen_keys, seen_titles = set(), set()
    for s in room.get("sessions") or []:
        k = s.get("key", "?")
        where = f"session {k!r}"
        if not NAME_RE.match(str(s.get("key", ""))):
            err(f"{where}: key must match [a-z0-9-] and be at most 24 characters")
        if k in seen_keys:
            err(f"{where}: key is not unique")
        seen_keys.add(k)
        t = s.get("title")
        if not t:
            err(f"{where}: no title")
        elif t in seen_titles:
            err(f"{where}: title {t!r} is not unique")
        seen_titles.add(t)
        role = s.get("role")
        if not (isinstance(role, str) and NAME_RE.match(role)) or role == "(custom)":
            err(f"{where}: role {role!r} must be a name of a-z, 0-9 and -")
        elif role not in ROLES and f"Role {role}" not in sections:
            err(f"{where}: the custom role {role!r} has no '## Role {role}' section in briefs.md")
        brief = s.get("brief")
        if brief not in brief_roles:
            err(f"{where}: brief {brief!r} has no '## Role {brief}' section in briefs.md")
        if s.get("start") not in START:
            err(f"{where}: start must be one of {', '.join(START)}")
        if s.get("repo") and s["repo"] not in names:
            err(f"{where}: repo {s['repo']!r} is not declared in `repos`")
        if s.get("use_worktree"):
            if not s.get("repo"):
                err(f"{where}: a worktree session needs a `repo`")
            if not s.get("source_branch"):
                err(f"{where}: a worktree session needs a `source_branch`")
        else:
            if not s.get("cwd"):
                err(f"{where}: a session with no worktree needs a `cwd`")
            else:
                derived(f"{where} cwd", s["cwd"])
        for opt in ("effort", "model", "permission_mode"):
            if opt in s and not s[opt]:
                err(f"{where}: {opt} is empty; leave it out to inherit")
        if role == "merge-queue" and not s.get("repos"):
            err(f"{where}: the merge queue has no `repos`")
        for pr in (s.get("repos") or []) if role == "merge-queue" else []:
            if pr not in names:
                err(f"{where}: merge-queue repo {pr!r} is not declared in `repos`")
        if role == "janitor":
            for pr in s.get("repos") or []:
                if pr not in names:
                    err(f"{where}: janitor repo {pr!r} is not declared in `repos`")
            if not s.get("repos"):
                err(f"{where}: the janitor has no `repos`")
            if minutes(s.get("interval")) is None:
                err(f"{where}: the janitor needs an `interval` such as 60m")
            if "stopped_after" in s and minutes(s["stopped_after"]) is None:
                err(f"{where}: `stopped_after` must be a whole number and m or h, such as 60m")
        if role == "patrol":
            for pr in s.get("repos") or []:
                if pr not in names:
                    err(f"{where}: patrol repo {pr!r} is not declared in `repos`")
            if not s.get("repos"):
                err(f"{where}: the patrol has no `repos`")
            if not s.get("interval"):
                err(f"{where}: the patrol has no `interval`")
    if not seen_keys:
        err("the room file has no sessions")
    return errors


# ---- dry run ------------------------------------------------------------------------------


def resolve(text, workspace):
    return text.replace("<workspace>", workspace) if isinstance(text, str) else text


def fill(template, values):
    def sub(m):
        return str(values[m.group(1)])

    return re.sub(r"\{\{(\w+)\}\}", sub, template)


def dry_run(room, briefs_path, only, spike, no_patrol):
    current_names(room)
    _, _, sections = read_briefs(briefs_path)
    ws = room["workspace"]
    repos = {r["name"]: r for r in room.get("repos") or []}
    sessions = sorted(room["sessions"], key=lambda s: role_order(s["role"]))
    out = []
    out.append(
        f"== standing job: the tick runs every {watch_interval(room)}; "
        f"a session silent for more than {idle_limit(room)} is stalled"
    )
    if room.get("work_host") or room.get("juniors"):
        j = room.get("juniors") or {}
        out.append(f"== work host: {room.get('work_host', 'not set')}")
        out.append(
            f"== juniors: max {j.get('max', DEFAULT_JUNIORS_MAX)}, host {juniors_host(room) or 'not set'}"
            if j
            else "== juniors: not enabled"
        )
        if j:
            out.append(
                "   the lead starts each junior with start_session: preset "
                f"{juniors_host(room)!r}, context fresh, use_worktree true, wake_when_done true"
            )
    for s in sessions:
        key = s["key"]
        why = None
        if no_patrol and s["role"] == "patrol":
            why = "skipped: --no-patrol"
        elif s["role"] == "merge-queue" and not merger_enabled(room):
            why = "skipped: the merger is off (set merger.enabled: true to start it)"
        elif only and key not in only:
            why = "skipped: not in --only"
        elif s["start"] == "on-request" and key != spike and key not in (only or []):
            why = "skipped: start is on-request (use --spike " + key + ")"
        repo = repos.get(s.get("repo", ""), {})
        branch = s.get("resume_branch") or s.get("source_branch") or ""
        shown_branch = branch or "the default branch of your checkout"
        values = {
            "project": room["project"],
            "title": s["title"],
            "role": s["role"],
            "repo": s.get("repo", ""),
            "repo_path": resolve(s.get("cwd") or repo.get("path", ""), ws),
            "branch": shown_branch,
            "resume_branch": s.get("resume_branch", "none"),
            "repos": ", ".join(s.get("repos") or []),
            "gate": room["gate"].strip(),
            "handoff": room["handoff"],
            "rules_file": room["rules_file"],
            "interval": s.get("interval", ""),
            "notes": (s.get("notes") or "").strip(),
            "clearinghouse_id": "<clearinghouse session id>",
            "work_host": juniors_host(room) or "not set",
            "juniors_max": (room.get("juniors") or {}).get("max", DEFAULT_JUNIORS_MAX),
            "idle_limit": idle_limit(room),
            "read_first": read_first(room),
            "limits": text_or(room, "limits", DEFAULT_LIMITS),
            "project_rules": text_or(room, "project_rules", DEFAULT_RULES),
            "juniors_grant": grant_text(room, "juniors"),
            "merge_grant": grant_text(room, "merge_queue" if s["role"] == "merge-queue" else "merge"),
            "sweep_grant": grant_text(room, "sweep"),
            "stopped_after": s.get("stopped_after", DEFAULT_STOPPED_AFTER),
            "api_only_repos": ", ".join(r["name"] for r in repos.values() if r.get("patrol") == "api-only")
            or "none",
        }
        out.append(f"== {key} ({s['role']}): {'would start' if why is None else why}")
        if why:
            continue
        args = [
            ("title", s["title"]),
            ("name", key),
            ("branch_name", key),
            ("initiation", "user_asked"),
            ("context", s.get("context", "fresh")),
            ("wake_when_done", "true"),
        ]
        if s["role"] == "merge-queue" and room.get("work_host"):
            # It reads and merges through the API on the work host: a place, not a worktree.
            args.append(("preset", room["work_host"]))
            args.append(("cwd", resolve(s["cwd"], ws)))
        elif s["role"] == "spike" and room.get("work_host"):
            args.append(("preset", room["work_host"]))
            args.append(("use_worktree", "true"))
            args.append(("source_branch", branch or "main"))
        elif s.get("use_worktree"):
            args.append(("use_worktree", "true"))
            args.append(("source_branch", branch or "main"))
        else:
            args.append(("cwd", resolve(s["cwd"], ws)))
        for opt in ("effort", "model", "permission_mode"):
            if s.get(opt):
                args.append((opt, s[opt]))
        out.append("start_session:")
        out.extend(f"  {k}: {v}" for k, v in args)
        if s.get("resume_branch") and s.get("use_worktree"):
            rp = resolve(repo.get("path", ""), ws)
            out.append(f"before it, in {rp}:")
            out.append(f"  git fetch origin {s['resume_branch']}")
            out.append(f"  git branch {s['resume_branch']} origin/{s['resume_branch']}  (skip if it exists)")
        brief = fill(sections["Common block"] + "\n\n" + sections["Role " + s["brief"]], values)
        left = re.findall(r"\{\{(\w+)\}\}", brief)
        if left:
            out.append(f"ERROR: placeholders left in the brief: {sorted(set(left))}")
        out.append("prompt: the brief below, " + str(len(brief)) + " characters")
        out.append(f"background: write 3 to 6 lines about the goal, the decisions and the limits, from {room['handoff']}")
        out.append("--- brief ---")
        out.append(brief)
        out.append("--- end brief ---")
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--room", default=".claude/dev-session.yaml")
    ap.add_argument("--briefs", default=".claude/skills/dev-session/briefs.md")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--only", default="")
    ap.add_argument("--spike", default="")
    ap.add_argument("--no-patrol", action="store_true")
    a = ap.parse_args()
    try:
        room = parse_yaml(Path(a.room).read_text())
    except (OSError, YamlError) as e:
        print(f"FAIL: cannot read {a.room}: {e}")
        return 1
    try:
        errors = check(room, a.briefs)
    except OSError as e:
        print(f"FAIL: cannot read {a.briefs}: {e}")
        return 1
    for e in errors:
        print(f"FAIL: {e}")
    if errors:
        print(f"{len(errors)} problem(s)")
        return 1
    if a.dry_run:
        only = [x for x in a.only.split(",") if x]
        lines = dry_run(room, a.briefs, only, a.spike, a.no_patrol)
        print("\n".join(lines))
        return 1 if any(x.startswith("ERROR:") for x in lines) else 0
    print(f"ok: {len(room['sessions'])} sessions, {len(room['repos'])} repos")
    return 0


if __name__ == "__main__":
    sys.exit(main())
