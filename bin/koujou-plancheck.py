#!/usr/bin/env python3
"""koujou plan-check <epic-id> | --label factory:pass-<n>
Refuse a plan for what a run would otherwise fail on after its approval, while the plan can still be changed.
`koujou approve` runs this first and stamps nothing for a plan it refuses. The run is read once (`bd export`); its
tasks are the beads a builder would get: not a decision, an epic, a factory:needs-user input, or a task moved out
(factory:deferred) or covered by another, and not one that has already landed. A plan is refused when:

  - a task has no acceptance command (metadata `accept`), or its command does not run. Each is run here, in the current
    directory, and must end well or fail as it should before the task is built: because no test carries the task's id
    yet, or because the tests that carry it fail. One the shell cannot start, one that names a file or a tool that is
    missing, one that fails before any test was collected and one that never ends are refused, with what it printed;
  - a criterion of the epic (metadata `criteria`, a list of {text, task}) names no task of the epic;
  - a task has no lane (metadata `lane`, a list of path globs from the repository's top, matched as fnmatch does);
  - two tasks' lanes can match the same file, unless one depends on the other or lists it under `shares`;
  - a `qa` task does not say what it covers (metadata `covers`, a list of task ids of the epic);
  - a lane names a path that no row of the profile's Test map names: the paths in backticks in a row's Module cell,
    where a file or directory stands for everything under it too. Tests, Markdown and a `qa` task's lane need no row;
  - a row of the `## Prerequisites` table (in the work order's requirements.md or intake.md, found from the spec_id)
    is neither `provided` nor marked `next pass`, and no factory:needs-user bead titled with its number, behind an open
    gate, is waited on by a task of the epic.

`lane`, `shares`, `covers` and `criteria` are each a JSON string in metadata, as factory-plan writes them. It warns, and
still passes, when the profile has no Task check row (every builder then runs the full gate, one at a time) and when
there is no FACTORY.md to read a Test map from.

Prints each thing it refuses; exit 0 when the plan passes, 1 when it is refused, 2 on a wrong call."""
import json
import os
import pathlib
import re
import signal
import subprocess
import sys

from koujou_lib import covered, export, labels, load, meta, profile_command, profile_text, top  # noqa: E402

NX, AC, CL = load("next"), load("accept"), load("close")
USAGE = "usage: koujou plan-check <epic-id> | --label factory:pass-<n>"
ASK, QA, RUN, PASS = "factory:needs-user", "qa", "factory:run", "factory:pass-"
NOT_WORK = {"factory:decision", ASK, "factory:deferred"}   # a pass's run record is not among its tasks: koujou next's run_of
# What a tool prints when a file or a tool the command names is not there (the shell, node, pytest, python).
MISSING = re.compile(r"command not found|No such file or directory|file or directory not found|Could not find"
                     r"|Cannot find (?:module|package)|No module named")
# A runner that got as far as its tests and found none for this task. koujou accept's list is of runs that end well;
# these end with an error for the same reason (pytest: every test deselected; unittest; a filter matching nothing).
NONE_RAN = re.compile(AC.EMPTY.pattern + r"|\b\d+ deselected\b|\bran 0 tests\b|\b0 examples\b|\bno tests? (?:match|were|collected)",
                      re.M | re.I)
MARKDOWN = re.compile(r"\.(md|markdown)$", re.I)
STAR, ANY = "*", "?"   # in a glob's tokens: any run of characters, any one character


def is_work(d):
    """A bead a builder would get, built or not."""
    return d.get("issue_type") not in ("epic", "decision") and not labels(d) & NOT_WORK and not covered(d)


def listed(d, key):
    """The list in the bead's metadata `key` (a JSON string, or the list itself), as non-empty strings; None when it is
    missing or anything else: `lane=direct`, the mark of a Direct bead, is no list of globs."""
    v = meta(d).get(key)
    if isinstance(v, str):
        try:
            v = json.loads(v)
        except ValueError:
            return None
    ok = isinstance(v, list) and all(isinstance(x, str) and x.strip() for x in v)
    return [x.strip() for x in v] if ok else None


# --- acceptance commands ---------------------------------------------------------------------------------------------
def run(cmd, seconds):
    """(exit status, output) of a shell command run here; (None, output) when it did not end within `seconds`. It gets
    a process group of its own, so that at the limit, or on an interrupt, the shell and all it started end together:
    a test file that starts a server and never stops it would otherwise hold the pipe, and this command, for ever."""
    p = subprocess.Popen(cmd, shell=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                         text=True, errors="replace", start_new_session=True)
    try:
        out, _ = p.communicate(timeout=seconds)
        return p.returncode, out
    except BaseException as e:
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        out, _ = p.communicate()
        if isinstance(e, subprocess.TimeoutExpired):
            return None, out
        raise


