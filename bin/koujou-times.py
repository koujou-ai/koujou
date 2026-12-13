#!/usr/bin/env python3
"""koujou times <epic-id> | --label <label> — where a factory run's time went, read from beads, and each agent that
finished: its role, how long it ran, how it ended and what it was for (the issues' `agent_log`). From the run's record
(the epic's, or a pass's run record's metadata): the sessions by step, the checks by kind and who, and the waits by kind."""
import json
import sys
from datetime import datetime, timezone


from koujou_lib import bd, export, load, meta, now, ts  # noqa: E402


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


def entries(m, key):
    """A list the run keeps in metadata (`session_log`, `check_log`, `waits`): beads holds it as a JSON string; anything
    unreadable, and any entry that is not an object, counts as nothing."""
    v = m.get(key)
    if isinstance(v, str):
        try:
            v = json.loads(v) if v else []
        except ValueError:
            v = []
    return [e for e in v if isinstance(e, dict)] if isinstance(v, list) else []


def times_of(v):
    """`ready_at`: one time, or a JSON list of them (a task made ready again after it was returned)."""
    if isinstance(v, str) and v.lstrip().startswith("["):
        try:
            v = json.loads(v)
        except ValueError:
            return []
    return [t for t in (ts(x) for x in (v if isinstance(v, list) else [v])) if t]


def number(v):
    try:
        return float(v)
    except (TypeError, ValueError):
        return None


def sessions(log):
    """Lines for the `session_log`, totalled by step in the order the steps first ran: count, time, dollars, tokens."""
    by = {}
    for e in sorted(log, key=lambda e: str(e.get("start") or "")):
        t = by.setdefault(str(e.get("step") or "?"), [0, 0.0, 0.0, 0, False, False])
        t[0] += 1
        t[1] += dur(ts(e.get("start")), ts(e.get("end"))) or 0
        usd, tok = number(e.get("cost_usd")), number(e.get("tokens"))
        if usd is not None:  # a session that reported nothing is not a free one: no dollars shown unless one did
            t[2], t[4] = t[2] + usd, True
        if tok is not None:
            t[3], t[5] = t[3] + int(tok), True
    out = [f"  sessions by step: {len(log)}"]
    w = max(len(k) for k in by)
    for step, (n, secs, usd, tok, has_usd, has_tok) in by.items():
        out.append(f"    {step:<{w}}  {n:>3} session(s)  {fmt(secs):>6}" + (f"  ${usd:,.2f}" if has_usd else "")
                   + (f"  {tok:,} tok" if has_tok else ""))
    return out


# The kinds of check whose command is one task's own: its acceptance command, and that command's red run. Every other
# kind (the gate, the Fast gate) runs a command of the profile, the same whoever runs it and for whichever task.
OWN = ("accept", "red")


def checks(log):
    """Lines for the `check_log` by kind and who: runs, total seconds, and the repeats: a pass on a tree where that kind
    had already passed (the run a check record would have spared). A gate is one whoever ran it before and for
    whichever task, as ship's is on the tree the final check passed; a task's own check (OWN) only where that task's
    had passed."""
    by, passed, repeats = {}, set(), 0
    for e in sorted(log, key=lambda e: str(e.get("at") or "")):
        kind = str(e.get("kind") or "?")
        t = by.setdefault((kind, str(e.get("who") or "?")), [0, 0.0, 0])
        t[0] += 1
        t[1] += number(e.get("seconds")) or 0
        if str(e.get("result")) == "pass" and e.get("tree"):
            seen = (kind, e["tree"], str(e.get("task") or "") if kind in OWN else None)
            if seen in passed:
                t[2] += 1
                repeats += 1
            passed.add(seen)
    out = [f"  checks: {len(log)} run(s)" + (f", {repeats} repeat(s) on a tree that had already passed" if repeats else "")]
    wk, ww = max(len(k) for k, _ in by), max(len(w) for _, w in by)
    for (kind, who), (n, secs, rep) in by.items():
        out.append(f"    {kind:<{wk}}  {who:<{ww}}  {n:>3} run(s)  {fmt(secs):>6}" + (f"  {rep} repeat(s)" if rep else ""))
    return out


