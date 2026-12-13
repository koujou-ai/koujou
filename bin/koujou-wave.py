#!/usr/bin/env python3
"""koujou wave args <epic> [--slots N]
koujou wave take <epic> --wave <id> [--slot <n>]
koujou wave report <task> --status done|blocked [--note <text>]
koujou wave report <task> --verdict pass|fail [--note <text>]

The build wave's decisions and writes, for a workflow whose agents only build. Each slot of the wave is a loop: an
agent asks `take` for a task, builds it, hands it in with `report`, and the slot asks again. Nothing here trusts what
an agent says: readiness, lanes and slots are read from beads and git at each call, and a task lands through
`koujou land` and closes through `koujou close`. Every call prints one JSON object; exit 0 unless the call is wrong.
A call that is made twice, or killed and made again, ends where one call would have.

  args    starts a wave: stamps a new wave id and the slots on the epic and prints {"epic", "slots", "wave"}, what the
          host passes to the workflow. slots is the smaller of the profile's max_parallel_builders (3 by default) and
          --slots. A task claimed under an older wave id (or under none) and not landed is an orphan from then on.
  take    {"task": {id, title, worktree, branch, continue}}: claimed for this wave, its worktree
          (<worktree root>/<task>) and branch (factory-task/<task>, cut from factory/<epic>) made, the worktree before
          the claim, and its builder counted as `koujou spawned` counts one. An orphan, and a task whose review or
          landing sent it back with nobody holding it, keeps its own and has continue: true. With --slot, a slot that
          asks again while its task is still being built gets that task again and nothing new: its agent was started
          again.
          {"wait": true}: nothing can start now and tasks of this wave are in flight. {"done": true}: no task of the
          epic is left to build. {"stop": "<why>"}: nothing can start and nothing is in flight, the wave id is not the
          epic's, or the run is over its budget.
          A task is given when it is ready (as koujou next reads the epic), each task of the epic it waits on is on
          the epic branch (a close alone releases nothing), its lane meets no lane in flight, and fewer than `slots`
          tasks are in flight. Two lanes meet when one path can match a glob of each, as koujou plan-check reads
          them, unless one task lists the other under `shares`. A lane is the metadata `lane` (a JSON list of globs);
          a task without one is read from the paths its design field names, and shares with the tasks that field
          names. Calls take turns under the tracker's lock, so two at once never get the same task.
  report  --status done: {"landed": true, "closed": true} after `koujou land` and `koujou close`; where the profile
          leaves a landed task open until the user merges (`- Merge: user`), {"landed": true, "closed": false,
          "awaiting_merge": true} after `koujou close --awaiting-merge`;
          {"returned": "<what koujou land said>"} when the branch came back: the builder fixes and reports again. The
          third return of a task in one wave, or a return that reaches the profile's limit, answers {"stuck": true}
          and labels the task factory:stuck. A task labelled security or review answers {"hold": "review", "worktree",
          "branch", "base"}, what its reviewer's brief needs (base is the epic's branch, to diff against), with
          "failed": "<text>" when an earlier verdict failed it. It lands on `--verdict pass` from its reviewer;
          `--verdict fail --note <text>` frees it for the next `take`, and its builder's next report answers
          {"returned": "<text>"}.
          --status blocked: {"blocked": true}. The claim is released, the task is not given again in this wave, and
          an entry goes on the run's `asks`.

Landed is read from the epic branch, never from the bead or the task's branch (koujou close removes it): a merge on
the branch's first-parent line whose subject names factory-task/<task>. The hand-in is stored on the bead before it
lands, so one whose command died is landed by the next `take` or `args`, with no new builder.

What a wave keeps is beads metadata: `wave` and `wave_slots` on the epic; on a task `wave` (the wave that claimed
it), `wave_slot`, `wave_returns`, `wave_state` (handed: handed in, to land; review: waits for a verdict; returned: sent
back, nobody holds it), `wave_note` (what its builder's next report answers), `wave_verdict` (what its last failed
review said, until it lands) and `wave_blocked` (the wave it reported blocked in).

A wave's agents are counted as the session counted them before the wave: `take` runs `koujou spawned` for the builder
it gives a task to, a hold runs it for the reviewer, and `report` runs `koujou reported` with what the agent said, so
the budget, `koujou status` and `koujou times` see them. An agent still live on a task that is given again is gone:
it is logged as lost."""
import contextlib
import fcntl
import json
import os
import pathlib
import re
import subprocess
import sys
import urllib.parse

