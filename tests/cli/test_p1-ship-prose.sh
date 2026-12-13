#!/bin/bash
# p1-ship-prose: three places in the skills say what the check record (phase 1) and the plan's lanes (phase 2) made
# untrue: a ship that always gates, two instructions for the moment after a builder's rebase, and a lane kept in the
# design field. Each now names what replaced it, in no more words than the three files had. Reads files only: no beads,
# no fixture.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
R="$TESTS_DIR/.."
SHIP="$R/skills/factory-ship/SKILL.md"; SWARM="$R/skills/factory/reference/swarm.md"; BEADS="$R/skills/factory/reference/beads.md"

echo "  skills/factory-ship/SKILL.md"
check "p1-ship-prose: the ship skill no longer describes a ship that always runs the gate" python3 - "$SHIP" <<'PY'
import sys
s = open(sys.argv[1]).read()
step1 = s[s.index("## 1. Check that it is ready"):s.index("## 1b.")]
assert "It runs the gate where" not in s
# step 1 sent the session to gate by hand a tree the ship then gated again
assert "re-run the gate" not in step1 and "run the full gate again" not in step1, step1
PY
check "p1-ship-prose: the ship skill names koujou gate's record: no gate on a tree that passed, the Fast gate after Markdown-only commits" bash -c '
  l="$(grep -F "carries on through steps 3 to 5" "$0")" || exit 1
  grep -qF "\`koujou gate\`" <<<"$l" && grep -q "not on a tree its record shows passed" <<<"$l" && grep -q "Fast gate for .*Markdown-only commits since" <<<"$l"' "$SHIP"

echo "  skills/factory/reference/swarm.md"
check "p1-ship-prose: the swarm protocol no longer has a second instruction for the moment after a builder's rebase" bash -c '
  ! grep -q "acceptance command and the Fast gate again" "$0"' "$SWARM"
check "p1-ship-prose: after its rebase a builder runs koujou gate, as its step 8 does" bash -c '
  l="$(grep -F "**Rebase your own branch onto the epic branch**" "$0")" || exit 1
  grep -qF "Then run \`env KOUJOU_ROLE=builder koujou gate\`" <<<"$l" || exit 1
  grep -qF "\`env KOUJOU_ROLE=builder koujou gate\`" "$1"' "$SWARM" "$R/agents/factory-builder.md"

echo "  a task's lane"
check "p1-ship-prose: neither the beads conventions nor the swarm protocol gives a task's lane as its design field" bash -c '
  ! grep -q "design. field lists the files" "$1" && ! grep -q "design field names the task it shares with" "$1" || exit 1
  l="$(grep "^Fields: " "$0")" || exit 1
  ! grep -q "files expected to change" <<<"$l"' "$BEADS" "$SWARM"
check "p1-ship-prose: the beads conventions name the lane metadata, a JSON list of globs, with shares and covers" bash -c '
  l="$(grep "^Fields: " "$0")" || exit 1
  grep -qF "\`lane\` metadata" <<<"$l" && grep -q "JSON list of globs" <<<"$l" && grep -qF "\`shares\`" <<<"$l" && grep -qF "\`covers\`" <<<"$l"' "$BEADS"
check "p1-ship-prose: the swarm protocol's section 1 names the lane metadata, shares, and the branch koujou land returns" python3 - "$SWARM" <<'PY'
import sys
s = open(sys.argv[1]).read()
one = s[s.index("## 1. Lanes"):s.index("## 2.")]
assert "`lane` metadata" in one and "`shares`" in one, one
assert "`koujou land` returns a branch that changes a file in another task's lane" in one, one
PY

echo "  words"
# 2210, 1079 and 1126 words before the change: what it adds, it cuts in the same files.
check "p1-ship-prose: the three files have no more words than before the change" python3 - "$SHIP" "$SWARM" "$BEADS" <<'PY'
import sys
words = sum(len(open(f).read().split()) for f in sys.argv[1:])
assert words <= 2210 + 1079 + 1126, words
PY

finish
