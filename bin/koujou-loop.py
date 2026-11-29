#!/usr/bin/env python3
"""koujou loop start [--epic <id> | --queue] [--max-passes N] [--pass-hours H] [--factory <dir>] [--foreground] | status | stop [--now] | log [-n N]

The driver (docs/design/loop.md): re-runs `claude -p "/factory-run <epic> --headless"` with a fresh context, one pass at
a time, until the epic is done, parked or the loop is stopped, with all state on disk. Each cycle takes the project lock,
honours the STOP file, ends the agents a gone pass left live (outcome `lost`), asks `koujou next` what the epic needs,
runs one pass under a wall-clock timer that kills its process group, and acts on the marker the pass ends with
(skills/factory-run/marker.schema.json). A failed pass is classified first: a usage cap, overload or rate limit sleeps
and retries uncounted, a timeout the machine slept through retries uncounted, anything else retries once and then parks
that epic (never the whole loop). --factory <dir> (or KOUJOU_FACTORY) points each pass at another koujou checkout's
skills, workers and CLI instead of the installed ones in ~/.claude (a test of a factory change). State: ${KOUJOU_STATE:-~/.koujou}/loop/<project-hash>/ (lock, STOP, log, parked.json).

Test hooks (env): KOUJOU_CLAUDE (the claude command), KOUJOU_NEXT (the `koujou next` command), KOUJOU_LOOP_PASS_SECONDS
(the pass timer), KOUJOU_LOOP_RATE_SLEEP, KOUJOU_LOOP_RETRY_SLEEP, KOUJOU_LOOP_PAUSE_SECONDS (sleeps), KOUJOU_LOOP_FAKE_GAP
(seconds the wall clock runs ahead of the monotonic one during a pass, as if the machine slept), KOUJOU_LOOP_SLEEP_GAP,
KOUJOU_LOOP_DAILY_PASSES, KOUJOU_LOOP_DAILY_AGENTS (the daily caps), KOUJOU_LOOP_NO_AWAKE."""
import hashlib
import importlib.util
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
FMT = "%Y-%m-%dT%H:%M:%SZ"


def env_f(name, default):
    try:
        return float(os.environ.get(name, default))
    except ValueError:
        return float(default)


def now():
    return datetime.now(timezone.utc)


def stamp(t=None):
    return (t or now()).strftime(FMT)


def project():
    top = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True).stdout.strip()
    return pathlib.Path(top or os.getcwd()).resolve()


def state_dir():
    root = pathlib.Path(os.environ.get("KOUJOU_STATE") or pathlib.Path.home() / ".koujou")
    d = root / "loop" / hashlib.sha1(str(project()).encode()).hexdigest()[:12]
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


def has_command(sub):
    """Does bin/koujou implement `koujou <sub>`? (Sibling tasks add next, notify and allowlist.)"""
    try:
        return re.search(rf"^  {re.escape(sub)}\)", KOUJOU.read_text(), re.M) is not None
    except OSError:
        return False


def koujou(*a, **kw):
    return subprocess.run([str(KOUJOU), *a], capture_output=True, text=True, stdin=subprocess.DEVNULL, **kw)


def say(*a):
    print(f"[{stamp()}]", *a, flush=True)


