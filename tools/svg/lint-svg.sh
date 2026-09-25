#!/usr/bin/env bash
# Canonical copy: agent-standards/tools/svg/lint-svg.sh. Symlink it into a consuming project
# as `bin/lint-svg.sh`. See agent-standards/README.md, section "Vector image lint".
#
# Check that each SVG file the repo tracks is an image a browser can show.
#
# Why: in one consuming repo, a render script put a <style> block inside the <svg ...> open
# tag, because Graphviz 16.1 writes that tag over two lines. All 8 diagrams were broken XML.
# Browsers and the forge showed each one as a broken image, and no check found them.
#
# Blocking checks (each one sets a non-zero exit):
#   1. The file is well-formed XML.
#   2. The root element is <svg> in the SVG namespace (http://www.w3.org/2000/svg).
#   3. The root element has a viewBox attribute. Without it, the image does not scale in
#      Markdown.
#
# Advisory check (prints, never fails):
#   4. The file has a <style> block with prefers-color-scheme, but an element also sets a
#      fixed fill or stroke colour as an attribute. A CSS rule can override that attribute, so
#      a person must look at it.
#
# The parser is Python 3's standard xml.parsers.expat. It needs no install on a CI runner
# image or on macOS. xmllint needs the libxml2-utils package on a Debian-based runner.
# expat does not load an external DTD, so a Graphviz DOCTYPE line causes no network access.
#
# Scope: with no arguments, every *.svg file in `git ls-files`. The script skips symlinks,
# submodules, and any path under vendor/ or node_modules/. With arguments, it checks only the
# files you give.
#
# Usage: bin/lint-svg.sh [<file.svg>...]
# Exit 0 = no blocking fault. 1 = at least one blocking fault. 2 = the script cannot run.

set -euo pipefail

if ! command -v python3 >/dev/null 2>&1; then
  echo "lint-svg: python3 is not on PATH. Install Python 3 to run this check." >&2
  exit 2
fi

files=()
if [ "$#" -gt 0 ]; then
  files=("$@")
else
  # Not the script's own directory: a consuming repo symlinks this file into its bin/, and the
  # symlink target is inside the submodule. The git top level is the repo to check.
  root="$(git rev-parse --show-toplevel)"
  cd "$root"
  # Mode 100644 or 100755 is a regular file. 120000 is a symlink, 160000 is a submodule.
  while IFS= read -r -d '' entry; do
    mode="${entry%% *}"
    path="${entry#*$'\t'}"
    case "$mode" in 100644 | 100755) ;; *) continue ;; esac
    case "/$path" in */vendor/* | */node_modules/*) continue ;; esac
    files+=("$path")
  done < <(git ls-files -s -z -- '*.svg' '*.SVG')
fi

if [ "${#files[@]}" -eq 0 ]; then
  echo "lint-svg: no SVG files to check."
  exit 0
fi

python3 - "${files[@]}" <<'PY'
import re
import sys
import xml.parsers.expat

SVG_NS = "http://www.w3.org/2000/svg"
SEP = " "
FIXED_COLOUR = re.compile(r"^\s*(#[0-9a-fA-F]{3,8}|rgba?\(|hsla?\(|[a-zA-Z]+)\s*")
NOT_FIXED = {"none", "currentcolor", "inherit", "transparent", "context-fill", "context-stroke"}

faults = 0
advisories = 0


def fixed_colour(value):
    v = value.strip()
    if v.lower() in NOT_FIXED or v.startswith("url(") or v.startswith("var("):
        return False
    return bool(FIXED_COLOUR.match(v))


def check(path):
    global faults, advisories
    state = {"root": None, "style": False, "in_style": False, "css": [], "fixed": []}
    parser = xml.parsers.expat.ParserCreate(namespace_separator=SEP)

    def start(name, attrs):
        line = parser.CurrentLineNumber
        if state["root"] is None:
            state["root"] = (name, attrs, line)
        if name == SVG_NS + SEP + "style":
            state["in_style"] = True
        for key in ("fill", "stroke"):
            if key in attrs and fixed_colour(attrs[key]):
                state["fixed"].append((line, key, attrs[key]))

    def end(name):
        if name == SVG_NS + SEP + "style":
            state["in_style"] = False

    def text(data):
        if state["in_style"]:
            state["css"].append(data)

    parser.StartElementHandler = start
    parser.EndElementHandler = end
    parser.CharacterDataHandler = text

    try:
        with open(path, "rb") as handle:
            parser.ParseFile(handle)
    except OSError as err:
        print(f"{path}:0:0: error: cannot read the file ({err.strerror})")
        faults += 1
        return
    except xml.parsers.expat.ExpatError as err:
        message = xml.parsers.expat.ErrorString(err.code)
        print(f"{path}:{err.lineno}:{err.offset + 1}: error: the XML parser stopped: {message}")
        faults += 1
        return

    name, attrs, line = state["root"]
    if name != SVG_NS + SEP + "svg":
        shown = name.split(SEP)[-1]
        ns = name.split(SEP)[0] if SEP in name else "no namespace"
        print(f"{path}:{line}:1: error: the root element is <{shown}> in {ns}. "
              f"It must be <svg> in {SVG_NS}")
        faults += 1
        return
    if "viewBox" not in attrs:
        print(f"{path}:{line}:1: error: the root <svg> has no viewBox attribute. "
              "Add one, so that the image scales in Markdown")
        faults += 1

    if "prefers-color-scheme" in "".join(state["css"]) and state["fixed"]:
        first_line, key, value = state["fixed"][0]
        count = len(state["fixed"])
        print(f"{path}:{first_line}:1: advisory: the <style> block supports light and dark "
              f"themes, but {count} element(s) set a fixed fill or stroke colour. The first "
              f"one is {key}=\"{value}\". Make sure that a CSS rule overrides each one")
        advisories += 1


for arg in sys.argv[1:]:
    check(arg)

total = len(sys.argv) - 1
if faults:
    print(f"lint-svg: {faults} blocking fault(s) in {total} SVG file(s).")
    sys.exit(1)
print(f"lint-svg: {total} SVG file(s) are well-formed, with an SVG root and a viewBox. "
      f"{advisories} advisory note(s).")
PY