def waits(log):
    """Lines for the `waits` by kind: count and total time; a wait with no end yet is counted up to now."""
    by, at = {}, now()
    for e in sorted(log, key=lambda e: str(e.get("start") or "")):
        t = by.setdefault(str(e.get("kind") or "?"), [0, 0.0, 0])
        t[0] += 1
        end = ts(e.get("end"))
        t[2] += not end
        t[1] += dur(ts(e.get("start")), end or at) or 0
    out = [f"  waits: {len(log)}"]
    w = max(len(k) for k in by)
    for kind, (n, secs, open_) in by.items():
        out.append(f"    {kind:<{w}}  {n:>3} wait(s)  {fmt(secs):>6}" + (f"  ({open_} still open)" if open_ else ""))
    return out


def escaped(epic, ids):
    """Bugs filed after the epic shipped that say they were discovered from it or from one of its issues: what the
    run let through. None when the epic has not shipped. One `bd export`."""
    shipped = ts((epic.get("metadata") or {}).get("shipped_at"))
    if not shipped:
        return None
    of, found = set(ids) | {epic["id"]}, []
    for d in export().values():
        made = ts(d.get("created_at"))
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

    sp = load("spawned")
    tasks, firsts, lasts, runs_total, run_level, finished, readied = [], [], [], 0, 0, [], []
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
        landing = ts(m.get("land_started_at"))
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
        # ready to claimed: the last time the task became ready before it was claimed
        ready = [t for t in times_of(meta(d).get("ready_at")) if start and t <= start]
        if ready:
            readied.append((d["id"], dur(max(ready), start)))
        # `koujou land` stamps reviewed_at and merged_at in the same second, so reviewed to merged reads zero; with
        # land_started_at, queue is the wait for a landing and land is the landing itself
        queue = dur(built, landing) if landing else dur(reviewed, merged)
        tasks.append((
            [d["id"], d.get("status", ""), fmt(dur(start, built)), fmt(dur(built, reviewed)), fmt(queue)],
            fmt(dur(landing, merged)) if landing else "-", landing is not None,
            [fmt(dur(start, end)), str(m.get("fix_attempts", 0)), str(m.get("rebases", 0)),
             str(runs if runs is not None else "-"), (d.get("title") or "")[:44]],
        ))

    if not tasks:
        sys.exit("no issues found")
    landed = any(t[2] for t in tasks)  # a run with no land_started_at prints what it printed before the stamp
    rows = [tuple(a + ([land] if landed else []) + b) for a, land, _, b in tasks]
    head = ("issue", "status", "build", "review", "queue") + (("land",) if landed else ()) + (
        "total", "bounces", "rebases", "agents", "title")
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
            waited += int(dur(ts(m["waiting_since"]), datetime.now(timezone.utc)) or 0)
        if waited:
            print(f"  of which stopped, waiting on the user: {fmt(waited)}")
        if ts(epic.get("closed_at")):
            print(f"  start to closed: {fmt(dur(s, ts(epic.get('closed_at'))))}")
        try:
            run_level = int(m.get("agent_runs"))  # agents not tied to one task: the validator, scouts
        except (TypeError, ValueError):
            run_level = 0
        if "validate_rounds" in m:
            print(f"  validation rounds: {m['validate_rounds']}"
                  + (f" (open fix-now bugs after each: {str(m['round_open']).replace(',', ', ')})" if m.get("round_open") else ""))
    if readied:
        print("  ready to claimed:")
        for i, secs in readied:
            print(f"    {i}  {fmt(secs)}")
    run = meta(epic) if epic else {}
    for key, lines in (("session_log", sessions), ("check_log", checks), ("waits", waits)):
        if entries(run, key):
            print("\n".join(lines(entries(run, key))))
    esc = escaped(epic, ids) if epic else None
    if esc is not None:
        print(f"  escaped since shipping: {len(esc)} bug(s)" + (": " + ", ".join(esc) if esc else ""))
    if runs_total or run_level:
        print(f"  agents spawned: {runs_total + run_level}"
              + (f" ({runs_total} on tasks, {run_level} for the run: the validator, scouts)" if run_level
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
          + ("queue = built to land started (else to landing) · land = land started to merged" if landed
             else "queue = to landing on the epic branch") + " · '-' = not recorded")


if __name__ == "__main__":
    main(sys.argv[1:])
