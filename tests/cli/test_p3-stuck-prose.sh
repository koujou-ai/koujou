#!/bin/bash
# p3-stuck-prose: five places in the skills still described what the panel and the wave replaced. A stuck task goes
# to the panel with no gate, where the session gated it and told the user; the overview and the run skill say tasks
# are cut for width, as the plan skill cuts them; a fix round's bugs are built and landed by a wave, where the session
# continued or spawned a builder; the swarm protocol names the code that checks lanes and lands (koujou wave take,
# koujou wave report); and the beads conventions list the wave's keys. Reads files only: no beads, no fixture.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
R="$TESTS_DIR/.."
RUN="$R/skills/factory-run/SKILL.md"; BUILD="$R/skills/factory-run/steps/build.md"; VAL="$R/skills/factory-run/steps/validate.md"
CORE="$R/skills/factory/SKILL.md"; SWARM="$R/skills/factory/reference/swarm.md"; BEADS="$R/skills/factory/reference/beads.md"

echo "  stuck goes to the panel"
check "p3-stuck-prose: Stuck puts the task to the panel (koujou panel open, the workflow koujou-panel, koujou panel tally), in that order" python3 - "$RUN" <<'PY'
import sys
s = open(sys.argv[1]).read()
stuck = s[s.index("### Stuck"):]
stuck = stuck[:stuck.index("\n<!-- protected: one-way -->")]
o, w, t = (stuck.find(x) for x in ("koujou panel open <task>", "`koujou-panel`", "`koujou panel tally <panel>`"))
assert -1 < o < w < t, (o, w, t)
assert "returns it as `stuck`" in stuck, stuck   # the wave's outcome is one of the ways in
PY
check "p3-stuck-prose: Stuck creates no gate and no longer has the session tell the user about a stuck task" python3 - "$RUN" <<'PY'
import sys
s = open(sys.argv[1]).read()
stuck = s[s.index("### Stuck"):]
stuck = stuck[:stuck.index("\n<!-- protected: one-way -->")]
assert "bd gate create" not in stuck and "bd unclaim" not in stuck, stuck
assert "Create no gate" in stuck and "retry" in stuck, stuck      # and why: a retry cannot start behind one
assert "Tell the user about stuck tasks" not in s and "a stuck task nothing else can pass" not in s
assert "tells the user" in stuck, stuck                          # code does, at the tally
PY
check "p3-stuck-prose: build.md sends a task the wave returns as stuck to the panel, with no gate" python3 - "$BUILD" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
row = re.search(r"^- \*\*`stuck`\*\*: (.*)$", s, re.M).group(1)
assert "Do the rest of" not in s, row
assert "panel" in row and "*Stuck*" in row and "no gate" in row, row
assert "what the user is told" not in s
PY
check "p3-stuck-prose: beads.md no longer has factory:stuck waiting on the user, or a gate for a stuck task" python3 - "$BEADS" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
label = re.search(r"`factory:stuck` \(([^)]*)\)", s).group(1)
assert "waiting on the user" not in label and "`koujou panel`" in label, label
gates = [l for l in s.splitlines() if "Use gates for:" in l][0]
assert "stuck" not in gates, gates
PY

echo "  width"
check "p3-stuck-prose: neither the overview nor the run skill says the plan makes few larger tasks; both say width" python3 - "$CORE" "$RUN" <<'PY'
import re, sys
for path in sys.argv[1:]:
    s = open(path).read()
    assert not re.search(r"few(er)?,? larger tasks", s, re.I), path
core, run = (open(p).read() for p in sys.argv[1:])
lean = [l for l in core.splitlines() if l.startswith("- **Lean, inside a budget.**")][0]
assert "width" in lean, lean
most = [l for l in run.splitlines() if l.startswith("- **At most `max_parallel_builders` builders")][0]
assert "width" in most, most
PY

