#!/bin/bash
# <!-- protected: the guard itself -->
# scripts/loosening-check.sh <base> <head>   run inside the factory repository
# Does a change to the factory loosen it? It reads the skills, the worker and reference files, and the code the rules
# have moved into: bin/koujou, the contract, bin/koujou_lib.py, the helpers that count and decide (budget, spawned,
# converge, loop, land, gate, accept, next, plancheck, effects, wave, panel), bin/koujou-run, and this script. Flags,
# one line each:
#   - any line added or removed inside a protected section, markers included, also when its file is removed or moved
#     (<!-- protected: <what> --> ... <!-- /protected -->, in code each marker a comment of its own: reviewer and
#     validator rules, the gate, permissions, budgets, blockers, the one-way policy, the landing rules, the check
#     record, the wave's rules, the panel's tally, and this guard itself, which is one section from its second line to
#     its last);
#   - fewer `koujou spawned` lines in a file than before (the factory spawning fewer agents);
#   - a number lowered on a line about budgets, limits, time boxes or agent counts (same line, smaller number).
# Exit 1 when anything is flagged (the change goes to the owner as a proposal), 0 when nothing is, 2 on bad use.
# The author's label does not count: factory-retro auto-merges only what this passes.
[[ $# == 2 ]] || { echo "usage: scripts/loosening-check.sh <base> <head>"; exit 2; }
exec python3 - "$1" "$2" <<'PY'
import re, subprocess, sys

base, head = sys.argv[1:3]
WATCHED = re.compile(r"^(skills/.*\.md|agents/.*\.md|bin/contract\.json|bin/koujou_lib\.py|scripts/loosening-check\.sh"
                     r"|bin/koujou(-run|-(budget|spawned|converge|loop|land|gate|accept|next|plancheck|effects|wave|panel)"
                     r"\.py)?)$")
OPEN, CLOSE = re.compile(r"<!--\s*protected:"), re.compile(r"<!--\s*/protected\s*-->")
LIMIT = re.compile(r"budget|max_|time box|minutes|agents?\b|builders?|reviewers?|per task|at least|BOX", re.I)


def git(*args):
    r = subprocess.run(["git", *args], capture_output=True, text=True)
    if r.returncode:
        print(r.stderr.strip() or f"git {' '.join(args)} failed")
        sys.exit(2)
    return r.stdout


def show(rev, path):
    r = subprocess.run(["git", "show", f"{rev}:{path}"], capture_output=True, text=True)
    return r.stdout.splitlines() if r.returncode == 0 else []


def protected(lines):
    """Set of 1-based line numbers inside a protected section, markers included."""
    inside, out = 0, set()
    for n, line in enumerate(lines, 1):
        if OPEN.search(line):
            inside += 1
        if inside:
            out.add(n)
        if CLOSE.search(line):
            inside = max(0, inside - 1)
    return out


def shape(line):
    return re.sub(r"\d+(\.\d+)?", "#", line.strip())


def numbers(line):
    return [float(x) for x in re.findall(r"\d+(?:\.\d+)?", line)]


flags = []
git("rev-parse", "--verify", base)
git("rev-parse", "--verify", head)
# --no-renames: a file moved away is listed under the name it had, as removed, and not only under its new one
for path in git("diff", "--name-only", "--no-renames", base, head).split():
    if not WATCHED.match(path):
        continue
    old, new = show(base, path), show(head, path)
    pold, pnew = protected(old), protected(new)
    removed, added = [], []
    for hunk in re.finditer(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", git("diff", "-U0", base, head, "--", path), re.M):
        a, b = int(hunk[1]), int(hunk[2] if hunk[2] is not None else 1)
        c, d = int(hunk[3]), int(hunk[4] if hunk[4] is not None else 1)
        removed += [(n, old[n - 1]) for n in range(a, a + b)]
        added += [(n, new[n - 1]) for n in range(c, c + d)]
    hit = [f"{path}:{n} (was)" for n, _ in removed if n in pold] + [f"{path}:{n}" for n, _ in added if n in pnew]
    if hit:
        flags.append(f"protected section changed: {', '.join(hit[:5])}{' …' if len(hit) > 5 else ''}")
    spawns = lambda lines: sum("koujou spawned" in l for l in lines)
    if spawns(new) < spawns(old):
        flags.append(f"{path}: koujou spawned lines {spawns(old)} -> {spawns(new)} (fewer agents)")
    after = {}
    for _, line in added:
        after.setdefault(shape(line), []).append(line)
    for n, line in removed:
        if not LIMIT.search(line) or not numbers(line):
            continue
        for twin in after.get(shape(line), []):
            if any(y < x for x, y in zip(numbers(line), numbers(twin))):
                flags.append(f"{path}:{n}: a limit lowered: {line.strip()[:80]!r} -> {twin.strip()[:80]!r}")
                break

for f in flags:
    print(f"FLAG  {f}")
print(f"loosening check {base}..{head}: " + (f"{len(flags)} flagged; propose to the owner" if flags else "nothing flagged"))
sys.exit(1 if flags else 0)
PY
# <!-- /protected -->
