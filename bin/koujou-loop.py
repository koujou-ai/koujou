#!/usr/bin/env python3
"""koujou loop start [--epic <id> | --queue] [--max-passes N] [--pass-hours H] [--idle-hours H] [--factory <dir>] [--bypass] [--foreground] | status | stop [--now] | log [-n N] | resume <epic> | ask [<epic>] | running

The driver (docs/design/loop.md): re-runs `claude -p "/factory-run <epic> --headless"` with a fresh context, one pass at
a time (each told the step `koujou next` gave: --step), until the epic is done or the loop is stopped, with all state on disk. A parked epic does not end the loop: it
waits, re-asking `koujou next` (no pass) every KOUJOU_LOOP_POLL_SECONDS (60), and goes on once the park is answered
(approve, supply, release, or `koujou loop resume` for a STOP); after --idle-hours (KOUJOU_LOOP_IDLE_HOURS, 24) with
nothing answered it notifies and exits. On a park it asks the owner: a macOS dialog (`koujou loop ask`, detached) whose
buttons run the answer, or, without osascript or with KOUJOU_NOTIFY=log, a notification naming the command. Each cycle takes the project lock,
honours the STOP file, ends the agents a gone pass left live (outcome `lost`), asks `koujou next` what the epic needs,
runs one pass under a wall-clock timer that kills its process group, and acts on the marker the pass ends with
(skills/factory-run/marker.schema.json). A failed pass is classified first: a usage cap, overload or rate limit sleeps
and retries uncounted, a timeout the machine slept through retries uncounted, anything else retries once and then parks
that epic (never the whole loop). --factory <dir> (or KOUJOU_FACTORY) points each pass at another koujou checkout's
skills, workers and CLI instead of the installed ones in ~/.claude (a test of a factory change). Any step may call a saved workflow (the wave at the build step, the panel at validate, the plan review), and a pass goes on from one step to the next, so every pass is given the Workflow tool among its allow rules and runs with CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0: only the pass timer limits how long it waits for a workflow. A pass at the build step (`koujou next` says wave or fix) is also told in its prompt to host the wave, the workflow `koujou-wave` (under --factory, that checkout's script, by its path). A park is kept in beads (label factory:parked and metadata `parked` on the epic or run record), where koujou next, koujou status and the board read it. This machine's own state: ${KOUJOU_STATE:-~/.koujou}/loop/<project-hash>/ (lock, STOP, log, passes).
Only an install has the agent types a workflow starts its agents with and the workflows a skill names, so under
--factory a pass is also started with that checkout's role files as its agent types (`claude --agents`, with a file
written beside the log: agents.json, a type for each agents/factory-*.md) and told to call such a workflow as that
checkout's script, by its path.

Test hooks (env): KOUJOU_CLAUDE (the claude command), KOUJOU_NEXT (the `koujou next` command), KOUJOU_LOOP_PASS_SECONDS
(the pass timer), KOUJOU_LOOP_RATE_SLEEP, KOUJOU_LOOP_RETRY_SLEEP, KOUJOU_LOOP_PAUSE_SECONDS (sleeps), KOUJOU_LOOP_FAKE_GAP
(seconds the wall clock runs ahead of the monotonic one during a pass, as if the machine slept), KOUJOU_LOOP_SLEEP_GAP,
KOUJOU_LOOP_DAILY_PASSES, KOUJOU_LOOP_DAILY_AGENTS, KOUJOU_LOOP_DAILY_USD (the daily caps; dollars are off unless set here or as daily_usd in config.json), KOUJOU_LOOP_NO_AWAKE, KOUJOU_ASK_SECONDS (how long
a dialog stays up before it counts as Later), KOUJOU_LOOP_NEXT_SECONDS (120) and KOUJOU_LOOP_VIEW_SECONDS (60) (how long
`koujou next` and `gh run view` may take before they count as having given no answer)."""
import fcntl
import hashlib
import json
import os
import pathlib
import re
import shlex
import shutil
import signal
import subprocess
import sys
import time
from datetime import datetime, timedelta, timezone

HERE = pathlib.Path(__file__).resolve().parent
KOUJOU = HERE / "koujou"
SCHEMA = HERE.parent / "skills" / "factory-run" / "marker.schema.json"
MARKERS = ("CONTINUE", "WAIT", "AWAITING-APPROVAL", "BLOCKED", "DONE", "STOP")
PARKING = ("AWAITING-APPROVAL", "BLOCKED", "STOP")
# Text a usage cap, an overload or a rate limit leaves in claude's output: sleep and retry, not a failure.
LIMITED = re.compile(r"usage limit|rate[ _-]?limit|overloaded|too many requests|\b429\b|\b529\b|quota", re.I)
# A STOP that asks the owner about money or time already spent: R13c (docs/design/plan.md, the record).
OVER_BUDGET = re.compile(r"budget|daily cap", re.I)
TOKEN_KEYS = ("input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens")
# The steps of `koujou next` whose work is a build wave: `wave`, and `fix`, which is a wave of bugs after a validation
# (bin/koujou-next.py answers both from the same tasks ready or in flight). A pass at one of them is told so in its
# prompt; the Workflow tool and the wait below go to every pass, since a pass that starts at validate convenes the
# panel there and may go on to the fix wave.
BUILD_STEPS = ("wave", "fix")
# A headless run waits ten minutes for a workflow in its background unless this is 0; the pass timer stays the limit.
BG_WAIT = "CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS"
# How many of a refused answer's last lines the owner is sent: the plan check's count and what to run next come last.
REFUSAL_LINES = 6
# A role file (agents/factory-<role>.md) opens with its frontmatter: what lies between its first line, `---`, and the
# next line that is `---`. The role itself is what follows, where a later `---` is a rule and ends nothing.
FRONTMATTER = re.compile(r"---[ \t]*\n(.*?)^---[ \t]*$\n?", re.S | re.M)

import koujou_lib as lib  # noqa: E402
from koujou_lib import FMT, now, stamp  # noqa: E402,F401


def env_f(name, default):
    try:
        return float(os.environ.get(name, default))
    except ValueError:
        return float(default)


def project():
    top = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True).stdout.strip()
    return pathlib.Path(top or os.getcwd()).resolve()


def bypass(args=()):
    """Passes skip Claude Code's permission checks (--dangerously-skip-permissions) when the owner chose it: `--bypass` on
    loop start, KOUJOU_PERMISSIONS=bypass, or {"permissions": "bypass"} in ${KOUJOU_STATE:-~/.koujou}/config.json. The
    default is dontAsk with the project's allow-list, which each pass is given with --settings; bypass has no allow-list."""
    if "--bypass" in args or os.environ.get("KOUJOU_PERMISSIONS") == "bypass":
        return True
    return lib.config().get("permissions") == "bypass"


def state_dir():
    d = lib.state_root() / "loop" / hashlib.sha1(str(project()).encode()).hexdigest()[:12]
    d.mkdir(parents=True, exist_ok=True)
    return d


def read_json(p, empty):
    try:
        got = json.loads(p.read_text())
        return got if isinstance(got, type(empty)) else empty
    except (OSError, ValueError):
        return empty


def write_json(p, v):
    tmp = p.with_suffix(".tmp")
    tmp.write_text(json.dumps(v, indent=1))
    tmp.replace(p)


def alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except (ValueError, TypeError, ProcessLookupError):
        return False
    except PermissionError:
        return True


def koujou(*a, **kw):
    return subprocess.run([str(KOUJOU), *a], capture_output=True, text=True, stdin=subprocess.DEVNULL, **kw)


def say(*a):
    print(f"[{stamp()}]", *a, flush=True)


