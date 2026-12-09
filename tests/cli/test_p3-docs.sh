#!/bin/bash
# p3-docs: the docs say what phases 1 to 3 built: a CHANGELOG entry for each with its expected effect, its lines in bin/
# and what was not run; the README's new commands, flags and how a wave is run and watched; AGENTS.md's layout; the
# build step as a workflow on the loop's architecture page; the Node stand-in and the owner's first real run in
# tests/README.md; and the factory's own profile, which koujou doctor and koujou plan-check read. Reads files, runs
# koujou doctor and a builder's gate on a copy of the profile, and the first-run script under the Workflow stand-in.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
R="$(cd "$TESTS_DIR/.." && pwd)"

echo "  CHANGELOG.md"
cat > "$WORK/changelog.py" <<'PY'
import re, sys
what, path = sys.argv[1:]
entries = open(path).read().split("\n## ")[1:]
def entry(n):
    found = [e for e in entries if re.match(rf"\S+ — phase {n} of the plan", e.splitlines()[0])]
    assert len(found) == 1, f"phase {n}: {len(found)} entries"
    return found[0]
def lines(n):   # (what the entry says the phase adds, the total it states, the baseline it names)
    line = [l for l in entry(n).splitlines() if "Lines in `bin/`" in l][0]
    m = re.search(rf"phase {n} adds ([\d,]+).* ([\d,]+) lines against the baseline of ([\d,]+)", line)
    assert m, line
    return [int(x.replace(",", "")) for x in m.groups()]
if what == "entries":   # newest first, all three above phase 0's; the label alone states no effect
    order = [entries.index(entry(n)) for n in (3, 2, 1, 0)]
    assert order == sorted(order), order
    for n in (1, 2, 3):
        assert re.search(r"\*\*Expected effect:\*\*.*[A-Za-z]", entry(n)), n
elif what == "lines":
    # Each entry is held to its own sum, as phase 0's is: what a phase adds is its total less the phase before's, from
    # the total phase 0 states. Not to the lines bin/ has now: later changes add to bin/, and the entries stay as written.
    total = lines(0)[1]
    for n in (1, 2, 3):
        added, now, base = lines(n)
        assert base == 4165 and added > 0 and added == now - total, (n, added, now, total)
        total = now
elif what == "not-run":
    for n in (1, 2, 3):
        line = [l for l in entry(n).splitlines() if l.startswith("- **Not run on this change:**")]
        assert line and re.search(r"no scenario with real agents", line[0], re.I), n
    assert "no headless pass has hosted the Workflow tool" in entry(3)
elif what == "late":   # the tasks that landed after the phases' own, each under the phase it repairs
    for n, tasks in ((1, ("p1-followups", "p1-ship-prose")), (2, ("p2-land-meta",)), (3, ("p3-loop-followups", "p3-stuck-prose"))):
        for t in tasks:
            assert f"({t}):**" in entry(n), (n, t)
PY
check "p3-docs: the CHANGELOG has an entry for each of phases 1, 2 and 3, above phase 0's, each with an expected effect that has text" python3 "$WORK/changelog.py" entries "$R/CHANGELOG.md"
check "p3-docs: each entry's Lines line adds up: what the phase adds is its total less the phase before's, against the baseline of 4,165" python3 "$WORK/changelog.py" lines "$R/CHANGELOG.md"
check "p3-docs: each entry says plainly that no scenario with real agents was run, and phase 3's that no headless pass has hosted the Workflow tool" python3 "$WORK/changelog.py" not-run "$R/CHANGELOG.md"
check "p3-docs: each entry names the repairs that landed after its phase: the follow-ups of phases 1 and 3, and the landing's one reading of a lane in phase 2" python3 "$WORK/changelog.py" late "$R/CHANGELOG.md"

echo "  README.md"
check "p3-docs: the README names each command the phases added that bin/koujou dispatches, and every flag of koujou gate's usage in its row" python3 - "$R" <<'PY'
import re, sys
root = sys.argv[1]
readme, cli = open(f"{root}/README.md").read(), open(f"{root}/bin/koujou").read()
for sub in ("plan-check", "wave", "panel"):   # named here only because the dispatch has it
    assert re.search(rf"^  {sub}\) shift;", cli, re.M), f"bin/koujou dispatches no {sub}"
    assert f"`koujou {sub} " in readme, sub
