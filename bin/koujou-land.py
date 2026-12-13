#!/usr/bin/env python3
"""koujou land [-C <epic worktree>] [--fresh] <task-id>...
Land finished task branches on the epic branch, with no model in between. Run it in the epic worktree (or name it with
-C, for a pass that may not change directory), on the epic branch (`factory/<epic>` or `factory/pass-<n>`), with the
tasks whose builders reported done, in the order they did.

Each task's branch (`factory-task/<id>`, in its own worktree) is taken through the same steps, one after the other:
rebased onto the epic branch as it stands now, its acceptance command run there, its tests proved red without its
change (`koujou accept --red`), the profile's Fast gate where it has one, and then merged (`--no-ff`). A rebased
branch's tree is exactly what the merge produces, so every check has run on what lands and a red one never reaches the
epic branch. A branch that lands is stamped `merged_at` (and `reviewed_at`, unless a reviewer's verdict stamped it
after the build), and every sibling still building is told in its mailbox where the epic branch now is. A branch that fails a step is left unmerged and returned to its builder with
the reason: a conflict counts in `rebases`, a failed check in `fix_attempts`; the rest of the batch goes on.

Three things send a branch back whatever its checks say. Before any check runs: it changes or deletes a test that was
there where the branch was cut, and its lane does not name that file (a task does not weaken another's test); or it
changes a file that defines the gate (`FACTORY.md`, or a path or glob on the profile's `- Gate files:` line) that its
lane does not name. And where its red run would come: it changes only tests, and is neither a `qa` task nor a stacked
bug (a `bug` bead that depends on another `bug`), so there is no change for its tests to be red without.

A branch also stays out of the other tasks' lanes, as the plan wrote them. Where the run's tasks carry a `lane` in
metadata (a JSON list of path globs), a branch that changes a file another task's lane names is returned before its
checks run, unless its own lane names the file too or one of the two tasks lists the other under `shares`.

A task's own lane is read one way by all of these. Where it has a `lane` in metadata, a file is in the lane when one of
the globs is its path or matches it as fnmatch does. Only a task that has none is read from its `design` field, which
names a file when the file's path, or a directory above it written with a slash, is among its words.

The Fast gate and the limits are read from the epic branch's own `FACTORY.md` as it stands before each merge
(`git show <epic branch>:FACTORY.md`), never from the task's tree: a branch cannot bring the gate it is checked by.

A check that passes is recorded for the rebased tree (under $KOUJOU_STATE/<project>/checks/, as `koujou gate` and
`koujou accept --parent` record theirs), and one the record holds a pass for on that tree is not run again: it is
listed as on record and logs no run. So the final check does not repeat the acceptance command of the task that
landed last, and a landing started again on an unchanged tree repeats nothing. --fresh runs every check.

Two landings on one epic branch take turns: the batch holds a lock for the branch from its first rebase to its last
merge, and a landing that had to wait for it records a `landing-lock` wait on the run. Each task is stamped
`land_started_at` before its checks, and every check it runs is logged to the run's `check_log` with the tree it ran on.

The builder ran the same checks before it reported; they are run again here because nobody closes their own work.
Exit 0 when every task landed, 1 when any was returned, 2 on bad use."""
import contextlib
import fcntl
import fnmatch
import json
import os
import pathlib
import re
import subprocess
import sys
import time
import urllib.parse

from koujou_lib import (bd, bd_write, holder_of, labels, load, log_check, log_wait, meta, now, num,  # noqa: E402
                        passed_at, profile_command, profile_limit, profile_text, record_pass, record_tree, stamp,
                        tree_of, ts)

KOUJOU = pathlib.Path(__file__).resolve().parent / "koujou"
EPIC_PREFIX, TASK_PREFIX = "factory/", "factory-task/"


def git(*a, cwd=None):
    return subprocess.run(["git", *a], capture_output=True, text=True, cwd=cwd, stdin=subprocess.DEVNULL)


def out(*a, cwd=None):
    r = git(*a, cwd=cwd)
    return r.stdout.strip() if r.returncode == 0 else ""


def tail(text, n=12):
    return "\n".join("            " + line for line in text.strip().splitlines()[-n:])


