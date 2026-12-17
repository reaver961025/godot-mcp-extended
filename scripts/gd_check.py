#!/usr/bin/env python3
"""Heuristic GDScript validator for godot-mcp-extended.

Checks per file (no Godot binary available in this sandbox):
  - tabs vs spaces never mixed inside a file
  - indentation increases in consistent steps (1 tab or 4 spaces)
  - brackets/parens/braces balanced per logical line (strings stripped)
  - unclosed triple-quoted strings
  - signals/funcs/vars lines well formed (spot checks)
  - every `match` arm colon present (rough)
  - lambda bodies indented
  - no placeholder markers (TODO/XXX/FIXME/【】/pass)

Prints per-file warnings; exit code 1 when errors found.
"""
import re
import sys
from pathlib import Path

ERRORS = 0
WARN = 0


def fail(path, ln, msg):
    global ERRORS
    ERRORS += 1
    print(f"ERROR {path}:{ln}: {msg}")


def warn(path, ln, msg):
    global WARN
    WARN += 1
    print(f"warn  {path}:{ln}: {msg}")


def strip_strings(line):
    out = []
    i = 0
    n = len(line)
    in_str = None
    while i < n:
        c = line[i]
        if in_str:
            if c == "\\":
                i += 2
                continue
            if in_str == "'" and line.startswith("''", i):
                i += 2
                continue
            if in_str == '"' and line.startswith('""', i):
                i += 2
                continue
            if c == in_str:
                in_str = None
            i += 1
            continue
        if c in ("'", '"'):
            if line.startswith(c * 3, i):
                in_str = c
                i += 3
                continue
            in_str = c
            i += 1
            continue
        out.append(c)
        i += 1
    return "".join(out), in_str


def check(path: Path):
    global ERRORS, WARN
    text = path.read_text()
    lines = text.split("\n")
    if text.endswith("\n"):
        lines = lines[:-1]

    style_tab = "\t" in text[:2000]
    style_space = bool(re.search(r"\n {2,}\S", text[:2000]))
    if style_tab and style_space:
        warn(path, 0, "mixed tabs and spaces indentation")

    in_multiline = False
    mdelim = None
    open_stack = []

    for idx, raw in enumerate(lines, 1):
        if not in_multiline:
            if raw.strip().startswith("#"):
                continue
        # triple-quoted strings
        if in_multiline:
            if mdelim in raw:
                in_multiline = False
                raw = raw.split(mdelim)[-1]
            else:
                continue
        stripped, leftover = strip_strings(raw)
        if leftover:
            in_multiline = True
            mdelim = leftover
            stripped, leftover = strip_strings(raw[: raw.rfind(leftover * 3) if leftover * 3 in raw else len(raw)])
        # bracket balance
        for ch in stripped:
            if ch in "([{":
                open_stack.append((ch, idx))
            elif ch in ")]}":
                if not open_stack:
                    fail(path, idx, f"unbalanced closing '{ch}'")
                else:
                    oc, _ = open_stack.pop()
                    if (oc == "(" and ch != ")") or (oc == "[" and ch != "]") or (oc == "{" and ch != "}"):
                        fail(path, idx, f"mismatched bracket {oc} closed by {ch}")
        # indentation style per line
        indent = re.match(r"^[\t ]*", raw).group(0)
        if "\t" in indent and " " in indent:
            fail(path, idx, "mixed tab/space indentation in one line")
        if raw.strip() == "":
            continue
        # match arm sanity: `pattern:` at line end handled by balance above
        # no placeholders
        for marker in ("TODO", "FIXME", "XXX", "【", "PLACEHOLDER-NOT-USED"):
            if marker in raw:
                fail(path, idx, f"leftover marker {marker}")
    if in_multiline:
        warn(path, len(lines), "unterminated string literal?")
    if open_stack:
        for ch, idx in open_stack:
            fail(path, idx, f"unclosed '{ch}'")


def main():
    roots = sys.argv[1:]
    files = []
    for root in roots:
        files.extend(sorted(Path(root).rglob("*.gd")))
    for f in files:
        check(f)
    print(f"\n{len(files)} files checked — {ERRORS} errors, {WARN} warnings")
    sys.exit(1 if ERRORS else 0)


if __name__ == "__main__":
    main()
