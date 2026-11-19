#!/usr/bin/env python3
"""Test scripts/sessions-table.py. Run: python3 scripts/test-sessions-table.py"""
import copy
import json
import subprocess
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
SCRIPT = HERE / "sessions-table.py"
SAMPLE = json.loads((HERE / "sessions-table.sample.json").read_text())
GOLDEN = (HERE / "sessions-table.sample.txt").read_text()


def run(data):
    proc = subprocess.run(
        [sys.executable, "-I", str(SCRIPT)],
        input=json.dumps(data),
        capture_output=True,
        text=True,
    )
    return proc.returncode, proc.stdout, proc.stderr


def with_session(**changes):
    data = copy.deepcopy(SAMPLE)
    data["sessions"][0].update(changes)
    return data


class SessionsTable(unittest.TestCase):
    def test_sample_matches_golden_output(self):
        code, out, err = run(SAMPLE)
        self.assertEqual(code, 0, err)
        self.assertEqual(out, GOLDEN)

    def test_sort_order_is_you_classifier_blocked_running_idle(self):
        _, out, _ = run(SAMPLE)
        rows = [line for line in out.splitlines() if line.startswith("| [")]
        ids = [row.split("(#")[1].split(")")[0] for row in rows]
        self.assertEqual(
            ids,
            ["local_aaaa0002", "local_aaaa0003", "local_aaaa0006", "local_aaaa0005",
             "local_aaaa0004", "local_aaaa0001", "local_aaaa0007"],
        )

    def test_archived_row_is_dropped(self):
        _, out, _ = run(SAMPLE)
        self.assertNotIn("Old session", out)
        self.assertTrue(out.startswith("7 open:"))

    def test_counts_line_lists_each_cause(self):
        _, out, _ = run(SAMPLE)
        self.assertEqual(
            out.splitlines()[0],
            "7 open: you 1, classifier 1, host load 1, CI 1, PR 1, none 2",
        )

    def test_green_claim_shows_head_sha(self):
        _, out, _ = run(SAMPLE)
        self.assertIn("PR #22 (green, head b7d0e41)", out)

    def test_green_claim_without_head_fails(self):
        data = copy.deepcopy(SAMPLE)
        del data["sessions"][5]["pr"]["head"]
        code, _, err = run(data)
        self.assertEqual(code, 1)
        self.assertIn("green claim needs the 7 character head sha", err)

    def test_idle_with_no_cause_gets_one_nudge(self):
        _, out, _ = run(SAMPLE)
        self.assertIn("nudge: take work or /all-good", out)
        data = copy.deepcopy(SAMPLE)
        data["sessions"][6]["nudged"] = True
        _, out, _ = run(data)
        self.assertNotIn("nudge: take work", out)
        self.assertIn("leave, nudged", out)

    def test_classifier_is_reported_never_nudged(self):
        _, out, _ = run(SAMPLE)
        row = next(line for line in out.splitlines() if "Webcam app" in line)
        self.assertIn("report to the user, no nudge, no retry", row)

    def test_you_lists_the_exact_question(self):
        _, out, _ = run(SAMPLE)
        self.assertIn("Approve the diagonal wipe design, yes or no?", out)

    def test_you_without_question_fails(self):
        data = copy.deepcopy(SAMPLE)
        del data["sessions"][1]["question"]
        code, _, err = run(data)
        self.assertEqual(code, 1)
        self.assertIn("needs the exact question", err)

    def test_unknown_cause_fails(self):
        code, _, err = run(with_session(cause="bored"))
        self.assertEqual(code, 1)
        self.assertIn("cause must be one of", err)

    def test_cause_without_detail_fails(self):
        code, _, err = run(with_session(cause="tablet"))
        self.assertEqual(code, 1)
        self.assertIn("needs a detail", err)

    def test_host_load_claim_needs_load_above_cores(self):
        data = copy.deepcopy(SAMPLE)
        data["load"] = {"one_minute": 4.0, "cores": 10}
        code, _, err = run(data)
        self.assertEqual(code, 1)
        self.assertIn("not above 10 cores", err)

    def test_ci_cause_needs_live_pr(self):
        code, _, err = run(with_session(cause="CI", detail="pending"))
        self.assertEqual(code, 1)
        self.assertIn("needs the live pr number", err)

    def test_pipe_in_text_does_not_break_the_row(self):
        _, out, _ = run(with_session(doing="a | b"))
        row = next(line for line in out.splitlines() if "Greeter" in line)
        self.assertEqual(row.count("|"), 8)

    def test_doing_is_cut_to_one_line(self):
        _, out, _ = run(with_session(doing="word " * 60))
        row = next(line for line in out.splitlines() if "Greeter" in line)
        self.assertIn("…", row)

    def test_script_offered_column(self):
        _, out, _ = run(SAMPLE)
        self.assertIn("| Script offered |", out)
        webcam = next(line for line in out.splitlines() if "Webcam app" in line)
        self.assertIn("| yes |", webcam)
        osk = next(line for line in out.splitlines() if "OSK UI" in line)
        self.assertIn("| no |", osk)

    def test_you_next_carries_the_question(self):
        _, out, _ = run(SAMPLE)
        row = next(line for line in out.splitlines() if "Diagonal wipe" in line)
        self.assertIn("ask the user: Approve the diagonal wipe design", row)

    def test_bad_json_fails(self):
        proc = subprocess.run(
            [sys.executable, "-I", str(SCRIPT)], input="{", capture_output=True, text=True
        )
        self.assertEqual(proc.returncode, 1)


if __name__ == "__main__":
    unittest.main()
