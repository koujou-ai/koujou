#!/usr/bin/env python3
"""koujou panel open <task> --question <text> [--choices retry,set-aside]
koujou panel vote <panel> --seat <n> --choice <choice> --reason <text>
koujou panel tally <panel>
Three seats decide what happens to a task the factory could not finish (label factory:stuck), so that the owner is told
and not asked. The seats are agents (workflows/koujou-panel.js starts them); everything they decide is counted and
applied here.

  open   prints {"panel": "<task>:<n>", "task", "question", "choices", "evidence"}: what the workflow is called with.
         A task whose panel is still undecided gets that panel again, so a host that died asks with the same command.
         Once a panel has given a task its retry, a later one can only set it aside: its one choice is set-aside.
  vote   one vote a seat (1 to 3), the first one it casts. Votes are kept on this machine, beside the tracker's lock,
         and reach the task's record only at the tally: until then nothing a seat can read of the task shows another
         seat's choice. Prints {"voted": true|false, "seat", "choice"}; after the tally, {"voted": false, "decision"}.
  tally  prints {"decision": "<choice>"}: the choice two seats share, else set-aside (three choices, or a seat that
         never voted), and applies it once:
           retry      the factory:stuck label goes and the claim is released, for one more attempt; the agreeing
                      seats' reasons go on the task's notes, where its next builder reads them. A bug whose fix
                      failed validation twice (`reopened` of 2 or more) goes back to 1: `koujou converge` counts it
                      as going until its next failed validation, and does not stop the loop the panel sent on
           set-aside  the task, and each unfinished task of its run that waits behind it, leaves the run as
                      `koujou defer` moves a gated task out (no parent, factory:deferred, on the run's `deferred`);
                      it keeps factory:stuck and loses its claim, and the run goes on without it. An open
                      factory:one-way decision stays in the run even behind the task: its hold is the owner's
           any other choice the panel was opened with is recorded and left to the session that convened it
         The decision goes on the task (metadata `panel`, a list, the votes with it), on the run's `asks` with the
         clause `panel`, and to the owner (`koujou notify`). A tally asked for again answers the same and applies
         nothing; a vote that arrives after it changes nothing.

Exit 0 unless the call itself is wrong (2)."""
import json
import os
import pathlib
import re
import subprocess
import sys
import urllib.parse

from koujou_lib import (append_list, bd, bd_write, export, flock, holder_of, labels, load, log_ask, main_worktree,  # noqa: E402
                        meta, num, record_lock, stamp, top)

NX, CL = load("next"), load("close")
KOUJOU = pathlib.Path(__file__).resolve().parent / "koujou"
STUCK, DEFERRED, ONE_WAY = "factory:stuck", "factory:deferred", "factory:one-way"
RETRY, ASIDE = "retry", "set-aside"
SEATS = 3
USAGE = "usage: " + "\n       ".join(__doc__.strip().splitlines()[:3])


class Wrong(Exception):
    """The call itself is wrong: said on stderr, exit 2."""


def store():
    """Where votes wait for the tally: a directory beside the tracker's lock, so every worktree and every code
    repository that shares the tracker finds the same one, and no bead holds a vote before the tally."""
    return record_lock().with_suffix(".panels")


def seat_file(panel, seat):
    return store() / urllib.parse.quote(panel, safe="") / f"seat-{seat}.json"


def shown(task):
    got = bd("show", task, strict=False)
    d = got[0] if isinstance(got, list) and got else got if isinstance(got, dict) else None
    return d if isinstance(d, dict) and d.get("id") else None


def panels_of(d):
    """The task's panels, oldest first: its metadata `panel`, a JSON list (anything else counts as none)."""
    try:
        got = json.loads(meta(d).get("panel"))
    except (TypeError, ValueError):
        return []
    return [p for p in got if isinstance(p, dict)] if isinstance(got, list) else []