def worktrees():
    """{branch: path} for every worktree of this repository that is on a branch."""
    found, path = {}, None
    for line in out("worktree", "list", "--porcelain").splitlines():
        if line.startswith("worktree "):
            path = line[len("worktree "):]
        elif line.startswith("branch refs/heads/") and path:
            found[line[len("branch refs/heads/"):]] = path
    return found


class Returned(Exception):
    """The branch goes back to its builder: `kind` is the counter it adds to (rebases or fix_attempts), or None."""

    def __init__(self, why, kind=None, detail=""):
        super().__init__(why)
        self.why, self.kind, self.detail = why, kind, detail


@contextlib.contextmanager
def landing_lock(epic, run):
    """Hold the epic branch's landing lock for the block: a file in the repository's common git directory, so every
    worktree of it meets the same one. When another landing holds it, wait, and record the wait on the run. Not
    koujou_lib's flock: that one waits without saying whether it had to."""
    common = pathlib.Path(out("rev-parse", "--git-common-dir") or ".git").resolve()
    with open(common / f"koujou-land-{urllib.parse.quote(epic, safe='')}.lock", "a") as f:
        try:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            start = now()
            fcntl.flock(f, fcntl.LOCK_EX)
            log_wait(run, "landing-lock", start, now())
        try:
            yield
        finally:
            fcntl.flock(f, fcntl.LOCK_UN)


def timed(run, task, kind, tree, cmd, cwd):
    """Run one check and log it to the run's check_log, as `land` ran it on `tree`; the finished process."""
    t = time.time()
    r = subprocess.run(cmd, shell=isinstance(cmd, str), capture_output=True, text=True, cwd=cwd, stdin=subprocess.DEVNULL)
    log_check(run, kind, tree, "pass" if r.returncode == 0 else "fail", time.time() - t, "land", task)
    return r


# <!-- protected: the landing rules, the check record -->
# --- the landing rules: what a branch may not bring, whatever its checks say ------------------------------------------
def profile_of(epic):
    """The profile as the epic branch holds it now, before the merge. A task's branch may rewrite FACTORY.md, and the
    Fast gate and the limits a landing goes by are the ones the epic has, not the ones the branch brings. Where the
    epic branch tracks no FACTORY.md (a code repository nested in the workspace repository that holds the profile),
    the profile as it is found from the epic worktree."""
    r = git("show", f"{epic}:FACTORY.md")
    return r.stdout if r.returncode == 0 else profile_text()


def gate_files(text):
    """The files that define the gate: FACTORY.md, and every path or glob on the profile's `- Gate files:` line, each
    in backticks and separated by commas, as profile_command reads a row's commands. A template's placeholder
    (`<…>`) names nothing."""
    m = re.search(r"^- Gate files:([^\n]*)", text, re.M)
    return ["FACTORY.md"] + [p for p in re.findall(r"`([^`]+)`", m.group(1) if m else "") if not p.startswith("<")]


def defines_gate(f, patterns):
    """Whether one of the gate's files is this path: the path itself, a directory above it, or a glob, matched from
    the repository's top as fnmatch does."""
    return any(f == p or f.startswith(p.rstrip("/") + "/") or fnmatch.fnmatchcase(f, p)
               for p in (p.removeprefix("./") for p in patterns))


def listed(d, key):
    """A task's `lane` or `shares` as factory-plan writes it, a JSON list in metadata; [] for anything else (a Direct
    bead's `lane=direct`, a task planned before lanes were lists)."""
    v = meta(d).get(key)
    if isinstance(v, str):
        try:
            v = json.loads(v)
        except ValueError:
            return []
    return [str(x) for x in v] if isinstance(v, list) else []


def matches(globs, path):
    """Does one of a lane's globs match the path? It is the path, or matches it as fnmatch does (so `dir/*` is
    everything under dir). Equality comes first: to fnmatch the `[id]` of `src/app/[id]/page.tsx` is a set of
    characters, and the entry would not match the file it names."""
    return any(path == g or fnmatch.fnmatchcase(path, g) for g in globs)