def broken(task, cmd):
    """Why the task's acceptance command does not run, as (reason, output), or None when it does. Before the task is
    built the command is expected to fail; what tells a plan that works from one that does not is how. It runs when it
    ends well (whether it selects real tests is `koujou accept`'s to say, once there is something to accept), when
    tests named with the task's id ran, and when the runner collected its tests and none was the task's. The id must
    come from a test's name, as koujou accept reads it: not from the command, and not from a path."""
    try:   # past this a command counts as hung; a value that is no number is taken for none
        seconds = float(os.environ.get("KOUJOU_PLAN_CHECK_SECONDS") or 900)
    except ValueError:
        seconds = 900.0
    rc, out = run(cmd, seconds)
    if rc is None:
        return f"did not end within {seconds:g} s", out
    if rc in (126, 127) or (rc != 0 and MISSING.search(out)):
        return f"cannot start (exit {rc}): a file or a tool it names is missing, or may not be run", out
    if rc == 0 or re.search(r"(?<![\w/.-])" + re.escape(task), out.replace(cmd, "")) or NONE_RAN.search(out):
        return None
    return f"fails before any test ran (exit {rc}), where it may fail only for want of a test named {task}", out


# --- lanes -----------------------------------------------------------------------------------------------------------
def tokens(glob):
    """A glob as fnmatch reads it: `*` is any run of characters (a `/` too), `?` any one, and so here is a `[...]` set
    (which characters a set allows is not compared); every other character is itself."""
    out, i = [], 0
    while i < len(glob):
        c = glob[i]
        if c == "[":   # a set runs to the first `]` after its first member; with none, fnmatch reads the `[` as itself
            j = i + 2 if glob[i + 1:i + 2] == "!" else i + 1
            j = glob.find("]", j + 1 if glob[j:j + 1] == "]" else j)
            c, i = (ANY, j) if j > 0 else (("[",), i)
        elif c not in (STAR, ANY):
            c = (c,)   # a character that stands for itself, told apart from the two wildcards
        out.append(c)
        i += 1
    return out


def meet(a, b):
    """Can one path match both globs? Decided from the globs alone, so a file the base has and one a task will add
    count alike: wherever both say a literal character it has to be the same one, and a `*` on either side takes up
    whatever the other says there."""
    a, b = tokens(a), tokens(b)
    n, m = len(a), len(b)
    ok = [[False] * (m + 1) for _ in range(n + 1)]   # ok[i][j]: the rest of a from i and of b from j can agree
    ok[n][m] = True
    for i in range(n, -1, -1):
        for j in range(m, -1, -1):
            if i < n and a[i] == STAR:
                ok[i][j] = ok[i + 1][j] or (j < m and ok[i][j + 1])
            elif j < m and b[j] == STAR:
                ok[i][j] = ok[i][j + 1] or (i < n and ok[i + 1][j])
            elif i < n and j < m:
                ok[i][j] = (ANY in (a[i], b[j]) or a[i] == b[j]) and ok[i + 1][j + 1]
    return ok[0][0]


def waits_on(issues, a, b):
    """Does task a depend on task b, directly or through others? Then the two are never built at once."""
    seen, todo = {a}, [a]
    while todo:
        for x in NX.deps(issues.get(todo.pop()) or {}, "blocks"):
            if x == b:
                return True
            if x not in seen:
                seen.add(x)
                todo.append(x)
    return False


def collisions(issues, lanes):
    """(task, task, glob, glob) for each two tasks whose lanes can match one file with nothing to keep them apart."""
    out, ids = [], sorted(lanes)
    for k, a in enumerate(ids):
        for b in ids[k + 1:]:
            if waits_on(issues, a, b) or waits_on(issues, b, a):
                continue
            if b in (listed(issues[a], "shares") or []) or a in (listed(issues[b], "shares") or []):
                continue
            hit = next(((x, y) for x in lanes[a] for y in lanes[b] if meet(x, y)), None)
            if hit:
                out.append((a, b, *hit))
    return out