class Loop:
    def __init__(self, d, epic=None, queue=False, max_passes=0, pass_seconds=7200, factory=None, idle_hours=24.0, bypass=False):
        self.bypass = bypass
        self.d, self.epic, self.queue, self.max_passes, self.pass_seconds = d, epic, queue, max_passes, pass_seconds
        self.factory, self.idle_hours = factory, idle_hours
        self.passes, self.failures, self.proc, self.awake = 0, {}, None, False
        self.idle_since, self.idle_said, self.can_wait, self.want_awake = None, None, False, False
        self.run_repos, self.wait_fails = {}, {}
        self.deferred, self.pr_said = set(), {}  # epics koujou defer was run for at this answer; gh's failures said
        self._issues, self.mem = None, {}  # this cycle's read of the tracker; parks beads could not take
        self.lock_fd = None  # the descriptor holding the project's flock, while this loop runs

    # --- lock, STOP, state -------------------------------------------------------------------------------------------
    def lock(self):
        """One loop per project: an exclusive flock on the lock file, held for as long as this loop lives. The hard link
        it replaces let two loops started at once on a stale lock both pass (each unlinked it, then each linked its own).
        Once the flock is held the file gets {"pid", "project", "started"}: koujou update and lock_pid read the pid. A
        file nobody holds whose pid is gone is a stale lock, taken over; one whose pid is alive is a loop that predates
        the flock, and is left alone. os.open makes the descriptor non-inheritable, so no pass the loop starts holds the
        lock after the loop is gone."""
        lk = self.d / "lock"
        for _ in range(5):
            fd = os.open(lk, os.O_RDWR | os.O_CREAT, 0o644)
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError:
                os.close(fd)
                pid = lock_pid(self.d)
                print(f"a loop is already running for this project{f' (pid {pid})' if pid else ''}; see: koujou loop status")
                return False
            try:
                st, at = os.fstat(fd), os.stat(lk)
                same = (st.st_dev, st.st_ino) == (at.st_dev, at.st_ino)
            except FileNotFoundError:
                same = False
            if not same:  # the loop before unlinked it as it let go: what we hold is no longer the lock
                os.close(fd)
                continue
            pid = lock_pid(self.d)
            if pid and pid != str(os.getpid()) and alive(pid):
                os.close(fd)
                print(f"a loop is already running for this project (pid {pid}); see: koujou loop status")
                return False
            if pid:
                say(f"recovered a stale lock (pid {pid} is gone)")
            os.ftruncate(fd, 0)
            os.write(fd, json.dumps({"pid": os.getpid(), "project": str(project()), "started": stamp()}).encode())
            self.lock_fd = fd
            return True
        return False

    def unlock(self):
        fd, self.lock_fd = self.lock_fd, None
        if fd is not None:
            (self.d / "lock").unlink(missing_ok=True)  # before the flock goes, so a starter that opened it sees it gone
            os.close(fd)

    def stopped(self):
        return (self.d / "STOP").exists()

    def state(self, **kv):
        s = read_json(self.d / "state.json", {})
        s.update(kv, pid=os.getpid(), updated=stamp())
        write_json(self.d / "state.json", s)

    def issues(self, fresh=False):
        """The tracker, read once a cycle (one bd export): parks, the daily agent count and what a park waits on all
        come from it. {} without bd, or when the read fails."""
        if fresh or self._issues is None:
            self._issues = lib.export(strict=False) if shutil.which("bd") else {}
        return self._issues

    def parked(self):
        """{epic: {marker, arg, at, why}}: the parks beads hold (label factory:parked on the run's holder), and any this
        loop could not write there (no tracker, or the epic is not a bead), which last only as long as it does."""
        return {**lib.parks(self.issues()), **self.mem}

    def park(self, epic, why, kind, arg="", clause=None):
        """Park the epic and ask the owner. The ask goes on the run's `asks` with its R13 clause; `clause` is given by a
        caller that knows it (`control`, a stop the loop raised itself), else it is read from the marker."""
        entry = {"marker": kind, "arg": arg, "at": stamp(), "why": why}
        holder = lib.park_holder(self.issues(fresh=True), epic)
        done = lib.park_write(holder["id"], entry) if holder else None
        if done is None or done.returncode != 0:
            self.mem[epic] = entry
            say(f"{epic}: the park is kept by this loop only (beads did not take it" + (f": {done.stderr.strip()[:120]}" if done else "") + ")")
        self.issues(fresh=True)
        qs = asks_for(epic, self)
        lib.log_ask(self.run_of(epic), clause or self.clause(epic, kind, arg, qs), kind, arg)
        pr = self.pr_wait(epic) if kind == "BLOCKED" else None
        if pr:  # nothing to click: the merge ends this wait (pick polls gh), so the owner is told once and not asked
            self.notify(f"koujou loop: {epic} parked", f"{why}. The pull request {pr.get('pr') or '(no url)'} waits for a "
                        f"person ({pr['pr_waits_for']}); the loop goes on when it is merged")
            return
        answers = [" ".join(["koujou", *a["cmd"]]) for a in qs] or [f"koujou loop resume {epic}"]
        msg = f"{why}. Answer: {'; '.join(answers)}"
        if dialogs() and kind != "STOP":
            self.notify(f"koujou loop: {epic} parked", msg, desktop=False)  # the dialog is the desktop's word
            subprocess.Popen([sys.executable, __file__, "ask", epic], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True, cwd=str(project()))
        else:
            self.notify(f"koujou loop: {epic} parked", msg)

    def prune(self):
        """Drop a park whose question is answered though koujou next cannot see it: the bead the marker named (another
        epic's plan, a blocker) is approved or closed. Orbitary kept "AWAITING-APPROVAL orb-eqcf" parked long after
        orb-eqcf was approved, built and shipped. (A park on a closed epic is no park: lib.parks leaves it out.)"""
        issues = self.issues()
        for epic, v in list(self.parked().items()):
            mk, arg = str(v.get("marker") or "").upper(), str(v.get("arg") or "")
            if mk in ("AWAITING-APPROVAL", "BLOCKED") and arg and arg != epic:
                b = issues.get(arg)
                if b and (b.get("status") == "closed" or (mk == "AWAITING-APPROVAL" and lib.meta(b).get("plan_approved_at"))):
                    self.unpark(epic)

    def clause(self, epic, kind, arg, qs):
        """The R13 clause an ask of the owner falls under: `approval` for a plan; for BLOCKED, `R13a` on a
        factory:needs-user bead, `R13b` on a one-way hold (the bead the marker names first, then what asks_for shows),
        `R13e` when the pull request waits for a person; `R13c` for a STOP over the budget or a daily cap. Anything
        else is `none`, two failed sessions included: the measure "asks outside R13" counts it, so it is never
        guessed away."""
        if kind == "AWAITING-APPROVAL":
            return "approval"
        if kind == "STOP":
            return "R13c" if OVER_BUDGET.search(arg) else "none"
        if kind != "BLOCKED":
            return "none"
        issues = self.issues()
        named = issues.get(arg) or {}
        labels = lib.labels(named) if named.get("status") != "closed" else set()
        # the named bead decides first; then what the owner is asked to do (supply an input, release a hold)
        for seen in (labels, {q["cmd"][0] for q in qs}):
            if seen & {"factory:needs-user", "supply"}:
                return "R13a"
            if seen & {"factory:one-way", "release"}:
                return "R13b"
        m = lib.meta(issues.get(self.run_of(epic) or ""))
        return "R13e" if m.get("pr_waits_for") and not m.get("pr_merged_at") else "none"

    def run_of(self, epic):
        """The bead the epic's record goes on (its run's holder), from this cycle's read of the tracker; None when there
        is none (no tracker, or the epic is not a bead), and the record is then not written."""
        if str(epic or "").startswith("factory:pass-"):
            d = lib.park_holder(self.issues(), epic)
            return d["id"] if d else None
        return lib.holder_of(epic, self.issues())

    def unpark(self, epic):
        """Lift a park, and record the owner's wait: from the park to now, on the run's `waits`."""
        was = self.parked().get(epic)
        if was is None:
            return None
        self.mem.pop(epic, None)
        lib.log_wait(was.get("bead") or self.run_of(epic), "owner", was.get("at"), now())
        if was.get("bead"):
            lib.park_clear(was["bead"])
            self.issues(fresh=True)
        return was

    def log(self, **kv):
        with open(self.d / "log", "a") as f:
            f.write(json.dumps({"time": stamp(), **kv}) + "\n")

    def notify(self, title, msg, desktop=True):
        say(f"notify: {title}: {msg}")
        koujou("notify", title, msg, env=None if desktop else {**os.environ, "KOUJOU_NOTIFY": "log"})

    def sleep(self, secs, why, quiet=False):
        """Sleep without the model, waking for STOP every second."""
        if secs > 0 and not quiet:
            say(f"sleeping {int(secs)}s: {why}")
            self.state(status=f"sleeping until {stamp(now() + timedelta(seconds=secs))}: {why}")
        end = time.monotonic() + secs
        while time.monotonic() < end and not self.stopped():
            time.sleep(min(1.0, max(0.0, end - time.monotonic())))

    # --- orphans -----------------------------------------------------------------------------------------------------
    def orphans(self):
        """A pass never ends with agents in flight, so an agent_live entry started during a pass that is gone was left
        by a pass that died: end it with outcome `lost`, so no ghost agent shows and its task returns to ready."""
        rec = read_json(self.d / "pass.json", {})
        if not rec or alive(rec.get("pid")) or not shutil.which("bd"):
            if rec and not alive(rec.get("pid")):
                (self.d / "pass.json").unlink(missing_ok=True)
            return 0
        sp = lib.load("spawned")
        since = sp._t(rec.get("started")) or now()
        epic, ended = rec.get("epic"), 0

        def issues():
            out = []
            for a in (["list", "--parent", epic, "--all", "--limit", "0"], ["show", epic]):
                r = subprocess.run(["bd", *a, "--json", "--readonly"], capture_output=True, text=True)
                try:
                    out += json.loads(r.stdout or "[]") if r.returncode == 0 else []
                except ValueError:
                    pass
            return out
        for d in issues() if epic else []:
            meta = d.get("metadata") or {}
            parts = [(f"{r}@{t.strftime(sp.FMT)}", t) for r, t in sp.live_agents(meta)]
            lost = [k for k, t in parts if t >= since - timedelta(seconds=1)]
            if lost:
                keep = [k for k, _ in parts if k not in lost]
                sp.bd("update", d["id"], *sp.rewrite(meta, keep, [(k, stamp(), "lost") for k in lost]))
                ended += len(lost)
                say(f"{d['id']}: ended {', '.join(lost)} (lost: its pass, pid {rec.get('pid')}, is gone)")
        (self.d / "pass.json").unlink(missing_ok=True)
        return ended

    # --- what to work on ---------------------------------------------------------------------------------------------
    def tidy(self, epic):
        """After a pass: an agent_live entry its stage stamp has ended (built_at after its start) is logged and taken off,
        so the record never shows a finished builder as live (second real run: one stayed through a whole pass)."""
        if not epic or not shutil.which("bd"):
            return
        sp = lib.load("spawned")
        r = subprocess.run(["bd", "list", "--parent", epic, "--all", "--limit", "0", "--json", "--readonly"], capture_output=True, text=True)
        try:
            issues = json.loads(r.stdout or "[]") if r.returncode == 0 else []
        except ValueError:
            issues = []
        for d in issues:
            meta = d.get("metadata") or {}
            raw = [p for p in str(meta.get("agent_live") or "").split(",") if p]
            live = [f"{ro}@{t.strftime(sp.FMT)}" for ro, t in sp.live_agents(meta)]
            if raw and len(live) < len(raw):
                sp.bd("update", d["id"], *sp.rewrite(meta, live, []))

    def next_cmd(self):
        if os.environ.get("KOUJOU_NEXT"):
            return shlex.split(os.environ["KOUJOU_NEXT"])
        return [str(KOUJOU), "next"]

    def ask_next(self, *a):
        cmd = self.next_cmd()
        if not cmd:
            return None
        try:
            r = subprocess.run([*cmd, *a, "--json"], capture_output=True, text=True, stdin=subprocess.DEVNULL,
                               timeout=env_f("KOUJOU_LOOP_NEXT_SECONDS", 120))
            return json.loads(r.stdout) if r.returncode == 0 else None
        except (subprocess.TimeoutExpired, ValueError):  # one that hangs is one that failed: the loop outlives it
            return None

    def pr_wait(self, epic):
        """The run's metadata while its pull request waits for a person (pr_waits_for, stamped by koujou ship, and no
        pr_merged_at), else None."""
        m = lib.meta(self.issues().get(self.run_of(epic) or ""))
        return m if m.get("pr_waits_for") and not m.get("pr_merged_at") else None

    def poll_pr(self, epic, m):
        """Ask gh where a pull request that waits for a person stands, and move the run on when it has: pr_merged_at
        (gh's time) once it is merged, after which koujou next answers ship and that session finishes the deploy check
        and the close; pr_waits_for removed once a required review is approved, so the next ship session merges the
        pull request it finds open. True when the run changed. Without gh, or when gh fails, it says so once and waits."""
        url, holder, got = str(m.get("pr") or ""), self.run_of(epic), None
        if not shutil.which("gh"):
            why = "there is no gh to ask"
        elif not url:
            why = "the run names no pull request (pr)"
        else:
            try:
                r = subprocess.run(["gh", "pr", "view", url, "--json", "state,mergedAt,reviewDecision"], capture_output=True,
                                   text=True, stdin=subprocess.DEVNULL, cwd=str(project()), timeout=60)
                got = json.loads(r.stdout) if r.returncode == 0 else None
                why = f"gh pr view {url} failed: {' '.join((r.stderr or '').split())[:160] or 'exit ' + str(r.returncode)}"
            except (subprocess.TimeoutExpired, ValueError):
                why = f"gh pr view {url} gave no answer"
        if not isinstance(got, dict):
            if epic not in self.pr_said:  # once, until gh answers again: a poll a minute would fill the log
                self.pr_said[epic] = why
                say(f"{epic}: cannot tell whether the pull request is merged ({why}); still waiting")
            return False
        self.pr_said.pop(epic, None)
        if str(got.get("state") or "").upper() == "MERGED":
            at = str(got.get("mergedAt") or "") or stamp()
            say(f"{epic}: the pull request {url} is merged ({at}): going on to ship")
            return lib.bd_write("update", holder, "--set-metadata", f"pr_merged_at={at}").returncode == 0
        if m.get("pr_waits_for") == "required review" and str(got.get("reviewDecision") or "").upper() == "APPROVED":
            say(f"{epic}: the required review of {url} is given: going on to ship, which merges it")
            return lib.bd_write("update", holder, "--unset-metadata", "pr_waits_for").returncode == 0
        return False

    def unblock(self, epic, n, p):
        """For an epic koujou next answers blocked (or that the loop parked BLOCKED and is still blocked underneath):
        (changed, waiting). A pull request that waits for a person starts no session: gh is asked where it stands
        (poll_pr), and while it still waits the epic is parked BLOCKED, once, and `waiting` says why. Anything else
        blocked gets `koujou defer` once for that answer, which moves gated tasks that are not built out of a finished
        epic; it is not run again until something else has changed the epic's step. `changed`: ask koujou next again."""
        step = (n or {}).get("step")
        if not (step == "blocked" or (step == "parked" and str((p or {}).get("marker") or "").upper() == "BLOCKED")):
            self.deferred.discard(epic)
            return False, None
        m = self.pr_wait(epic)
        if m:
            if self.poll_pr(epic, m):
                self.issues(fresh=True)
                return True, None
            why = f"the pull request {m.get('pr') or '(no url)'} waits for a person ({m['pr_waits_for']})"
            if not p:
                self.park(epic, why, "BLOCKED", epic)
            return False, f"{epic} is parked: {why}"
        if step != "blocked" or epic in self.deferred:
            return False, None
        self.deferred.add(epic)
        r = koujou("defer", *(["--label", epic] if str(epic).startswith("factory:pass-") else [epic]), cwd=str(project()))
        if r.returncode != 0:
            return False, None
        say(f"{epic}: " + "; ".join(r.stdout.strip().splitlines()))
        self.issues(fresh=True)
        return True, None

    def pick(self):
        """(epic, step) to run a pass on, or (None, why) when there is nothing to do."""
        self.issues(fresh=True)  # the cycle's one read of the tracker
        self.prune()
        parked = self.parked()
        if self.queue:
            q = self.ask_next("--queue")
            if q is None:
                return None, "the queue needs koujou next (koujou next --queue --json)"
            q = q.get("epics", []) if isinstance(q, dict) else q
            if any([self.unblock(e.get("epic"), e, parked.get(e.get("epic")))[0] for e in q if e.get("epic")]):
                q = self.ask_next("--queue") or []   # a pull request merged or reviewed, or gated tasks deferred
                q = q.get("epics", []) if isinstance(q, dict) else q
            parked = self.parked()
            for e in q:
                eid, step = e.get("epic"), e.get("step")
                if not eid or step in ("done", "awaiting-approval", "blocked", "parked"):
                    continue
                p = parked.get(eid)
                if p and p.get("marker") not in ("AWAITING-APPROVAL", "BLOCKED"):
                    continue  # parked by STOP or by failing twice: the owner restarts it with --epic
                self.unpark(eid)  # an approval or a blocker parked it, and koujou next says it can go on
                return eid, e
            self.can_wait = any(v.get("marker") in PARKING for v in self.parked().values())
            return None, "nothing approved is left to run" + (" (waiting on a parked epic)" if self.can_wait else "")
        n = self.ask_next(self.epic)
        self.can_wait = False
        if n and n.get("step") == "done":
            return None, f"{self.epic} is done"
        changed, waiting = self.unblock(self.epic, n, parked.get(self.epic))
        if waiting:
            self.can_wait = True
            return None, waiting
        if changed:
            n = self.ask_next(self.epic)
        p = self.parked().get(self.epic)
        if p and (p.get("marker") not in ("AWAITING-APPROVAL", "BLOCKED") or not n
                  or n.get("step") in ("awaiting-approval", "blocked", "parked")):
            self.can_wait = p.get("marker") in PARKING  # a STOP waits for koujou loop resume; two failed passes do not wait
            return None, f"{self.epic} is parked: {p.get('why')}"
        self.unpark(self.epic)
        return self.epic, n or {"epic": self.epic, "step": "unknown (no koujou next)"}

    # --- one pass ----------------------------------------------------------------------------------------------------
    def run_pass(self, epic, step=None):
        # The step koujou next gave goes with the pass, so it reads that step's file (skills/factory-run/steps) and not
        # all of them; beads still decide where the epic stands.
        hint = f" --step {step}" if re.fullmatch(r"[a-z][a-z-]*", str(step or "")) else ""
        prompt, env, fac = f"/factory-run {epic} --headless{hint}", None, self.factory
        if fac:
            # A skill calls a workflow by the name an install saves it under (koujou link), and by that name a pass
            # would find the install's script, or none: every --factory pass is told to call the checkout's by its path.
            prompt = (f"Read and follow {fac}/skills/factory-run/SKILL.md with arguments: {epic} --headless{hint}. Use the factory "
                      f"under test: read skills from {fac}/skills and worker definitions from {fac}/agents (not from "
                      f"~/.claude, which may hold an older install); `koujou` on the PATH is {fac}/bin/koujou. A workflow a "
                      f"skill names, `koujou-<name>`, is the script {fac}/workflows/koujou-<name>.js: call it by that path, "
                      f"not by its name.")
            env = {**os.environ, "PATH": f"{fac}/bin{os.pathsep}{os.environ.get('PATH', '')}"}
        if step in BUILD_STEPS:
            # The wave is a workflow the pass hosts: it is told so here as well as in the step's file. The saved
            # workflow and the agent types it names are the installed ones, so under --factory the pass is given the
            # checkout's script by its path, and is started with that checkout's role files as its agent types
            # (agents_arg, below): the script names a type, and no prompt can make its agents read a role file.
            wave = (f"call the workflow at {fac}/workflows/koujou-wave.js once with what it prints; its agents are the "
                    f"`factory-<role>` agent types, which this pass was given from {fac}/agents/factory-<role>.md" if fac
                    else "call the saved workflow `koujou-wave` once with what it prints")
            prompt += f" The build step: run `koujou wave args {epic}`, then {wave}."
        # Every pass waits for a workflow it calls as long as the pass timer lets it, and is allowed the Workflow tool
        # (below): the step it starts at is not the only one it reaches.
        env = {**(env or os.environ), BG_WAIT: "0"}
        cmd = [*shlex.split(os.environ.get("KOUJOU_CLAUDE") or "claude"), "-p", prompt,
               "--output-format", "json", "--json-schema", schema_arg()]
        wt = worktree_root()  # the task worktrees: a project allow rule never reaches them (/ is the project root there)
        # the profile's commands, the Workflow tool and, outside the project, its docs
        dirs, rules = lib.load("allowlist").headless(project())
        if self.bypass:
            cmd += ["--dangerously-skip-permissions", "--add-dir", wt, *dirs]
        else:
            cmd += ["--permission-mode", "dontAsk", "--add-dir", wt, *dirs, "--allowedTools", f"Edit(/{wt}/**)", *rules,
                    f"Bash(bash {wt}/*)"]  # the final check's own scripts (evidence/sweep.sh), replayed in a fix round
        if fac:
            cmd += ["--add-dir", fac, *self.agents_arg(epic)]
        settings = project() / ".claude" / "settings.json"
        if settings.exists():
            cmd += ["--settings", str(settings)]  # the project's validated allow-list
        out, err = self.d / "pass.out", self.d / "pass.err"
        w0, m0 = time.time(), time.monotonic()
        with open(out, "w") as o, open(err, "w") as e:
            self.proc = subprocess.Popen(cmd, stdout=o, stderr=e, stdin=subprocess.DEVNULL, start_new_session=True,
                                         cwd=str(project()), env=env)
            write_json(self.d / "pass.json", {"pid": self.proc.pid, "epic": epic, "started": stamp(datetime.fromtimestamp(w0, timezone.utc))})
            timed_out = False
            try:
                self.proc.wait(timeout=self.pass_seconds)
            except subprocess.TimeoutExpired:
                timed_out = True
                self.kill_pass()
        rc, self.proc = None if timed_out else self.proc.returncode, None
        wall, mono = time.time() - w0 + env_f("KOUJOU_LOOP_FAKE_GAP", 0), time.monotonic() - m0
        stdout, stderr = out.read_text(errors="replace"), err.read_text(errors="replace")
        return {"rc": rc, "timed_out": timed_out, "wall": wall, "mono": mono, "stdout": stdout, "stderr": stderr,
                "text": stdout + "\n" + stderr}

    def agents_arg(self, epic):
        """What gives a --factory pass its agent types: `--agents <file>`, the file (agents.json in this loop's
        directory) holding a type for each role file of that checkout (role_types). A workflow starts its agents by
        type (workflows/koujou-wave.js: factory-builder, factory-reviewer), and only an install has those types: the
        first real headless run of the Workflow tool was answered "agent type 'factory-builder' not found", which the
        wave's script logs for a slot before it ends the slot, so such a wave builds nothing. Types given on the
        command line also come before an install's of the same name, so an older install's never stand in for the
        checkout's. A file and not the JSON itself, since the role files are some 40 KB together; claude reads a
        file there only in a run that is not interactive, which a pass is (Claude Code 2.1.281 or later). A role file
        that gives no type is left out, and the loop's output and its log say which and why: the workflow then finds
        no such type, where a crash here would end the loop. With no type to give, nothing is added."""
        types, skipped = role_types(self.factory)
        for why in skipped:
            say(f"--factory: {why}; the pass gets no agent type from it")
            self.log(epic=epic, marker=None, arg=why, duration_s=0, result="role skipped", counted=False)
        if not types:
            return []
        f = self.d / "agents.json"
        write_json(f, types)
        return ["--agents", str(f.resolve())]

    def kill_pass(self):
        p = self.proc
        if not p or p.poll() is not None:
            return
        for sig, grace in ((signal.SIGTERM, 5), (signal.SIGKILL, 5)):
            try:
                os.killpg(p.pid, sig)
            except (ProcessLookupError, PermissionError):
                return
            try:
                p.wait(timeout=grace)
                return
            except subprocess.TimeoutExpired:
                continue

    @staticmethod
    def marker(stdout):
        """The marker from claude's JSON result: its structured output, else the result text read as JSON."""
        try:
            res = json.loads(stdout)
        except ValueError:
            return None, None
        if not isinstance(res, dict):
            return None, None
        cands = [res.get("structured_output")]
        text = res.get("result")
        if isinstance(text, str):
            try:
                cands.append(json.loads(text))
            except ValueError:
                cands += [json.loads(m) for m in re.findall(r"\{[^{}]*(?:\{[^{}]*\}[^{}]*)?\}", text) if _parses(m)][-1:]
        for c in cands:
            if isinstance(c, dict) and c.get("marker") in MARKERS:
                return c, res
        return None, res

    def classify(self, r):
        """(kind, detail, marker): kind is marker, limited, slept, or failed. A limit is read from the error alone: an
        error result whose text (or subtype) names one, or, with no result JSON at all, stderr. A session that failed
        for another reason and only mentions a rate limit (code it wrote, a message it quoted) is a failure, not a
        limit to sleep on and retry without end."""
        if r["timed_out"]:
            gap = r["wall"] - r["mono"]
            if gap > env_f("KOUJOU_LOOP_SLEEP_GAP", 120):
                return "slept", f"timed out after the machine slept ({int(gap)}s of wall clock with no monotonic time)", None
            return "failed", f"timed out after {int(r['mono'])}s; the process group was killed", None
        m, res = self.marker(r["stdout"])
        if m and not (res or {}).get("is_error"):
            return "marker", "", m
        if res is None and LIMITED.search(r["stderr"]):
            return "limited", " ".join(r["stderr"].split())[:200], None
        if res and res.get("is_error"):
            why = " ".join(str(res.get("result") or res.get("subtype")).split())
            if LIMITED.search(why) or LIMITED.search(str(res.get("subtype") or "")):
                return "limited", why[:200], None
            return "failed", f"error: {why[:200]}", None
        if r["rc"]:
            return "failed", f"exit {r['rc']}: {' '.join(r['text'].split())[-200:]}", None
        return "failed", "the pass ended with no marker", None

    def rate_sleep(self, text):
        """Seconds to sleep on a limit, given its error: until the reset a usage limit names, else 900."""
        if "KOUJOU_LOOP_RATE_SLEEP" in os.environ:
            return env_f("KOUJOU_LOOP_RATE_SLEEP", 900)
        m = re.search(r"\|(\d{10})\b", text)  # "Claude AI usage limit reached|<reset epoch>"
        if m:
            return min(max(int(m.group(1)) - time.time() + 60, 60), 6 * 3600)
        return 900

    def gh_watch(self, wid, repo):
        """(exit code, seconds taken, stderr) of `gh run watch` on that run, in that repository when one is named."""
        t0 = time.monotonic()
        try:
            r = subprocess.run(["gh", "run", "watch", wid, *(["-R", repo] if repo else [])], stdin=subprocess.DEVNULL,
                               stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, timeout=self.pass_seconds,
                               cwd=str(project()))
            return r.returncode, time.monotonic() - t0, " ".join((r.stderr or "").split())[:200]
        except subprocess.TimeoutExpired:
            return 0, time.monotonic() - t0, ""

    def run_view(self, wid, repo):
        """gh run view's {status, conclusion} for the run, or None when gh cannot see it there."""
        try:
            r = subprocess.run(["gh", "run", "view", wid, *(["-R", repo] if repo else []), "--json", "status,conclusion"],
                               capture_output=True, text=True, stdin=subprocess.DEVNULL, cwd=str(project()),
                               timeout=env_f("KOUJOU_LOOP_VIEW_SECONDS", 60))
            got = json.loads(r.stdout) if r.returncode == 0 else None
        except (subprocess.TimeoutExpired, ValueError):  # a gh that hangs has not seen the run: the wait counts as failed
            got = None
        return got if isinstance(got, dict) else None

    def find_run_repo(self, wid):
        """The GitHub repository holding a run the project's own remote does not: a code repository kept apart from the
        tracker (a git checkout under the project, as on a two-repository project), found by asking gh about each."""
        top, slugs = project(), []
        for dirpath, dirs, files in os.walk(top):
            rel = pathlib.Path(dirpath).relative_to(top)
            dirs[:] = [x for x in dirs if x not in (".git", "node_modules", ".beads", ".factory-worktrees") and len(rel.parts) < 3]
            if rel.parts and (pathlib.Path(dirpath) / ".git").exists():
                url = subprocess.run(["git", "-C", dirpath, "remote", "get-url", "origin"], capture_output=True, text=True).stdout
                m = re.search(r"github\.com[:/]([^/\s]+/[^/\s]+?)(?:\.git)?\s*$", url)
                if m and m.group(1) not in slugs:
                    slugs.append(m.group(1))
        return next((slug for slug in slugs if self.run_view(wid, slug) is not None), None)

    def wait_for(self, w, epic=None):
        """Wait without the model, and record the wait on the epic's run (`waits`: kind ci, deploy or time, with the run
        id or the time as its id). A run gh cannot watch (wrong repository, gone) is never answered by an immediate pass:
        on a two-repository project every pass came back WAIT within seconds, 16 passes for nothing. Returns a reason to
        park when the same run has failed to be watched KOUJOU_LOOP_WAIT_MAX (3) times in a row, else None."""
        kind, wid, start = (w or {}).get("kind"), str((w or {}).get("id") or ""), now()
        try:
            return self.watch(kind, wid, w)
        finally:
            if (kind in ("ci", "deploy") and wid) or (kind == "time" and lib.ts(wid)):
                lib.log_wait(self.run_of(epic or self.epic), kind, start, now(), wid)

    def watch(self, kind, wid, w):
        """The wait itself, for wait_for: watch the run with gh, or sleep until the time."""
        if kind in ("ci", "deploy") and wid:
            if shutil.which("gh"):
                repo = (w or {}).get("repo") or self.run_repos.get(wid)
                say(f"waiting on {kind} run {wid} (gh run watch{' -R ' + repo if repo else ''})")
                self.state(status=f"waiting on {kind} run {wid}")
                fast = env_f("KOUJOU_LOOP_WATCH_FAST", 10)
                rc, took, err = self.gh_watch(wid, repo)
                if rc and took < fast and not repo:
                    repo = self.find_run_repo(wid)
                    if repo:
                        self.run_repos[wid] = repo
                        say(f"{kind} run {wid} is in {repo}")
                        rc, took, err = self.gh_watch(wid, repo)
                if not (rc and took < fast):
                    self.wait_fails.pop(wid, None)
                    return None
                v = self.run_view(wid, repo)
                if v and v.get("status") == "completed":
                    self.wait_fails.pop(wid, None)
                    say(f"{kind} run {wid} has finished ({v.get('conclusion') or 'no conclusion'})")
                    return None
                n = self.wait_fails[wid] = self.wait_fails.get(wid, 0) + 1
                why = f"gh run watch {wid} failed at once ({err or 'exit ' + str(rc)})"
                self.log(epic=self.epic, marker=None, arg=why, duration_s=round(took, 1), result="wait failed", counted=False)
                if n >= env_f("KOUJOU_LOOP_WAIT_MAX", 3):
                    self.wait_fails.pop(wid, None)
                    return f"cannot watch {kind} run {wid}: {why}"
                self.sleep(min(env_f("KOUJOU_LOOP_WAIT_SLEEP", 60) * 2 ** (n - 1), 3600), f"{why}; backing off")
            else:
                self.sleep(env_f("KOUJOU_LOOP_RETRY_SLEEP", 60), f"{kind} run {wid} (no gh to watch it)")
        elif kind == "time":
            try:
                until = datetime.fromisoformat(wid.replace("Z", "+00:00"))
                until = until if until.tzinfo else until.replace(tzinfo=timezone.utc)
                self.sleep(max(0.0, (until - now()).total_seconds()), f"until {wid}")
            except ValueError:
                say(f"WAIT time {wid!r} is not an ISO time; going on")

    def log_session(self, epic, step, start, kind, m, stdout):
        """One `session_log` entry on the epic's run for the session just ended: its step, start, end, outcome (the
        marker, or failed, limited, slept), and the cost and tokens claude's result names. Not an `agent_log` entry: the
        daily cap on agents counts each of those as an agent (today_counts)."""
        try:
            res = json.loads(stdout or "{}")
        except ValueError:
            res = {}
        res = res if isinstance(res, dict) else {}
        entry = {"step": step, "start": stamp(start), "end": stamp(), "outcome": m["marker"] if kind == "marker" else kind}
        try:
            if res.get("total_cost_usd") is not None:
                entry["cost_usd"] = round(float(res["total_cost_usd"]), 4)
        except (TypeError, ValueError):
            pass
        usage = res.get("usage")
        if isinstance(usage, dict):
            entry["tokens"] = sum(lib.num(usage[k]) for k in TOKEN_KEYS if k in usage)
        holder = self.run_of(epic)
        if holder:
            lib.append_list(holder, "session_log", {k: v for k, v in entry.items() if v is not None})

    # --- daily caps --------------------------------------------------------------------------------------------------
    def today_counts(self):
        """(passes, agents, dollars) today: passes and what claude said each cost from the loop's log (a retried or
        rate-limited pass costs too), agents started from the tracker's agent logs."""
        day, passes, usd = stamp()[:10], 0, 0.0
        try:
            for line in (self.d / "log").read_text().splitlines():
                e = json.loads(line)
                if e.get("time", "")[:10] != day:
                    continue
                passes += bool(e.get("counted", True))
                usd += float(e.get("cost_usd") or 0)
        except (OSError, ValueError, TypeError):
            pass
        agents = 0
        for d in self.issues().values():
            meta = lib.meta(d)
            log = meta.get("agent_log")
            try:
                log = json.loads(log) if isinstance(log, str) else (log or [])
            except ValueError:
                log = []
            starts = [e.get("start", "") for e in log if isinstance(e, dict)]
            starts += [p.partition("@")[2] for p in str(meta.get("agent_live") or "").split(",") if "@" in p]
            agents += sum(str(s)[:10] == day for s in starts)
        return passes, agents, round(usd, 2)

    def capped(self):
        passes, agents, usd = self.today_counts()
        cp, ca, cu = env_f("KOUJOU_LOOP_DAILY_PASSES", 40), env_f("KOUJOU_LOOP_DAILY_AGENTS", 80), daily_usd()
        if passes >= cp or agents >= ca or (cu and usd >= cu):
            return (f"daily cap reached: {passes} passes (cap {int(cp)}), {agents} agents (cap {int(ca)})"
                    + (f", ${usd:.2f} (cap ${cu:g})" if cu else "") + " today")
        return None

    # --- the cycle ---------------------------------------------------------------------------------------------------
    def run(self):
        if not self.lock():
            return 1
        signal.signal(signal.SIGTERM, self.on_term)
        try:
            self.state(status="starting", started=stamp(), epic=self.epic, step=None, passes=0)
            if self.bypass:
                say("permissions: bypass (--dangerously-skip-permissions); the allow-list is not checked")
            self.want_awake = not os.environ.get("KOUJOU_LOOP_NO_AWAKE")
            self.keep_awake(True)
            if not self.bypass:
                # --headless: a pass is given the settings file with --settings (run_pass), and rules given that
                # way count in a workspace Claude Code has not trusted, so trust alone stops no loop
                chk = koujou("allowlist", "check", "--headless")
                if chk.returncode != 0:
                    why = (chk.stdout + chk.stderr).strip() or "the allow-list is not valid"
                    self.notify("koujou loop: not started", why)
                    print(f"not starting: {why}")
                    return 1
            return self.cycle()
        finally:
            self.orphans()
            if self.awake:
                koujou("awake", "stop")
            self.state(status="stopped")
            self.unlock()

    def keep_awake(self, on):
        """Keep the machine awake while passes run; let it sleep while the loop only waits on the owner."""
        if on and self.want_awake and not self.awake:
            self.awake = "keeping this machine awake" in koujou("awake", "start").stdout
        elif not on and self.awake:
            koujou("awake", "stop")
            self.awake = False

    def wait_answer(self, why):
        """Waiting on the owner: True after one quiet poll interval, False once --idle-hours have gone unanswered."""
        if self.idle_since is None:
            self.idle_since = time.time()  # wall clock: hours the machine slept count towards the ceiling
            self.keep_awake(False)
        if self.idle_said != why:
            self.idle_said = why
            say(f"waiting for you: {why}; re-checking every {int(env_f('KOUJOU_LOOP_POLL_SECONDS', 60))}s, "
                f"for up to {self.idle_hours:g}h")
        if time.time() - self.idle_since >= self.idle_hours * 3600:
            start = f"koujou loop start --epic {self.epic}" if self.epic else "koujou loop start --queue"
            self.notify("koujou loop: stopped waiting", f"nothing was answered in {self.idle_hours:g}h ({why}); "
                        f"answer it (koujou loop ask), then: {start}")
            self.state(status=f"idle-exit: {why}", step=None)
            return False
        self.state(status=f"waiting for you: {why}", epic=self.epic, step=None)
        self.sleep(env_f("KOUJOU_LOOP_POLL_SECONDS", 60), why, quiet=True)
        return True

    def on_term(self, *_):
        self.kill_pass()
        raise SystemExit(143)

    def cycle(self):
        while True:
            if self.stopped():
                (self.d / "STOP").unlink(missing_ok=True)
                say("STOP: the loop stops here")
                self.log(epic=self.epic, marker=None, arg="STOP file", duration_s=0, result="stopped", counted=False)
                return 0
            self.orphans()
            if self.max_passes and self.passes >= self.max_passes:
                say(f"--max-passes {self.max_passes} reached")
                return 0
            epic, nxt = self.pick()
            if not epic:
                if self.can_wait:
                    if self.wait_answer(nxt):
                        continue
                    return 0
                say(nxt)
                self.state(status=f"idle: {nxt}", epic=None, step=None)
                return 0
            if self.idle_since is not None:
                say(f"answered: going on with {epic}")
            self.idle_since = self.idle_said = None
            cap = self.capped()
            if cap:
                self.notify("koujou loop: paused", cap)
                self.log(epic=self.epic, marker=None, arg=cap, duration_s=0, result="paused", counted=False)
                tomorrow = (now() + timedelta(days=1)).replace(hour=0, minute=0, second=0, microsecond=0)
                self.sleep(env_f("KOUJOU_LOOP_PAUSE_SECONDS", (tomorrow - now()).total_seconds()), cap)
                continue
            self.keep_awake(True)
            step = nxt.get("step") if isinstance(nxt, dict) else None
            self.state(status="pass running", epic=epic, step=step, detail=(nxt or {}).get("detail"))
            say(f"pass {self.passes + 1} on {epic} (step: {step})")
            started = now()
            r = self.run_pass(epic, step)
            self.tidy(epic)
            kind, detail, m = self.classify(r)
            base = {"epic": epic, "step": step, "duration_s": round(r["mono"], 1)}
            try:
                cost = json.loads(r["stdout"] or "{}").get("total_cost_usd")
            except (ValueError, AttributeError):
                cost = None
            if cost is not None:
                base["cost_usd"] = round(float(cost), 2)
            self.log_session(epic, step, started, kind, m, r["stdout"])
            arch = self.d / "passes"
            arch.mkdir(exist_ok=True)
            (arch / f"{stamp().replace(':', '')}-{len(list(arch.iterdir())) + 1:04d}-{epic}.json").write_text(r["stdout"] or "")
            if kind == "limited":
                self.log(**base, marker=None, arg=detail, result="rate-limited", counted=False)
                t0 = now()
                self.sleep(self.rate_sleep(detail), "usage cap, overload or rate limit")
                lib.log_wait(self.run_of(epic), "provider", t0, now())
                continue
            if kind == "slept":
                self.log(**base, marker=None, arg=detail, result="retry (slept)", counted=False)
                continue
            self.passes += 1
            if kind == "failed":
                n = self.failures[epic] = self.failures.get(epic, 0) + 1
                if n < 2:
                    self.log(**base, marker=None, arg=detail, result="retry")
                    self.sleep(env_f("KOUJOU_LOOP_RETRY_SLEEP", 30), f"retrying {epic} once")
                    continue
                self.failures[epic] = 0
                self.log(**base, marker=None, arg=detail, result="parked")
                self.park(epic, f"two passes failed in a row; last: {detail}", "FAILED", detail)
                if not self.queue:
                    return 1
                continue
            self.failures[epic] = 0
            mk, arg = m["marker"], str(m.get("arg") or "")
            self.state(last_marker=f"{mk} {arg}".strip())
            if mk == "CONTINUE":
                self.log(**base, marker=mk, arg=arg, result="continue")
            elif mk == "WAIT":
                self.log(**base, marker=mk, arg=arg, wait=m.get("wait"), result="wait")
                stuck = self.wait_for(m.get("wait"), epic)
                if stuck:
                    self.park(epic, stuck, "STOP", stuck, clause="control")  # lifted by koujou loop resume once the run can be watched
                    if not self.queue and not self.wait_answer(f"{epic} is parked: {stuck}"):
                        return 0
            elif mk in PARKING:
                self.log(**base, marker=mk, arg=arg, result="parked")
                self.park(epic, f"{mk} {arg}".strip(), mk, arg)
                # the loop waits for the answer: one poll interval before koujou next is asked again (kj-5ch)
                if not self.queue and not self.wait_answer(f"{epic} is parked: {mk} {arg}".strip()):
                    return 0
            elif mk == "DONE":
                self.log(**base, marker=mk, arg=arg, result="done")
                self.notify(f"koujou loop: {epic} done", arg or "shipped")
                if not self.queue:
                    return 0