class Loop:
    def __init__(self, d, epic=None, queue=False, max_passes=0, pass_seconds=7200, factory=None):
        self.d, self.epic, self.queue, self.max_passes, self.pass_seconds = d, epic, queue, max_passes, pass_seconds
        self.factory = factory
        self.passes, self.failures, self.proc, self.awake = 0, {}, None, False

    # --- lock, STOP, state -------------------------------------------------------------------------------------------
    def lock(self):
        """One loop per project. The lock is a file holding {"pid", "project"} (koujou update reads it too), put in
        place with a hard link so it never exists half written; a lock whose pid is gone is stale and recovered."""
        lk, tmp = self.d / "lock", self.d / f"lock.{os.getpid()}"
        tmp.write_text(json.dumps({"pid": os.getpid(), "project": str(project()), "started": stamp()}))
        try:
            for _ in range(2):
                try:
                    os.link(tmp, lk)
                    return True
                except FileExistsError:
                    pid = lock_pid(self.d)
                    if pid and alive(pid):
                        print(f"a loop is already running for this project (pid {pid}); see: koujou loop status")
                        return False
                    say(f"recovered a stale lock (pid {pid or '?'} is gone)")
                    lk.unlink(missing_ok=True)
            return False
        finally:
            tmp.unlink(missing_ok=True)

    def unlock(self):
        if lock_pid(self.d) == str(os.getpid()):
            (self.d / "lock").unlink(missing_ok=True)

    def stopped(self):
        return (self.d / "STOP").exists()

    def state(self, **kv):
        s = read_json(self.d / "state.json", {})
        s.update(kv, pid=os.getpid(), updated=stamp())
        write_json(self.d / "state.json", s)

    def parked(self):
        return read_json(self.d / "parked.json", {})

    def park(self, epic, why, kind, arg=""):
        p = self.parked()
        # marker, arg, at: the shape koujou next reads to say an epic is parked (kj-po8.1)
        p[epic] = {"marker": kind, "arg": arg, "at": stamp(), "why": why, "kind": kind, "since": stamp()}
        write_json(self.d / "parked.json", p)
        self.notify(f"koujou loop: {epic} parked", why)

    def unpark(self, epic):
        p = self.parked()
        if p.pop(epic, None) is not None:
            write_json(self.d / "parked.json", p)

    def log(self, **kv):
        with open(self.d / "log", "a") as f:
            f.write(json.dumps({"time": stamp(), **kv}) + "\n")

    def notify(self, title, msg):
        say(f"notify: {title}: {msg}")
        if has_command("notify"):
            koujou("notify", title, msg)
            return
        root = pathlib.Path(os.environ.get("KOUJOU_STATE") or pathlib.Path.home() / ".koujou")
        with open(root / "notifications.log", "a") as f:
            f.write(json.dumps({"time": stamp(), "title": title, "message": msg}) + "\n")

    def sleep(self, secs, why):
        """Sleep without the model, waking for STOP every second."""
        if secs > 0:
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
        spec = importlib.util.spec_from_file_location("spawned", HERE / "koujou-spawned.py")
        sp = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(sp)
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
        spec = importlib.util.spec_from_file_location("spawned", HERE / "koujou-spawned.py")
        sp = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(sp)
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
        return [str(KOUJOU), "next"] if has_command("next") else None

    def ask_next(self, *a):
        cmd = self.next_cmd()
        if not cmd:
            return None
        r = subprocess.run([*cmd, *a, "--json"], capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=120)
        try:
            return json.loads(r.stdout) if r.returncode == 0 else None
        except ValueError:
            return None

    def pick(self):
        """(epic, step) to run a pass on, or (None, why) when there is nothing to do."""
        parked = self.parked()
        if self.queue:
            q = self.ask_next("--queue")
            if q is None:
                return None, "the queue needs koujou next (koujou next --queue --json)"
            q = q.get("epics", []) if isinstance(q, dict) else q
            for e in q:
                eid, step = e.get("epic"), e.get("step")
                if not eid or step in ("done", "awaiting-approval", "blocked", "parked"):
                    continue
                p = parked.get(eid)
                if p and p.get("kind") not in ("AWAITING-APPROVAL", "BLOCKED"):
                    continue  # parked by STOP or by failing twice: the owner restarts it with --epic
                self.unpark(eid)  # an approval or a blocker parked it, and koujou next says it can go on
                return eid, e
            return None, "nothing approved is left to run"
        n = self.ask_next(self.epic)
        if n and n.get("step") == "done":
            return None, f"{self.epic} is done"
        p = parked.get(self.epic)
        if p and (p.get("kind") not in ("AWAITING-APPROVAL", "BLOCKED") or not n
                  or n.get("step") in ("awaiting-approval", "blocked", "parked")):
            return None, f"{self.epic} is parked: {p.get('why')}"
        self.unpark(self.epic)
        return self.epic, n or {"epic": self.epic, "step": "unknown (no koujou next)"}

    # --- one pass ----------------------------------------------------------------------------------------------------
    def run_pass(self, epic):
        prompt, env, fac = f"/factory-run {epic} --headless", None, self.factory
        if fac:
            prompt = (f"Read and follow {fac}/skills/factory-run/SKILL.md with arguments: {epic} --headless. Use the factory "
                      f"under test: read skills from {fac}/skills and worker definitions from {fac}/agents (not from "
                      f"~/.claude, which may hold an older install); `koujou` on the PATH is {fac}/bin/koujou.")
            env = {**os.environ, "PATH": f"{fac}/bin{os.pathsep}{os.environ.get('PATH', '')}"}
        cmd = [*shlex.split(os.environ.get("KOUJOU_CLAUDE") or "claude"), "-p", prompt,
               "--output-format", "json", "--json-schema", schema_arg(), "--permission-mode", "dontAsk"]
        wt = worktree_root()  # the task worktrees: a project allow rule never reaches them (/ is the project root there)
        cmd += ["--add-dir", wt, "--allowedTools", f"Edit(/{wt}/**)"]
        if fac:
            cmd += ["--add-dir", fac]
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
        text = out.read_text(errors="replace") + "\n" + err.read_text(errors="replace")
        return {"rc": rc, "timed_out": timed_out, "wall": wall, "mono": mono, "stdout": out.read_text(errors="replace"), "text": text}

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
        """(kind, detail, marker): kind is marker, limited, slept, or failed."""
        if r["timed_out"]:
            gap = r["wall"] - r["mono"]
            if gap > env_f("KOUJOU_LOOP_SLEEP_GAP", 120):
                return "slept", f"timed out after the machine slept ({int(gap)}s of wall clock with no monotonic time)", None
            return "failed", f"timed out after {int(r['mono'])}s; the process group was killed", None
        m, res = self.marker(r["stdout"])
        if m and not (res or {}).get("is_error"):
            return "marker", "", m
        if LIMITED.search(r["text"]):
            return "limited", " ".join(r["text"].split())[:200], None
        if res and res.get("is_error"):
            return "failed", f"error: {' '.join(str(res.get('result') or res.get('subtype')).split())[:200]}", None
        if r["rc"]:
            return "failed", f"exit {r['rc']}: {' '.join(r['text'].split())[-200:]}", None
        return "failed", "the pass ended with no marker", None

    def rate_sleep(self, text):
        if "KOUJOU_LOOP_RATE_SLEEP" in os.environ:
            return env_f("KOUJOU_LOOP_RATE_SLEEP", 900)
        m = re.search(r"\|(\d{10})\b", text)  # "Claude AI usage limit reached|<reset epoch>"
        if m:
            return min(max(int(m.group(1)) - time.time() + 60, 60), 6 * 3600)
        return 900

    def wait_for(self, w):
        kind, wid = (w or {}).get("kind"), str((w or {}).get("id") or "")
        if kind in ("ci", "deploy") and wid:
            if shutil.which("gh"):
                say(f"waiting on {kind} run {wid} (gh run watch)")
                self.state(status=f"waiting on {kind} run {wid}")
                try:
                    subprocess.run(["gh", "run", "watch", wid], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                   stderr=subprocess.DEVNULL, timeout=self.pass_seconds, cwd=str(project()))
                except subprocess.TimeoutExpired:
                    pass
            else:
                self.sleep(env_f("KOUJOU_LOOP_RETRY_SLEEP", 60), f"{kind} run {wid} (no gh to watch it)")
        elif kind == "time":
            try:
                until = datetime.fromisoformat(wid.replace("Z", "+00:00"))
                until = until if until.tzinfo else until.replace(tzinfo=timezone.utc)
                self.sleep(max(0.0, (until - now()).total_seconds()), f"until {wid}")
            except ValueError:
                say(f"WAIT time {wid!r} is not an ISO time; going on")

    # --- daily caps --------------------------------------------------------------------------------------------------
    def today_counts(self):
        day, passes = stamp()[:10], 0
        try:
            for line in (self.d / "log").read_text().splitlines():
                e = json.loads(line)
                passes += e.get("time", "")[:10] == day and e.get("counted", True)
        except (OSError, ValueError):
            pass
        agents = 0
        if shutil.which("bd"):
            r = subprocess.run(["bd", "list", "--all", "--limit", "0", "--json", "--readonly"], capture_output=True, text=True)
            try:
                for d in json.loads(r.stdout or "[]") if r.returncode == 0 else []:
                    meta = d.get("metadata") or {}
                    log = meta.get("agent_log")
                    try:
                        log = json.loads(log) if isinstance(log, str) else (log or [])
                    except ValueError:
                        log = []
                    starts = [e.get("start", "") for e in log if isinstance(e, dict)]
                    starts += [p.partition("@")[2] for p in str(meta.get("agent_live") or "").split(",") if "@" in p]
                    agents += sum(s[:10] == day for s in starts)
            except ValueError:
                pass
        return passes, agents

    def capped(self):
        passes, agents = self.today_counts()
        cp, ca = env_f("KOUJOU_LOOP_DAILY_PASSES", 40), env_f("KOUJOU_LOOP_DAILY_AGENTS", 80)
        if passes >= cp or agents >= ca:
            return f"daily cap reached: {passes} passes (cap {int(cp)}), {agents} agents (cap {int(ca)}) today"
        return None

    # --- the cycle ---------------------------------------------------------------------------------------------------
    def run(self):
        if not self.lock():
            return 1
        signal.signal(signal.SIGTERM, self.on_term)
        try:
            self.state(status="starting", started=stamp(), epic=self.epic, step=None, passes=0)
            if not os.environ.get("KOUJOU_LOOP_NO_AWAKE"):
                self.awake = "keeping this machine awake" in koujou("awake", "start").stdout
            if has_command("allowlist"):
                chk = koujou("allowlist", "check")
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
            cap = self.capped()
            if cap:
                self.notify("koujou loop: paused", cap)
                self.log(epic=self.epic, marker=None, arg=cap, duration_s=0, result="paused", counted=False)
                tomorrow = (now() + timedelta(days=1)).replace(hour=0, minute=0, second=0, microsecond=0)
                self.sleep(env_f("KOUJOU_LOOP_PAUSE_SECONDS", (tomorrow - now()).total_seconds()), cap)
                continue
            epic, nxt = self.pick()
            if not epic:
                say(nxt)
                self.state(status=f"idle: {nxt}", epic=None, step=None)
                return 0
            step = nxt.get("step") if isinstance(nxt, dict) else None
            self.state(status="pass running", epic=epic, step=step, detail=(nxt or {}).get("detail"))
            say(f"pass {self.passes + 1} on {epic} (step: {step})")
            r = self.run_pass(epic)
            self.tidy(epic)
            kind, detail, m = self.classify(r)
            base = {"epic": epic, "step": step, "duration_s": round(r["mono"], 1)}
            try:
                cost = json.loads(r["stdout"] or "{}").get("total_cost_usd")
            except (ValueError, AttributeError):
                cost = None
            if cost is not None:
                base["cost_usd"] = round(float(cost), 2)
            arch = self.d / "passes"
            arch.mkdir(exist_ok=True)
            (arch / f"{stamp().replace(':', '')}-{len(list(arch.iterdir())) + 1:04d}-{epic}.json").write_text(r["stdout"] or "")
            if kind == "limited":
                self.log(**base, marker=None, arg=detail, result="rate-limited", counted=False)
                self.sleep(self.rate_sleep(r["text"]), "usage cap, overload or rate limit")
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
                self.wait_for(m.get("wait"))
            elif mk in PARKING:
                self.log(**base, marker=mk, arg=arg, result="parked")
                self.park(epic, f"{mk} {arg}".strip(), mk, arg)
                if not self.queue:
                    return 0
            elif mk == "DONE":
                self.log(**base, marker=mk, arg=arg, result="done")
                self.notify(f"koujou loop: {epic} done", arg or "shipped")
                if not self.queue:
                    return 0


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
    top, raw = project(), "../.factory-worktrees/<repo-name>"
    try:
        m = re.search(r"Worktree root:\s*`([^`]+)`", (top / "FACTORY.md").read_text())
        raw = m.group(1) if m else raw
    except OSError:
        pass
    root = (top / os.path.expanduser(raw.replace("<repo-name>", top.name))).resolve()
    root.mkdir(parents=True, exist_ok=True)
    return str(root)


