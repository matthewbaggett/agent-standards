#!/usr/bin/env python3
"""Tests for bin/check-dev-session.py. Run: bin/check-dev-session.test.sh (or this file)."""
import copy
import importlib.util
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
spec = importlib.util.spec_from_file_location("chk", HERE / "check-dev-session.py")
chk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chk)

BRIEFS = ROOT / "skills" / "dev-session" / "briefs.md"
TEMPLATE = ROOT / "templates" / "dev-session.yaml"


def template():
    return chk.parse_yaml(TEMPLATE.read_text())


def run(fn, *args):
    out = []
    fn(*args, out.append)
    return out


class Template(unittest.TestCase):
    def test_template_is_valid(self):
        self.assertEqual(chk.check(template(), BRIEFS), [])

    def test_dry_run_fills_every_placeholder(self):
        lines = chk.dry_run(template(), BRIEFS, [], "", False)
        self.assertFalse([x for x in lines if x.startswith("ERROR:")])
        self.assertNotIn("{{", "\n".join(lines))

    def test_dry_run_skips_on_request_and_patrol_flags(self):
        room = template()
        room["sessions"][0]["start"] = "on-request"
        lines = "\n".join(chk.dry_run(room, BRIEFS, [], "", True))
        self.assertIn("skipped: start is on-request", lines)
        self.assertIn("skipped: --no-patrol", lines)

    def test_missing_required_key_fails(self):
        for key in ("project", "gate", "handoff", "rules_file", "main_checkout", "workspace"):
            room = template()
            del room[key]
            self.assertTrue(chk.check(room, BRIEFS), key)

    def test_heavy_wrapper_is_optional_but_must_derive_from_workspace(self):
        room = template()
        room["heavy_wrapper"] = "/abs/heavy.sh"
        self.assertTrue(chk.check(room, BRIEFS))
        room["heavy_wrapper"] = "<workspace>/heavy.sh"
        self.assertEqual(chk.check(room, BRIEFS), [])


class Grants(unittest.TestCase):
    GOOD = {"quote": "Yes, add it.", "date": "2026-01-01"}

    def test_absent_is_fine(self):
        self.assertEqual(run(chk.check_grants, {}), [])

    def test_valid(self):
        self.assertEqual(run(chk.check_grants, {"grants": {"merge": self.GOOD}}), [])

    def test_needs_quote_and_date(self):
        self.assertTrue(run(chk.check_grants, {"grants": {"merge": {"quote": "x"}}}))
        self.assertTrue(run(chk.check_grants, {"grants": {"merge": {"date": "2026-01-01"}}}))

    def test_unknown_grant(self):
        self.assertTrue(run(chk.check_grants, {"grants": {"deploy": self.GOOD}}))

    def test_juniors_need_a_grant(self):
        self.assertTrue(run(chk.check_grants, {"juniors": {"max": 2}}))
        self.assertEqual(
            run(chk.check_grants, {"juniors": {"max": 2}, "grants": {"juniors": self.GOOD}}), []
        )

    def test_the_merger_is_off_by_default(self):
        room = {"sessions": [{"role": "merge-queue"}]}
        self.assertFalse(chk.merger_enabled(room))
        self.assertEqual(run(chk.check_grants, room), [])
        self.assertEqual(run(chk.check_merger_switch, room), [])
        room["merger"] = {"enabled": False}
        self.assertFalse(chk.merger_enabled(room))
        self.assertEqual(run(chk.check_grants, room), [])

    def test_the_merger_on_with_a_grant(self):
        room = {"merger": {"enabled": True}, "sessions": [{"role": "merge-queue"}],
                "grants": {"merge_queue": self.GOOD}}
        self.assertTrue(chk.merger_enabled(room))
        self.assertEqual(run(chk.check_grants, room), [])
        self.assertEqual(run(chk.check_merger_switch, room), [])

    def test_the_merger_on_without_a_grant_fails(self):
        room = {"merger": {"enabled": True}, "sessions": [{"role": "merge-queue"}]}
        self.assertTrue(run(chk.check_grants, room))
        room["grants"] = {"merge_queue": {"quote": "", "date": "2026-01-01"}}
        self.assertTrue(run(chk.check_grants, room))

    def test_the_merger_switch_is_validated(self):
        self.assertTrue(run(chk.check_merger_switch, {"merger": True}))
        self.assertTrue(run(chk.check_merger_switch, {"merger": {"enabled": "yes"}}))
        self.assertTrue(run(chk.check_merger_switch, {"merger": {"on": True}}))
        self.assertTrue(run(chk.check_merger_switch, {"merger": {"enabled": True}, "sessions": []}))

    def test_the_dry_run_skips_the_merger_when_it_is_off_and_starts_it_when_on(self):
        room = template()
        off = chk.dry_run(room, BRIEFS, [], "", False)
        self.assertIn("== merger (merge-queue): skipped: the merger is off", "\n".join(off))
        room["merger"] = {"enabled": True}
        room["grants"] = {"merge_queue": self.GOOD}
        on = chk.dry_run(room, BRIEFS, [], "", False)
        self.assertIn("== merger (merge-queue): would start", "\n".join(on))

    def test_grant_text_quotes_the_user_or_says_none(self):
        self.assertIn("Yes, add it.", chk.grant_text({"grants": {"merge": self.GOOD}}, "merge"))
        self.assertIn("Ask the user first", chk.grant_text({}, "merge"))