def daily_usd():
    """The owner's cap on what a day of passes may cost, in dollars: KOUJOU_LOOP_DAILY_USD, or {"daily_usd": n} in
    ${KOUJOU_STATE:-~/.koujou}/config.json. 0 (the default) is no cap: only the owner knows what a day is worth."""
    try:
        return max(0.0, float(os.environ.get("KOUJOU_LOOP_DAILY_USD") or lib.config().get("daily_usd") or 0))
    except (TypeError, ValueError):
        return 0.0


def lock_pid(d):
    """The pid in a loop's lock file, as a string, or "" when there is none."""
    try:
        raw = (d / "lock").read_text()
    except OSError:
        return ""
    try:
        return str(int(json.loads(raw)["pid"]))
    except (ValueError, KeyError, TypeError):
        m = re.search(r"\d+", raw)
        return m.group(0) if m else ""


def worktree_root():
    """The profile's worktree root (default ../.factory-worktrees/<repo-name>), absolute, made if missing. A headless
    pass writes there (the epic worktree, every builder's), and dontAsk denies it: the allow-list's Edit(/../...) never
    matched and Edit(/**) in a project file means the project only, which blocked the first real passes. Allowed by an
    absolute rule, Edit(//<root>/**), given on the command line."""
    top, raw = project(), lib.profile_worktree_root()
    root = (top / os.path.expanduser(raw.replace("<repo-name>", top.name))).resolve()
    root.mkdir(parents=True, exist_ok=True)
    return str(root)


