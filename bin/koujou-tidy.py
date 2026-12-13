#!/usr/bin/env python3
"""koujou tidy [--repo <code repo>] [--base <branch>] — beads that look stale, each with why and the command that fixes it.

Work ships while nobody updates the tracker: a task merged by hand stays open, an epic outlives its last child, a
claim outlives its agent, a pull request merges while its set waits "for merge". On Orbitary one issue shipped and
stayed open, another merged and stayed open two days, and the owner had to ask for a sweep. This is that sweep:

  1. an open or in-progress bead whose id is in a commit on the base branch of the code repository
  2. an open or in-progress epic whose children are all closed
  3. an in-progress bead with no lease (expired, or never held) and no live agent, unless its epic's wave holds it;
     one claimed by an older wave is given again by the next wave, not unclaimed
  4. a set labelled factory:awaiting-merge whose pull request (factory/<epic> or factory/pass-<n>) has merged, when gh works
  5. a bead with covered_by=<task> whose covering task is closed

The code repository is the current one unless --repo names another (beads in a workspace, code in a product repo); the
base is --base, else FACTORY.md's `- Base branch:`, else main. One read of the tracker and one of git, plus one gh call
per awaiting-merge set. Read-only: it prints commands and runs none of them."""
import json
import re
import shlex
import shutil
import subprocess
import sys
from datetime import datetime, timezone

AWAIT = "factory:awaiting-merge"
WAITING = {"factory:stuck", "factory:needs-user", "factory:run", AWAIT}   # in progress on purpose: not abandoned claims
LIVE = ("open", "in_progress")


def run(cmd, cwd=None, timeout=60):
    try:
        return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired):
        return None


def when(s):
    try:
        return datetime.strptime(str(s)[:19], "%Y-%m-%dT%H:%M:%S").replace(tzinfo=timezone.utc)
    except ValueError:
        return None


