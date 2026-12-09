#!/usr/bin/env python3
"""koujou close <task>... --reason <text> [--awaiting-merge]
Close landed tasks as steps/build.md g says, one at a time:

  1. `bd close <task> --reason <text>`; with --awaiting-merge, the label factory:awaiting-merge instead (the reason, when
     given, goes on its notes) and the task stays in progress. A task with a blocker not finished (an open one-way hold)
     is refused, and nothing else is done for it.
  2. when factory-task/<task> is on the epic branch (factory/<epic> for the epic above the task, factory/pass-<n> for a
     pass), its worktree goes (--force: untracked build output is expected) and so does the branch (-D: it is merged
     into the epic branch, not into the checkout's own). When it is not, both stay and the command says so.
  3. `ready_at` (a list of times) gets the time now on each task of the same run that this close has just made ready:
     open, not held, depending on the closed task, and with every blocker finished (closed or awaiting merge).

Exit 0 when every task was closed (or labelled), 1 when one was refused, 2 on a wrong call."""
import subprocess
import sys

from koujou_lib import CONTRACT, append_list, bd_write, export, holder_of, labels, stamp  # noqa: E402

DONE_LABEL = CONTRACT["labels"]["awaiting_merge"]
HELD = set(CONTRACT["labels"]["held"])
USAGE = "usage: koujou close <task>... --reason <text> [--awaiting-merge]"


def finished(d):
    """As koujou next reads it: closed, or built and landed and left open until the user merges."""
    return d is None or d.get("status") == "closed" or DONE_LABEL in labels(d)


def blockers(d):
    return [x.get("depends_on_id") for x in (d or {}).get("dependencies") or [] if x.get("type") == "blocks"]


def git(*a):
    return subprocess.run(["git", *a], capture_output=True, text=True)


def epic_branch(issues, task):
    """The branch a task lands on: factory/pass-<n> for a pass's task, factory/<epic> for the epic above it; None."""
    pass_label = next((l for l in sorted(labels(issues.get(task))) if l.startswith("factory:pass-")), None)
    if pass_label:
        return "factory/" + pass_label[len("factory:"):]
    epic = holder_of(task, issues)
    return f"factory/{epic}" if epic else None


def worktree_of(branch):
    """The path of the worktree that has `branch` checked out, or None."""
    path = None
    for line in git("worktree", "list", "--porcelain").stdout.splitlines():
        if line.startswith("worktree "):
            path = line[len("worktree "):]
        elif line == f"branch refs/heads/{branch}":
            return path
    return None


def tidy(issues, task):
    """Remove the task's worktree and branch once the branch is on its epic branch; say what was done or left."""
    branch = f"factory-task/{task}"
    if git("rev-parse", "--verify", "-q", f"refs/heads/{branch}").returncode != 0:
        return
    epic = epic_branch(issues, task)
    if not epic or git("merge-base", "--is-ancestor", branch, epic).returncode != 0:
        print(f"  left {branch} and its worktree: it is not on {epic or 'an epic branch'}")
        return
    path = worktree_of(branch)
    if path:
        r = git("worktree", "remove", "--force", path)
        if r.returncode != 0:
            print(f"  left {branch}: removing {path} failed: {r.stderr.strip()}")
            return
    r = git("branch", "-D", branch)
    print(f"  removed {path + ' and ' if path else ''}{branch}" if r.returncode == 0 else f"  left {branch}: {r.stderr.strip()}")


def stamp_ready(issues, task):
    """Append the time to `ready_at` on each task of the same run that the close of `task` has just made ready."""
    run = holder_of(task, issues)
    for d in sorted(issues.values(), key=lambda x: x["id"]):
        if task not in blockers(d) or d.get("status") != "open" or labels(d) & HELD:
            continue
        if holder_of(d["id"], issues) != run or not all(finished(issues.get(b)) for b in blockers(d)):
            continue
        if append_list(d["id"], "ready_at", stamp()):
            print(f"  ready: {d['id']}")


def close_one(issues, task, reason, awaiting):
    """Close (or label) one task, then tidy and stamp; True when it was closed or labelled."""
    d = issues.get(task)
    if d is None:
        print(f"koujou close: no issue {task}", file=sys.stderr)
        return False
    was_finished = finished(d)
    if awaiting:
        # bd close refuses a task with an open blocker; labelling it done must refuse the same, or a one-way hold leaks
        held_by = [b for b in blockers(d) if not finished(issues.get(b))]
        if held_by:
            print(f"koujou close: {task} is behind {', '.join(held_by)}: not labelled", file=sys.stderr)
            return False
        r = bd_write("update", task, "--add-label", DONE_LABEL, *(["--append-notes", reason] if reason else []))
    else:
        r = bd_write("close", task, "--reason", reason)
    if r.returncode != 0:
        print(f"koujou close: {task} not closed: {(r.stderr or r.stdout).strip()}", file=sys.stderr)
        return False
    print(f"{'labelled ' + DONE_LABEL + ':' if awaiting else 'closed'} {task}")
    if awaiting:
        d.setdefault("labels", []).append(DONE_LABEL)
    else:
        d["status"] = "closed"
    tidy(issues, task)
    if not was_finished:   # a task already awaiting merge made its dependents ready when it was labelled
        stamp_ready(issues, task)
    return True


def usage():
    print(USAGE, file=sys.stderr)
    sys.exit(2)


def main(args):
    tasks, reason, awaiting = [], None, False
    it = iter(args)
    for a in it:
        if a == "--reason":
            reason = next(it, None)
            if reason is None:
                usage()
        elif a.startswith("--reason="):
            reason = a.split("=", 1)[1]
        elif a == "--awaiting-merge":
            awaiting = True
        elif a.startswith("-"):
            usage()
        else:
            tasks.append(a)
    if not tasks or (not awaiting and not reason):
        usage()
    issues = export()
    ok = [close_one(issues, t, reason, awaiting) for t in tasks]
    sys.exit(0 if all(ok) else 1)


if __name__ == "__main__":
    main(sys.argv[1:])