usage = re.search(r'^USAGE = "usage: (koujou gate[^"]*)"', open(f"{root}/bin/koujou-gate.py").read(), re.M).group(1)
flags = re.findall(r"--[a-z-]+", usage)
assert {"--yield", "--fresh"} <= set(flags), usage
row = [l for l in readme.splitlines() if l.startswith("| `koujou gate ")][0]
assert all(f in row.split("|")[1] for f in flags), row.split("|")[1]
assert "--fresh" in [l for l in readme.splitlines() if l.startswith("| `koujou accept <task-id>`")][0]
PY
check "p3-docs: the README says how a wave is run and watched: koujou wave args, the koujou-wave workflow, /workflows" python3 - "$R/README.md" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
step = re.search(r"^\*\*3\. The builders build\.\*\*[^\n]*", s, re.M).group(0)
for need in ("`koujou wave args <epic>`", "`koujou-wave`", "`koujou wave take`", "`koujou wave report`", "`/workflows`", "`koujou ready <epic>`"):
    assert need in step, need
assert "| [`workflows/`](workflows) |" in s
PY
check "p3-docs: the README names the profile's Task check row, its Gate files line and the notes koujou doctor prints without them" python3 - "$R" <<'PY'
import re, sys
root = sys.argv[1]
readme = open(f"{root}/README.md").read()
notes = re.search(r"^profile_notes\(\) \{.*?^\}", open(f"{root}/bin/koujou").read(), re.M | re.S).group(0)
assert "`Task check` row" in readme and "`- Gate files:` line" in readme
row = [l for l in readme.splitlines() if l.startswith("| `koujou doctor` |")][0]
for said in ("each builder runs the full gate, one at a time", "a task can change what the gate runs outside its lane and still land"):
    assert said in notes, f"koujou doctor no longer prints: {said}"   # the README quotes what the command prints
    assert said in row, said
assert "`note`" in row
PY

echo "  AGENTS.md"
check "p3-docs: AGENTS.md has a layout row for workflows/ that names every script there" python3 - "$R" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
row = [l for l in (root / "AGENTS.md").read_text().splitlines() if l.startswith("| `workflows/` |")][0]
scripts = sorted(p.name for p in (root / "workflows").glob("*.js"))
assert scripts and all(f"`{n}`" in row for n in scripts), (scripts, row)
PY
check "p3-docs: AGENTS.md's bin/ row names the helpers the phases added: panel, plancheck, wave" python3 - "$R" <<'PY'
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
row = [l for l in (root / "AGENTS.md").read_text().splitlines() if l.startswith("| `bin/` |")][0]
named = {h.strip() for h in re.search(r"python helpers: ([a-z, ]+),? on", row).group(1).split(",")}
for h in ("panel", "plancheck", "wave"):
    assert (root / "bin" / f"koujou-{h}.py").exists() and h in named, h
assert "check record" in row
PY

echo "  docs/design/loop-architecture.html"
check "p3-docs: the architecture page's wave step is the koujou-wave workflow, hosted by the pass or a session, its tasks taken and handed in through koujou wave" python3 - "$R/docs/design/loop-architecture.html" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
row = re.search(r'<tr><td class="m">wave</td>.*?</tr>', s, re.S).group(0)
for need in ("workflow", "<code>koujou-wave</code>", "<code>koujou wave args</code>", "<code>koujou wave take</code>",
             "<code>koujou wave report</code>", "<code>koujou land</code>", "<code>koujou close</code>", "session"):
    assert need in row, need
assert "Builders on every ready task in parallel" not in s   # what the step was before the wave
run = re.search(r"<h3>Run one pass</h3><p>.*?</p>", s, re.S).group(0)
assert "<code>Workflow</code>" in run
PY
check "p3-docs: the architecture page names koujou plan-check at the approval and koujou panel for a stuck bug, and says no headless pass has hosted the tool" python3 - "$R/docs/design/loop-architecture.html" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
assert "<code>koujou plan-check</code>" in re.search(r'<tr><td class="m">awaiting-approval</td>.*?</tr>', s, re.S).group(0)
assert "<code>koujou plan-check</code>" in re.search(r"<h3>Approve the plan</h3><p>.*?</p>", s, re.S).group(0)
assert "<code>koujou panel</code>" in re.search(r'<tr><td class="m">fix</td>.*?</tr>', s, re.S).group(0)
live = s[s.index("What is live"):]
live = live[:live.index("</div></div>")]
assert "<code>koujou wave</code>" in live and "No headless pass has hosted the Workflow tool" in live
PY

