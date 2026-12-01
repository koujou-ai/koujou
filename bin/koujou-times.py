#!/usr/bin/env python3
"""koujou times <epic-id> | --label <label> — where a factory run's time went, read from beads, and each agent that
finished: its role, how long it ran, how it ended and what it was for (the issues' `agent_log`)."""
import importlib.util
import json
import pathlib
import subprocess
import sys
from datetime import datetime


def bd(*a):
    out = subprocess.run(["bd", *a, "--json", "--readonly"], capture_output=True, text=True)
    if out.returncode != 0:
        sys.exit(out.stderr.strip() or "bd failed")
    return json.loads(out.stdout or "[]")


def ts(v):
    try:
        return datetime.fromisoformat(str(v).replace("Z", "+00:00"))
    except (TypeError, ValueError):
        return None


def dur(a, b):
    if not a or not b or b < a:
        return None
    return (b - a).total_seconds()


def fmt(s):
    if s is None:
        return "-"
    s = int(s)
    h, m = divmod(s // 60, 60)
    return f"{h}h{m:02d}m" if h else (f"{m}m{s % 60:02d}s" if m else f"{s}s")


def escaped(epic, ids):
    """Bugs filed after the epic shipped that say they were discovered from it or from one of its issues: what the
    run let through. None when the epic has not shipped. One `bd export`."""
    shipped = ts((epic.get("metadata") or {}).get("shipped_at"))
    if not shipped:
        return None
    out = subprocess.run(["bd", "export", "--all", "--readonly"], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    of, found = set(ids) | {epic["id"]}, []
    for line in out.stdout.splitlines():
        try:
            d = json.loads(line)
        except ValueError:
            continue
        made = ts(d.get("created_at")) if isinstance(d, dict) else None
        if made and d.get("issue_type") == "bug" and made > shipped and any(
                x.get("type") == "discovered-from" and x.get("depends_on_id") in of for x in d.get("dependencies") or []):
            found.append(d["id"])
    return sorted(found)


def main(args):
    if not args or (args[0] == "--label" and len(args) < 2):
        sys.exit("usage: koujou times <epic-id> | --label <label>")
    epic = None
    if args[0] == "--label":
        ids = [i["id"] for i in bd("list", "--label", args[1], "--all", "--limit", "0")]
        title = f"label {args[1]}"
    else:
        shown = bd("show", args[0])
        if not shown:
            sys.exit(f"no issue {args[0]}")
        epic = shown[0]
        ids = [i["id"] for i in bd("list", "--parent", args[0], "--all", "--limit", "0")]
        title = f"{epic['id']} — {epic['title']}"

    spec = importlib.util.spec_from_file_location("spawned", pathlib.Path(__file__).with_name("koujou-spawned.py"))
    sp = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(sp)
    rows, firsts, lasts, runs_total, run_level, finished = [], [], [], 0, 0, []
    for d in (bd("show", *ids) if ids else []):  # one call for all of them
        finished += [(d["id"], e) for e in sp.agent_log(d.get("metadata") or {})]
        if d.get("issue_type") == "epic":
            continue
        if "factory:run" in (d.get("labels") or []):  # a pass's run record stands in for the epic
            epic = d
            continue
        m = d.get("metadata") or {}
        # beads keeps the first claim's time for good; a backlog issue someone claimed weeks ago would make this
        # run look weeks long, so the run's own stamp wins when it is there
        start = ts(m.get("claimed_at")) or ts(d.get("started_at"))
        built, reviewed, merged = ts(m.get("built_at")), ts(m.get("reviewed_at")), ts(m.get("merged_at"))
        end = merged or ts(d.get("closed_at"))
        if start:
            firsts.append(start)
        last = end or reviewed or built
        if last:
            lasts.append(last)
        runs = m.get("agent_runs")
        try:
            runs_total += int(runs)
        except (TypeError, ValueError):
            pass
        rows.append((
            d["id"], d.get("status", ""),
            fmt(dur(start, built)), fmt(dur(built, reviewed)), fmt(dur(reviewed, merged)), fmt(dur(start, end)),
            str(m.get("fix_attempts", 0)), str(m.get("rebases", 0)), str(runs if runs is not None else "-"),
            (d.get("title") or "")[:44],
        ))

    if not rows:
        sys.exit("no issues found")
    head = ("issue", "status", "build", "review", "queue", "total", "bounces", "rebases", "agents", "title")
    w = [max(len(r[k]) for r in rows + [head]) for k in range(len(head))]
    print(title)
    for r in [head] + rows:
        print("  " + "  ".join(c.ljust(w[k]) for k, c in enumerate(r)).rstrip())
    print()
    if firsts and lasts:
        print(f"  build waves, first claim to last landing: {fmt(dur(min(firsts), max(lasts)))}")
    if epic:
        m = epic.get("metadata") or {}
        s = ts(epic.get("started_at"))
        if firsts and (not s or min(firsts) < s):
            s = min(firsts)
        for label, key in (("security review done", "security_at"), ("validated", "validated_at"), ("shipped", "shipped_at")):
            if ts(m.get(key)):
                print(f"  start to {label}: {fmt(dur(s, ts(m.get(key))))}")
        waited = 0
        try:
            waited = int(m.get("waited_s") or 0)
        except (TypeError, ValueError):
            pass
        if ts(m.get("waiting_since")):  # still waiting now
            from datetime import timezone
            waited += int(dur(ts(m["waiting_since"]), datetime.now(timezone.utc)) or 0)
        if waited:
            print(f"  of which stopped, waiting on the user: {fmt(waited)}")
        if ts(epic.get("closed_at")):
            print(f"  start to closed: {fmt(dur(s, ts(epic.get('closed_at'))))}")
        try:
            run_level = int(m.get("agent_runs"))  # agents not tied to one task: the epic review, the validator, scouts
        except (TypeError, ValueError):
            run_level = 0
        if "validate_rounds" in m:
            print(f"  validation rounds: {m['validate_rounds']}"
                  + (f" (open fix-now bugs after each: {str(m['round_open']).replace(',', ', ')})" if m.get("round_open") else ""))
    esc = escaped(epic, ids) if epic else None
    if esc is not None:
        print(f"  escaped since shipping: {len(esc)} bug(s)" + (": " + ", ".join(esc) if esc else ""))
    if runs_total or run_level:
        print(f"  agents spawned: {runs_total + run_level}"
              + (f" ({runs_total} on tasks, {run_level} for the run: the epic review, the validator, scouts)" if run_level
                 else (" (tasks only; none counted for the run itself: security lenses and validators go on the epic,"
                       " `koujou spawned <epic>`)" if epic and ((epic.get("metadata") or {}).get("security_at")
                                                               or (epic.get("metadata") or {}).get("validated_at")) else "")))
    if epic and epic["id"] not in ids:
        finished += [(epic["id"], e) for e in sp.agent_log(epic.get("metadata") or {})]
    if finished:
        finished.sort(key=lambda f: str(f[1].get("end") or ""))
        print(f"  agents finished: {len(finished)}")
        told = [e["tokens"] for _, e in finished if isinstance(e.get("tokens"), int)]
        if told:  # what each agent's result said it used; the orchestrator's own tokens are not in it
            print(f"  agent tokens: {sum(told):,}" + (f" ({len(finished) - len(told)} agent(s) not recorded)" if len(told) < len(finished) else ""))
        for i, e in finished:
            print(f"    {i}  {str(e.get('role', '?')):<11} {fmt(dur(ts(e.get('start')), ts(e.get('end')))):>6}  "
                  f"{str(e.get('outcome') or '-'):<9}" + (f" {e['tokens']:>9,} tok" if isinstance(e.get("tokens"), int) else "")
                  + (" (resumed)" if e.get("resumed") else "")
                  + (f"  {e['brief']}" if e.get("brief") else ""))
    print("  build = claim to builder done (incl. retries) · review = to review pass · "
          "queue = to landing on the epic branch · '-' = not recorded")


if __name__ == "__main__":
    main(sys.argv[1:])