class TextFields(unittest.TestCase):
    def test_empty_free_text_fails(self):
        self.assertTrue(run(chk.check_text_fields, {"limits": " "}))
        self.assertTrue(run(chk.check_text_fields, {"project_rules": ""}))

    def test_read_first_is_a_list_of_names(self):
        self.assertEqual(run(chk.check_text_fields, {"read_first": ["a.md"]}), [])
        self.assertTrue(run(chk.check_text_fields, {"read_first": "a.md"}))
        self.assertTrue(run(chk.check_text_fields, {"read_first": []}))

    def test_read_first_adds_handoff_and_rules_once(self):
        room = {"read_first": ["README.md", "CLAUDE.md"], "handoff": "H.md", "rules_file": "CLAUDE.md"}
        self.assertEqual(chk.read_first(room), "`README.md`, `CLAUDE.md`, `H.md`")


class Juniors(unittest.TestCase):
    SECTIONS = {"Role junior": "x"}

    def errors(self, room, sections=None):
        return run(chk.check_juniors, room, sections if sections is not None else self.SECTIONS)

    def test_absent_is_fine(self):
        self.assertEqual(self.errors({}), [])

    def test_valid(self):
        self.assertEqual(self.errors({"work_host": "H", "juniors": {"max": 3}}), [])

    def test_no_host(self):
        self.assertTrue(self.errors({"juniors": {"max": 2}}))

    def test_bad_max(self):
        for bad in (0, 9, True, "3"):
            self.assertTrue(self.errors({"work_host": "H", "juniors": {"max": bad}}), bad)

    def test_missing_brief(self):
        self.assertTrue(self.errors({"work_host": "H", "juniors": {"max": 3}}, {}))

    def test_places(self):
        self.assertEqual(self.errors({"work_host": "H", "places": {"display": "this-computer", "compute": "H"}}), [])
        self.assertTrue(self.errors({"work_host": "H", "places": {"compute": "G"}}))
        self.assertTrue(self.errors({"places": {"gpu": "x"}}))


class Watch(unittest.TestCase):
    def test_minutes(self):
        self.assertEqual(chk.minutes("10m"), 10)
        self.assertEqual(chk.minutes("2h"), 120)
        for bad in ("0m", "10", "m", 10, None):
            self.assertIsNone(chk.minutes(bad), bad)

    def test_idle_limit_below_interval_fails(self):
        self.assertTrue(run(chk.check_watch, {"watch_interval": "30m", "idle_limit": "15m"}))
        self.assertTrue(run(chk.check_watch, {"watch_interval": "30m"}))
        self.assertEqual(run(chk.check_watch, {}), [])


