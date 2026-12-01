#!/usr/bin/env python3
"""koujou next <epic-id> | --label factory:pass-<n> [--json]    koujou next --queue [--json]
What an epic (or a pass) needs next, computed from beads and git alone, never from a field a pass writes about itself:
a pass that died would leave such a field stale. One `bd export` read.

  direct             sized Direct at intake (metadata `lane=direct`): no plan approval, stages or agents; the pass
                     makes the change itself and ships it (koujou ship); done once shipped
  awaiting-approval  no `plan_approved_at` (koujou approve)
  blocked            nothing can be built: every remaining task sits behind a gate, a needs-user or a stuck bead
                     (or a gate on the epic itself, or a fix loop that has stopped converging)
  wave               tasks ready, or in flight with no live agent to finish them
  epic-review        every task landed; no `epic_reviewed_at`
  validate           reviewed; no `validated_at`, or a fix landed after it
  fix                open fix-now bugs after a validation round (triage recorded by `koujou converge --record`)
  ship               validated; no `shipped_at` (merged with the deploy unchecked is still ship)
  retro              shipped (`shipped_at`, or closed); no `retro_at`
  done               shipped and the retro is done
  parked             the loop parked it (its parked.json), and the reason it was parked still holds

--queue lists every approved (or Direct) epic and pass not yet done, in priority order, with its step. --json prints one object
({epic, step, detail, ready, blocked_by}) or, with --queue, a list of them. Exit 0 unless the call itself is wrong."""
import hashlib
import importlib.util
import json
import os
import pathlib
import re
import subprocess
import sys

HERE = pathlib.Path(__file__).parent
_LABELS = json.loads(pathlib.Path(__file__).resolve().with_name("contract.json").read_text())["labels"]  # shared with the board
DONE_LABEL = _LABELS["awaiting_merge"]
HELD = set(_LABELS["held"])
OUT = {"factory:deferred"}


