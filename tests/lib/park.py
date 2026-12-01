#!/usr/bin/env python3
"""park.py get <bead> | set <bead> <marker> <arg> [<why>] | clear <bead>: a loop park as beads holds it (label
factory:parked, metadata `parked`), for the CLI tests. get prints the park as JSON, or exits 1 when the bead has none."""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "bin"))
import koujou_lib as lib  # noqa: E402

cmd, bead, rest = sys.argv[1], sys.argv[2], sys.argv[3:]
if cmd == "get":
    got = {v["bead"]: v for v in lib.parks(lib.export()).values()}.get(bead)
    if got is None:
        sys.exit(1)
    print(json.dumps(got))
elif cmd == "set":
    why = rest[2] if len(rest) > 2 else f"{rest[0]} {rest[1]}"
    sys.exit(lib.park_write(bead, {"marker": rest[0], "arg": rest[1], "at": lib.stamp(), "why": why}).returncode)
elif cmd == "clear":
    sys.exit(lib.park_clear(bead).returncode)
