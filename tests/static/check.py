#!/usr/bin/env python3
"""Tier 0: checks that need no model and no beads. Run from anywhere: python3 tests/static/check.py

The factory is prose that agents follow, so the cheap failures are broken references: a skill that names a file,
a worker, a label or a command that does not exist. Everything here is that kind of check."""
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
fails, warns = [], []


def fail(msg):
    fails.append(msg)


def front(path):
    text = path.read_text()
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    if not m:
        return None
    return dict(line.split(":", 1) for line in m.group(1).splitlines() if ":" in line and not line.startswith(" "))


skills = {p.parent.name: p for p in sorted(ROOT.glob("skills/*/SKILL.md"))}
agents = {p.stem: p for p in sorted(ROOT.glob("agents/*.md"))}
steps = sorted(ROOT.glob("skills/factory-run/steps/*.md"))
docs = [*skills.values(), *agents.values(), *sorted(ROOT.glob("skills/factory/reference/*.md")), *steps, ROOT / "README.md"]

# 1. frontmatter
for name, path in {**skills, **agents}.items():
    fm = front(path)
    rel = path.relative_to(ROOT)
    if fm is None:
        fail(f"{rel}: no frontmatter")
        continue
    if fm.get("name", "").strip() != name:
        fail(f"{rel}: frontmatter name is {fm.get('name', '').strip()!r}, expected {name!r}")
    desc = fm.get("description", "").strip()
    if not desc:
        fail(f"{rel}: no description")
    elif len(desc) > 1024:
        fail(f"{rel}: description is {len(desc)} characters (limit 1024)")

# 2. every factory-<name> mentioned is a skill or a worker that exists
known = set(skills) | set(agents)
not_names = {"factory-task", "factory-worktrees", "factory-test"}  # branch prefix, directory, the repo's own test skill
for path in docs:
    for word in set(re.findall(r"\bfactory-[a-z]+\b", path.read_text())):
        if word not in known and word not in not_names:
            fail(f"{path.relative_to(ROOT)}: mentions `{word}`, which is neither a skill nor a worker")

# 3. every referenced file exists
for path in docs:
    text = path.read_text()
    for ref in set(re.findall(r"~/\.claude/skills/([\w./-]+\.(?:md|json))", text)):
        if not (ROOT / "skills" / ref).exists():
            fail(f"{path.relative_to(ROOT)}: points to ~/.claude/skills/{ref}, which does not exist")
    for ref in set(re.findall(r"~/\.claude/agents/factory/([\w.-]+\.md)", text)):
        if "<" not in ref and not (ROOT / "agents" / ref).exists():
            fail(f"{path.relative_to(ROOT)}: points to agent file {ref}, which does not exist")
    for ref in set(re.findall(r"\]\((?!https?:|#)([^)\s]+)\)", text)):
        if path.name.endswith("-template.md"):
            continue  # links in a template are relative to the project it is copied into
        if not (path.parent / ref).exists():
            fail(f"{path.relative_to(ROOT)}: link to {ref} is broken")
    for ref in set(re.findall(r"`((?:skills|agents|bin|scripts|docs|tests)/[\w./-]+)`", text)):
        if not (ROOT / ref).exists():
            fail(f"{path.relative_to(ROOT)}: names `{ref}`, which does not exist")

# 4. labels: every factory:<label> used is documented in the beads reference
beads_ref = (ROOT / "skills/factory/reference/beads.md").read_text()
documented = set(re.findall(r"`factory:([a-z-]+)", beads_ref))
for path in docs:
    for label in set(re.findall(r"\bfactory:([a-z][a-z-]*)", path.read_text())):
        if label not in documented and label.rstrip("-") not in documented:
            fail(f"{path.relative_to(ROOT)}: uses label factory:{label}, which beads.md does not document")