from koujou_lib import (bd, bd_write, export, flock, holder_of, labels, load, log_ask, meta, num, profile_limit,  # noqa: E402
                        profile_text, project_state, record_lock, stamp, worktree_root_path)

NX, PC = load("next"), load("plancheck")   # what is ready, and when two globs meet: read here as there
SP = load("spawned")                       # who is live on a bead
KOUJOU = pathlib.Path(__file__).resolve().parent / "koujou"
EPIC_PREFIX, TASK_PREFIX = "factory/", "factory-task/"
STUCK = "factory:stuck"
# <!-- protected: the wave's rules -->
REVIEWED = {"security", "review"}   # steps/build.md d: these get a reviewer before they land
MAX_RETURNS = 3
# <!-- /protected -->
USAGE = __doc__.strip().split("\n\n")[0]


def say(answer):
    print(json.dumps(answer))
    return 0


def wrong(why):
    """The call itself is wrong: no answer, the reason on stderr, exit 2."""
    print(f"koujou wave: {why}", file=sys.stderr)
    return 2


def git(*a, cwd=None):
    return subprocess.run(["git", *a], capture_output=True, text=True, cwd=cwd, stdin=subprocess.DEVNULL)


def worktrees():
    """{branch: path} for every worktree of this repository that is on a branch."""
    found, path = {}, None
    for line in git("worktree", "list", "--porcelain").stdout.splitlines():
        if line.startswith("worktree "):
            path = line[len("worktree "):]
        elif line.startswith("branch refs/heads/") and path:
            found[line[len("branch refs/heads/"):]] = path
    return found


def has_branch(name):
    return git("rev-parse", "--verify", "--quiet", f"refs/heads/{name}").returncode == 0


def epic_of(issues, epic):
    d = issues.get(epic)
    return d if d is not None and d.get("issue_type") == "epic" else None


# <!-- protected: the wave's rules -->
def landings(epic):
    """The subjects of the merges on the epic branch's first-parent line: what has landed on it, read where it is."""
    return git("log", "--first-parent", "--merges", "--format=%s", EPIC_PREFIX + epic).stdout.splitlines()


def landed(task, subjects):
    return any(re.search(rf"{TASK_PREFIX}{re.escape(task)}(?![\w.-])", s) for s in subjects)
# <!-- /protected -->


def agent(*a):
    """`koujou spawned` or `koujou reported` for an agent of the wave, as the session ran them before the wave: the
    budget's count, koujou status, koujou times and the over-box mark read what they write. Its answer is not the
    wave's: a run over its budget is counted all the same, and the next take stops on it."""
    subprocess.run([str(KOUJOU), *a], capture_output=True, text=True, stdin=subprocess.DEVNULL)


def working(d, role):
    """Is an agent of that role live on the bead, as koujou status reads it?"""
    return any(r == role for r, _ in SP.live_agents(meta(d)))


def keeps_open():
    """Does the profile leave a landed task open until the user merges the branch? `- Merge: user`, as koujou ship
    reads who merges."""
    return bool(re.search(r"^- Merge:\s*(the )?user\b", profile_text(), re.M | re.I))


# --- lanes -----------------------------------------------------------------------------------------------------------
def lane(d):
    """The task's lane as globs from the repository's top: metadata `lane`, else the paths its design field names
    (in backticks, with a slash or a file extension). A directory counts as everything under it."""
    globs = PC.listed(d, "lane")
    if globs is None:
        globs = [t for t in re.findall(r"`([^`\s]+)`", str(d.get("design") or "")) if "/" in t or re.search(r"\.\w+$", t)]
    return [g + "*" if g.endswith("/") else g for g in globs]