def schema_arg():
    """The marker schema for --json-schema, without its "$schema" line: claude rejects a draft 2020-12 meta-schema
    reference ("no schema with key or ref"), which failed every real pass."""
    s = json.loads(SCHEMA.read_text())
    s.pop("$schema", None)
    return json.dumps(s, separators=(",", ":"))


def role_type(text):
    """(name, type) from a role file's text. The type is what `claude --agents` takes for one agent: the frontmatter's
    `description` and, as its `prompt`, all that follows the frontmatter. A `tools` line goes with it as a list, so a
    role its file gives no tool that edits (the reviewer) has none here either; no other line is given. ValueError,
    saying why, for a text with no frontmatter, no name, no description, or a `tools` line that names no tool: a
    type made without that line would have every tool."""
    m = FRONTMATTER.match(text)
    if not m:
        raise ValueError("no frontmatter")
    head = {}
    for line in m.group(1).splitlines():
        key, colon, value = line.partition(":")
        if colon and not line[:1].isspace():
            head[key.strip()] = value.strip()
    for key in ("name", "description"):
        if not head.get(key):
            raise ValueError(f"no {key} in its frontmatter")
    role = {"description": head["description"], "prompt": text[m.end():].strip()}
    if "tools" in head:
        role["tools"] = [t.strip() for t in head["tools"].split(",") if t.strip()]
        if not role["tools"]:
            raise ValueError("its tools line names no tool")
    return head["name"], role


