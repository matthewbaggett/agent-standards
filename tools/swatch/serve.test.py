"""Tests of serve.py: what it serves, what it saves, and what it refuses."""
import http.client
import json
import pathlib
import socket
import subprocess
import sys
import tempfile
import unittest

KIT = pathlib.Path(__file__).resolve().parent
PAGE = '<!doctype html><script type="application/json" id="swatch-questions">{"id": "p"}</script>'


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Serve(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = pathlib.Path(temp.name)
        self.pages, self.out = root / "pages", root / "out"
        self.pages.mkdir()
        (self.pages / "asks.html").write_text(PAGE)
        (self.pages / "plain.html").write_text("<!doctype html><p>no questions</p>")
        self.port = free_port()
        self.host = f"127.0.0.1:{self.port}"
        self.server = subprocess.Popen(
            [sys.executable, "-I", str(KIT / "serve.py"), str(self.pages), "--out", str(self.out), "--port", str(self.port)],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.addCleanup(self.stop)
        self.assertIn("serving", self.server.stderr.readline())

    def stop(self):
        self.server.kill()
        self.server.communicate()

    def call(self, method, path, body=None, headers=None):
        link = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        try:
            link.request(method, path, body, headers or {})
            reply = link.getresponse()
            return reply.status, reply.read().decode()
        finally:
            link.close()

    def post(self, path, data, origin=None):
        body = data if isinstance(data, str) else json.dumps(data)
        return self.call("POST", path, body, {"Origin": origin or f"http://{self.host}"})

    def test_panel_only_on_a_page_with_questions(self):
        self.assertIn("/__kit/decide.js", self.call("GET", "/asks.html")[1])
        plain = self.call("GET", "/plain.html")[1]
        self.assertNotIn("/__kit/decide.js", plain)
        self.assertIn("/__stamp", plain)
        self.assertIn("function swatchRound", self.call("GET", "/__kit/decide.js")[1])

    def test_stamp_changes_with_the_file(self):
        before = self.call("GET", "/__stamp?f=/asks.html")[1]
        (self.pages / "asks.html").write_text(PAGE + "<p>changed</p>")
        self.assertNotEqual(before, self.call("GET", "/__stamp?f=/asks.html")[1])

    def test_save_writes_a_file_and_prints_a_line(self):
        self.assertEqual(200, self.post("/__save", {"id": "p", "notes": "hi"})[0])
        line = self.server.stdout.readline().split()
        self.assertEqual("SAVED", line[0])
        saved = json.loads(pathlib.Path(line[1]).read_text())
        self.assertEqual("hi", saved["notes"])
        self.assertIn("saved_at", saved)

    def test_still_open_is_reported(self):
        self.assertEqual(200, self.post("/__stillopen", {"id": "p"})[0])
        self.assertEqual("STILLOPEN p", self.server.stdout.readline().strip())

    def test_state_keeps_the_latest_entry_of_this_page_only(self):
        first = {"id": "p", "designs": [{"id": "d", "decision": "reject"}], "answers": [{"id": "q", "value": "a"}]}
        self.post("/__save", first)
        self.post("/__save", {"id": "p", "designs": [{"id": "d", "decision": "accept"}]})
        self.post("/__save", {"id": "p-two", "designs": [{"id": "d", "decision": "reject"}]})
        state = json.loads(self.call("GET", "/__state?id=p")[1])
        self.assertEqual("accept", state["designs"]["d"]["decision"])
        self.assertEqual("a", state["answers"]["q"]["value"])

    def test_the_set_is_listed_in_one_place(self):
        self.assertIn("Waiting for your answer", self.call("GET", "/")[1])
        listed = json.loads(self.call("GET", "/__list")[1])
        self.assertEqual([("asks.html", "p")], [(p["name"], p["spec"]["id"]) for p in listed])

    def test_refusals(self):
        self.assertEqual(403, self.post("/__save", {"id": "p"}, origin="http://elsewhere.example")[0])
        self.assertEqual(403, self.call("POST", "/__save", "{}")[0])
        self.assertEqual(403, self.call("GET", "/asks.html", headers={"Host": "elsewhere.example"})[0])
        self.assertEqual(400, self.post("/__save", {"id": "../x"})[0])
        self.assertEqual(400, self.post("/__save", "not json")[0])
        self.assertEqual(400, self.post("/__save", {"id": "p", "notes": "x" * 70000})[0])
        self.assertEqual(400, self.call("GET", "/__state?id=../x")[0])
        self.assertFalse(self.out.exists())


if __name__ == "__main__":
    unittest.main()
