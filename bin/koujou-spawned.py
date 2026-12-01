#!/usr/bin/env python3
"""koujou spawned <id>... [bd flags, e.g. --sandbox]
Count one agent run against each id: a task, or the epic (or a pass's run record) for agents that belong to no single
task: the epic review, the validator, scouts. Adds one to the issue's `agent_runs`, so nobody keeps the number in
their head; `koujou times` and the budget in `koujou converge` read it.

After counting it checks the run's budget (koujou budget) and exits 3, with the reason, when the run is over it:
the spawn is still counted, but the orchestrator must go to the user before starting it, and does not count it
again once the user raises the budget. An issue with no epic, pass label or parent is counted but has no budget.

With --role it also marks the agent live (`agent_live`, "role@start,…"), and `--for "<one-line brief>"` records
what it is for (`agent_brief`, a JSON object keyed by "role@start", kept apart so readers of agent_live are unchanged).
When the agent ends (koujou reported, or its stage stamped: built_at, reviewed_at, validated_at) an entry goes on the
issue's `agent_log`: a JSON list of {role, brief, start, end, outcome[, resumed][, tokens]}; `tokens` is what the
agent's result said it used (koujou reported --tokens), which `koujou times` adds up."""
import importlib.util
import json
import pathlib
import subprocess
import sys
from datetime import datetime, timedelta, timezone

# bin/contract.json is what koujou and the board (koujou-ui) must agree on; each repository's tests hold the copies equal.
CONTRACT = json.loads(pathlib.Path(__file__).resolve().with_name("contract.json").read_text())
# Time boxes in minutes, by role: what `koujou status` and `koujou ready` hold each live agent to.
BOX = CONTRACT["boxes"]
# A role is over once its stage is stamped later than the spawn, so a forgotten `koujou reported` is not a false alarm.
DONE_STAMP = CONTRACT["done_stamp"]


OUTCOMES = ("done", "blocked", "fail", "pass", "withdrawn", "lost")  # withdrawn: continued, then not used (kj-vfd);
# lost: left live by a koujou loop pass that is gone (kj-po8.2)
FMT = "%Y-%m-%dT%H:%M:%SZ"


def bd(*a):
    """Every tracker call goes through here."""
    return subprocess.run(["bd", *a], capture_output=True, text=True)


def show(i):
    out = bd("show", i, "--json", "--readonly")
    return (json.loads(out.stdout or "[]") or [None])[0] if out.returncode == 0 else None


def _t(v):
    try:
        return datetime.strptime(str(v), FMT).replace(tzinfo=timezone.utc)
    except ValueError:
        return None


def _json(v, empty):
    """A metadata value holding JSON: beads keeps it as a string; anything unreadable counts as empty."""
    if isinstance(v, type(empty)):
        return v
    try:
        got = json.loads(v) if v else empty
    except (TypeError, ValueError):
        return empty
    return got if isinstance(got, type(empty)) else empty


def briefs(meta):
    """{"role@start": brief} from the `agent_brief` metadata."""
    return _json(meta.get("agent_brief"), {})


def agent_log(meta):
    """The finished agents: the `agent_log` entries, then any agent still in agent_live whose stage has been stamped
    since it started (it ended then, though nobody has written its entry yet)."""
    log = [e for e in _json(meta.get("agent_log"), []) if isinstance(e, dict)]
    return log + _ended(meta, log)


def _ended(meta, log):
    have = {(e.get("role"), e.get("start")) for e in log}
    out = []
    for part in str(meta.get("agent_live") or "").split(","):
        role, _, at = part.partition("@")
        t, stamp = _t(at), meta.get(DONE_STAMP.get(role, ""))
        if t and _t(stamp) and _t(stamp) >= t and (role, at) not in have:
            out.append(_entry(meta, role, at, stamp, DONE_STAMP[role].replace("_at", "")))
    return out


def _entry(meta, role, at, end, outcome):
    e = {"role": role, "brief": briefs(meta).get(f"{role}@{at}", ""), "start": at, "end": end, "outcome": outcome}
    if f"{role}@{at}" in _json(meta.get("agent_resumed"), []):
        e["resumed"] = True
    return e