def find(panel):
    """(task, its panels, the index of `panel` among them) for a panel id, `<task>:<n>`."""
    task, _, n = panel.rpartition(":")
    d = shown(task) if task and n.isdigit() else None
    panels = panels_of(d)
    if d is None or not 1 <= int(n) <= len(panels) or panels[int(n) - 1].get("id") != panel:
        raise Wrong(f"no panel {panel}: koujou panel open <task> prints its id")
    return d, panels, int(n) - 1


def save(task, panels, *more):
    r = bd_write("update", task, "--set-metadata", f"panel={json.dumps(panels)}", *more)
    if r.returncode != 0:
        sys.exit(f"could not write {task}: {r.stderr.strip() or 'bd update failed'}")


def answer(obj):
    print(json.dumps(obj))
    return 0


def opened(task, p, issues):
    """What `open` prints: the panel, and what each seat is given (the question, the choices, where the evidence is)."""
    base = CL.epic_branch(issues, task)
    evidence = [f"bd show {task}: the task, its acceptance lines and, in its notes, what koujou land returned each time"]
    if base:
        evidence.append(f"git diff {base}...factory-task/{task}: what its branch changes")
    return answer({"panel": p["id"], "task": task, "question": p["question"], "choices": p["choices"], "evidence": evidence})


def cmd_open(task, question, choices):
    issues = export()
    d = issues.get(task)
    if d is None:
        raise Wrong(f"no issue {task}")
    if STUCK not in labels(d) or d.get("status") == "closed":
        raise Wrong(f"{task} is not stuck (label {STUCK}, not closed): a panel is convened for a stuck task only")
    with flock(store() / "lock"):
        panels = panels_of(shown(task))
        if panels and not panels[-1].get("decision"):
            return opened(task, panels[-1], issues)
        if any(p.get("decision") == RETRY for p in panels):
            choices = [ASIDE]   # the retry a panel gave has been spent: nothing is left to choose but how it ends
        p = {"id": f"{task}:{len(panels) + 1}", "question": question, "choices": choices, "opened_at": stamp()}
        save(task, panels + [p])
    return opened(task, p, issues)


def cmd_vote(panel, seat, choice, reason):
    with flock(store() / "lock"):
        _, panels, i = find(panel)
        p = panels[i]
        if choice not in p["choices"]:
            raise Wrong(f"{choice} is not a choice of {panel}: {', '.join(p['choices'])}")
        if p.get("decision"):
            return answer({"voted": False, "decision": p["decision"]})
        f = seat_file(panel, seat)
        if f.exists():   # a seat started again votes again; its first vote stands
            return answer({"voted": False, "seat": seat, "choice": json.loads(f.read_text())["choice"]})
        f.parent.mkdir(parents=True, exist_ok=True)
        tmp = f.with_suffix(".tmp")
        tmp.write_text(json.dumps({"seat": seat, "choice": choice, "reason": reason, "at": stamp()}))
        os.replace(tmp, f)
    return answer({"voted": True, "seat": seat, "choice": choice})


# <!-- protected: the panel's tally -->
def votes_of(panel):
    out = []
    for seat in range(1, SEATS + 1):
        try:
            out.append(json.loads(seat_file(panel, seat).read_text()))
        except (OSError, ValueError):
            continue
    return out


def decide(p, votes):
    """The choice two seats share; else set-aside. A panel with nothing to choose but set-aside decides that."""
    if p["choices"] == [ASIDE]:
        return ASIDE
    counts = {}
    for v in votes:
        counts[v["choice"]] = counts.get(v["choice"], 0) + 1
    return next((c for c, n in counts.items() if n >= 2 and c in p["choices"]), ASIDE)
# <!-- /protected -->


def behind(issues, task):
    """The unfinished tasks of the task's run that wait behind it, directly or through one another: with the task set
    aside none of them can start, and left in the run they would hold it at `blocked`. Never a factory:one-way
    decision: `koujou ship` looks for an open hold among the run's own beads, and one moved out would let it merge."""
    sel = next((l for l in sorted(labels(issues[task])) if l.startswith("factory:pass-")), None) or holder_of(task, issues)
    if not sel:
        return []
    _, members = NX.run_of(issues, sel)
    tasks = NX.standing(issues, members)[0]
    out = {task}
    while True:
        more = {d["id"] for d in tasks if not NX.finished(d) and ONE_WAY not in labels(d) and set(NX.deps(d, "blocks")) & out} - out
        if not more:
            return sorted(out - {task})
        out |= more