def schema_arg():
    """The marker schema for --json-schema, without its "$schema" line: claude rejects a draft 2020-12 meta-schema
    reference ("no schema with key or ref"), which failed every real pass."""
    s = json.loads(SCHEMA.read_text())
    s.pop("$schema", None)
    return json.dumps(s, separators=(",", ":"))


def _parses(s):
    try:
        json.loads(s)
        return True
    except ValueError:
        return False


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
        sys.exit("usage: koujou loop start --epic <id> | --queue [--max-passes N] [--pass-hours H] [--factory <dir>] [--foreground]")
    secs = env_f("KOUJOU_LOOP_PASS_SECONDS", opt(args, "--pass-hours", float, 2.0) * 3600)
    fac = opt(args, "--factory") or os.environ.get("KOUJOU_FACTORY")
    if fac:
        fac = str(pathlib.Path(fac).expanduser().resolve())
        if not (pathlib.Path(fac) / "skills" / "factory-run" / "SKILL.md").is_file():
            sys.exit(f"--factory {fac}: not a koujou checkout (no skills/factory-run/SKILL.md)")
    loop = Loop(d, epic=epic, queue=queue, max_passes=opt(args, "--max-passes", int, 0), pass_seconds=secs, factory=fac)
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
    pid = lock_pid(d)
    s = read_json(d / "state.json", {})
    if pid and alive(pid):
        print(f"loop: running (pid {pid}) since {s.get('started', '?')}: {s.get('status', '')}")
    else:
        print("loop: not running" + (f" (last: {s.get('status')}, {s.get('updated')})" if s else ""))
    if s.get("epic"):
        step, detail = s.get("step"), s.get("detail")
        if not (pid and alive(pid)) and has_command("next"):  # not running: what the epic needs now, not at the last pass
            r = koujou("next", s["epic"], "--json")
            try:
                n = json.loads(r.stdout)
                step, detail = n.get("step"), n.get("detail")
            except (ValueError, AttributeError):
                pass
        print(f"epic: {s['epic']}  step: {step or '?'}" + (f"  ({detail})" if detail else ""))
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
    p = read_json(d / "parked.json", {})
    print("parked:" + ("" if p else " none"))
    for k, v in p.items():
        print(f"  {k}: {v.get('why')} (since {v.get('since')})")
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


def main(args):
    cmds = {"start": start, "status": status, "stop": stop, "log": show_log}
    if not args or args[0] not in cmds:
        sys.exit(__doc__.splitlines()[0].replace("koujou loop ", "usage: koujou loop ", 1))
    return cmds[args[0]](args[1:])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