# 5. every `koujou <sub>` mentioned is implemented, and every one implemented is in the README. A command's name may
# hold a hyphen (`plan-check`) and is read whole: cut at the hyphen, `koujou plan-check` would be taken for `koujou plan`,
# which nothing implements, and its dispatch line for no command at all.
SUB = r"[a-z]+(?:-[a-z]+)*"
cli = (ROOT / "bin/koujou").read_text()
implemented = set(re.findall(rf"^  ({SUB})\)", cli, re.M))
for path in docs:
    for sub in set(re.findall(rf"`koujou ({SUB})\b", path.read_text())):
        if sub not in implemented:
            fail(f"{path.relative_to(ROOT)}: mentions `koujou {sub}`, which bin/koujou does not implement")
readme = (ROOT / "README.md").read_text()
for sub in implemented - {"link"}:
    if f"koujou {sub}" not in readme:
        fail(f"README.md: `koujou {sub}` is implemented but not documented")
for name in skills:
    if name not in ("factory-adopt", "factory-new") and f"/{name}" not in readme:
        fail(f"README.md: skill /{name} is not in the commands table")
for name in agents:
    if name not in readme:
        fail(f"README.md: worker {name} is not in the workers table")

# 6. worker roster is the same everywhere it is listed
# factory-security works only in the on-demand factory-security-review, never in the delivery loop.
ON_DEMAND = {"factory-security"}
for path, pattern, expected in (
    (skills["factory"], r"\| `(factory-[a-z]+)`(?: \(QA\))? \| Subagent", set(agents)),
    (skills["factory-run"], r"subagent types ([^.]*)\.", set(agents) - ON_DEMAND),
):
    text = path.read_text()
    listed = set(re.findall(r"factory-[a-z]+", " ".join(re.findall(pattern, text))))
    if listed != expected:
        fail(f"{path.relative_to(ROOT)}: lists workers {sorted(listed)}, expected {sorted(expected)}")
if "factory-security`" not in skills["factory-security-review"].read_text():
    fail("skills/factory-security-review/SKILL.md: does not name the factory-security worker")

# 7. templates and data files
try:
    plan = json.loads((ROOT / "skills/factory/reference/plan-example.json").read_text())
    keys = {n["key"] for n in plan["nodes"]}
    for e in plan["edges"]:
        if e["from_key"] not in keys or e["to_key"] not in keys:
            fail("plan-example.json: an edge names a key that is not a node")
except (ValueError, KeyError) as e:
    fail(f"plan-example.json: {e}")
template = (ROOT / "skills/factory/reference/agents-template.md").read_text()
if template.count("<!-- BEGIN SOFTWARE FACTORY") != 1 or template.count("<!-- END SOFTWARE FACTORY -->") != 1:
    fail("agents-template.md: must contain exactly one BEGIN and one END marker")
profile = (ROOT / "skills/factory/reference/profile-template.md").read_text()
for section in ("Commands", "Git policy", "Deploy policy", "Test map", "QA", "Security review", "Limits", "Lessons"):
    if f"## {section}" not in profile:
        fail(f"profile-template.md: section '## {section}' is missing (skills read it)")
for limit in set(re.findall(r"`(max_[a-z_]+)`", "".join(p.read_text() for p in skills.values()))):
    if limit not in profile:
        fail(f"profile-template.md: skills use `{limit}` but the template does not define it")

# 8. scripts parse
for script in ("bin/koujou", "install.sh"):
    if subprocess.run(["bash", "-n", str(ROOT / script)], capture_output=True).returncode:
        fail(f"{script}: bash syntax error")
for script in sorted(ROOT.glob("bin/*.py")) + sorted(ROOT.glob("scripts/*.py")) + sorted(ROOT.glob("tests/**/*.py")):
    try:
        compile(script.read_text(), str(script), "exec")
    except SyntaxError as e:
        fail(f"{script.relative_to(ROOT)}: {e}")