def ago(t):
    m = max(0, int((datetime.now(timezone.utc) - t).total_seconds() // 60))
    return f"{m // 1440}d{m % 1440 // 60}h" if m >= 1440 else f"{m // 60}h{m % 60:02d}m" if m >= 60 else f"{m}m"


def q(s):
    return shlex.quote(s)


def tracker():
    out = run(["bd", "export", "--readonly"], timeout=120)
    if out is None or out.returncode != 0:
        sys.exit("koujou tidy: cannot read the tracker (bd export failed)" + (f": {out.stderr.strip()}" if out else ""))
    return [r for r in (json.loads(l) for l in out.stdout.splitlines() if l.strip()) if r.get("_type", "issue") == "issue"]


def live_agent(meta):
    for part in str(meta.get("agent_live") or "").split(","):
        if "@" in part:
            return True
    return False


from koujou_lib import main_worktree, meta, profile_base, top as git_top  # noqa: E402


def commits(repo, base):
    """[(short sha, subject, body)] on the base branch, or (None, why)."""
    for ref in (base, f"origin/{base}"):
        ok = run(["git", "-C", repo, "rev-parse", "--verify", "--quiet", ref + "^{commit}"])
        if ok and ok.returncode == 0:
            out = run(["git", "-C", repo, "log", ref, "--format=%h%x1f%s%x1f%b%x1e"], timeout=120)
            if out and out.returncode == 0:
                return ref, [tuple((c.strip("\n").split("\x1f") + ["", ""])[:3]) for c in out.stdout.split("\x1e") if c.strip()]
    return None, f"no branch {base} in {repo}"


def parse(args):
    opts = {"--repo": None, "--base": None}
    i = 0
    while i < len(args):
        if args[i] in opts and i + 1 < len(args):
            opts[args[i]] = args[i + 1]
            i += 2
        else:
            sys.exit("usage: koujou tidy [--repo <code repo>] [--base <branch>]")
    return opts["--repo"], opts["--base"]


def main(args):
    repo_arg, base = parse(args)
    issues = tracker()
    by_id = {d["id"]: d for d in issues}
    parent = {}
    for d in issues:
        for dep in d.get("dependencies") or []:
            if dep.get("type") == "parent-child" and dep.get("issue_id") == d["id"]:
                parent[d["id"]] = dep.get("depends_on_id")
    children = {}
    for c, p in parent.items():
        children.setdefault(p, []).append(c)
    labels = {d["id"]: set(d.get("labels") or []) for d in issues}
    found = {}   # id -> [(why, fix)]
    notes = []

    def flag(i, why, fix):
        found.setdefault(i, []).append((why, fix))

    # 1. ids in commits on the base branch
    cwd_top = git_top(".")
    repo = git_top(repo_arg) if repo_arg else cwd_top
    if repo_arg and not repo:
        sys.exit(f"koujou tidy: {repo_arg} is not a git repository")
    live = [d["id"] for d in issues if d.get("status") in LIVE]
    if not repo:
        notes.append("not in a git repository (give --repo): commits not checked")
    elif live:
        base = base or profile_base(repo, cwd_top, main_worktree(repo) if repo else None, main_worktree(cwd_top) if cwd_top else None, default=None) or "main"
        ref, log = commits(repo, base)
        if ref is None:
            notes.append(f"{log}: commits not checked (give --base)")
        else:
            pat = re.compile(r"(?<![\w.-])(" + "|".join(re.escape(i) for i in sorted(live, key=len, reverse=True)) + r")(?![\w-]|\.\w)")
            seen = set()
            for sha, subj, body in log:   # newest first: the latest commit naming an id is the one shown
                for i in set(pat.findall(subj + "\n" + body)) - seen:
                    seen.add(i)
                    flag(i, f"named in a commit on {ref}: {sha} {subj[:80]}", f"bd close {i} -r {q('shipped in ' + sha)}")

    # 2. epics whose children are all closed
    for d in issues:
        kids = children.get(d["id"], [])
        if d.get("issue_type") == "epic" and d.get("status") in LIVE and kids and all(by_id[k].get("status") == "closed" for k in kids if k in by_id):
            m = d.get("metadata") or {}
            if m.get("validated_at") and not m.get("shipped_at"):
                flag(d["id"], f"epic with all {len(kids)} children closed, validated but not shipped", "ship it: factory-ship (do not close it before its branch is merged)")
            else:
                flag(d["id"], f"epic with all {len(kids)} children closed", f"bd close {d['id']} -r {q('every child closed')}")

    # 3. in progress, no lease, no live agent
    now = datetime.now(timezone.utc)
    for d in issues:
        if d.get("status") != "in_progress" or d.get("issue_type") == "epic" or labels[d["id"]] & WAITING:
            continue
        if live_agent(d.get("metadata") or {}):
            continue
        # A wave holds its tasks by the wave id, with no agent_live and no lease: one claimed under the epic's wave is
        # being built, reviewed or landed, and unclaiming it would fail its builder's report and give it out twice.
        epic = parent.get(d["id"])
        wave = str(meta(d).get("wave") or "")
        if wave and epic and wave == str(meta(by_id.get(epic)).get("wave") or ""):
            continue
        lease = when(d.get("lease_expires_at") or "")
        if lease and lease > now:
            continue
        since = lease or when(d.get("started_at") or d.get("updated_at") or "")
        why = f"in progress, lease expired {ago(lease)} ago" if lease else \
            "in progress with no lease" + (f" for {ago(since)}" if since else "")
        if wave and epic:   # an orphan: a wave gives it again with its worktree and branch, which an unclaim would strand
            flag(d["id"], f"{why}, claimed by {wave}, which is not the wave of {epic}",
                 f"koujou wave args {epic} (the wave it starts takes the task up again; not while a wave runs)")
        else:
            flag(d["id"], why + ", no live agent", f"bd update {d['id']} --status open --assignee ''")

    # 4. awaiting-merge sets whose pull request merged
    sets = {}
    for d in issues:
        if AWAIT in labels[d["id"]] and d.get("status") != "closed":
            p = parent.get(d["id"])
            pas = next((l for l in sorted(labels[d["id"]]) if l.startswith("factory:pass-")), None)
            key = p or (pas.removeprefix("factory:") if pas else (d["id"] if d.get("issue_type") == "epic" else None))
            if key:
                sets.setdefault(key, []).append(d["id"])
    if sets and not shutil.which("gh"):
        notes.append(f"gh not found: {len(sets)} awaiting-merge set(s) not checked against their pull requests")
    elif sets:
        for key, ids in sorted(sets.items()):
            out = run(["gh", "pr", "list", "--head", f"factory/{key}", "--state", "merged", "--json", "number,url,mergedAt"],
                      cwd=repo or None, timeout=30)
            if out is None or out.returncode != 0:
                notes.append(f"gh pr list failed for factory/{key}: awaiting-merge set not checked")
                continue
            prs = json.loads(out.stdout or "[]") or []
            if not prs:
                continue
            pr = prs[0]
            url = pr.get("url") or f"#{pr.get('number')}"
            t = when(pr.get("mergedAt") or "")
            closing = ids + ([key] if key in by_id and by_id[key].get("status") in LIVE and key not in ids else [])
            for i in ids:
                flag(i, f"awaiting merge, but factory/{key} merged" + (f" {ago(t)} ago" if t else "") + f": {url}",
                     f"bd update {' '.join(ids)} --remove-label {AWAIT} && bd close {' '.join(closing)} -r {q('merged in ' + url)}")

    # 5. covered by a closed task
    for d in issues:
        cov = str((d.get("metadata") or {}).get("covered_by") or "")
        if d.get("status") in LIVE and cov and by_id.get(cov, {}).get("status") == "closed":
            flag(d["id"], f"covered by {cov}, which is closed", f"bd close {d['id']} -r {q('covered by ' + cov)}")

    for i in sorted(found, key=lambda i: (by_id[i].get("issue_type") == "epic", i)):
        d = by_id[i]
        print(f"{i}  [{d.get('status')}]  {d.get('title', '')[:80]}")
        for why, _ in found[i]:
            print(f"  why  {why}")
        print(f"  fix  {found[i][0][1]}")
    print(f"{len(found)} bead(s) look stale; nothing was changed" if found else "nothing looks stale")
    for n in notes:
        print(f"note: {n}")


if __name__ == "__main__":
    main(sys.argv[1:])