echo "  the fix loop"
check "p3-stuck-prose: the fix loop no longer has the session continue a lane's builder by message or spawn one" python3 - "$VAL" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
loop = s[s.index("### The fix loop"):]
loop = loop[:loop.index("\n<!-- protected: validator -->")]
for gone in (r"SendMessage", r"--resumed", r"spawn one", r"Give a lane's bugs", r"--outcome withdrawn", r"before cutting fix worktrees"):
    assert not re.search(gone, loop), gone
assert "brief its builder" not in s
PY
check "p3-stuck-prose: a round's bugs, and a deeper bug, are built and landed by the next wave" python3 - "$VAL" <<'PY'
import sys
s = open(sys.argv[1]).read()
loop = s[s.index("### The fix loop"):]
loop = loop[:loop.index("\n<!-- protected: validator -->")]
assert "the next wave builds and lands them" in loop and "`steps/build.md`" in loop, loop
assert "you continue no builder and start none" in loop, loop
assert "*Small fixes go small*" in loop, loop                    # the one fix that is still the session's
stack = [l for l in s.splitlines() if l.startswith("**Bugs stack.**")][0]
assert "built, reviewed and landed" not in stack and "its builder continues" not in stack, stack
assert "the next wave builds and lands the deeper one" in stack, stack
PY

echo "  the swarm protocol"
check "p3-stuck-prose: the swarm protocol no longer has the orchestrator brief the path, ports and stores, re-check lanes or hand branches to koujou land" python3 - "$SWARM" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
for gone in (r"in every builder brief", r"the orchestrator re-checks", r"Before spawning a wave", r"orchestrator hands finished branches",
             r"values the brief gives it", r"orchestrator assigns"):
    assert not re.search(gone, s, re.I), gone
PY
check "p3-stuck-prose: the swarm protocol names what does it: koujou wave take for lanes, koujou wave report for landing, the role file and the profile for the rest" python3 - "$SWARM" <<'PY'
import sys
s = open(sys.argv[1]).read()
one = s[s.index("## 1. Lanes"):s.index("## 2.")]
assert "`koujou wave take`" in one and "lane meets one in flight" in one, one
land = [l for l in s.splitlines() if l.startswith("- **One branch lands at a time, by code.**")][0]
assert "`koujou wave report`, which runs `koujou land`" in land, land
assert "role file names this file" in s[:s.index("## 1.")]
six = s[s.index("## 6. Shared machine resources"):]
assert "one no sibling does" in six and "Worktree setup" in six, six
PY

echo "  the wave's keys"
check "p3-stuck-prose: beads.md lists the wave's keys in one line: wave and wave_slots on the epic; wave, wave_slot, wave_returns, wave_state on a task" python3 - "$BEADS" <<'PY'
import re, sys
lines = [l for l in open(sys.argv[1]).read().splitlines() if "`wave_slots`" in l]
assert len(lines) == 1, lines
epic, task = lines[0].split("on the epic")
assert re.findall(r"`(wave\w*)`", epic) == ["wave", "wave_slots"], epic
assert re.findall(r"`(wave\w*)`", task) == ["wave", "wave_slot", "wave_returns", "wave_state"] and "on a task" in task, task
PY

echo "  the static tier and the words"
check "p3-stuck-prose: the static tier fails on none of the six files (every command and label they name exists)" bash -c '
  python3 "$0/tests/static/check.py" > "$1/static.out" 2>&1; grep -q "^  static: " "$1/static.out" || exit 1
  ! grep "^  FAIL" "$1/static.out" | grep -E "factory-run/SKILL\.md|steps/(build|validate)\.md|factory/SKILL\.md|reference/(swarm|beads)\.md"' "$R" "$WORK"
# What the six files held before this task, on the phase branch it was cut from with p1-ship-prose landed (wc -w):
# each sentence was changed where it stood, and what it adds it cuts.
BEFORE=11729
check "p3-stuck-prose: the six files hold no more words than before the change" bash -c '[ "$(cat "$@" | wc -w)" -le "$0" ]' "$BEFORE" "$RUN" "$BUILD" "$VAL" "$CORE" "$SWARM" "$BEADS"
finish