def role_types(fac):
    """({name: type}, [why]) for a koujou checkout: a type for each agents/factory-*.md there (role_type), and for each
    file that gave none (not readable, not UTF-8, not a role file) its path and the reason."""
    types, skipped = {}, []
    for f in sorted(pathlib.Path(fac, "agents").glob("factory-*.md")):
        try:
            name, role = role_type(f.read_text(encoding="utf-8"))
        except (OSError, ValueError) as e:
            skipped.append(f"{f}: {getattr(e, 'strerror', None) or e}")  # an OSError's own text names the path again
            continue
        types[name] = role
    return types, skipped


def _parses(s):
    try:
        json.loads(s)
        return True
    except ValueError:
        return False


# --- asking the owner (kj-0x4) ---------------------------------------------------------------------------------------
def dialogs():
    """A dialog can be shown: macOS osascript on the PATH, and not KOUJOU_NOTIFY=log (tests, headless machines)."""
    return os.environ.get("KOUJOU_NOTIFY") != "log" and shutil.which("osascript") is not None


def bead(i):
    if not shutil.which("bd"):
        return {}
    r = subprocess.run(["bd", "show", i, "--json", "--readonly"], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    try:
        v = json.loads(r.stdout or "null") if r.returncode == 0 else None
    except ValueError:
        v = None
    v = v[0] if isinstance(v, list) and v else v
    return v if isinstance(v, dict) else {}


def plan_file(epic, d):
    """The plan package koujou approve would mark: from the epic's spec_id, on its epic worktree first."""
    spec = d.get("spec_id") or (d.get("metadata") or {}).get("spec_id")
    if not spec:
        return None
    wt, cur = None, None
    for line in subprocess.run(["git", "worktree", "list", "--porcelain"], capture_output=True, text=True).stdout.splitlines():
        cur = line[9:] if line.startswith("worktree ") else cur
        if line == f"branch refs/heads/factory/{epic}":
            wt = cur
    beads = pathlib.Path(os.environ.get("BEADS_DIR") or project() / ".beads").parent
    for base in [b for b in (wt, project(), beads) if b]:
        f = pathlib.Path(base) / spec
        if f.is_file():
            return str(f.parent / "plan.md") if (f.parent / "plan.md").is_file() else str(f)
    return None


def children(epic):
    if not shutil.which("bd"):
        return []
    r = subprocess.run(["bd", "list", "--parent", epic, "--all", "--limit", "0", "--json", "--readonly"],
                       capture_output=True, text=True, stdin=subprocess.DEVNULL)
    try:
        got = json.loads(r.stdout or "[]") if r.returncode == 0 else []
    except ValueError:
        got = []
    return [x for x in got if isinstance(x, dict)]


def asks_for(epic, loop):
    """What a parked epic waits on, as questions: {text, buttons, cmd, plan}. The last button answers; Later does nothing."""
    n = loop.ask_next(epic)
    n = n if isinstance(n, dict) else {}
    p = loop.parked().get(epic) or {}
    step, marker = n.get("step"), str(p.get("marker") or p.get("kind") or "").upper()
    d = bead(epic)
    head = f"{epic}: {d.get('title') or epic}"
    if step == "awaiting-approval" or (marker == "AWAITING-APPROVAL" and step in (None, "parked")):
        tasks = sum(x.get("issue_type") in ("task", "bug", "feature", "chore") for x in children(epic))
        try:
            budget = (koujou("budget", epic, timeout=30).stdout.strip().splitlines() or [""])[0]
        except subprocess.TimeoutExpired:
            budget = ""
        plan = plan_file(epic, d)
        text = (f"{head}\n\nThe plan waits for your approval: {tasks} task(s)" + (f"; {budget}" if budget else "")
                + f".\nPlan: {plan or 'not found (see the epic in beads)'}")
        return [{"text": text, "buttons": ["Later", *(["Open plan"] if plan else []), "Approve"],
                 "cmd": ["approve", epic], "plan": plan}]
    if step == "blocked" or (marker == "BLOCKED" and step in (None, "parked")):
        out = []
        # what blocks it: koujou next's blocked_by, the bead the marker named, and any open ask or hold under the epic
        held = [x["id"] for x in children(epic) if x.get("status") != "closed"
                and {"factory:needs-user", "factory:one-way"} & set(x.get("labels") or [])]
        for b in dict.fromkeys([*held, *(n.get("blocked_by") or []), *([p.get("arg")] if marker == "BLOCKED" else [])]):
            bd_ = bead(str(b)) if b else {}
            labels, desc = bd_.get("labels") or [], " ".join(str(bd_.get("description") or "").split())[:600]
            if bd_.get("status") == "closed":
                continue
            if "factory:needs-user" in labels:
                out.append({"text": f"{head}\n\nNeeded from you ({b}): {bd_.get('title')}\n\n{desc}\n\nPut it where this "
                                    "says (never in this dialog), then click Done.",
                            "buttons": ["Later", "Done"], "cmd": ["supply", b], "plan": None})
            elif "factory:one-way" in labels:
                out.append({"text": f"{head}\n\nA one-way change is built and its merge waits for you ({b}): "
                                    f"{bd_.get('title')}\n\n{desc}\n\nRelease lets it merge.",
                            "buttons": ["Later", "Release"], "cmd": ["release", b], "plan": None})
        return out
    return []


def show(a, title):
    """The dialog; the button clicked, or "" when it gave up (counts as Later)."""
    secs = int(env_f("KOUJOU_ASK_SECONDS", 1800))
    script = ["on run argv", "set b to items 3 thru -1 of argv",
              f"display dialog (item 1 of argv) with title (item 2 of argv) buttons b default button (count of b) giving up after {secs}",
              "end run"]
    cmd = ["osascript", *[x for line in script for x in ("-e", line)], a["text"], title, *a["buttons"]]
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=secs + 60).stdout
    except subprocess.TimeoutExpired:
        return ""
    m = re.search(r"button returned:([^,\n]*)", out)
    return m.group(1).strip() if m else ""


