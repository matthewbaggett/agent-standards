"""Serve a folder of swatches on 127.0.0.1, with live reload and an answer panel.

Usage: `serve.py FOLDER --out ANSWERS --port 8765`.

A page with a `swatch-questions` block gets the panel of decide.js. A save writes
one JSON file to ANSWERS. Then the server prints one line:

    SAVED /path/to/<id>-<time>.json
    STILLOPEN <id>      (the browser refused to close the tab)

A page reloads only when its own file changes. FOLDER/src/build.py is optional. The
server runs it when src/NAME.src.html is newer than NAME.html.
"""
import argparse
import datetime
import functools
import http.server
import json
import pathlib
import re
import subprocess
import sys
import urllib.parse

KIT = pathlib.Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("folder", type=pathlib.Path)
parser.add_argument("--out", type=pathlib.Path, required=True)
parser.add_argument("--port", type=int, default=8765)
ARGS = parser.parse_args()
ROOT = ARGS.folder.resolve()
OUT = ARGS.out.resolve()
HOST = f"127.0.0.1:{ARGS.port}"

RELOAD = """<script>
(() => {
  const key = 'live:' + location.pathname;
  const controls = () => [...document.querySelectorAll('input,select')];
  const value = e => e.type === 'checkbox' || e.type === 'radio' ? e.checked : e.value;
  addEventListener('load', () => {
    const kept = JSON.parse(sessionStorage.getItem(key) || 'null');
    if (!kept) return;
    sessionStorage.removeItem(key);
    controls().forEach((e, i) => {
      if (i >= kept.values.length || value(e) === kept.values[i]) return;
      if (typeof kept.values[i] === 'boolean') e.checked = kept.values[i]; else e.value = kept.values[i];
      e.dispatchEvent(new Event('input', {bubbles: true}));
      e.dispatchEvent(new Event('change', {bubbles: true}));
    });
    setTimeout(() => scrollTo(kept.x, kept.y), 50);
  });
  let first;
  setInterval(async () => {
    try {
      const reply = await fetch('/__stamp?f=' + encodeURIComponent(location.pathname), {cache: 'no-store'});
      const stamp = await reply.text();
      if (first === undefined) first = stamp;
      else if (stamp !== first && stamp !== '0') {
        sessionStorage.setItem(key, JSON.stringify({x: scrollX, y: scrollY, values: controls().map(value)}));
        location.reload();
      }
    } catch (e) { /* the server is away: keep the page as it is */ }
  }, 1000);
})();
</script>"""


def pages():
    """Each page of the folder that asks a question, with its question block."""
    found = []
    for page in sorted(ROOT.glob("*.html")):
        build_if_stale(page.stem)
        block = re.search(r'<script type="application/json" id="swatch-questions">(.*?)</script>',
                          page.read_text(errors="replace"), re.S)
        try:
            spec = json.loads(block.group(1)) if block else None
        except ValueError:
            spec = None
        if isinstance(spec, dict) and re.fullmatch(r"[a-z0-9-]{1,40}", str(spec.get("id", ""))):
            found.append({"name": page.name, "spec": spec})
    return found


def build_if_stale(name):
    source, page, build = ROOT / "src" / f"{name}.src.html", ROOT / f"{name}.html", ROOT / "src" / "build.py"
    if build.is_file() and source.is_file() and (not page.is_file() or source.stat().st_mtime > page.stat().st_mtime):
        # Its output must not reach stdout: each stdout line is an event for the session.
        subprocess.run([sys.executable, "-I", str(build)], check=False, stdout=sys.stderr)


def settled_so_far(ident):
    """The latest saved entry of each design and question of one page, over all its saves."""
    saves = []
    for path in OUT.glob(f"{ident}-*.json"):
        try:
            data = json.loads(path.read_text())
            if data["id"] == ident:
                saves.append((data.get("saved_at", ""), path.name, data))
        except (OSError, ValueError, KeyError, TypeError):
            continue
    state = {"designs": {}, "answers": {}}
    for _, _, data in sorted(saves, key=lambda s: s[:2]):
        for kind in state:
            for entry in data.get(kind, []):
                state[kind][entry["id"]] = {**entry, "saved_at": data.get("saved_at", "")}
    return state


class Handler(http.server.SimpleHTTPRequestHandler):
    def reply(self, body, kind="text/plain", status=200):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def local(self):
        # Another site could name this address through DNS. Serve only the real host.
        return self.headers.get("Host") == HOST

    def do_GET(self):
        if not self.local():
            return self.reply(b"wrong host", status=403)
        url = urllib.parse.urlsplit(self.path)
        if url.path == "/__kit/decide.js":
            return self.reply((KIT / "decide.js").read_bytes(), "text/javascript; charset=utf-8")
        if url.path == "/":
            return self.reply((KIT / "set.html").read_bytes(), "text/html; charset=utf-8")
        if url.path == "/__list":
            return self.reply(json.dumps(pages()).encode(), "application/json")
        if url.path == "/__state":
            ident = urllib.parse.parse_qs(url.query).get("id", [""])[0]
            if not re.fullmatch(r"[a-z0-9-]{1,40}", ident):
                return self.reply(b"bad id", status=400)
            return self.reply(json.dumps(settled_so_far(ident)).encode(), "application/json")
        asked = urllib.parse.parse_qs(url.query).get("f", [""])[0] if url.path == "/__stamp" else url.path
        name = pathlib.PurePosixPath(urllib.parse.unquote(asked)).name
        page = ROOT / name
        if name.endswith(".html"):
            build_if_stale(name[:-5])
        if url.path == "/__stamp":
            return self.reply(str(page.stat().st_mtime_ns if page.is_file() else 0).encode())
        if name.endswith(".html") and url.path == "/" + name and page.is_file():
            body = page.read_bytes()
            extra = RELOAD
            if b'id="swatch-questions"' in body:
                extra += '<script src="/__kit/decide.js"></script>'
            return self.reply(body + extra.encode(), "text/html; charset=utf-8")
        return super().do_GET()

    def do_POST(self):
        # Only a page of this server may save: a browser always sends Origin with a POST.
        if not self.local() or self.headers.get("Origin") != f"http://{HOST}":
            return self.reply(b"refused", status=403)
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= 65536:
                raise ValueError("size")
            data = json.loads(self.rfile.read(length))
            ident = data["id"]
            if not re.fullmatch(r"[a-z0-9-]{1,40}", ident):
                raise ValueError("id")
        except (ValueError, KeyError, TypeError):
            return self.reply(b"bad request", status=400)
        if self.path == "/__stillopen":
            print(f"STILLOPEN {ident}", flush=True)
            return self.reply(b"ok")
        if self.path != "/__save":
            return self.reply(b"no such path", status=404)
        OUT.mkdir(parents=True, exist_ok=True)
        now = datetime.datetime.now().astimezone()
        data["saved_at"] = now.isoformat(timespec="seconds")
        target = OUT / f"{ident}-{now:%Y%m%d-%H%M%S-%f}.json"
        target.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
        print(f"SAVED {target}", flush=True)
        return self.reply(b"ok")

    def log_message(self, *args):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", ARGS.port), functools.partial(Handler, directory=str(ROOT)))
print(f"serving {ROOT} on http://{HOST}/", file=sys.stderr, flush=True)
server.serve_forever()