echo "  tests/README.md"
T="$R/tests/README.md"
check "p3-docs: tests/README.md says what the Node stand-in is, and that Node is a need of the tests only" bash -c 'grep -qF "tests/lib/workflow.mjs" "$0" && grep -qF "tests/lib/players/" "$0" && grep -q "Node is a need of these tests only: nothing in .bin/. runs it" "$0" && grep -q "skipped by name" "$0"' "$T"
# The first real run's section, its script and its command, as the README holds them.
python3 - "$T" "$WORK" <<'PY'
import pathlib, re, sys
s, work = open(sys.argv[1]).read(), pathlib.Path(sys.argv[2])
m = re.search(r"^## The owner's first real run\n(.*?)(?=^## |\Z)", s, re.M | re.S)
sec = m.group(1) if m else ""
(work / "first-run.md").write_text(sec)
for lang in ("js", "bash"):
    b = re.search(rf"^```{lang}\n(.*?)^```", sec, re.M | re.S)
    (work / f"first-run.{lang}").write_text(b.group(1) if b else "")
PY
check "p3-docs: tests/README.md holds the owner's first real run: a throwaway workflow written out in full, twenty lines at most, one factory-builder with a schema" python3 - "$WORK/first-run.js" <<'PY'
import sys
js = open(sys.argv[1]).read()
assert js.startswith("export const meta = {") and 10 <= len(js.splitlines()) <= 20, len(js.splitlines())
for need in ("agentType: 'factory-builder'", "schema:", "await agent(", "return "):
    assert need in js, need
PY
check "p3-docs: the first real run lists the seven things it must show" python3 - "$WORK/first-run.md" <<'PY'
import re, sys
sec = open(sys.argv[1]).read()
points = re.findall(r"^(\d)\. \*\*(.+?)\*\*", sec, re.M)
assert [n for n, _ in points] == list("1234567"), points
for (_, text), need in zip(points, ("dontAsk", "ten minutes", "allow rules, added directories and environment",
                                    "agentType: 'factory-builder'", "marker", "cost", "watchdog")):
    assert need in text, (need, text)
assert "todo" in sec and "What no run has shown yet" in sec
PY
check "p3-docs: the pass of the first real run gets what the loop gives a pass at the build step: dontAsk, the Workflow tool, no limit on the wait" python3 - "$WORK/first-run.bash" "$R/bin/koujou-loop.py" <<'PY'
import re, sys
cmd, loop = open(sys.argv[1]).read(), open(sys.argv[2]).read()
var = re.search(r'^BG_WAIT = "([A-Z_]+)"', loop, re.M).group(1)   # the variable the loop sets, by the name it has there
assert f"{var}=0 claude -p" in cmd, var
for need in ("--permission-mode dontAsk", "--allowedTools Workflow", "--add-dir", "--output-format json",
             "tests/scenarios/demo-todo/setup.sh", "koujou-first-run"):
    assert need in cmd, need
PY
# The script under the stand-in: a player answers the six commands the brief names, or dies when one is missing.
mkdir -p "$WORK/players"
cat > "$WORK/players/factory-builder.sh" <<'SH'
brief="$(cat)"
for c in 'pwd' 'printenv KOUJOU_FIRST_RUN' 'git status --short --branch' 'whoami' 'ls /added/here' 'sleep 7'; do
  printf '%s' "$brief" | grep -qF "\`$c\`" || { echo "the brief names no \`$c\`" >&2; exit 1; }
done
echo '{"cwd": "/x", "env": "seen", "allowed": "## main", "denied": "refused", "added": "proof", "slept": "woke"}'
SH
first_run() { # the README's script, run with a player for its agent: what it returned and how many agents it started
  timeout 300 node "$TESTS_DIR/lib/workflow.mjs" "$WORK/first-run.js" --args '{"added": "/added/here", "sleep": 7}' \
    --players "$WORK/players" --events "$WORK/first-run.events" > "$WORK/first-run.json" 2> "$WORK/first-run.err" || return 1
  python3 - "$WORK/first-run.json" "$WORK/first-run.events" <<'PY'
import json, sys
out = json.load(open(sys.argv[1]))
ev = [json.loads(l) for l in open(sys.argv[2])]
assert out["meta"]["name"] == "koujou-first-run" and out["agents"] == 1, out
assert [e["agentType"] for e in ev if e["ev"] == "start"] == ["factory-builder"], ev
assert out["result"] == {"cwd": "/x", "env": "seen", "allowed": "## main", "denied": "refused", "added": "proof", "slept": "woke"}, out
assert any("woke" in l for l in out["logs"]), out["logs"]
PY
}
name="p3-docs: the first-run script runs under the Workflow stand-in: one factory-builder, briefed with the six commands, and its object is what the script returns"
if command -v node >/dev/null 2>&1; then check "$name" first_run
elif [[ -z "${KOUJOU_CHECK:-}" || "$name" =~ $KOUJOU_CHECK ]]; then echo "    skip  $name (node is not installed)"; fi