class Roles(unittest.TestCase):
    def test_custom_role_needs_its_brief(self):
        room = template()
        room["sessions"][0]["role"] = "keeper"
        self.assertTrue(chk.check(room, BRIEFS))

    def test_custom_role_with_a_brief_starts_after_spikes(self):
        with tempfile.TemporaryDirectory() as d:
            briefs = Path(d) / "briefs.md"
            briefs.write_text(BRIEFS.read_text() + "\n## Role keeper\n\nYou keep the {{project}} build.\n")
            room = template()
            room["sessions"].append(copy.deepcopy(room["sessions"][0]))
            extra = room["sessions"][-1]
            extra.update(key="keeper", title="Example: keeper", role="keeper", brief="keeper")
            self.assertEqual(chk.check(room, briefs), [])
            order = [x.split()[1] for x in chk.dry_run(room, briefs, [], "", False) if x.startswith("== ") and "(" in x]
            self.assertEqual(order, ["metatron", "lead", "validator", "keeper", "merger", "janitor", "patrol"])

    def test_validator_brief_exists_and_holds_the_protocol(self):
        text = BRIEFS.read_text()
        self.assertIn("## Role validator", text)
        for word in ("VALIDATE", "VALIDATED", "REWORK", "trivial"):
            self.assertIn(word, text)

    def test_bad_role_name(self):
        room = template()
        room["sessions"][0]["role"] = "Bad Role"
        self.assertTrue(chk.check(room, BRIEFS))


class Briefs(unittest.TestCase):
    def sections(self):
        return chk.read_briefs(BRIEFS)[2]

    def test_state_examples_match_the_format(self):
        examples = [x.strip() for x in self.sections()["Common block"].split("\n") if x.strip().startswith("STATE ")]
        examples = [x for x in examples if x != chk.STATE_FORMAT]
        self.assertTrue(examples)
        for x in examples:
            self.assertRegex(x, chk.STATE_RE)

    def test_state_regex_rejects_bad_lines(self):
        for bad in ("STATE idle", "STATE done 1 abcdef1 next=x", "STATE idle 1 xyz next=x", "STATE idle - - next="):
            self.assertIsNone(chk.STATE_RE.match(bad), bad)

    def test_a_brief_without_the_format_fails(self):
        with tempfile.TemporaryDirectory() as d:
            briefs = Path(d) / "briefs.md"
            briefs.write_text(BRIEFS.read_text().replace(chk.STATE_FORMAT, "STATE whatever"))
            self.assertTrue(chk.check(template(), briefs))

    def test_a_common_block_without_each_phrase_fails(self):
        for phrase, _ in chk.COMMON_PHRASES:
            with tempfile.TemporaryDirectory() as d:
                briefs = Path(d) / "briefs.md"
                briefs.write_text(BRIEFS.read_text().replace(phrase, "REMOVED", 1))
                self.assertTrue(chk.check(template(), briefs), phrase)

    def test_merge_queue_brief_holds_its_rules(self):
        body = chk.squash(self.sections()["Role merge-queue"])
        for phrase, _ in chk.MERGE_QUEUE_PHRASES:
            self.assertIn(phrase, body)

    def test_the_merge_queue_brief_quotes_the_merge_queue_grant(self):
        room = template()
        room["merger"] = {"enabled": True}
        room["grants"] = {
            "merge_queue": {"quote": "Run the queue.", "date": "2026-01-01"},
            "merge": {"quote": "Merge by hand.", "date": "2026-01-01"},
        }
        out = "\n".join(chk.dry_run(room, BRIEFS, ["merger"], "", False))
        self.assertIn("Run the queue.", out)
        self.assertNotIn("Merge by hand.", out)

    def test_the_merger_skill_holds_its_rules(self):
        body = chk.squash((ROOT / "skills" / "dev-merger" / "SKILL.md").read_text()).lower()
        for phrase, _ in chk.MERGER_PHRASES:
            self.assertIn(phrase.lower(), body)

    def test_a_missing_merger_skill_or_phrase_fails(self):
        with tempfile.TemporaryDirectory() as d:
            skills = Path(d) / "skills"
            (skills / "dev-session").mkdir(parents=True)
            briefs = skills / "dev-session" / "briefs.md"
            briefs.write_text(BRIEFS.read_text())
            errs = []
            chk.check_merger(briefs, errs.append)
            self.assertEqual(errs, [])
            (skills / "dev-session" / "SKILL.md").write_text("x")
            chk.check_merger(briefs, errs.append)
            self.assertTrue(any("is missing" in e for e in errs))
            (skills / "dev-merger").mkdir()
            (skills / "dev-merger" / "SKILL.md").write_text("empty")
            errs = []
            chk.check_merger(briefs, errs.append)
            self.assertEqual(len(errs), len(chk.MERGER_PHRASES))
            briefs.write_text("no role here")
            errs = []
            chk.check_merger(briefs, errs.append)
            self.assertEqual(errs, [])

    def test_the_skills_hold_the_merge_and_status_rules(self):
        skill = chk.squash((ROOT / "skills" / "dev-session" / "SKILL.md").read_text())
        for phrase, _ in chk.MERGE_PHRASES:
            self.assertIn(phrase, skill)
        status = chk.squash((ROOT / "skills" / "status-of-the-room" / "SKILL.md").read_text())
        for phrase, _ in chk.STATUS_PHRASES:
            self.assertIn(phrase, status)

    def test_no_project_specific_words_leak_into_the_shared_files(self):
        for path in (BRIEFS, ROOT / "skills" / "dev-session" / "SKILL.md",
                     ROOT / "skills" / "dev-session-stop" / "SKILL.md",
                     ROOT / "skills" / "status-of-the-room" / "SKILL.md",
                     ROOT / "skills" / "dev-janitor" / "SKILL.md"):
            text = path.read_text().lower()
            for word in ("rustlancer", "cargo", "retail", "game-data", "playtest", "relioncross"):
                self.assertNotIn(word, text, f"{word} in {path.name}")