# --- the profile's Test map, and the work order's prerequisites ------------------------------------------------------
def test_map(text):
    """The paths the profile's Test map names, as globs: each `code` without a space in a row's Module cell (its first:
    "todos (`src/store.js`, `src/server.js`)"). A path may be a directory, so each also stands for everything under
    it. The template's placeholder, `<name, and its paths>`, is no path and names nothing."""
    m = re.search(r"^## Test map[ \t]*$(.*?)(?=^## |\Z)", text, re.M | re.S)
    out = []
    for line in (m.group(1) if m else "").splitlines():
        if line.lstrip().startswith("|"):
            for p in re.findall(r"`([^`\s]+)`", line.strip().strip("|").split("|")[0]):
                out += [p.rstrip("/"), p.rstrip("/") + "/*"]
    return out


def documents(holder, sel):
    """The work order's requirements.md and intake.md, found from the run's spec_id as `koujou approve` finds the plan
    package: on the epic branch's worktree first (a headless pass writes it there), then here, at the repository's top
    and beside the tracker."""
    spec = (holder or {}).get("spec_id") or meta(holder).get("spec_id")
    if not spec:
        return []
    branch = "factory/" + (sel[len("factory:"):] if sel.startswith("factory:") else sel)
    beads = pathlib.Path(os.environ.get("BEADS_DIR") or pathlib.Path.cwd() / ".beads").parent
    for root in (CL.worktree_of(branch), os.getcwd(), top(), beads):
        if root and (pathlib.Path(root) / spec).is_file():
            d = (pathlib.Path(root) / spec).parent
            return [f for f in (d / "requirements.md", d / "intake.md") if f.is_file()]
    return []


def prerequisites(text):
    """(number, what, status) for each row of the document's `## Prerequisites` table, its columns found by the table's
    own header (`#`, `What`, `Status`, as blockers.md lays it out); a table without them is read by position."""
    m = re.search(r"^## Prerequisites[ \t]*$(.*?)(?=^## |\Z)", text, re.M | re.S)
    rows = [[c.strip() for c in line.strip().strip("|").split("|")]
            for line in (m.group(1) if m else "").splitlines() if line.lstrip().startswith("|")]
    rows = [r for r in rows if not all(re.fullmatch(r":?-+:?", c) for c in r)]   # the rule under the header
    if not rows:
        return []
    head = [c.lower() for c in rows[0]]
    at = {name: head.index(name) if name in head else default for name, default in (("#", 0), ("what", 1), ("status", 4))}
    return [tuple(r[at[k]] if at[k] < len(r) else "" for k in ("#", "what", "status")) for r in rows[1:]]


def gated(issues, members, number):
    """Is the prerequisite behind a gate: a factory:needs-user bead titled with its number ("P1: …"), with an open gate
    on it, that a task of the run waits on (or that is itself of the run)? The number alone would match another epic's
    P1; an input that was supplied has no open gate left, and its row says `provided`."""
    if not number:
        return False
    ours = {d["id"] for d in members} | {b for d in members for b in NX.deps(d, "blocks")}
    for d in issues.values():
        if ASK not in labels(d) or d["id"] not in ours:
            continue
        if not re.match(r"\W*" + re.escape(number) + r"(?!\w)", d.get("title") or "", re.I):
            continue
        gates = [issues.get(g) or {} for g in NX.deps(d, "blocks")]
        if any(g.get("issue_type") == "gate" and g.get("status") != "closed" for g in gates):
            return True
    return False


# --- the check -------------------------------------------------------------------------------------------------------
def tail(text, n=6, width=200):
    """The end of what a command printed, fit for a terminal and a log: a control character (a colour code, a stray
    byte of a binary) is shown as `?`, and a long line is cut."""
    lines = ["".join(c if c.isprintable() else "?" for c in line.replace("\t", "    ")) for line in text.strip().splitlines()[-n:]]
    return "\n".join("             " + (line if len(line) <= width else line[:width] + " …") for line in lines)