echo "  FACTORY.md, the factory's own profile"
mkdir -p "$WORK/prof" && cp "$R/FACTORY.md" "$WORK/prof/" && cd "$WORK/prof" || exit 1
koujou doctor > "$WORK/doctor.out" 2>&1   # it has more to say of a directory with no tracker; the profile's lines are what is read
check "p3-docs: koujou doctor finds the factory's own profile current: nothing missing, and no note" bash -c 'grep -q "^  ok    FACTORY.md$" "$0" && ! grep -q "predates" "$0" && ! grep -q "^  note  FACTORY.md" "$0"' "$WORK/doctor.out"
check "p3-docs: the profile's Gate files are tests/run.sh, tests/lib/ and tests/static/, and its Task check is the task's own test file and the static tier" python3 - "$R" <<'PY'
import re, sys
root = sys.argv[1]
sys.path.insert(0, f"{root}/bin")
import koujou_lib as lib
text = open(f"{root}/FACTORY.md").read()
line = re.search(r"^- Gate files:([^\n]*)", text, re.M).group(1)
assert re.findall(r"`([^`]+)`", line) == ["tests/run.sh", "tests/lib/", "tests/static/"], line
cmd = lib.profile_command("Task check", text, first=True)   # as koujou gate reads the row
assert cmd and "tests/cli/test_" in cmd and cmd.endswith("&& tests/run.sh static"), cmd
assert lib.profile_command("Gate", text, first=True) == "tests/run.sh"
PY
check "p3-docs: every file of bin/, workflows/, skills/, agents/ and scripts/ has a row in the profile's Test map, as koujou plan-check reads it" python3 - "$R" <<'PY'
import fnmatch, importlib.util, pathlib, sys
root = pathlib.Path(sys.argv[1])
sys.path.insert(0, str(root / "bin"))
spec = importlib.util.spec_from_file_location("plancheck", root / "bin" / "koujou-plancheck.py")
pc = importlib.util.module_from_spec(spec); spec.loader.exec_module(pc)
rows = pc.test_map((root / "FACTORY.md").read_text())
assert rows, "no Test map"
files = [str(p.relative_to(root)) for d in ("bin", "workflows", "skills", "agents", "scripts") for p in (root / d).rglob("*")
         if p.is_file() and "__pycache__" not in p.parts and p.suffix != ".md"]
bare = [f for f in files if not any(fnmatch.fnmatchcase(f, r) for r in rows)]
assert len(files) > 20 and not bare, bare
PY
# A builder's gate, as its role file runs it, on a task branch of a small repository that holds the profile: the stubs
# say what ran. Without the Task check row the builder runs the Gate row: tests/run.sh with no argument, and no test file.
G="$WORK/gate"; mkdir -p "$G/tests/cli" && cp "$R/FACTORY.md" "$G/" && cd "$G" && git init -q -b main || exit 1
git config user.name "koujou test" && git config user.email "test@koujou.invalid"
printf '#!/bin/bash\necho "run.sh ${1:-all}" >> "%s/ran"\n' "$WORK" > tests/run.sh && chmod +x tests/run.sh
for t in t1 t2; do printf 'echo "test_%s" >> "%s/ran"\n' "$t" "$WORK" > "tests/cli/test_$t.sh"; done
git add -A && git commit -q -m "a profile and stand-ins for its commands" && git checkout -q -b factory-task/t1
( unset BEADS_DIR; env KOUJOU_ROLE=builder timeout 300 koujou gate > "$WORK/gate.out" 2>&1 ); echo $? > "$WORK/gate.rc"
check "p3-docs: a builder's gate on a task branch runs that task's test file and then the static tier, and no other task's" bash -c '[ "$(cat "$0/gate.rc")" = 0 ] && [ "$(cat "$0/ran")" = "test_t1
run.sh static" ]' "$WORK"

finish