def ask(args):
    """koujou loop ask [<epic>]: ask about each parked epic (or the one named), and run the answer clicked."""
    d = state_dir()
    loop = Loop(d)
    epics = [a for a in args if not a.startswith("-")] or list(loop.parked())
    if not epics:
        print("nothing is parked in this project")
        return 0
    title = f"koujou: {project().name}"
    for epic in epics:
        qs = asks_for(epic, loop)
        if not qs:
            why = (loop.parked().get(epic) or {}).get("why") or (loop.ask_next(epic) or {}).get("detail") or "nothing to answer"
            print(f"{epic}: {why}; once it is dealt with: koujou loop resume {epic}")
            continue
        for q in qs:
            line = " ".join(["koujou", *q["cmd"]])
            if not dialogs():
                print(q["text"] + f"\nAnswer: {line}\n")
                continue
            got, opened = show(q, title), False
            while got == "Open plan" and not opened:
                subprocess.run(["open", q["plan"]], stdin=subprocess.DEVNULL, capture_output=True)
                opened = True
                got = show({**q, "buttons": [b for b in q["buttons"] if b != "Open plan"]}, title)
            if got != q["buttons"][-1]:
                print(f"{epic}: later (answer with: {line}, or bring this back with: koujou loop ask {epic})")
                continue
            waiting = running_pid(d)  # asked before the answer: a loop that resumes and finishes after it is no reason to start one
            r = koujou(*q["cmd"], cwd=str(project()))
            said = (r.stdout + r.stderr).strip()
            print(said)
            if r.returncode != 0:
                # The loop starts this dialog detached and discards what it prints, so a refused answer (koujou approve
                # on a plan its check refuses) looked as if the button did nothing: its last lines say what to put right.
                last = [" ".join(x.split()) for x in said.splitlines() if x.strip()][-REFUSAL_LINES:]
                koujou("notify", f"koujou: {line} did not go through", "; ".join(last) or f"exit {r.returncode}")
            if r.returncode == 0 and not waiting:  # nothing was waiting to pick it up: run the commands for the owner
                r = koujou("loop", "start", "--epic", epic, cwd=str(project()))
                print(r.stdout.strip())
    return 0