# 9. scenarios are well formed, and every worker has one
covered = set()
names = {p.name for p in (ROOT / "tests/scenarios").iterdir() if p.is_dir()}
for name in sorted(names):
    d = ROOT / "tests/scenarios" / name
    fm = front(d / "scenario.md") if (d / "scenario.md").exists() else None
    if fm is None:
        fail(f"tests/scenarios/{name}: scenario.md with frontmatter is missing")
        continue
    fm = {k: v.strip() for k, v in fm.items()}
    if fm.get("name") != name:
        fail(f"tests/scenarios/{name}: frontmatter name must be the directory name")
    if fm.get("tier") not in ("module", "demo"):
        fail(f"tests/scenarios/{name}: tier must be module or demo")
    subject = fm.get("subject", "")
    if not subject or not (ROOT / subject).exists():
        fail(f"tests/scenarios/{name}: subject {subject!r} does not exist")
    covered.add(subject)
    for key in ("control", "control-for"):
        if key in fm and fm[key] not in names:
            fail(f"tests/scenarios/{name}: {key} names {fm[key]!r}, which is not a scenario")
    if "## Brief" not in (d / "scenario.md").read_text():
        fail(f"tests/scenarios/{name}: scenario.md has no '## Brief' section")
    for script in ("setup.sh", "expect.sh"):
        f = d / script
        if not f.exists():
            fail(f"tests/scenarios/{name}: {script} is missing")
        elif subprocess.run(["bash", "-n", str(f)], capture_output=True).returncode:
            fail(f"tests/scenarios/{name}/{script}: bash syntax error")
for name, path in agents.items():
    if str(path.relative_to(ROOT)) not in covered:
        warns.append(f"no scenario has agents/{name}.md as its subject")

# 10. the skills do not grow unnoticed: every word costs attention on every run. The total may exceed the recorded
# baseline by at most WORD_MARGIN; a change that needs more records a new baseline in the same commit, in the open.
WORD_MARGIN = 500
words = sum(len(p.read_text().split()) for p in [*ROOT.glob("skills/**/*.md"), *agents.values()])
baseline_file = ROOT / "tests/static/words.baseline"
try:
    baseline = int(baseline_file.read_text().split()[0])
except (OSError, ValueError, IndexError):
    baseline = None
    fail(f"{baseline_file.relative_to(ROOT)}: missing or not a number (record the count: {words})")
print(f"  words: {words} in skills and workers (baseline {baseline}, margin {WORD_MARGIN})")
if baseline is not None and words > baseline + WORD_MARGIN:
    fail(f"skills and workers have {words} words, {words - baseline} over the baseline {baseline} (margin {WORD_MARGIN}): "
         f"cut, or record the new count in tests/static/words.baseline in this commit and say why")

# 11. trivial work does not pay for the whole run (kj-1vg): the Direct marker koujou next reads is the one planning sets,
# the headless pass knows the step, profiles have a Fast gate row, and no skill tells a session to tail a running gate.
plan_text, run_core = skills["factory-plan"].read_text(), skills["factory-run"].read_text()
run_text = run_core + "".join(p.read_text() for p in steps)
if '"lane"' not in (ROOT / "bin/koujou-next.py").read_text() or not all("lane=direct" in skills[s].read_text() for s in ("factory", "factory-plan", "factory-run")):
    fail("kj-1vg.1: the Direct marker (metadata lane=direct) must be read by bin/koujou-next.py and named in factory, factory-plan and factory-run")
headless = run_core.split("## Headless", 1)[-1]
if "`direct`" not in headless or "koujou ship --bead" not in headless:
    fail("kj-1vg.1: factory-run's Headless section must say what a pass does on a `direct` step (koujou ship --bead)")
for path in (ROOT / "skills/factory/reference/profile-template.md", ROOT / "FACTORY.md"):
    if "| Fast gate |" not in path.read_text():
        fail(f"kj-1vg.2: {path.relative_to(ROOT)} has no `Fast gate` Commands row (koujou ship runs it for a Markdown-only diff)")
if "once per epic" not in run_text:
    fail("kj-1vg.2: factory-run must say the full gate runs once per epic, not after every landing")
if not re.search(r"Size honestly first.*docs-only", plan_text, re.S | re.I) or "manual:` reads by the validator" not in plan_text:
    fail("kj-1vg.4: factory-plan must size docs-only or few-line work Direct, and check documentation by a validator's read")
for path in docs:
    for line in path.read_text().splitlines():
        if "tail -f" in line and "never `tail -f`" not in line:
            fail(f"kj-1vg.5: {path.relative_to(ROOT)} mentions `tail -f` other than to forbid it: {line.strip()[:80]}")

