#!/usr/bin/env python3
"""Check the dev-session room file and its briefs, and print a dry run.

Usage: .claude/skills/dev-session/check-dev-session.py [--room FILE] [--briefs FILE]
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

ROLES = ["lead", "service", "spike", "patrol"]  # also the start order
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


def check(room, briefs_path):
    errors = []

    def err(msg):
        errors.append(msg)

    listed, used, sections = read_briefs(briefs_path)
    for p in sorted(used - listed):
        err(f"briefs.md uses {{{{{p}}}}}, which its Placeholders list does not define")
    for p in sorted(listed - used):
        err(f"briefs.md lists {{{{{p}}}}} in Placeholders but never uses it")
    if "Common block" not in sections:
        err("briefs.md has no '## Common block' section")
    brief_roles = {k[: -len(" role")].lower() for k in sections if k.endswith(" role")}

    workspace = room.get("workspace")
    if not isinstance(workspace, str) or not workspace:
        err("the room file has no `workspace`")
        workspace = None
    for key in ("project", "gate", "handoff", "rules_file", "heavy_wrapper", "main_checkout"):
        if not room.get(key):
            err(f"the room file has no `{key}`")

    def derived(label, path):
        if workspace and not (isinstance(path, str) and path.startswith("<workspace>/")):
            err(f"{label} is {path!r}; it must start with <workspace>/")

    derived("heavy_wrapper", room.get("heavy_wrapper"))
    derived("main_checkout", room.get("main_checkout"))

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
        if role not in ROLES:
            err(f"{where}: role {role!r} is not one of {', '.join(ROLES)}")
        brief = s.get("brief")
        if brief not in brief_roles:
            err(f"{where}: brief {brief!r} has no '## {brief.capitalize()} role' section in briefs.md")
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
    _, _, sections = read_briefs(briefs_path)
    ws = room["workspace"]
    repos = {r["name"]: r for r in room.get("repos") or []}
    order = {r: i for i, r in enumerate(ROLES)}
    sessions = sorted(room["sessions"], key=lambda s: order[s["role"]])
    out = []
    for s in sessions:
        key = s["key"]
        why = None
        if no_patrol and s["role"] == "patrol":
            why = "skipped: --no-patrol"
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
            "heavy_wrapper": resolve(room["heavy_wrapper"], ws),
            "handoff": room["handoff"],
            "rules_file": room["rules_file"],
            "interval": s.get("interval", ""),
            "notes": (s.get("notes") or "").strip(),
            "clearinghouse_id": "<clearinghouse session id>",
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
        if s.get("use_worktree"):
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
        brief = fill(sections["Common block"] + "\n\n" + sections[s["brief"].capitalize() + " role"], values)
        left = re.findall(r"\{\{(\w+)\}\}", brief)
        if left:
            out.append(f"ERROR: placeholders left in the brief: {sorted(set(left))}")
        out.append("prompt: the brief below, " + str(len(brief)) + " characters")
        out.append("background: write 3 to 6 lines from docs/HANDOFF.md sections 1, 3 and 6")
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
