#!/bin/bash
# p0-docs: the docs say what phase 0 built: the CHANGELOG entry with its expected effect and the lines it adds to bin/,
# the new helpers in AGENTS.md's layout, gate/close/defer and the record on the loop's architecture page, and how the
# CLI tier is laid out, written and run one task at a time. Reads files only: no beads, no fixture.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
R="$TESTS_DIR/.."

echo "  CHANGELOG.md"
check "p0-docs: the CHANGELOG has a phase 0 entry, with an expected effect and the lines it adds to bin/" python3 - "$R/CHANGELOG.md" <<'PY'
import re, sys
entry = [e for e in open(sys.argv[1]).read().split("\n## ")[1:] if "phase 0" in e.splitlines()[0]][0]
assert re.search(r"\*\*Expected effect:\*\*.*[A-Za-z]", entry)   # the label alone states no effect
# What the entry says phase 0 adds is the total it states less the baseline. It is held to its own sum, not to the lines
# bin/ has now: later phases add to bin/, and this entry stays as written.
line = [l for l in entry.splitlines() if "Lines in `bin/`" in l][0]
added, total, base = (int(n.replace(",", "")) for n in re.search(
    r"phase 0 adds ([\d,]+).* ([\d,]+) lines against the baseline of ([\d,]+)", line).groups())
assert base == 4165 and added == total - base, line
PY

echo "  AGENTS.md"
check "p0-docs: AGENTS.md's bin/ row names the gate, close and defer helpers" python3 - "$R/AGENTS.md" <<'PY'
import re, sys
row = [l for l in open(sys.argv[1]) if l.startswith("| `bin/` |")][0]
helpers = re.search(r"python helpers: ([a-z, ]+),? on", row).group(1)
assert {"gate", "close", "defer"} <= {h.strip() for h in helpers.split(",")}, helpers
PY

echo "  docs/design/loop-architecture.html"
A="$R/docs/design/loop-architecture.html"
check "p0-docs: the architecture page names koujou gate, koujou close and koujou defer" bash -c 'for c in gate close defer; do grep -q "koujou $c" "$0" || exit 1; done' "$A"
check "p0-docs: the architecture page names the keys the loop writes: session_log, waits, asks" bash -c 'for k in session_log waits asks; do grep -q "<code>$k</code>" "$0" || exit 1; done' "$A"
check "p0-docs: the architecture page's What is live panel names phase 0's commands" python3 - "$A" <<'PY'
import sys
s = open(sys.argv[1]).read()
live = s[s.index("What is live"):]
live = live[:live.index("</div></div>")]
assert all(f"koujou {c}" in live for c in ("gate", "close", "defer")), live
PY

echo "  tests/README.md and FACTORY.md"
T="$R/tests/README.md"
check "p0-docs: tests/README.md says how one task's checks run alone" grep -qF "KOUJOU_CHECK='^<task>:' tests/run.sh cli" "$T"
check "p0-docs: tests/README.md says how one file runs" grep -qF 'bash tests/cli/test_<area>.sh' "$T"
check "p0-docs: tests/README.md says a new CLI file starts from tests/lib/cli.sh" grep -qF '. "$(dirname "$0")/../lib/cli.sh"' "$T"
check "p0-docs: tests/README.md and FACTORY.md name the CLI tier tests/cli/test_*.sh, not one file" bash -c 'for f; do grep -qF "tests/cli/test_*.sh" "$f" && ! grep -qF "tests/cli/test_koujou.sh" "$f" || exit 1; done' _ "$T" "$R/FACTORY.md"
check "p0-docs: tests/README.md says a test file depends on no other file and a fixture is the smallest that shows the behaviour" bash -c 'grep -qi "depends on no other file" "$0" && grep -qi "smallest thing that shows the behaviour" "$0" && grep -qi "fails without it" "$0"' "$T"

finish