# 12. the loop's architecture page (docs/design/loop-architecture.html) names every step koujou next returns and every
# marker a pass can end on, so a change to either cannot land without the page.
arch = (ROOT / "docs/design/loop-architecture.html").read_text()
nxt_doc = (ROOT / "bin/koujou-next.py").read_text().split('"""')[1]
for step in re.findall(r"^  ([a-z][a-z-]+)  ", nxt_doc, re.M):
    if step not in ("done", "parked") and f'<td class="m">{step}</td>' not in arch:
        fail(f"docs/design/loop-architecture.html: step `{step}` (bin/koujou-next.py) is not in the steps table")
for mk in json.loads((ROOT / "skills/factory-run/marker.schema.json").read_text())["properties"]["marker"]["enum"]:
    if f'<span class="m">{mk}</span>' not in arch:
        fail(f"docs/design/loop-architecture.html: marker {mk} (marker.schema.json) is not in the cycle")

# 13. factory-run is read a step at a time: every step koujou next returns is in the skill's steps table, the files the
# table names exist and hold their sections, no step's text has drifted back into the core, and the loop names the step.
table = run_core.split("## The steps", 1)[-1].split("\n## ", 1)[0]
rows = [r for r in table.splitlines() if r.startswith("| `")]
for step in re.findall(r"^  ([a-z][a-z-]+)  ", nxt_doc, re.M):
    if step not in ("done", "parked") and not any(f"`{step}`" in r.split("|")[1] for r in rows):
        fail(f"skills/factory-run/SKILL.md: step `{step}` (bin/koujou-next.py) is not in the steps table")
for name, heads in (("build", ("## 1. Build waves",)), ("validate", ("## 2. ", "## 3. Validate", "## 4. Triage", "### The fix loop")),
                    ("ship", ("## 5. Report and ship", "## 6. Retro"))):
    f = ROOT / "skills/factory-run/steps" / f"{name}.md"
    body = f.read_text() if f.exists() else ""
    if f"factory-run/steps/{name}.md" not in table:
        fail(f"skills/factory-run/SKILL.md: the steps table does not name steps/{name}.md")
    for h in heads:
        if h not in body:
            fail(f"skills/factory-run/steps/{name}.md: section '{h}' is missing")
        if h in run_core:
            fail(f"skills/factory-run/SKILL.md: section '{h}' belongs in steps/{name}.md (every pass reads the core)")
if "--step" not in headless or "--headless{hint}" not in (ROOT / "bin/koujou-loop.py").read_text():
    fail("factory-run's Headless section and bin/koujou-loop.py must both carry the step (--step) a pass starts at")