def shares(d, other):
    """Does `d` say it shares a file with `other`? Metadata `shares`; without a stored lane, the design field naming it."""
    listed = PC.listed(d, "shares") or []
    if PC.listed(d, "lane") is None and re.search(rf"(?<![\w.-]){re.escape(other['id'])}(?![\w-])", str(d.get("design") or "")):
        listed = [*listed, other["id"]]
    return other["id"] in listed


def meet(a, b):
    """Can the lanes of two tasks match one file? Not when either lists the other under `shares`: those were planned
    to meet at the landing."""
    if shares(a, b) or shares(b, a):
        return False
    return any(PC.meet(x, y) for x in lane(a) for y in lane(b))


# --- handing in: koujou land and koujou close, by code ---------------------------------------------------------------
@contextlib.contextmanager
def handing(task, wait=True):
    """Hold the task's hand-in lock for the block; yields False when another command holds it and `wait` is off. A
    report holds it from before it reads the bead to after its landing, so two reports of one task take turns, and a
    hand-in stored on a bead whose lock is free is one whose command died (the kernel frees the lock with it). Not the
    tracker's lock: koujou land and koujou close record under that one, and would wait on their caller for ever."""
    with open(project_state() / f"wave-{urllib.parse.quote(task, safe='')}.lock", "a") as f:
        try:
            fcntl.flock(f, fcntl.LOCK_EX | (0 if wait else fcntl.LOCK_NB))
        except BlockingIOError:
            yield False
            return
        try:
            yield True
        finally:
            fcntl.flock(f, fcntl.LOCK_UN)


def close(task, wt, reason):
    awaiting = keeps_open()   # steps/build.md g: such a task is labelled factory:awaiting-merge, and the user closes it
    c = subprocess.run([str(KOUJOU), "close", task, "--reason", reason, *(["--awaiting-merge"] if awaiting else [])],
                       capture_output=True, text=True, cwd=wt, stdin=subprocess.DEVNULL)
    bd_write("update", task, "--unset-metadata", "wave_state", "--unset-metadata", "wave_note", "--unset-metadata", "wave_verdict")
    if c.returncode != 0:   # landed and left open (a blocker not finished): koujou close said why
        return {"landed": True, "closed": False, "why": (c.stderr or c.stdout).strip()}
    return {"landed": True, "closed": False, "awaiting_merge": True} if awaiting else {"landed": True, "closed": True}


# <!-- protected: the wave's rules -->
def returned(task, said, held, kind=None):
    """Count a return of the task in this wave and answer it: {"returned": said}, or {"stuck": true} for the third in
    one wave or one at the profile's limit, which labels the task. `kind` is the counter a review's verdict adds to (a
    landing's return is counted by koujou land itself). With `held` off nobody is on the task to hear the answer: it is
    kept on the bead for the next builder's report, and the next take gives the task. The counters are read and
    written under the tracker's lock."""
    with flock(record_lock()):
        got = bd("show", task, strict=False)
        m = meta(got[0] if got else {})
        n, at_limit = num(m.get("wave_returns")) + 1, "at its limit: stuck" in said
        sets = ["--set-metadata", f"wave_returns={n}"]
        if kind:
            k = num(m.get(kind)) + 1
            at_limit = k >= int(profile_limit("max_fix_attempts") or 3)
            sets += ["--set-metadata", f"{kind}={k}", "--set-metadata", f"wave_verdict={said}",   # for its next reviewer's brief
                     "--append-notes", f"review {k}: {said.splitlines()[0] if said else 'failed'}"]
        if n >= MAX_RETURNS or at_limit:
            bd_write("update", task, *sets, "--unset-metadata", "wave_state", "--unset-metadata", "wave_note", "--add-label", STUCK,
                     "--append-notes", f"stuck in wave {m.get('wave') or '?'} after {n} return(s); the last: {said}")
            return {"stuck": True}
        sets += ["--unset-metadata", "wave_state"] if held else ["--set-metadata", "wave_state=returned", "--set-metadata", f"wave_note={said}"]
        bd_write("update", task, *sets)
        return {"returned": said}
