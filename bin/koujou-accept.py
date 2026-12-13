#!/usr/bin/env python3
"""koujou accept <task-id>... | --parent <epic-id> | --label <label> [--fresh]
Run each task's acceptance command (beads metadata `accept`) in the current directory and report pass or fail.

With --parent or --label (a run's check) a command that passes is recorded for the tree it ran on (HEAD^{tree}, under
$KOUJOU_STATE/<project>/checks/), and one the record holds a pass for on this tree is not run again: it is listed as
passed, on record. So the check runs only what the tip's tree has no record for. A record counts for
`check_record_hours` (bin/contract.json); --fresh runs every command. A run with KOUJOU_ROLE=builder and a worktree
with uncommitted or untracked files neither read nor write a record, and nor does `koujou accept <task-id>`, the form a
builder runs on its own work.

koujou accept --red <task-id> --base <ref>
Prove the task's tests fail without its change: in the current worktree (clean), take the code back to <ref> while
keeping the branch's test files, run the acceptance command, then restore the branch. It must FAIL; a pass means the
tests do not test the change. This replaces the hollow-test check a per-task reviewer used to make."""
import os
import re
import subprocess
import sys
import time

# What common runners print when a filter matches nothing (node:test, pytest, jest, vitest, go test, playwright).
EMPTY = re.compile(r"^# tests 0\s*$|no tests ran|No tests found|no test files|no tests to run|^Tests:\s+0 total", re.M | re.I)


from koujou_lib import bd, covered, export, holder_of, log_check, passed_at, record_pass, record_tree, stamp, tree_of  # noqa: E402


TESTISH = re.compile(r"(^|/)(tests?|__tests__|spec|e2e)/|[._-](test|spec)\.[a-z0-9]+$|_test\.[a-z]+$|(^|/)test_[^/]+$", re.I)


def git(*a, check=True):
    r = subprocess.run(["git", *a], capture_output=True, text=True)
    if check and r.returncode != 0:
        sys.exit(f"git {' '.join(a)}: {r.stderr.strip()}")
    return r.stdout


def red(args):
    if len(args) != 3 or args[1] != "--base":
        sys.exit("usage: koujou accept --red <task-id> --base <ref>")
    i, base = args[0], args[2]
    shown = bd("show", i)
    if not shown:
        sys.exit(f"no issue {i}")
    cmd = (shown[0].get("metadata") or {}).get("accept")
    if not cmd:
        sys.exit(f"{i}: no acceptance command recorded")
    if git("status", "--porcelain").strip():
        sys.exit("the worktree has uncommitted changes; commit or stash them first")
    fork = git("merge-base", "HEAD", base).strip()
    changed = [f for f in git("diff", "--name-only", f"{fork}..HEAD").splitlines() if f]
    code = [f for f in changed if not TESTISH.search(f)]
    if not code:
        sys.exit(f"{i}: the branch changes only test files; nothing to take back")
    try:
        # code files back to where the branch started; files the branch added are removed
        existed = set(git("ls-tree", "-r", "--name-only", fork, "--", *code).splitlines())
        if existed:
            git("checkout", fork, "--", *sorted(existed))
        for f in set(code) - existed:
            git("rm", "-q", "--cached", "--", f, check=False)
            try:
                __import__("os").remove(f)
            except OSError:
                pass
        r = subprocess.run(cmd, shell=True, capture_output=True, text=True)
    finally:
        git("reset", "-q", "--hard", "HEAD")
    out = (r.stdout + r.stderr).replace(cmd, "")
    if r.returncode != 0 and not re.search(r"(?<![\w/.-])" + re.escape(i), out):
        # a command that breaks before any test runs (a bad path, a missing tool) fails too, and proves nothing
        print(f"  FAIL  {i}  without the change no test named with '{i}' ran, so the check proves nothing:")
        print("\n".join("        " + line for line in out.strip().splitlines()[-10:]))
        sys.exit(1)
    if r.returncode == 0:
        print(f"  FAIL  {i}  its tests pass without the change ({len(code)} code file(s) taken back to {fork[:8]}): "
              "they do not test what the task changed")
        sys.exit(1)
    print(f"  red   {i}  its tests fail without the change, as they should ({len(code)} code file(s) taken back)")