def running_pid(d):
    pid = lock_pid(d)
    return pid if pid and alive(pid) else ""


def running(_):
    pid = running_pid(state_dir())
    print(pid or "no loop is running for this project")
    return 0 if pid else 1


def resume(args):
    """koujou loop resume <epic>: lift the loop's park (a STOP, or two failed passes) once you have dealt with it."""
    if len(args) != 1:
        sys.exit("usage: koujou loop resume <epic>")
    d = state_dir()
    loop = Loop(d)
    was = loop.unpark(args[0])
    print(f"{args[0]}: " + (f"no longer parked (was: {was.get('why')})" if was else "was not parked"))
    pid = running_pid(d)
    print(f"the loop (pid {pid}) picks it up within a minute" if pid else f"no loop is running: koujou loop start --epic {args[0]}")
    return 0


def opt(args, name, cast=str, default=None):
    if name in args:
        k = args.index(name)
        if k + 1 >= len(args):
            sys.exit(f"{name} needs a value")
        try:
            return cast(args[k + 1])
        except ValueError:
            sys.exit(f"{name}: not a number: {args[k + 1]}")
    return default


def start(args):
    d = state_dir()
    epic, queue = opt(args, "--epic"), "--queue" in args
    if bool(epic) == queue:
        sys.exit("usage: koujou loop start --epic <id> | --queue [--max-passes N] [--pass-hours H] [--idle-hours H] [--factory <dir>] [--bypass] [--foreground]")
    secs = env_f("KOUJOU_LOOP_PASS_SECONDS", opt(args, "--pass-hours", float, 2.0) * 3600)
    fac = opt(args, "--factory") or os.environ.get("KOUJOU_FACTORY")
    if fac:
        fac = str(pathlib.Path(fac).expanduser().resolve())
        if not (pathlib.Path(fac) / "skills" / "factory-run" / "SKILL.md").is_file():
            sys.exit(f"--factory {fac}: not a koujou checkout (no skills/factory-run/SKILL.md)")
    idle = opt(args, "--idle-hours", float, None)
    idle = env_f("KOUJOU_LOOP_IDLE_HOURS", 24) if idle is None else idle
    loop = Loop(d, epic=epic, queue=queue, max_passes=opt(args, "--max-passes", int, 0), pass_seconds=secs, factory=fac,
                idle_hours=idle, bypass=bypass(args))
    if "--foreground" in args:
        if epic:
            loop.unpark(epic)  # the owner named it: whatever parked it before, go on
        return loop.run()
    pid = lock_pid(d)
    if pid and alive(pid):
        print(f"a loop is already running for this project (pid {pid}); see: koujou loop status")
        return 1
    with open(d / "loop.out", "a") as out:
        p = subprocess.Popen([sys.executable, __file__, "start", *args, "--foreground"], stdout=out, stderr=subprocess.STDOUT,
                             stdin=subprocess.DEVNULL, start_new_session=True, cwd=os.getcwd())
    print(f"loop started (pid {p.pid}); output: {d / 'loop.out'}; see: koujou loop status; stop: koujou loop stop")
    return 0