def lane(d):
    """The task's lane, as a test of a path: the one reading every lane rule here goes by. Where the plan wrote the
    lane in metadata (`lane`, a list of globs), a file is in it when one of the globs matches. Only a task that has
    none is read from its `design` field: the paths its words name, without the punctuation a sentence puts around a
    path."""
    globs = listed(d, "lane")
    if globs:
        return lambda f: matches(globs, f)
    around = "`'\"()[]{}<>,;:"   # and a full stop after a path, in any order with these: "`FACTORY.md`." is FACTORY.md
    words = (w.lstrip(around).rstrip(around + ".").removeprefix("./") for w in str(d.get("design") or "").split())
    words = [w for w in words if w]
    return lambda f: in_lane(f, words)


def in_lane(f, words):
    """Whether a design field names this file: its path is there, or a directory above it. A directory is a word with
    a slash (`tests/`, `src/api`): a bare `tests` in a sentence is a word, and names nothing."""
    return any(f == w or ("/" in w and f.startswith(w.rstrip("/") + "/")) for w in words)


def stacked(d):
    """A bug whose fix may be a test alone: a `bug` bead that depends on another `bug` (`bd dep add <bug> <deeper
    bug>`). The deeper bug's fix landed underneath it, and what is left of this one is its reproduction."""
    return d.get("issue_type") == "bug" and any(
        isinstance(x, dict) and x.get("issue_type") == "bug" and x.get("dependency_type") == "blocks"
        for x in d.get("dependencies") or [])


def lane_rules(d, changed, text, testish):
    """Return a branch that changes, outside its lane, a file that defines the gate or a test it did not add.
    `changed` is what it changes against the epic branch it is rebased on, as (status, path); `text` is the epic
    branch's profile."""
    mine, gate = lane(d), gate_files(text)
    outside = [(s, f) for s, f in changed if not mine(f)]
    found = [f for _, f in outside if defines_gate(f, gate)]
    if found:
        raise Returned(f"it changes {', '.join(found)}, outside its lane: {'it defines' if len(found) == 1 else 'they define'} "
                       "the gate, which changes only in a task planned to change it", "fix_attempts")
    found = [f for s, f in outside if s != "A" and testish.search(f)]   # added by the branch: its own to write
    if found:
        raise Returned(f"it changes {', '.join(found)}, outside its lane: {'a test' if len(found) == 1 else 'tests'} that "
                       "existed where the branch was cut, and a task does not change another's test", "fix_attempts")


def tests_alone_rule(d):
    """Return a branch that changes only tests. A QA suite and a stacked bug's reproduction are tests alone by their
    nature; from any other task it is a change nobody can prove its tests against."""
    if "qa" not in labels(d) and not stacked(d):
        raise Returned("it changes only tests, and is neither a `qa` task nor a bug stacked on another: there is no "
                       "change for its tests to be red without", "fix_attempts")


def checks(d, wt, epic, text, run=None, fresh=False):
    """Rebase the task's branch onto the epic branch, hold it to the landing rules and run its checks there; the names
    of the checks that passed. Each check that runs is logged on the run with the rebased tree, which is the tree the
    merge lands, and a pass is recorded for that tree; one the record already holds a pass for there is not run."""
    task = d["id"]
    if out("status", "--porcelain", cwd=wt):
        raise Returned("its worktree has uncommitted changes: the builder commits before it reports")
    r = git("rebase", epic, cwd=wt)
    if r.returncode != 0:
        files = out("diff", "--name-only", "--diff-filter=U", cwd=wt).split()
        git("rebase", "--abort", cwd=wt)
        raise Returned(f"conflicts with {epic} (now at {out('rev-parse', '--short', epic)})"
                       + (f" in {', '.join(files)}" if files else ""), "rebases")
    testish = load("accept").TESTISH
    fork = out("merge-base", "HEAD", epic, cwd=wt)
    # -z: a path as it is, where git would otherwise quote one that has a letter outside ASCII and hide a test in it
    names = out("diff", "--name-status", "--no-renames", "-z", f"{fork}..HEAD", cwd=wt).split("\0")
    changed = [(s, f) for s, f in zip(names[::2], names[1::2]) if f]
    lane_rules(d, changed, text, testish)
    passed, tree = [], tree_of(wt)
    kept = record_tree(wt)   # the rebased tree, when this run may read and write the check record for it

    def step(name, kind, cmd, command, own, why):
        """One check: `command` is what the record knows it by, `own` the task when the check is the task's own."""
        if kept and command and not fresh and passed_at(kind, command, kept, own):
            passed.append(f"{name} on record")   # it passed on this very tree and was logged then
            return
        r = timed(run, task, kind, tree, cmd, wt)
        if r.returncode != 0:
            raise Returned(why, "fix_attempts", r.stdout + r.stderr)
        if kept and command and record_tree(wt) == kept:   # still clean and on that tree: the pass is this tree's
            record_pass(kind, command, kept, own)
        passed.append(name)

    accept = meta(d).get("accept")
    step("accept", "accept", [str(KOUJOU), "accept", task], accept, task,
         "its acceptance tests fail on the rebased branch")
    # A branch of tests alone has no code to take back: it lands without a red run where the rule lets it, as a QA
    # suite or a stacked bug's reproduction, and goes back where it does not.
    if changed and all(testish.search(f) for _, f in changed):
        tests_alone_rule(d)
    elif changed:
        # What a red run proves depends on where the code is taken back to, so its record names that tree as well.
        base = out("rev-parse", f"{fork}^{{tree}}", cwd=wt)
        step("red", "red", [str(KOUJOU), "accept", "--red", task, "--base", epic], accept and f"{accept} --base {base}",
             task, "its tests do not fail without its change")
    fast = profile_command("Fast gate", text)
    if fast:
        step("fast gate", "fast", fast, fast, None, f"the fast gate fails on the rebased branch ({fast})")
    return passed