def _spawned():
    spec = importlib.util.spec_from_file_location("koujou_spawned", HERE / "koujou-spawned.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


SP = _spawned()


def export():
    out = subprocess.run(["bd", "export", "--all", "--readonly"], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    if out.returncode != 0:
        sys.exit(out.stderr.strip() or "bd export failed")
    issues = {}
    for line in out.stdout.splitlines():
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if d.get("_type", "issue") == "issue" and d.get("id"):
            issues[d["id"]] = d
    return issues


def labels(d):
    return set(d.get("labels") or [])


def meta(d):
    m = d.get("metadata") or {}
    if isinstance(m, str):
        try:
            m = json.loads(m)
        except ValueError:
            m = {}
    return m if isinstance(m, dict) else {}


def num(v):
    try:
        return int(v)
    except (TypeError, ValueError):
        return 0


def finished(d):
    return d is None or d.get("status") == "closed" or DONE_LABEL in labels(d)


def deps(d, kind):
    return [x.get("depends_on_id") for x in d.get("dependencies") or [] if x.get("type") == kind]


def parked_entries():
    top = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True).stdout.strip() or os.getcwd()
    h = hashlib.sha1(os.path.realpath(top).encode()).hexdigest()[:12]
    state = pathlib.Path(os.environ.get("KOUJOU_STATE") or pathlib.Path.home() / ".koujou")
    try:
        got = json.loads((state / "loop" / h / "parked.json").read_text())
    except (OSError, ValueError):
        return {}
    if isinstance(got, list):
        got = {(x.get("epic") if isinstance(x, dict) else x): (x if isinstance(x, dict) else {}) for x in got}
    if not isinstance(got, dict):
        return {}
    return {k: (v if isinstance(v, dict) else {"arg": str(v)}) for k, v in got.items() if k}


def branch_merged(name):
    """Is factory/<name> merged into the profile's base branch? None when there is no such branch."""
    base = "main"
    try:
        m = re.search(r"Base branch:\s*`([^`]+)`", pathlib.Path("FACTORY.md").read_text())
        base = m.group(1) if m else base
    except OSError:
        pass
    br = f"factory/{name}"
    if subprocess.run(["git", "rev-parse", "--verify", "-q", br], capture_output=True).returncode != 0:
        return None
    return subprocess.run(["git", "merge-base", "--is-ancestor", br, base], capture_output=True).returncode == 0


def run_of(issues, sel):
    """(name, holder or None, member issues) for an epic id or a pass label."""
    if sel.startswith("factory:pass-"):
        members = [d for d in issues.values() if sel in labels(d)]
        holder = next((d for d in members if "factory:run" in labels(d)), None)
        tasks = [d for d in members if d is not holder]
        return holder, tasks
    holder = issues.get(sel)
    if holder is None:
        sys.exit(f"no issue {sel}")
    tasks = [d for d in issues.values() if sel in deps(d, "parent-child")]
    return holder, tasks


def direct(d):
    return d is not None and str(meta(d).get("lane") or "").lower() == "direct"


def approved(holder, tasks, sel):
    if holder is not None and meta(holder).get("plan_approved_at"):
        return True
    return sel.startswith("factory:pass-") and any(meta(d).get("plan_approved_at") for d in tasks)


def underlying(issues, sel):
    holder, members = run_of(issues, sel)
    hm = meta(holder) if holder else {}

    def res(step, detail, ready=(), blocked_by=()):
        return {"epic": sel, "step": step, "detail": detail, "ready": list(ready), "blocked_by": list(blocked_by)}

    closed = holder is not None and holder.get("status") == "closed"
    if hm.get("pr_merged_at") and not hm.get("shipped_at") and not closed and not direct(holder):
        # merged is not shipped: the deploy check, shipped_at and the close are factory-ship's, not the retro's (kj-5xx)
        return res("ship", "merged (pr_merged_at); no shipped_at: finish factory-ship (the deploy check, stamp, close)")
    shipped = bool(hm.get("pr_merged_at") or hm.get("shipped_at")) or closed
    if shipped:
        if direct(holder):
            return res("done", "Direct: shipped")
        return res("done", "shipped and the retro is done") if hm.get("retro_at") else res("retro", "shipped; no retro_at: run factory-retro")
    if direct(holder):
        gates = [g for g in deps(holder, "blocks") if not finished(issues.get(g))]
        if gates:
            return res("blocked", "the Direct change is behind " + ", ".join(gates), blocked_by=gates)
        return res("direct", "sized Direct: make the change, run the scoped gate, koujou ship --bead " + holder["id"], ready=[holder["id"]])
    if not approved(holder, members, sel):
        return res("awaiting-approval", "no plan_approved_at: the plan package waits for koujou approve")
    gates_on_epic = [g for g in (deps(holder, "blocks") if holder else []) if not finished(issues.get(g))]
    if gates_on_epic:
        return res("blocked", "the epic itself is behind " + ", ".join(gates_on_epic), blocked_by=gates_on_epic)

    tasks = [d for d in members if d.get("issue_type") not in ("epic", "gate") and "factory:run" not in labels(d)
             and not labels(d) & OUT]
    if not tasks:
        return res("blocked", "no tasks planned under it", blocked_by=[sel])
    remaining = [d for d in tasks if not finished(d)]

    def one_way(i):
        d = issues.get(i)
        return d is not None and "factory:one-way" in labels(d)

    ready, flight, live, held = [], [], [], set()
    for d in remaining:
        open_blockers = [b for b in deps(d, "blocks") if not finished(issues.get(b))]
        if labels(d) & HELD:
            held.add(d["id"])
            continue
        if d.get("status") == "in_progress":
            if open_blockers and all(one_way(b) for b in open_blockers) and meta(d).get("built_at"):
                held.update(open_blockers)   # built; only its merge waits on the one-way release
                continue
            (live if SP.live_agents(meta(d)) else flight).append(d["id"])
            continue
        if d.get("status") != "open":
            held.add(d["id"])          # blocked / deferred by beads' own status
            continue
        if [b for b in open_blockers if not one_way(b)]:
            for b in open_blockers:
                bd_ = issues.get(b)
                if bd_ is None or bd_.get("issue_type") == "gate" or labels(bd_) & HELD or b not in {t["id"] for t in remaining}:
                    held.add(b)
            continue
        ready.append(d["id"])

    validator_runs = sum(1 for e in SP.agent_log(hm) if e.get("role") == "validator")
    rounds = [num(x) for x in str(hm.get("round_open") or "").split(",") if x.strip()]
    validated_once = bool(rounds) or validator_runs > 0 or num(hm.get("validate_rounds")) > 0
    if len(rounds) >= 3 and rounds[-1] and rounds[-1] >= rounds[-2] >= rounds[-3]:
        return res("blocked", f"the fix loop is not converging: open fix-now bugs after each round were {','.join(map(str, rounds))}",
                   blocked_by=[d["id"] for d in remaining if d.get("issue_type") == "bug"])
    todo = ready + flight
    if todo or live:
        bugs_only = all(issues[i].get("issue_type") == "bug" for i in todo + live)
        step = "fix" if bugs_only and validated_once else "wave"
        parts = [f"{len(ready)} ready", f"{len(flight)} in flight with no live agent", f"{len(live)} with a live agent"]
        detail = ", ".join(parts)
        if step == "fix" and validator_runs > len(rounds):
            detail += f"; triage of round {validator_runs} not recorded: koujou converge {sel} --record"
        return res(step, detail, ready=todo)
    if remaining:
        return res("blocked", f"{len(remaining)} task(s) left, none can start: each waits behind a gate, an ask or a stuck bead",
                   blocked_by=sorted(held))

    live_roles = {r for r, _ in SP.live_agents(hm)}
    if not hm.get("epic_reviewed_at"):
        return res("epic-review", "every task landed; no epic_reviewed_at" + ("; its reviewer is live" if "epic-review" in live_roles else ""))
    last_fix = max((str(meta(d).get("merged_at") or d.get("closed_at") or "") for d in tasks if d.get("issue_type") == "bug"), default="")
    v = str(hm.get("validated_at") or "")
    if not v or (last_fix and last_fix > v):
        why = "no validated_at" if not v else "a fix landed after the last validation"
        return res("validate", why + ("; the validator is live" if "validator" in live_roles else ""))
    merged = branch_merged(sel if not sel.startswith("factory:") else sel.split(":", 1)[1])
    return res("ship", "validated; no pr_merged_at or shipped_at"
               + ("; the branch is merged already: finish factory-ship (stamp, close)" if merged else ""))


def step_of(issues, sel, parks):
    r = underlying(issues, sel)
    p = parks.get(sel)
    if p is None or r["step"] == "done":
        return r
    marker = str(p.get("marker") or "").upper()
    if (marker == "AWAITING-APPROVAL" and r["step"] != "awaiting-approval") or (marker == "BLOCKED" and r["step"] != "blocked"):
        return r   # what it was parked for has resolved: the loop picks it up again
    why = " ".join(str(x) for x in (p.get("marker"), p.get("arg")) if x) or "parked"
    return {**r, "step": "parked", "detail": f"parked by the loop ({why}); underneath: {r['step']}: {r['detail']}"}


def queue(issues, parks):
    out = []
    for d in issues.values():
        if direct(d) and d.get("status") != "closed" and "factory:run" not in labels(d):
            sel = d["id"]
        elif not meta(d).get("plan_approved_at"):
            continue
        elif d.get("issue_type") == "epic":
            sel = d["id"]
        elif "factory:run" in labels(d):
            sel = next((l for l in labels(d) if l.startswith("factory:pass-")), None)
            if not sel:
                continue
        else:
            continue
        r = step_of(issues, sel, parks)
        if r["step"] == "done":
            continue
        out.append(((num(d.get("priority")) if d.get("priority") is not None else 9, d.get("status") != "in_progress",
                     str(d.get("created_at") or ""), sel), r))
    return [r for _, r in sorted(out, key=lambda x: x[0])]


def main(args):
    as_json = "--json" in args
    args = [a for a in args if a != "--json"]
    usage = "usage: koujou next <epic-id> | --label factory:pass-<n> [--json]  |  koujou next --queue [--json]"
    if args == ["--queue"]:
        issues = export()
        rows = queue(issues, parked_entries())
        if as_json:
            print(json.dumps(rows))
        else:
            print("\n".join(f"{r['epic']}  {r['step']}  {r['detail']}" for r in rows) or "nothing approved is waiting")
        return
    if len(args) == 2 and args[0] == "--label":
        sel = args[1]
    elif len(args) == 1 and not args[0].startswith("-"):
        sel = args[0]
    else:
        sys.exit(usage)
    issues = export()
    r = step_of(issues, sel, parked_entries())
    if as_json:
        print(json.dumps(r))
        return
    print(f"{r['step']}: {r['detail']}")
    for i in r["ready"]:
        print(f"  {i}  {issues.get(i, {}).get('title', '')}")
    if r["blocked_by"]:
        print("  behind: " + ", ".join(r["blocked_by"]))


if __name__ == "__main__":
    main(sys.argv[1:])
