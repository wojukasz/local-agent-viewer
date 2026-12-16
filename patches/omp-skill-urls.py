#!/usr/bin/env python3
"""Make @grafana/agento11y-pi count oh-my-pi skill reads.

The extension recognises a skill read by looking the read path up in a catalogue
of skill files that Pi passes in the agent-start event. oh-my-pi passes no such
catalogue and reads skills as skill://<name>, so no read matches and the viewer's
Skills tab stays empty.

This adds one branch to matchSkillRead: a read of skill://<name>[/...] counts as
a use of skill <name>. It changes only the copy of the extension that install.sh
puts under ~/.local/share/coding-agent-o11y/ext, never the one Pi installs.

Usage: omp-skill-urls.py <path to dist/index.js>
Exit: 0 patched or already patched, 3 the file does not look like the pinned version.
"""
import sys

MARK = "/* local-agent-viewer: skill:// reads */"
ANCHOR = "function matchSkillRead(catalog, toolName, args, cwd) {\n  try {\n"
BRANCH = (
    "    " + MARK + "\n"
    "    if (toolName === \"read\" && args && typeof args === \"object\" && typeof args.path === \"string\" && args.path.startsWith(\"skill://\")) {\n"
    "      const first = args.path.slice(8).split(/[\\/?#]/)[0].replace(/:\\d+(?:-\\d+)?$/, \"\");\n"
    "      return validateSkillName(decodeURIComponent(first));\n"
    "    }\n"
)

path = sys.argv[1]
src = open(path, encoding="utf-8").read()
if MARK in src:
    print("already patched")
    sys.exit(0)
if src.count(ANCHOR) != 1:
    print("matchSkillRead not found as expected", file=sys.stderr)
    sys.exit(3)
open(path, "w", encoding="utf-8").write(src.replace(ANCHOR, ANCHOR + BRANCH, 1))
print("patched")