# <!-- /protected -->


def run_tasks(d):
    """The `bd list` arguments that select the tasks of this task's run (a pass's label, else its epic), or None."""
    run = next((l for l in sorted(labels(d)) if l.startswith("factory:pass-")), None)
    return ["--label", run] if run else ["--parent", d["parent"]] if d.get("parent") else None


def tell_siblings(d, batch, epic, sha, files):
    """Every task of the run still building hears where the epic branch is; the ones in this batch are rebased here."""
    sel = run_tasks(d)
    if not sel:
        return 0
    shown = ", ".join(files[:12]) + (f" and {len(files) - 12} more" if len(files) > 12 else "")
    told = 0
    for s in bd("list", *sel, "--status", "in_progress", "--limit", "0", strict=False):
        if s["id"] in batch or s.get("issue_type") == "epic" or "factory:run" in labels(s) or meta(s).get("merged_at"):
            continue
        r = bd_write("comment", s["id"], f"[from orchestrator] {epic} is now at {sha}: {d['id']} landed, touching {shown}")
        told += r.returncode == 0
    return told


# <!-- protected: the landing rules -->
def stay_in_lane(d, branch, epic):
    """Return a branch that changes a file in another task's lane: the plan gave that file to one builder, and a second
    change to it is one neither the plan check nor that builder has seen. A file the task's own lane names too is its
    own (the plan check has passed on that overlap), and two tasks of which one lists the other under `shares` were
    planned to meet. Its own lane is read as every lane rule reads it (`lane`); a sibling's is the globs in its
    metadata alone, so a run without them skips the rule. The files are the ones the branch changed since it left the
    epic branch, a rename counted at both ends: the same before the rebase as after it, so a branch out of its lane
    costs no check."""
    sel = run_tasks(d)
    if not sel:
        return
    changed = [f for f in out("diff", "--name-only", "--no-renames", f"{epic}...{branch}").splitlines() if f]
    own, shares = lane(d), set(listed(d, "shares"))
    for s in bd("list", *sel, "--all", "--limit", "0", strict=False):
        if s["id"] == d["id"] or s["id"] in shares or d["id"] in listed(s, "shares"):
            continue
        theirs = listed(s, "lane")
        hit = [f for f in changed if matches(theirs, f) and not own(f)]
        if hit:
            shown = ", ".join(hit[:6]) + (f" and {len(hit) - 6} more" if len(hit) > 6 else "")
            raise Returned(f"it changes {shown}, in the lane of {s['id']}, and neither task lists the other under "
                           "`shares`: the change belongs to that task, or the plan says the two share the file",
                           "fix_attempts")
# <!-- /protected -->