def main(args):
    if args and args[0] in ("-h", "--help"):
        print(__doc__.strip())
        return
    if args and args[0] == "--red":
        return red(args[1:])
    fresh, args = "--fresh" in args, [a for a in args if a != "--fresh"]
    if not args or (args[0] in ("--parent", "--label") and len(args) < 2):
        sys.exit("usage: koujou accept <task-id>... | --parent <epic-id> | --label <label> [--fresh]")
    # <!-- protected: the check record -->
    logged = args[0] in ("--parent", "--label")   # a run's check, onto its check_log; `koujou land` logs its own runs
    kept = None   # the tree this run may read and write the check record for: a run's check only, on a clean worktree
    if logged:
        ids = [i["id"] for i in bd("list", args[0], args[1], "--all", "--limit", "0")]
        issues, tree, who = export(strict=False), tree_of(), os.environ.get("KOUJOU_ROLE") or "session"
        kept = record_tree()
    else:
        ids = args
    # <!-- /protected -->
    failed, missing, ran, part, on_record = [], [], 0, 0, 0
    for i in ids:
        shown = bd("show", i)
        if not shown:
            sys.exit(f"no issue {i}")
        d = shown[0]
        labels = d.get("labels") or []
        if d.get("issue_type") in ("epic", "decision") or "factory:run" in labels or "factory:decision" in labels:
            continue  # not work with tests: the epic, a run record, a recorded decision
        cmd = (d.get("metadata") or {}).get("accept")
        if not cmd and covered(d):
            part += 1  # its tests run under the task that covers it
            continue
        if not cmd:
            missing.append(i)
            print(f"  none  {i}  no acceptance command recorded — {d.get('title', '')[:60]}")
            continue
        # <!-- protected: the check record -->
        at = passed_at("accept", cmd, kept, i) if kept and not fresh else None
        if at:
            on_record += 1
            print(f"  pass  {i}  on record for this tree since {stamp(at)}, not run again  {cmd}")
            continue
        # <!-- /protected -->
        t = time.time()
        r = subprocess.run(cmd, shell=True, capture_output=True, text=True)
        ran += 1
        secs = time.time() - t
        out = r.stdout + r.stderr
        # The id must come from a test's name. A worktree is usually named after its task, and runners print the
        # directory they run in and sometimes the command itself, so neither may count as the mention.
        names = out.replace(cmd, "")
        mentioned = re.search(r"(?<![\w/.-])" + re.escape(i), names)   # not as a path segment
        if r.returncode == 0 and (EMPTY.search(out) or not mentioned):
            # A filter that matches nothing "passes" in most runners, and that proves nothing. Tests are named
            # with the task id, so a run that never prints the id ran none of this task's tests.
            failed.append(i)
            print(f"  FAIL  {i}  {secs:.1f}s  {cmd}\n        no test named with '{i}' ran (the output never mentions it)")
        elif r.returncode == 0:
            print(f"  pass  {i}  {secs:.1f}s  {cmd}")
        else:
            failed.append(i)
            print(f"  FAIL  {i}  {secs:.1f}s  {cmd}")
            print("\n".join("        " + line for line in out.strip().splitlines()[-15:]))
        # <!-- protected: the check record -->
        if logged:
            log_check(holder_of(i, issues), "accept", tree, "fail" if i in failed else "pass", secs, who, task=i)
            if i not in failed and kept and record_tree() == kept:   # still clean, still that tree: its pass
                record_pass("accept", cmd, kept, i)
        # <!-- /protected -->
    print(f"\n  {ran - len(failed)} passed, {len(failed)} failed, {len(missing)} without an acceptance command"
          + (f", {part} covered by a task" if part else "")
          + (f", {on_record} on record for this tree and not run again" if on_record else ""))
    sys.exit(1 if failed or missing else 0)


if __name__ == "__main__":
    main(sys.argv[1:])