# <!-- /protected -->


def hand_in(task, d, epic, note, held):
    """Land a hand-in stored on the bead and close it, phase 0's commands as they are: (0, the answer), or (2, why
    koujou land could not run). Under the task's hand-in lock, never under the tracker's."""
    wt = worktrees().get(EPIC_PREFIX + epic)
    if not wt:
        return 2, f"{EPIC_PREFIX}{epic} is checked out in no worktree: koujou land runs there"
    r = subprocess.run([str(KOUJOU), "land", "-C", wt, task], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    said = "\n".join(l for l in r.stdout.splitlines() if not re.match(r"\s*\d+ landed, \d+ returned;", l)).strip()
    if r.returncode == 0:
        return 0, close(task, wt, f"{note or d.get('title', task)} | evidence: {' '.join(said.split())} by `koujou land`, "
                                  f"in wave {meta(d).get('wave') or '?'} | residue: none")
    if r.returncode != 1:
        return 2, f"koujou land could not run: {(r.stdout + r.stderr).strip()}"
    return 0, returned(task, said or "koujou land returned it", held)


def recover(issues, epic):
    """Land each hand-in of the epic whose command died before it ended: stored on the bead, and its lock free. Nobody
    is on such a task, so one that comes back waits for the next take with what koujou land said."""
    for d in NX.run_of(issues, epic)[1]:
        if d.get("status") != "in_progress" or meta(d).get("wave_state") != "handed":
            continue
        with handing(d["id"], wait=False) as free:
            if not free:
                continue   # its report is alive, and landing it
            now = bd("show", d["id"], strict=False)   # as it stands under the lock: that report may just have ended
            if now and now[0].get("status") == "in_progress" and meta(now[0]).get("wave_state") == "handed":
                hand_in(d["id"], now[0], epic, None, False)


# --- args ------------------------------------------------------------------------------------------------------------
def cmd_args(args):
    slots, rest, it = None, [], iter(args)
    for a in it:
        if a == "--slots" or a.startswith("--slots="):
            slots = num(a.split("=", 1)[1] if "=" in a else next(it, None), 0)
            if slots < 1:
                return wrong("--slots takes a number, 1 or more")
        elif a.startswith("-"):
            return wrong(USAGE)
        else:
            rest.append(a)
    if len(rest) != 1:
        return wrong(USAGE)
    issues = export()
    if epic_of(issues, rest[0]) is None:
        return wrong(f"no epic {rest[0]}")
    recover(issues, rest[0])   # what the wave before handed in lands before its tasks become orphans
    limit = int(profile_limit("max_parallel_builders") or 3)
    slots = max(1, min(limit, slots) if slots else limit)
    wave = f"w{stamp().replace('-', '').replace(':', '')}-{os.urandom(3).hex()}"
    with flock(record_lock()):   # a take that is deciding finishes under the wave it read
        r = bd_write("update", rest[0], "--set-metadata", f"wave={wave}", "--set-metadata", f"wave_slots={slots}")
    if r.returncode != 0:
        return wrong(f"could not stamp the wave on {rest[0]}: {(r.stderr or r.stdout).strip()}")
    return say({"epic": rest[0], "slots": slots, "wave": wave})


# --- take ------------------------------------------------------------------------------------------------------------
def prepare(task, epic):
    """The task's worktree and branch, made where missing as steps/build.md b makes them: (path, the branch was there).
    Raises RuntimeError with git's words when it cannot."""
    branch, had = TASK_PREFIX + task, has_branch(TASK_PREFIX + task)
    path = worktrees().get(branch)
    if not path:
        path = str(worktree_root_path() / task)
        r = git("worktree", "add", path, branch) if had else git("worktree", "add", path, "-b", branch, EPIC_PREFIX + epic)
        if r.returncode != 0:
            raise RuntimeError(f"could not make the worktree of {task}: {(r.stderr or r.stdout).strip()}")
    return path, had


def cmd_take(args):
    opts, rest, it = {}, [], iter(args)
    for a in it:
        key, eq, val = a.partition("=")
        if key in ("--wave", "--slot"):
            opts[key] = val if eq else next(it, None)
        elif a.startswith("-"):
            return wrong(USAGE)
        else:
            rest.append(a)
    if len(rest) != 1 or not opts.get("--wave"):
        return wrong(USAGE)
    issues = export()
    if epic_of(issues, rest[0]) is None:
        return wrong(f"no epic {rest[0]}")
    recover(issues, rest[0])     # before the tracker's lock: a landing records under it
    with flock(record_lock()):   # one take at a time for the tracker: what one claims, the next reads as claimed
        issues = export()
        return say(take(issues, epic_of(issues, rest[0]), opts["--wave"], str(opts.get("--slot") or "")))


def take(issues, holder, wave, slot):
    epic, hm = holder["id"], meta(holder)
    if str(hm.get("wave") or "") != wave:
        return {"stop": f"{wave} is not the wave of {epic} ({hm.get('wave') or 'it has none'}): a wave starts with koujou wave args"}
    members = NX.run_of(issues, epic)[1]
    if not NX.approved(holder, members, epic):
        return {"stop": "no plan_approved_at: the plan waits for koujou approve"}
    gates = [g for g in NX.deps(holder, "blocks") if not NX.finished(issues.get(g))]
    if gates:
        return {"stop": f"the epic itself is behind {', '.join(gates)}"}
    tasks, remaining, ready, flight, live, held = NX.standing(issues, members)
    if not remaining:
        return {"done": True}
    over, line = load("budget").compute({**holder, "metadata": hm}, [{**d, "metadata": meta(d)} for d in tasks])
    if over:
        return {"stop": line.split(". ")[0]}
    if not has_branch(EPIC_PREFIX + epic):
        return {"stop": f"no branch {EPIC_PREFIX}{epic}: the wave builds on the epic branch"}

    moving = [issues[i] for i in flight + live]                     # claimed, and not held by a label or a one-way hold
    mine = [d for d in moving if str(meta(d).get("wave") or "") == wave]
    # their builder went with the wave that claimed them; one handed in is landed by its report or the next recover
    orphans = [d for d in moving if d not in mine and meta(d).get("wave_state") != "handed"]
    blocked = [i for i in ready if str(meta(issues[i]).get("wave_blocked") or "") == wave]
    fresh = sorted((issues[i] for i in ready if i not in blocked),
                   key=lambda d: (num(d.get("priority"), 9), str(d.get("created_at") or ""), d["id"]))

    def give(d, was_claimed, restart):
        try:
            path, had = prepare(d["id"], epic)   # first: a take that dies here leaves no claim without a worktree
        except RuntimeError as e:
            return {"stop": str(e)}
        sets = ["--unset-metadata", "wave_state", *(["--set-metadata", f"wave_slot={slot}"] if slot else ["--unset-metadata", "wave_slot"])]
        if restart:   # a new claim in this wave: its returns are counted from here
            sets += ["--set-metadata", f"wave={wave}", "--set-metadata", "wave_returns=0"]
        if not was_claimed:
            sets = ["--claim", "--set-metadata", f"claimed_at={stamp()}", *sets]
        r = bd_write("update", d["id"], *sets)
        if r.returncode != 0:
            return {"stop": f"could not claim {d['id']}: {(r.stderr or r.stdout).strip()}"}
        for role in ("builder", "reviewer"):   # a task is given when nobody is on it: an agent still live on it died
            if working(d, role):
                agent("reported", d["id"], "--role", role, "--outcome", "lost")
        agent("spawned", d["id"], "--role", "builder", "--for", f"wave {wave}" + (f", slot {slot}" if slot else ""))
        return {"task": {"id": d["id"], "title": d.get("title", ""), "worktree": path, "branch": TASK_PREFIX + d["id"],
                         "continue": bool(was_claimed or had)}}

    for d in mine:
        state = meta(d).get("wave_state")
        # sent back by its reviewer, or by a landing nobody waited for: in flight with nobody on it
        if state == "returned" or (slot and not state and str(meta(d).get("wave_slot") or "") == slot):
            return give(d, True, False)   # …or this slot's own task: its agent was started again, and builds on
    if len(mine) >= max(1, num(hm.get("wave_slots"), 1)):
        return {"wait": True}
    # <!-- protected: the wave's rules -->
    subjects, planned, unlanded = landings(epic), {d["id"] for d in tasks}, {}
    for d in orphans + fresh:
        # a task of the epic that is closed and not on the epic branch releases nobody: its code is not there
        off = [b for b in NX.deps(d, "blocks") if b in planned and PC.is_work(issues[b]) and not landed(b, subjects)]
        if off:
            unlanded[d["id"]] = off
        elif not any(meet(d, o) for o in mine):
            return give(d, d in orphans, True)
    # <!-- /protected -->
    if mine:
        return {"wait": True}
    why = [f"{', '.join(blocked)} reported blocked in this wave"] if blocked else []
    why += [f"{i} waits on {', '.join(off)}, finished but not on {EPIC_PREFIX}{epic}" for i, off in sorted(unlanded.items())]
    if not why:
        why = [f"{len(remaining)} task(s) left, each behind a gate, an ask or a stuck bead" + (f" ({', '.join(sorted(held))})" if held else "")]
    return {"stop": "nothing can start: " + "; ".join(why)}


# --- report ----------------------------------------------------------------------------------------------------------
def cmd_report(args):
    status = verdict = note = None
    rest, it = [], iter(args)
    for a in it:
        key, eq, val = a.partition("=")
        if key in ("--status", "--verdict", "--note"):
            val = val if eq else next(it, None)
            if val is None:
                return wrong(USAGE)
            status, verdict, note = (val, verdict, note) if key == "--status" else (status, val, note) if key == "--verdict" else (status, verdict, val)
        elif a.startswith("-"):
            return wrong(USAGE)
        else:
            rest.append(a)
    if len(rest) != 1 or (status is None) == (verdict is None) or status not in (None, "done", "blocked") or verdict not in (None, "pass", "fail"):
        return wrong(USAGE)
    with handing(rest[0]):   # held before the bead is read: a second report of the task reads what this one left
        return report(rest[0], status, verdict, note)


def report(task, status, verdict, note):
    issues = export()
    d = issues.get(task)
    if d is None:
        return wrong(f"no issue {task}")
    epic, m = holder_of(task, issues), meta(d)
    if epic_of(issues, epic) is None:
        return wrong(f"{task} is under no epic")
    wave = str(meta(issues[epic]).get("wave") or "")

    if (status == "done" or verdict == "pass") and landed(task, landings(epic)) and (
            not has_branch(TASK_PREFIX + task) or git("merge-base", "--is-ancestor", TASK_PREFIX + task, EPIC_PREFIX + epic).returncode == 0):
        # handed in before, and on the epic branch: nothing lands again; what a killed command left (the close) is done.
        # A branch with work the epic branch lacks is a reopened task built again: it lands as any other.
        if d.get("status") == "closed":
            return say({"landed": True, "closed": True})
        if NX.DONE_LABEL in labels(d):   # left open for the user's merge, as its profile says
            return say({"landed": True, "closed": False, "awaiting_merge": True})
        return say(close(task, worktrees().get(EPIC_PREFIX + epic), f"{note or d.get('title', task)} | evidence: on "
                                                                    f"{EPIC_PREFIX}{epic} by `koujou land` | residue: none"))
    if status == "blocked" and d.get("status") == "open" and wave and str(m.get("wave_blocked") or "") == wave:
        return say({"blocked": True})   # said before: released already, and asked once
    if verdict == "fail" and m.get("wave_state") == "returned" and m.get("wave_note"):
        return say({"returned": str(m["wave_note"])})   # said before: counted once
    if d.get("status") != "in_progress":
        return wrong(f"{task} is not claimed ({d.get('status')}): koujou wave take gives a task")

    if status == "blocked":
        agent("reported", task, "--role", "builder", "--outcome", "blocked")   # before the release: said again, it ends here once more
        with flock(record_lock()):   # no take between the mark and the release: it would give the task straight back
            bd_write("update", task, "--set-metadata", f"wave_blocked={m.get('wave') or ''}", "--unset-metadata", "wave_state",
                     "--append-notes", f"blocked in wave {m.get('wave') or '?'}: {note or 'no reason given'}")
            r = bd_write("unclaim", task)
        if r.returncode != 0:
            return wrong(f"could not release {task}: {(r.stderr or r.stdout).strip()}")
        log_ask(epic, "none", "BLOCKED", task)
        return say({"blocked": True})

    # <!-- protected: the wave's rules -->
    if verdict:
        # a fail is heard only of a task held for it: one being built has no state, and a return would give it away
        if m.get("wave_state") not in (("review", "handed") if verdict == "pass" else ("review",)):
            return wrong(f"{task} does not wait for a review: a verdict follows a report that answered hold")
        agent("reported", task, "--role", "reviewer", "--outcome", verdict)
        if verdict == "fail":
            return say(returned(task, note or "its reviewer failed it", False, "fix_attempts"))
        bd_write("update", task, "--set-metadata", f"reviewed_at={stamp()}", "--set-metadata", "wave_state=handed")
        rc, got = hand_in(task, d, epic, note, False)   # its builder is gone: a return waits on the bead for the next one
        return wrong(got) if rc else say(got)
    # <!-- /protected -->

    if m.get("wave_note"):   # what its reviewer, or a landing nobody waited for, sent back
        bd_write("update", task, "--unset-metadata", "wave_note")
        return say({"returned": str(m["wave_note"])})
    # <!-- protected: the wave's rules -->
    if labels(d) & REVIEWED:   # every hand-in of such a task gets a reviewer: one that landed on an old verdict was changed since
        agent("reported", task, "--role", "builder", "--outcome", "done")
        if not working(d, "reviewer"):   # a hold said twice is one reviewer: the workflow starts one for the hold it hears
            agent("spawned", task, "--role", "reviewer", "--for", f"review in wave {m.get('wave') or '?'}")
        bd_write("update", task, "--set-metadata", f"built_at={stamp()}", "--set-metadata", "wave_state=review")
        hold = {"hold": "review", "worktree": worktrees().get(TASK_PREFIX + task) or str(worktree_root_path() / task),
                "branch": TASK_PREFIX + task, "base": EPIC_PREFIX + epic}
        return say({**hold, "failed": str(m["wave_verdict"])} if m.get("wave_verdict") else hold)
    # <!-- /protected -->
    bd_write("update", task, "--set-metadata", f"built_at={stamp()}", "--set-metadata", "wave_state=handed")   # stored before it lands
    rc, got = hand_in(task, d, epic, note, True)
    if rc:
        return wrong(got)
    if "returned" in got:   # its builder goes on: live again, and not counted again
        agent("spawned", task, "--role", "builder", "--resumed")
    else:
        agent("reported", task, "--role", "builder", "--outcome", "done")
    return say(got)


def main(args):
    if not args or args[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0 if args else 2
    cmd = {"args": cmd_args, "take": cmd_take, "report": cmd_report}.get(args[0])
    return cmd(args[1:]) if cmd else wrong(USAGE)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