def land(task, batch, epic, trees, text, run=None, fresh=False):
    shown = bd("show", task, strict=False)
    if not shown:
        raise Returned("no such issue")
    d, branch = shown[0], TASK_PREFIX + task
    if not out("rev-parse", "--verify", "--quiet", f"refs/heads/{branch}"):
        raise Returned(f"no branch {branch}")
    if git("merge-base", "--is-ancestor", branch, epic).returncode == 0 and meta(d).get("merged_at"):
        return f"already on {epic}"
    wt = trees.get(branch)
    if not wt:
        raise Returned(f"{branch} has no worktree to check it in")
    bd_write("update", task, "--set-metadata", f"land_started_at={stamp()}")   # the last attempt's start wins
    # <!-- protected: the landing rules -->
    stay_in_lane(d, branch, epic)
    # <!-- /protected -->
    passed = checks(d, wt, epic, text, run, fresh)
    r = git("merge", "--no-ff", "--no-edit", branch)
    if r.returncode != 0:
        git("merge", "--abort")
        raise Returned(f"git would not merge it into {epic}", None, r.stderr or r.stdout)
    sha, now = out("rev-parse", "--short", "HEAD"), stamp()
    m = meta(d)
    reviewed, built = ts(m.get("reviewed_at")), ts(m.get("built_at"))
    keep = reviewed and (not built or reviewed >= built)  # a labelled task's own reviewer passed this build
    bd_write("update", task, "--set-metadata", f"merged_at={now}", *([] if keep else ["--set-metadata", f"reviewed_at={now}"]))
    told = tell_siblings(d, batch, epic, sha, out("diff", "--name-only", "HEAD^1", "HEAD").splitlines())
    return f"at {sha}  ({', '.join(passed)})" + (f"; {told} sibling(s) told" if told else "")


def count(task, kind, text):
    """Add one to the task's `rebases` or `fix_attempts`, and say where that leaves it against the limit in the epic
    branch's profile."""
    shown = bd("show", task, strict=False)
    n = num(meta(shown[0] if shown else {}).get(kind)) + 1
    cap = int(profile_limit("max_rebases" if kind == "rebases" else "max_fix_attempts", text) or 3)
    return n, cap


def main(args):
    if args and args[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    fresh, args = "--fresh" in args, [a for a in args if a != "--fresh"]
    if len(args) >= 2 and args[0] == "-C":
        try:
            os.chdir(args[1])
        except OSError as e:
            print(f"koujou land: {e}")
            return 2
        args = args[2:]
    if not args or any(a.startswith("-") for a in args):
        print("usage: koujou land [-C <epic worktree>] [--fresh] <task-id>...   (on the epic branch)")
        return 2
    epic = out("symbolic-ref", "--short", "HEAD")
    if not epic.startswith(EPIC_PREFIX):
        print(f"koujou land runs on the epic branch ({EPIC_PREFIX}<epic>), in its worktree; this is "
              f"{epic or 'not a branch'}. It never merges into any other branch.")
        return 2
    run = holder_of(epic)
    with landing_lock(epic, run):
        return batch(list(dict.fromkeys(args)), epic, run, fresh)


def batch(tasks, epic, run, fresh=False):
    """Land the tasks one after the other, under the epic branch's lock; the exit status."""
    # Under the lock: a landing that waited reads the epic branch, and the worktrees, as the one before it left them.
    if out("status", "--porcelain", "--untracked-files=no"):
        print(f"{epic} has uncommitted changes here; commit or drop them before landing")
        return 2
    trees, landed, returned = worktrees(), 0, 0
    for task in tasks:
        # <!-- protected: the landing rules -->
        text = profile_of(epic)   # as the epic branch stands before this merge, with what the batch has landed so far
        # <!-- /protected -->
        try:
            print(f"  landed    {task}  {land(task, set(tasks), epic, trees, text, run, fresh)}")
            landed += 1
        except Returned as e:
            returned += 1
            tally = ""
            if e.kind:
                n, cap = count(task, e.kind, text)
                bd_write("update", task, "--set-metadata", f"{e.kind}={n}", "--append-notes", f"land {n}: {e.why}")
                tally = f"  [{e.kind} {n} of {cap}" + ("; at its limit: stuck" if n >= cap else "") + "]"
            print(f"  returned  {task}  {e.why}{tally}")
            if e.detail.strip():
                print(tail(e.detail))
    print(f"\n  {landed} landed, {returned} returned; {epic} is at {out('rev-parse', '--short', 'HEAD')}")
    return 1 if returned else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