def live_agents(meta):
    """[(role, started datetime)] from the `agent_live` metadata, less those whose stage has since been stamped."""
    out = []
    for part in str(meta.get("agent_live") or "").split(","):
        role, _, at = part.partition("@")
        t = _t(at)
        if not t:
            continue
        stamp = _t(meta.get(DONE_STAMP.get(role, "")))
        if stamp and stamp >= t:
            continue
        out.append((role, t))
    return out


def rewrite(meta, live, ended, tokens=None):
    """--set-metadata flags that leave `live` ("role@start" strings) live and log `ended` [(role@start, end, outcome)],
    plus every agent its stage stamp has ended; briefs and resumed marks of agents no longer live are dropped."""
    log = [e for e in _json(meta.get("agent_log"), []) if isinstance(e, dict)]
    log += _ended(meta, log)
    have = {(e.get("role"), e.get("start")) for e in log}
    for key, end, outcome in ended:
        role, _, at = key.partition("@")
        if (role, at) not in have:
            log.append({**_entry(meta, role, at, end, outcome), **({"tokens": tokens} if tokens is not None else {})})
            have.add((role, at))
    b = {k: v for k, v in briefs(meta).items() if k in live}
    resumed = [k for k in _json(meta.get("agent_resumed"), []) if k in live]
    return ["--set-metadata", "agent_live=" + ",".join(live), "--set-metadata", "agent_brief=" + json.dumps(b),
            "--set-metadata", "agent_resumed=" + json.dumps(resumed), "--set-metadata", "agent_log=" + json.dumps(log)]


def reported(args):
    """koujou reported <id>... --role <role> [--outcome done|blocked|fail|pass] [--tokens <n>] | --all: the agent has
    reported; it is no longer live, and goes on the issue's agent_log with that outcome ("reported" when none is given)
    and the tokens its result said it used."""
    def opt(name):
        return args[args.index(name) + 1] if name in args and args.index(name) + 1 < len(args) else None
    role, outcome, tokens = opt("--role"), opt("--outcome"), opt("--tokens")
    ids = [a for i, a in enumerate(args) if not a.startswith("-") and (i == 0 or args[i - 1] not in ("--role", "--outcome", "--tokens"))]
    flags = [a for a in args if a.startswith("-") and a not in ("--role", "--all", "--outcome", "--tokens")]
    if not ids or not (role or "--all" in args):
        sys.exit("usage: koujou reported <id>... --role <role> [--outcome done|blocked|fail|pass] [--tokens <n>] | --all")
    if "--tokens" in args:
        if not role or not str(tokens or "").isdigit():
            sys.exit("--tokens is a whole number, the total the agent's result reported, and needs --role")
        tokens = int(tokens)
    if outcome is not None and outcome not in OUTCOMES:
        sys.exit(f"--outcome is one of: {', '.join(OUTCOMES)}")
    now = datetime.now(timezone.utc).strftime(FMT)
    for i in ids:
        shown = show(i)
        if not shown:
            sys.exit(f"no issue {i}")
        meta = shown.get("metadata") or {}
        parts = [f"{r}@{t.strftime(FMT)}" for r, t in live_agents(meta)]
        gone = parts if not role else [p for p in parts if p.startswith(role + "@")][:1]  # the oldest of that role
        keep = [p for p in parts if p not in gone]
        bd("update", i, *rewrite(meta, keep, [(p, now, outcome or "reported") for p in gone], tokens), *flags)
        if not gone and role and (outcome or tokens is not None):
            # Already ended by its stage stamp (built_at, reviewed_at, validated_at), which logged it with the stage as
            # its outcome; the agent's own report is the better word, so it replaces that on its latest entry.
            log = json.loads(((show(i) or {}).get("metadata") or {}).get("agent_log") or "[]")
            last = next((e for e in reversed(log) if e.get("role") == role), None)
            if last is not None:
                last.update({k: v for k, v in (("outcome", outcome), ("tokens", tokens)) if v is not None})
                bd("update", i, "--set-metadata", "agent_log=" + json.dumps(log, separators=(",", ":")), *flags)
                print(f"{i}: {role} had already ended at its stage stamp; its logged outcome is now {last.get('outcome')}")
                continue
        print(f"{i}: {len(keep)} agent(s) still live")


