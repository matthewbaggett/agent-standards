#!/usr/bin/env python3
"""Build a question page: template.html + project name -> index.html, and card documents.

build.py PROJECT OUT [--envs environments.json] [questions.json]

environments.json is a list of {"name", "url"} (url optional): the choices of the ask box.

questions.json is a list of card objects (see SKILL.md). A picture may give "file", a local
path. The script copies it to OUT/img, and you publish it with the page. The script writes
each card to OUT/db/<id>.json. Store that file in the database collection "questions".
"""
import colorsys
import hashlib
import html
import json
import pathlib
import shutil
import sys


def pastel(name, lightness, saturation):
    """A colour whose hue comes from the project name."""
    hue = int(hashlib.sha256(name.strip().lower().encode()).hexdigest()[:8], 16) % 360
    rgb = colorsys.hls_to_rgb(hue / 360, lightness, saturation)
    return "#" + "".join(f"{round(c * 255):02x}" for c in rgb)


def main(project, out, questions=None, envs=None):
    here = pathlib.Path(__file__).resolve().parent
    out = pathlib.Path(out)
    (out / "img").mkdir(parents=True, exist_ok=True)
    (out / "db").mkdir(exist_ok=True)
    page = (here / "template.html").read_text()
    page = page.replace("{{PROJECT}}", html.escape(project, quote=True))
    page = page.replace("{{BG_LIGHT}}", pastel(project, 0.92, 0.60))
    page = page.replace("{{BG_DARK}}", pastel(project, 0.09, 0.22))
    listed = json.loads(pathlib.Path(envs).read_text()) if envs else []
    page = page.replace("{{ENVS}}", json.dumps(listed).replace("<", "\\u003c"))
    (out / "index.html").write_text(page)
    cards = json.loads(pathlib.Path(questions).read_text()) if questions else []
    ids = [c["id"] for c in cards]
    assert len(ids) == len(set(ids)), "question ids must be unique"
    for n, card in enumerate(cards, 1):
        for picture in card.get("pictures", []):
            source = picture.pop("file", None)
            if source:
                name = f"{card['id']}-{pathlib.Path(source).name}"
                shutil.copyfile(source, out / "img" / name)
                picture["src"] = "img/" + name
        card.setdefault("order", n * 10)
        (out / "db" / f"{card.pop('id')}.json").write_text(json.dumps(card))
    print(f"{out / 'index.html'}: {len(cards)} card documents, background {pastel(project, 0.92, 0.60)}")


if __name__ == "__main__":
    args, envs = sys.argv[1:], None
    if "--envs" in args:
        i = args.index("--envs")
        envs = args[i + 1]
        del args[i:i + 2]
    main(*args, envs=envs)
