#!/usr/bin/env python3
"""koujou land [-C <epic worktree>] <task-id>...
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

The builder ran the same checks before it reported; they are run again here because nobody closes their own work.
Exit 0 when every task landed, 1 when any was returned, 2 on bad use."""
import os
import pathlib
import subprocess
import sys

from koujou_lib import bd, bd_write, labels, load, meta, num, profile_command, profile_limit, stamp, ts  # noqa: E402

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


def checks(task, wt, epic, fast):
    """Rebase the task's branch onto the epic branch and run its checks there; the names of the checks that passed."""
    if out("status", "--porcelain", cwd=wt):
        raise Returned("its worktree has uncommitted changes: the builder commits before it reports")
    r = git("rebase", epic, cwd=wt)
    if r.returncode != 0:
        files = out("diff", "--name-only", "--diff-filter=U", cwd=wt).split()
        git("rebase", "--abort", cwd=wt)
        raise Returned(f"conflicts with {epic} (now at {out('rev-parse', '--short', epic)})"
                       + (f" in {', '.join(files)}" if files else ""), "rebases")
    passed = []
    r = subprocess.run([str(KOUJOU), "accept", task], capture_output=True, text=True, cwd=wt, stdin=subprocess.DEVNULL)
    if r.returncode != 0:
        raise Returned("its acceptance tests fail on the rebased branch", "fix_attempts", r.stdout + r.stderr)
    passed.append("accept")
    # A branch of tests alone (a QA suite, a stacked bug's reproduction) has no code to take back.
    fork = out("merge-base", "HEAD", epic, cwd=wt)
    changed = [f for f in out("diff", "--name-only", f"{fork}..HEAD", cwd=wt).splitlines() if f]
    if any(not load("accept").TESTISH.search(f) for f in changed):
        r = subprocess.run([str(KOUJOU), "accept", "--red", task, "--base", epic], capture_output=True, text=True, cwd=wt,
                           stdin=subprocess.DEVNULL)
        if r.returncode != 0:
            raise Returned("its tests do not fail without its change", "fix_attempts", r.stdout + r.stderr)
        passed.append("red")
    if fast:
        r = subprocess.run(fast, shell=True, capture_output=True, text=True, cwd=wt, stdin=subprocess.DEVNULL)
        if r.returncode != 0:
            raise Returned(f"the fast gate fails on the rebased branch ({fast})", "fix_attempts", r.stdout + r.stderr)
        passed.append("fast gate")
    return passed


def tell_siblings(d, batch, epic, sha, files):
    """Every task of the run still building hears where the epic branch is; the ones in this batch are rebased here."""
    run = next((l for l in sorted(labels(d)) if l.startswith("factory:pass-")), None)
    sel = ["--label", run] if run else ["--parent", d["parent"]] if d.get("parent") else None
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


def land(task, batch, epic, trees, fast):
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
    passed = checks(task, wt, epic, fast)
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


def count(task, kind):
    """Add one to the task's `rebases` or `fix_attempts`, and say where that leaves it against the profile's limit."""
    shown = bd("show", task, strict=False)
    n = num(meta(shown[0] if shown else {}).get(kind)) + 1
    cap = int(profile_limit("max_rebases" if kind == "rebases" else "max_fix_attempts") or 3)
    return n, cap


def main(args):
    if args and args[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    if len(args) >= 2 and args[0] == "-C":
        try:
            os.chdir(args[1])
        except OSError as e:
            print(f"koujou land: {e}")
            return 2
        args = args[2:]
    if not args or any(a.startswith("-") for a in args):
        print("usage: koujou land [-C <epic worktree>] <task-id>...   (on the epic branch)")
        return 2
    epic = out("symbolic-ref", "--short", "HEAD")
    if not epic.startswith(EPIC_PREFIX):
        print(f"koujou land runs on the epic branch ({EPIC_PREFIX}<epic>), in its worktree; this is "
              f"{epic or 'not a branch'}. It never merges into any other branch.")
        return 2
    if out("status", "--porcelain", "--untracked-files=no"):
        print(f"{epic} has uncommitted changes here; commit or drop them before landing")
        return 2
    fast, trees, landed, returned = profile_command("Fast gate"), worktrees(), 0, 0
    tasks = list(dict.fromkeys(args))
    for task in tasks:
        try:
            print(f"  landed    {task}  {land(task, set(tasks), epic, trees, fast)}")
            landed += 1
        except Returned as e:
            returned += 1
            tally = ""
            if e.kind:
                n, cap = count(task, e.kind)
                bd_write("update", task, "--set-metadata", f"{e.kind}={n}", "--append-notes", f"land {n}: {e.why}")
                tally = f"  [{e.kind} {n} of {cap}" + ("; at its limit: stuck" if n >= cap else "") + "]"
            print(f"  returned  {task}  {e.why}{tally}")
            if e.detail.strip():
                print(tail(e.detail))
    print(f"\n  {landed} landed, {returned} returned; {epic} is at {out('rev-parse', '--short', 'HEAD')}")
    return 1 if returned else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