def run_of(issue):
    """The run an issue's agents count against: the epic, a pass's label, or None."""
    labels = issue.get("labels") or []
    if issue.get("issue_type") == "epic":
        return [issue["id"]]
    passes = [l for l in labels if l.startswith("factory:pass-")]
    if passes:
        return ["--label", passes[0]]
    if issue.get("parent"):
        return [issue["parent"]]
    return None


def main(args):
    if args and args[0] == "--reported":
        return reported(args[1:])
    role = None
    resumed = "--resumed" in args
    args = [a for a in args if a != "--resumed"]
    brief = None
    if "--for" in args:
        k = args.index("--for")
        brief = " ".join(str(args[k + 1] if k + 1 < len(args) else "").split())[:200]
        args = args[:k] + args[k + 2:]
    if "--role" in args:
        k = args.index("--role")
        role = args[k + 1] if k + 1 < len(args) else None
        if role not in BOX:
            sys.exit(f"--role is one of: {', '.join(BOX)}")
        args = args[:k] + args[k + 2:]
    ids = [a for a in args if not a.startswith("-")]
    flags = [a for a in args if a.startswith("-")]
    if not ids:
        sys.exit("usage: koujou spawned <id>... [--role builder|reviewer|epic-review|validator|tester|scout|security] [--for \"<brief>\"] [bd flags]")
    runs = []
    if brief and not role:
        sys.exit("--for needs --role: the brief belongs to the live agent")
    for i in ids:
        shown = [d for d in [show(i)] if d]
        if not shown:
            sys.exit(f"no issue {i}")
        try:
            n = int((shown[0].get("metadata") or {}).get("agent_runs") or 0) + 1
        except (TypeError, ValueError):
            n = 1
        sets = [] if resumed else ["--set-metadata", f"agent_runs={n}"]
        if resumed and not role:
            sys.exit("--resumed needs --role: it marks a continued agent live again without counting a new run")
        if role:
            meta = dict(shown[0].get("metadata") or {})
            started = datetime.now(timezone.utc).replace(microsecond=0)
            # Times are kept to the second, and an agent counts as ended once its stage is stamped at or after its start.
            # An agent started in the same second as that stamp (a builder sent back just after built_at) would vanish
            # at once; start it a second after the stamp instead (kj-af1: the flaky "--resumed marks it live" test).
            stamp = _t(meta.get(DONE_STAMP.get(role, ""))) if DONE_STAMP.get(role) else None
            if stamp and stamp >= started:
                started = stamp + timedelta(seconds=1)
            now = started.strftime(FMT)
            key = f"{role}@{now}"
            live = [k for k in (f"{r}@{t.strftime(FMT)}" for r, t in live_agents(meta)) if k != key] + [key]
            if not brief and resumed:  # a continued agent keeps the brief it was last given
                said = [e.get("brief") for e in agent_log(meta) if e.get("role") == role and e.get("brief")]
                said += [v for k, v in briefs(meta).items() if k.startswith(role + "@") and v]
                brief = said[-1] if said else None
            meta["agent_brief"] = json.dumps({**briefs(meta), **({key: brief} if brief else {})})
            if resumed:
                meta["agent_resumed"] = json.dumps(_json(meta.get("agent_resumed"), []) + [key])
            sets += rewrite(meta, live, [])
        done = bd("update", i, *sets, *flags)
        if done.returncode != 0:
            sys.exit(done.stderr.strip() or "bd update failed")
        print(f"{i}: {n - 1 if resumed else n} agent run{'s' if (n - 1 if resumed else n) != 1 else ''}"
              + (f" ({role} resumed, live again, not counted)" if resumed else ""))
        r = run_of(shown[0])
        if r and r not in runs:
            runs.append(r)
    spec = importlib.util.spec_from_file_location("budget", pathlib.Path(__file__).with_name("koujou-budget.py"))
    budget = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(budget)
    over_any = False
    for r in runs:
        over, line = budget.check(r)
        print(line)
        over_any = over_any or over
    if over_any:
        sys.exit(3)


if __name__ == "__main__":
    main(sys.argv[1:])