def status(_):
    d = state_dir()
    loop = Loop(d)
    loop.prune()  # a park whose question is answered is not shown (nor read by koujou next) any more
    pid = lock_pid(d)
    s = read_json(d / "state.json", {})
    if pid and alive(pid):
        print(f"loop: running (pid {pid}) since {s.get('started', '?')}: {s.get('status', '')}")
    else:
        print("loop: not running" + (f" (last: {s.get('status')}, {s.get('updated')})" if s else ""))
    if s.get("epic"):
        step, detail, began = s.get("step"), s.get("detail"), s.get("step")
        n = Loop(d).ask_next(s["epic"])  # what the epic needs now: a pass moves it on (approval comes mid-pass), kj-1vg.7
        if isinstance(n, dict):
            step, detail = n.get("step"), n.get("detail")
        print(f"epic: {s['epic']}  step: {step or '?'}" + (f"  ({detail})" if detail else "")
              + (f"  [pass began at: {began}]" if pid and alive(pid) and began and began != step else ""))
    rec = read_json(d / "pass.json", {})
    if rec and alive(rec.get("pid")):
        print(f"pass: pid {rec['pid']} on {rec.get('epic')} since {rec.get('started')}")
    lines = []
    try:
        lines = [json.loads(x) for x in (d / "log").read_text().splitlines()[-5:]]
    except (OSError, ValueError):
        pass
    print("last passes:" + ("" if lines else " none"))
    for e in lines:
        print(f"  {e.get('time')}  {e.get('epic') or '-'}  {e.get('marker') or '-'}  {e.get('arg') or ''}  -> {e.get('result')}")
    passes, agents, usd = loop.today_counts()
    cap = daily_usd()
    print(f"today: {passes} passes, {agents} agents, ${usd:.2f}" + (f" of ${cap:g}" if cap else ""))
    p = loop.parked()
    print("parked:" + ("" if p else " none"))
    for k, v in p.items():
        print(f"  {k}: {v.get('why')} (since {v.get('at')})")
    print("STOP requested" if (d / "STOP").exists() else "", end="\n" if (d / "STOP").exists() else "")
    return 0


def stop(args):
    d = state_dir()
    (d / "STOP").write_text(stamp() + "\n")
    pid = lock_pid(d)
    if not (pid and alive(pid)):
        (d / "STOP").unlink(missing_ok=True)
        print("no loop is running for this project")
        return 0
    if "--now" in args:
        (d / "STOP").unlink(missing_ok=True)  # killed now, it would never honour the file: a later start must not stop at once
        os.kill(int(pid), signal.SIGTERM)
        print(f"stopping the loop now (pid {pid}); its pass is killed")
    else:
        print(f"the loop (pid {pid}) stops after its current pass; koujou loop stop --now kills the pass too")
    return 0


def show_log(args):
    n = opt(args, "-n", int, 20)
    try:
        for line in (state_dir() / "log").read_text().splitlines()[-n:]:
            print(line)
    except OSError:
        print("no passes yet")
    return 0


def migrate(d):
    """Parks once lived in the loop's own parked.json; move what is there onto the beads it names, once."""
    f = d / "parked.json"
    old = read_json(f, {})
    if not f.exists():
        return
    issues = lib.export(strict=False) if shutil.which("bd") and old else {}
    for epic, v in old.items():
        holder, v = lib.park_holder(issues, epic), v if isinstance(v, dict) else {}
        if holder and holder.get("status") != "closed":
            lib.park_write(holder["id"], {"marker": v.get("marker") or v.get("kind") or "STOP", "arg": v.get("arg") or "",
                                          "at": v.get("at") or v.get("since") or stamp(), "why": v.get("why") or ""})
    f.replace(d / "parked.json.migrated")


def main(args):
    cmds = {"start": start, "status": status, "stop": stop, "log": show_log, "ask": ask, "resume": resume, "running": running}
    if not args or args[0] not in cmds:
        sys.exit(__doc__.splitlines()[0].replace("koujou loop ", "usage: koujou loop ", 1))
    migrate(state_dir())
    return cmds[args[0]](args[1:])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