def cmd_tally(panel):
    with flock(store() / "lock"):
        # <!-- protected: the panel's tally -->
        d, panels, i = find(panel)
        p, task = panels[i], d["id"]
        if p.get("decision"):
            return answer({"decision": p["decision"]})
        votes = votes_of(panel)
        decision = decide(p, votes)
        issues = export()
        holder = holder_of(task, issues)   # read before the task leaves its run
        said = "; ".join(f"seat {v['seat']} {v['choice']}: {v['reason']}" for v in votes) or "no seat voted"
        p.update(decision=decision, decided_at=stamp(), votes=votes)
        # <!-- /protected -->
        note = ["--append-notes", f"panel {panel}: {decision} ({said})"]
        moved = []
        if decision == RETRY:
            # koujou converge names a bug stuck at two failed validations and stops a loop whose every open bug is:
            # left at 2, the retry the panel gave would be answered by a stop. At 1 its next failure names it again.
            again = ["--set-metadata", "reopened=1"] if num(meta(d).get("reopened")) >= 2 else []
            save(task, panels, "--remove-label", STUCK, "--status", "open", "--assignee", "", *again, *note)
        elif decision == ASIDE:
            for other in behind(issues, task):
                if bd_write("update", other, "--parent", "", "--add-label", DEFERRED,
                            "--append-notes", f"set aside with {task} (panel {panel}), which it waits behind").returncode == 0:
                    moved.append(other)
            save(task, panels, "--parent", "", "--add-label", DEFERRED, "--status", "open", "--assignee", "", *note)
            moved.append(task)
        else:
            save(task, panels, *note)
        if holder:
            for other in moved:
                append_list(holder, "deferred", other)
            log_ask(holder, "panel", decision, task)
    project = pathlib.Path(main_worktree() or top() or os.getcwd()).name
    title = issues.get(task, {}).get("title", "")
    subprocess.run([str(KOUJOU), "notify", f"{project}: a panel decided", f"{task} {title}: {decision} ({said})"],
                   capture_output=True, stdin=subprocess.DEVNULL)   # told, not asked; never fails the tally
    return answer({"decision": decision})


def flags(args, *names):
    """{name: value} for `--name value` pairs; anything else, or a flag given twice or without a value, is a wrong call."""
    out = {}
    while args:
        a = args.pop(0)
        if not a.startswith("--") or a[2:] not in names or a[2:] in out or not args:
            raise Wrong(USAGE)
        out[a[2:]] = args.pop(0)
    return out


def main(args):
    if not args or args[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0 if args else 2
    sub, rest = args[0], args[1:]
    try:
        if not rest or rest[0].startswith("-"):
            raise Wrong(USAGE)
        target, opts = rest[0], rest[1:]
        if sub == "open":
            f = flags(opts, "question", "choices")
            choices = list(dict.fromkeys(c.strip() for c in f.get("choices", f"{RETRY},{ASIDE}").split(",")))
            if not f.get("question", "").strip() or not all(re.fullmatch(r"[a-z][a-z-]*", c) for c in choices):
                raise Wrong(USAGE)
            return cmd_open(target, f["question"].strip(), choices)
        if sub == "vote":
            f = flags(opts, "seat", "choice", "reason")
            if f.get("seat") not in [str(n) for n in range(1, SEATS + 1)] or not f.get("choice") or not f.get("reason", "").strip():
                raise Wrong(USAGE + f"\na seat is 1 to {SEATS}, and a vote names its choice and its reason")
            return cmd_vote(target, int(f["seat"]), f["choice"], f["reason"].strip())
        if sub == "tally" and not opts:
            return cmd_tally(target)
        raise Wrong(USAGE)
    except Wrong as e:
        print(e, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