class Janitor(unittest.TestCase):
    def entry(self, room):
        return next(s for s in room["sessions"] if s["role"] == "janitor")

    def test_brief_says_no_grant_or_quotes_the_grant(self):
        room = template()
        text = "\n".join(chk.dry_run(room, BRIEFS, ["janitor"], "", False))
        self.assertIn("No grant is recorded", text)
        room["grants"] = {"sweep": {"quote": "Archive the stopped ones.", "date": "2026-01-01"}}
        self.assertEqual(chk.check(room, BRIEFS), [])
        text = "\n".join(chk.dry_run(room, BRIEFS, ["janitor"], "", False))
        self.assertIn("Archive the stopped ones.", text)

    def test_a_room_file_from_before_the_rename_still_passes(self):
        room = template()
        self.entry(room).update(role="sweeper", brief="sweeper")
        self.assertEqual(chk.check(room, BRIEFS), [])

    def test_needs_interval_and_declared_repos(self):
        for field, bad in (("interval", "soon"), ("stopped_after", "1d"), ("repos", ["Org/other"]), ("repos", [])):
            room = template()
            self.entry(room)[field] = bad
            self.assertTrue(chk.check(room, BRIEFS), (field, bad))

    def test_the_skill_and_brief_hold_their_rules(self):
        skill = chk.squash((ROOT / "skills" / "dev-janitor" / "SKILL.md").read_text())
        for phrase, _ in chk.JANITOR_PHRASES:
            self.assertIn(phrase, skill)
        brief = chk.squash(chk.read_briefs(BRIEFS)[2]["Role janitor"])
        for phrase, _ in chk.JANITOR_BRIEF_PHRASES:
            self.assertIn(phrase, brief)

    def test_a_missing_skill_or_phrase_fails(self):
        with tempfile.TemporaryDirectory() as d:
            skills = Path(d) / "skills"
            (skills / "dev-session").mkdir(parents=True)
            (skills / "dev-session" / "SKILL.md").write_text("x")
            briefs = skills / "dev-session" / "briefs.md"
            briefs.write_text(BRIEFS.read_text())
            errs = run(chk.check_janitor, briefs)
            self.assertTrue(any("is missing" in e for e in errs))
            (skills / "dev-janitor").mkdir()
            (skills / "dev-janitor" / "SKILL.md").write_text("empty")
            self.assertEqual(len(run(chk.check_janitor, briefs)), len(chk.JANITOR_PHRASES))


class YamlSubset(unittest.TestCase):
    def test_parses_maps_lists_and_literals(self):
        doc = chk.parse_yaml("a: 1\nb:\n  - x\n  - k: v\nc: |\n  line1\n  line2\nd: true # note\n")
        self.assertEqual(doc, {"a": 1, "b": ["x", {"k": "v"}], "c": "line1\nline2\n", "d": True})

    def test_rejects_flow_style_and_duplicates(self):
        for bad in ("a: [1, 2]\n", "a: 1\na: 2\n", "- a\n"):
            with self.assertRaises(chk.YamlError):
                chk.parse_yaml(bad)


if __name__ == "__main__":
    unittest.main()
