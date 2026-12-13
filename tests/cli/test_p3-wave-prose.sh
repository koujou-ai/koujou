#!/bin/bash
# p3-wave-prose: the prose of the build step after the wave became a workflow. The session starts a wave with
# `koujou wave args` and the saved workflow `koujou-wave` and reads `koujou next` when it returns; it no longer picks,
# claims, starts builders, lands or closes, which code does. The builder takes and hands in through `koujou wave`, a
# reviewer in a wave gives its verdict to code, and what agents read did not grow. Reads files only: no beads, no fixture.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
R="$TESTS_DIR/.."
B="$R/skills/factory-run/steps/build.md"; S="$R/skills/factory-run/SKILL.md"
BUILDER="$R/agents/factory-builder.md"; REVIEWER="$R/agents/factory-reviewer.md"

echo "  skills/factory-run/steps/build.md"
check "p3-wave-prose: step 1 starts a wave with koujou wave args and the saved workflow koujou-wave, and reads koujou next when it returns" python3 - "$B" <<'PY'
import sys
s = open(sys.argv[1]).read()
one = s[s.index("## 1. Build waves"):]
one = one[:one.index("\n### ")]
a, w, n = (one.find(x) for x in ("koujou wave args <epic>", "`koujou-wave`", "`koujou next <epic>`"))
assert -1 < a < w < n, (a, w, n)   # in the order the session does them
PY
check "p3-wave-prose: build.md no longer tells the session to pick the wave, claim, make worktrees or start builders" python3 - "$B" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
for gone in (r"Pick the wave", r"bd update <task> --claim", r"git worktree add", r"Spawn the builders", r"spawn (a|the) (fresh )?(builder|`factory-reviewer`)",
             r"koujou spawned <task>", r"continue (the same|its) builder"):
    assert not re.search(gone, s, re.I), gone
PY
check "p3-wave-prose: build.md no longer tells the session to run koujou land or koujou close" bash -c '! grep -qE "koujou (land|close)" "$0"' "$B"
check "p3-wave-prose: build.md says what the session does with a blocked, a stuck and a stop outcome" python3 - "$B" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
left = s[s.index("### What a wave leaves to you"):]
left = left[:left.index("\n### ")]
rows = {m.group(1): m.group(2) for m in re.finditer(r"^- \*\*`(\w+)`\*\*: (.*)$", left, re.M)}
assert "*Waiting on the user*" in rows["blocked"] and "*Stuck*" in rows["blocked"], rows.get("blocked")
assert "factory:stuck" in rows["stuck"] and "*Stuck*" in rows["stuck"], rows.get("stuck")
assert "koujou next" in rows["stop"], rows.get("stop")
PY
check "p3-wave-prose: build.md keeps small fixes, and says what the session checks once the workflow restarts a silent agent" python3 - "$B" <<'PY'
import sys
s = open(sys.argv[1]).read()
assert "### Small fixes go small" in s
quiet = s[s.index("### A worker that has gone quiet"):]
assert "restarts an agent" in quiet and "taken again" in quiet            # what the workflow and code do
assert "`koujou ready <epic>`" in quiet and "`koujou status`" in quiet     # what the session checks, and with what
assert "OVER BOX" in quiet                                                # an agent the session started is still watched
PY
check "p3-wave-prose: build.md's protected block keeps its two rules: code checks a done before it merges, and a labelled task waits for a reviewer" python3 - "$B" <<'PY'
import sys
s = open(sys.argv[1]).read()
assert s.count("<!-- protected: gate, reviewer -->") == 1 and s.count("<!-- /protected -->") == 1
block = s[s.index("<!-- protected: gate, reviewer -->"):s.index("<!-- /protected -->")]
assert "`koujou wave report` runs the task's acceptance command" in block and "red without the change" in block
assert "labelled `security` or `review`" in block and "`factory-reviewer`" in block and "no builder's report reaches it" in block
PY

echo "  agents/"
check "p3-wave-prose: a builder whose brief names a wave takes its task with koujou wave take" grep -qE '^- \*\*Take your task:\*\* `koujou wave take <epic> --wave <id>`' "$BUILDER"
check "p3-wave-prose: the builder hands in with koujou wave report, and on returned fixes and reports again" python3 - "$BUILDER" <<'PY'
import sys
line = [l for l in open(sys.argv[1]) if l.startswith("- **Hand it in**")][0]
assert "`koujou wave report <task> --status done --note" in line and "--status blocked --note" in line, line
assert "every criterion is met" in line, line   # a done with a criterion not met is not handed in
r = line.index("`returned`")
assert "report again" in line[r:r + 80], line[r:r + 80]
PY
check "p3-wave-prose: the builder's own gate, rebase and red steps are still there" bash -c '[ "$(grep -c "env KOUJOU_ROLE=builder koujou gate" "$0")" = 2 ] && grep -q "^8. \*\*Rebase before you report" "$0" && grep -q "koujou accept --red <task>" "$0"' "$BUILDER"
check "p3-wave-prose: a reviewer in a wave gives its verdict to code: koujou wave report --verdict pass, or fail with a note" python3 - "$REVIEWER" <<'PY'
import sys
s = open(sys.argv[1]).read()
assert "`koujou wave report <task> --verdict pass`" in s and '`koujou wave report <task> --verdict fail --note' in s
inside = s[s.index("<!-- protected: reviewer -->"):s.index("<!-- /protected -->")]
assert "--verdict" in inside   # with the rest of the reviewer's rules, where the guard watches
PY

echo "  skills/factory-run/SKILL.md"
check "p3-wave-prose: the core's steps table names the workflow for the wave step, and the sections build.md now holds" python3 - "$S" "$B" <<'PY'
import re, sys
core, build = (open(p).read() for p in sys.argv[1:3])
row = [l for l in core.splitlines() if l.startswith("| `wave` |")][0]
assert "`koujou-wave`" in row and "a to g" not in row, row
for name in re.findall(r"\*([^*]+)\*", row.split("|")[3]):
    assert f"### {name}" in build, name
PY
check "p3-wave-prose: the core says a builder hands its task in with koujou wave report, where it said the session hands it to koujou land" python3 - "$S" <<'PY'
import sys
s = open(sys.argv[1]).read()
line = [l for l in s.splitlines() if l.startswith("- **A builder owns its lane")][0]
assert "`koujou wave report`" in line and "`koujou land`" in line, line   # code still lands it: that rule stays
assert "you hand the task to" not in line
assert "The one exception is the build wave" in s.split("## Headless", 1)[1]
PY

echo "  the static tier and the words"
check "p3-wave-prose: the static tier fails on none of the four files (every command they name exists)" bash -c '
  python3 "$0/tests/static/check.py" > "$1/static.out" 2>&1; grep -q "^  static: " "$1/static.out" || exit 1
  ! grep "^  FAIL" "$1/static.out" | grep -E "steps/build\.md|factory-run/SKILL\.md|factory-builder|factory-reviewer"' "$R" "$WORK"
# What the four files held before this task, on the phase branch it was cut from (wc -w): the wave moves text into
# code, so the prose a session and its workers read may shrink and may not grow past this.
BEFORE=9251
check "p3-wave-prose: the four files hold no more words than before the wave" bash -c '[ "$(cat "$@" | wc -w)" -le "$0" ]' "$BEFORE" "$B" "$S" "$BUILDER" "$REVIEWER"
finish