def check(issues, sel):
    """(refusals, warnings, how many tasks were checked) for the epic or pass `sel`; a refusal is (subject, why)."""
    holder, members = NX.run_of(issues, sel)
    name = holder["id"] if holder is not None and not sel.startswith(PASS) else sel
    work = [d for d in members if is_work(d)]
    tasks = sorted((d for d in work if not NX.finished(d)), key=lambda d: d["id"])
    known = {d["id"] for d in work}
    refused, warned = [], []

    for d in tasks:
        cmd = str(meta(d).get("accept") or "").strip()
        if not cmd:
            refused.append((d["id"], "no acceptance command (metadata accept): nothing could close it"))
            continue
        why = broken(d["id"], cmd)
        if why:
            refused.append((d["id"], f"its acceptance command {why[0]}: {cmd}" + ("\n" + tail(why[1]) if why[1].strip() else "")))

    criteria = meta(holder).get("criteria")
    if isinstance(criteria, str):
        try:
            criteria = json.loads(criteria) if criteria.strip() else None
        except ValueError:
            criteria = "unreadable"
    if criteria and not (isinstance(criteria, list) and all(isinstance(c, dict) for c in criteria)):
        refused.append((name, "its criteria (metadata criteria) are not a JSON list of {text, task}: no code can tell who owns each"))
    for c in criteria if isinstance(criteria, list) else []:
        if not isinstance(c, dict):
            continue
        text, owner = " ".join(str(c.get("text") or "(no text)").split())[:70], str(c.get("task") or "").strip()
        if not owner:
            refused.append((name, f'the criterion "{text}" names no task: every approved criterion is owned by one'))
        elif owner not in known:
            refused.append((name, f'the criterion "{text}" names {owner}, which is not a task of {name}'))

    lanes = {}
    for d in tasks:
        lane = listed(d, "lane")
        if lane:
            lanes[d["id"]] = lane
        else:
            refused.append((d["id"], "no lane (metadata lane: a JSON list of path globs from the repository's top), so no "
                                     "code can tell which files it owns"))

    for a, b, x, y in collisions(issues, lanes):
        refused.append((a, f"its lane and {b}'s can match the same file ({x} and {y}): make one depend on the other, or "
                           "list one under the other's shares"))

    for d in tasks:
        if QA not in labels(d):
            continue
        covers = listed(d, "covers")
        if not covers:
            refused.append((d["id"], "a qa task says what it covers (metadata covers: a JSON list of the task ids its suite covers)"))
        for i in sorted(set(covers or []) - (known - {d["id"]})):
            refused.append((d["id"], f"it covers {i}, which is not another task of {name}"))

    profile = profile_text()
    if profile:
        rows = test_map(profile)
        for i, lane in sorted(lanes.items()):
            if QA in labels(issues[i]):
                continue   # its lane is its suite and the suite's configuration: no module of the product
            bare = [g for g in lane if not AC.TESTISH.search(g) and not MARKDOWN.search(g) and not any(meet(g, r) for r in rows)]
            if bare:
                refused.append((i, f"no row of the profile's Test map names {', '.join(bare)}: add the module's row to "
                                   "FACTORY.md (how it is exercised, where its state lives), or the path to the row it belongs to"))
    else:
        warned.append("no FACTORY.md found: there is no Test map to hold the lanes to")

    for f in documents(holder, sel):
        for number, what, status in prerequisites(f.read_text(errors="replace")):
            status = re.sub(r"[`*_]", "", status).strip().lower()
            if status.startswith("provided") or "next pass" in status or gated(issues, members, number):
                continue
            refused.append((name, f"prerequisite {number or '(no number)'} ({' '.join(what.split())[:60]}) in {f.name} is "
                                  f"{status or 'not settled'}: not provided, not marked next pass, and no task waits on a "
                                  f"factory:needs-user bead titled \"{number}: …\" behind an open gate"))

    if not profile_command("Task check", profile):
        warned.append("the profile has no Task check row: each builder runs the full gate, one at a time under the suite "
                      "lock, where a Task check would run beside the others")
    return refused, warned, len(tasks)


def main(args):
    if args[:1] in (["-h"], ["--help"]):
        print(__doc__.strip())
        return 0
    if len(args) == 2 and args[0] == "--label" and args[1].startswith(PASS):
        sel = args[1]
    elif len(args) == 1 and args[0] and not args[0].startswith("-"):
        sel = args[0]
    else:
        print(USAGE, file=sys.stderr)
        return 2
    issues = export()
    if RUN in labels(issues.get(sel)):   # a pass's run record stands for the pass, as an epic's id does for the epic
        sel = next((l for l in sorted(labels(issues[sel])) if l.startswith(PASS)), sel)
    if sel.startswith(PASS) and not any(sel in labels(d) for d in issues.values()):   # a plan that is not there passes nothing
        print(f"koujou plan-check: no issue is labelled {sel}", file=sys.stderr)
        return 2
    if not sel.startswith(PASS) and sel not in issues:
        print(f"koujou plan-check: no issue {sel}", file=sys.stderr)
        return 2
    refused, warned, n = check(issues, sel)
    for subject, why in refused:
        print(f"  refused  {subject}  {why}")
    for w in warned:
        print(f"  warn     {w}")
    if refused:
        print(f"\n  plan check: {sel} is refused, with {len(refused)} to put right in the plan; nothing is approved until it passes")
        return 1
    print(f"  plan check: {sel} passes ({n} task{'' if n == 1 else 's'} checked)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