# 14. the contract with the board (bin/contract.json): the budget formula gives what its cases say (koujou-ui runs the
# same cases against its own code), and where a koujou-ui checkout is beside this one (or KOUJOU_UI names one) its copy
# is this file. The board once counted decision beads as planned work, which koujou never did.
import importlib.util, os
from datetime import datetime, timezone
contract_file = ROOT / "bin/contract.json"
contract = json.loads(contract_file.read_text())
sys.path.insert(0, str(ROOT / "bin"))  # the helpers import koujou_lib from beside them
spec = importlib.util.spec_from_file_location("koujou_budget", ROOT / "bin/koujou-budget.py")
budget = importlib.util.module_from_spec(spec)
spec.loader.exec_module(budget)
for case in contract["budget_cases"]:
    now = datetime.strptime(case["now"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    got = budget.figures(case["holder"], case["issues"], limit=case["profile"].get, now=now)
    got = {**got, "used_h": round(got["used_h"], 1), "over": got["runs"] > got["agents"] or got["used_h"] > got["hours"]}
    if got != case["expect"]:
        fail(f"bin/contract.json: budget case {case['name']!r}: koujou budget gives {got}, the case expects {case['expect']}")
ui = [pathlib.Path(p) for p in (os.environ.get("KOUJOU_UI"), ROOT.parent / "koujou-ui") if p]
ui_copy = next((p / "server/contract.json" for p in ui if (p / "server").is_dir()), None)
if ui_copy is None:
    print("  contract: no koujou-ui checkout beside this one (set KOUJOU_UI to compare its copy)")
elif not ui_copy.exists() or json.loads(ui_copy.read_text()) != contract:
    fail(f"bin/contract.json and {ui_copy} differ: the board reads its copy; change both together")

# 15. no helper uses a name nothing in its file binds: "scripts parse" (8) passes a script that calls a function a
# refactor took away, and only the command that reaches the line fails. Bound anywhere in the file counts, so this
# never cries wolf; it caught koujou tidy left without three helpers when they moved to koujou_lib.
import ast, builtins
for script in sorted(ROOT.glob("bin/*.py")) + sorted(ROOT.glob("tests/**/*.py")):
    try:
        tree = ast.parse(script.read_text())
    except SyntaxError:
        continue  # reported by 8
    bound = set(dir(builtins)) | {"__file__", "__name__", "__doc__"}
    for node in ast.walk(tree):
        if isinstance(node, ast.Name) and not isinstance(node.ctx, ast.Load):
            bound.add(node.id)
        elif isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            bound.add(node.name)
        elif isinstance(node, (ast.Import, ast.ImportFrom)):
            bound.update((a.asname or a.name).split(".")[0] for a in node.names)
        elif isinstance(node, ast.arg):
            bound.add(node.arg)
        elif isinstance(node, ast.ExceptHandler) and node.name:
            bound.add(node.name)
        elif isinstance(node, (ast.Global, ast.Nonlocal)):
            bound.update(node.names)
    for node in ast.walk(tree):
        if isinstance(node, ast.Name) and isinstance(node.ctx, ast.Load) and node.id not in bound:
            fail(f"{script.relative_to(ROOT)}:{node.lineno}: uses `{node.id}`, which nothing in the file defines or imports")

# 16. R17: the factory may not grow by what it reads, the steps it can be at or the markers a pass can end on. Four counts
# against tests/static/r17.json, the baseline taken at the commit before phase 0 changed anything. Until phase 3 sets
# `enforce`, they are only reported; then words, steps or markers above the baseline fail. Lines in bin/ are only ever
# reported: code that replaces prose may grow, and each phase's CHANGELOG entry says by how much.
def r17_counts(root):
    read = [p for d in ("skills", "agents") for pat in ("**/*.md", "**/*.schema.json") for p in (root / d).glob(pat)]
    nxt = (root / "bin/koujou-next.py").read_text().split('"""')[1]
    return {
        "words": sum(len(p.read_text().split()) for p in set(read)),
        "lines": sum(len(p.read_text(errors="replace").splitlines()) for p in (root / "bin").iterdir() if p.is_file()),
        "steps": len(re.findall(r"^  ([a-z][a-z-]+)  ", nxt, re.M)),   # as 12 reads them, done and parked included
        "markers": len(json.loads((root / "skills/factory-run/marker.schema.json").read_text())["properties"]["marker"]["enum"]),
    }


r17 = r17_counts(ROOT)
r17_file = ROOT / "tests/static/r17.json"
try:
    r17_base = json.loads(r17_file.read_text())
    r17_base = {**{k: int(r17_base[k]) for k in r17}, "commit": r17_base["commit"], "enforce": r17_base["enforce"] is True}
except (OSError, ValueError, KeyError, TypeError):
    r17_base = None
    fail(f"{r17_file.relative_to(ROOT)}: missing or malformed (the counts here: {json.dumps(r17)})")
if r17_base:
    print("  r17: " + ", ".join(f"{k} {v} (baseline {r17_base[k]})" for k, v in r17.items())
          + f" at {r17_base['commit']}; enforce {'on' if r17_base['enforce'] else 'off'}")
    for k in ("words", "steps", "markers"):
        if r17_base["enforce"] and r17[k] > r17_base[k]:
            fail(f"R17: {k} {r17[k]} is {r17[k] - r17_base[k]} above the baseline {r17_base[k]} (tests/static/r17.json)")
else:
    print("  r17: " + ", ".join(f"{k} {v}" for k, v in r17.items()) + " (no baseline)")

for w in warns:
    print(f"  warn  {w}")
for f in fails:
    print(f"  FAIL  {f}")
print(f"\n  static: {len(fails)} failed, {len(warns)} warnings")
sys.exit(1 if fails else 0)
