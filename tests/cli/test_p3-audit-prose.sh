#!/bin/bash
# p3-audit-prose: five places where the session's instructions did not match the wave as built. A wave that stopped
# on the budget is not started again; a bead another task depends on is a task of the wave, never a fix by hand;
# after a panel's tally the session asks koujou converge again; a backlog pass is not built by a wave yet and ends
# BLOCKED; and a reviewer in a wave diffs against the epic's branch and chooses its own scratch folder and port.
# Reads files only: no beads, no fixture.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
R="$TESTS_DIR/.."
B="$R/skills/factory-run/steps/build.md"; V="$R/skills/factory-run/steps/validate.md"
S="$R/skills/factory-run/SKILL.md"; REVIEWER="$R/agents/factory-reviewer.md"

echo "  skills/factory-run/steps/build.md"
check "p3-audit-prose: on a stop the session reads why: the budget starts no other wave and stops (headless: STOP); a gate or an outside blocker follows koujou next" python3 - "$B" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
row = re.search(r"^- \*\*`stop`\*\*: (.*)$", s, re.M).group(1)
y, b, n, t, g, k = (row.find(x) for x in ("`why`", "The budget", "start no other wave", "`STOP`", "blocker outside the epic", "`koujou next <epic>`"))
assert -1 < y < b < n < t < g < k, (y, b, n, t, g, k)   # the reason first, then what each one means
assert "tell the user" in row[n:g], row
PY
check "p3-audit-prose: a bead another task depends on is never fixed by hand: it is a task of the wave, and koujou wave take is why" python3 - "$B" <<'PY'
import sys
s = open(sys.argv[1]).read()
small = s[s.index("### Small fixes go small"):]
small = small[:small.index("\n### ")]
assert "another task depends on" in small and "never fixed by hand" in small and "task of the wave" in small, small
assert "`koujou wave take` gives a dependent only when its blocker is merged on the epic branch" in small, small
PY

echo "  skills/factory-run/steps/validate.md"
check "p3-audit-prose: a stuck bug's row runs koujou converge again after koujou panel tally, and follows what it says" python3 - "$V" <<'PY'
import sys
s = open(sys.argv[1]).read()
row = [l for l in s.splitlines() if l.startswith("| `stuck <bug>` |")][0]
t, c = row.find("`koujou panel tally <panel>`"), row.find("`koujou converge <epic>` again")
assert -1 < t < c, (t, c)
assert "follow what it says now" in row[c:], row
inside = s[s.index("<!-- protected: budgets -->"):]
assert row in inside[:inside.index("<!-- /protected -->")]   # still in the table the guard watches
PY

echo "  skills/factory-run/SKILL.md"
check "p3-audit-prose: the run skill says a pass is not built by a wave yet (koujou wave takes an epic only) and ends BLOCKED with that reason" python3 - "$S" <<'PY'
import sys
s = open(sys.argv[1]).read()
works = s[s.index("## What a run works on"):s.index("## 0. Preflight")]
line = [l for l in works.splitlines() if "--label factory:pass-<n>" in l][0]
w = line.find("`koujou wave` takes an epic only")
assert w > line.find("--label factory:pass-<n>") > -1, line
rest = line[w:w + 160]
assert "not built by a wave yet" in rest and "`BLOCKED` with that reason" in rest, rest
PY

echo "  agents/factory-reviewer.md"
check "p3-audit-prose: a reviewer in a wave diffs against the epic's branch, and chooses its scratch folder and a free port where the product needs them" python3 - "$REVIEWER" <<'PY'
import sys
s = open(sys.argv[1]).read()
brief = s[s.index("## What the brief gives you"):s.index("## Review in two passes")]
line = [l for l in brief.splitlines() if l.startswith("The task id, the worktree path and branch, the base to diff against")][0]
w = line.index("In a wave")
assert "the base is the epic's branch" in line[w:], line
assert "a scratch folder and a free port are yours to choose where the product needs them" in line[w:], line
inside = s[s.index("<!-- protected: reviewer -->"):s.index("<!-- /protected -->")]
assert line in inside
PY

echo "  the static tier and the words"
check "p3-audit-prose: the static tier fails on none of the four files (every command they name exists)" bash -c '
  python3 "$0/tests/static/check.py" > "$1/static.out" 2>&1; grep -q "^  static: " "$1/static.out" || exit 1
  ! grep "^  FAIL" "$1/static.out" | grep -E "steps/(build|validate)\.md|factory-run/SKILL\.md|factory-reviewer"' "$R" "$WORK"
# What the four files held before this task, on the phase branch it was cut from (wc -w): each sentence was changed
# where it stood, and the five rules may cost no more than 60 words between them.
BEFORE=8723
check "p3-audit-prose: the four files hold no more than 60 words above what they held before the change" bash -c '[ "$(cat "$@" | wc -w)" -le "$(($0 + 60))" ]' "$BEFORE" "$B" "$V" "$S" "$REVIEWER"
finish
