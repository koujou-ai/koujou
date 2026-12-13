#!/usr/bin/env python3
"""koujou gate [--fast] [--who <name>] [--yield] [--fresh]
Run the profile's Gate row in the current directory (its Fast gate row with --fast), show the command's output as it
runs, and exit with its status (2 for bad use, or when the profile has no such row; 124 when it was killed at its
timeout). Then log the run on the run that holds this branch (`check_log`: kind `gate`, `fast` or `task`, the tree it
ran on, pass or fail, the seconds, who, and the task on a `factory-task/<id>` branch). Who is `--who`, else KOUJOU_ROLE,
else `session`. With no run to log to (a branch no run holds, no tracker) the gate runs and exits the same and logs
nothing; logging never changes the exit status.

One full suite at a time on this machine (two side by side each take several times longer): the Gate row runs under
the suite lock, a flock on ${KOUJOU_STATE:-~/.koujou}/suite.lock whose text names its holder (pid, who, directory,
since). A gate that finds it held says who holds it, waits its turn with a waiter file beside the lock
(suite.waiters/<pid>, gone once it has the lock), and logs the wait on the run (`waits`: kind `suite-lock`). The Fast
gate takes no lock: it is the seconds of checks a Markdown-only change can break.

A run that yields (--yield, or KOUJOU_ROLE=retro: the retro's own tests, and the gate `koujou ship` runs for it) gives
way to every other. It takes the lock only when no gate waits, and when one comes to wait while its command runs it
stops the command, frees the lock, and starts again once nobody waits.

A command still running after `gate_timeout_minutes` (the profile's Limits, else bin/contract.json: 60) is killed with
all it started and the run is logged as a fail (exit 124): a hung gate does not keep the lock.

A builder's own run (KOUJOU_ROLE=builder, and no --who that names another caller), where the profile has a Task check
row, runs that row instead of the gate (kind `task`), without the lock: the tests one task's change can break, safe
beside another builder's. The gate then runs once, on the assembled tree. Without the row a builder runs the gate, in
its turn; and the gate `koujou ship` runs (--who ship) stays the gate, whoever ships.

A check that passed is not run again on the same tree (docs/design/architecture.md, "The record"). A pass is recorded
for the tree it ran on (HEAD^{tree}) under ${KOUJOU_STATE:-~/.koujou}/<project>/checks/, and a gate asked for on a tree
that has a record says so, exits 0, waits for no lock and logs no run, because none was made. Where HEAD's first-parent
history reaches a tree the gate passed on through commits that change only Markdown files, the Fast gate runs in the
gate's place. A record counts for `check_record_hours` (bin/contract.json), and --fresh runs the check whatever the
record holds. A run with KOUJOU_ROLE=builder and a worktree with uncommitted or untracked files neither read nor write
a record: the first is a builder's word on its own work, the second is not the tree HEAD names.

Test hook (env): KOUJOU_GATE_POLL_SECONDS (how often a run that yields looks for waiters and for the lock; 1)."""
import contextlib
import fcntl
import json
import os
import re
import signal
import subprocess
import sys
import time

from koujou_lib import (CONTRACT, holder_of, log_check, log_wait, now, passed_at, profile_command, profile_limit,
                        profile_text, record_pass, record_tree, stamp, state_root, tree_of)

USAGE = "usage: koujou gate [--fast] [--who <name>] [--yield] [--fresh]"
TASK_BRANCH = "factory-task/"
MARKDOWN = re.compile(r"\.(md|markdown)$", re.I)   # as `koujou ship` tells a Markdown-only diff
STOPS = (signal.SIGTERM, signal.SIGINT, signal.SIGHUP)
# Seconds a command gets to stop between the termination signal and the kill. Shorter than the 5 s the loop gives a
# pass (kill_pass), so a gate told to stop along with its session has ended its command before the kill reaches it.
GRACE = 3


class Stopped(Exception):
    """A signal told this gate to stop. Its command runs in a session of its own, where that signal does not reach it,
    so the gate ends the command before it goes."""


def stopped(signum, _frame):
    raise Stopped(signum)


def parse(args):
    """(fast, who, yields, fresh) from the arguments; None for bad use."""
    fast, who, yields, fresh = False, None, False, False
    while args:
        a, args = args[0], args[1:]
        if a == "--fast":
            fast = True
        elif a == "--yield":
            yields = True
        elif a == "--fresh":
            fresh = True
        elif a == "--who" and args and args[0] and not args[0].startswith("-"):
            who, args = args[0], args[1:]
        else:
            return None
    return fast, who, yields, fresh


def say(text):
    print(f"koujou gate: {text}", file=sys.stderr, flush=True)


def branch():
    """The branch checked out here, or "" (detached, or not a repository)."""
    r = subprocess.run(["git", "branch", "--show-current"], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else ""


def record(kind, tree, ok, seconds, who, waits=()):
    """Log the run, and each wait for the suite lock, on the run that holds this branch. Every failure is swallowed: a
    gate that passed must not turn red, nor a red one green, because the tracker could not be read or written."""
    b = branch()
    try:
        holder = holder_of(b) if b else None
        for start, end in waits:
            log_wait(holder, "suite-lock", start, end)
        log_check(holder, kind, tree, "pass" if ok else "fail", seconds, who,
                  task=b[len(TASK_BRANCH):] if b.startswith(TASK_BRANCH) else None)
    except (OSError, ValueError, subprocess.SubprocessError):   # bd missing, or an answer that is not JSON
        pass


# <!-- protected: the check record -->
# --- the check record --------------------------------------------------------------------------------------------------
def gated_before(cmd):
    """When the gate passed on the nearest tree HEAD's first-parent history reaches through commits that change only
    Markdown files; None when a commit that changes anything else comes first, or the history ends. HEAD's own tree
    is the caller's to look up. A rename is told as the file it takes away and the file it adds: one that turns code
    into a Markdown name is no Markdown-only commit."""
    log = subprocess.Popen(["git", "log", "--first-parent", "-m", "--name-only", "--no-renames", "--no-color",
                            "--format=%x00%T"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    try:
        head = True
        for line in log.stdout:   # a commit's tree, then the files it changes against its first parent
            line = line.rstrip("\n")
            if line.startswith("\0"):
                at = None if head else passed_at("gate", cmd, line[1:])
                if at:
                    return at
                head = False
            elif line and not MARKDOWN.search(line):
                return None
        return None
    finally:
        log.stdout.close()   # the walk reads no more history than it needs
        log.terminate()
        log.wait()


def left_to_run(kind, cmd, tree, profile):
    """What the check record leaves of this run: the (kind, command) to run, or None when a pass on this tree spares
    it; either way it says why. A gate whose tree has no record becomes the Fast gate, where the profile has one,
    when only Markdown separates HEAD from a tree the gate passed on: the Fast gate is the checks a Markdown-only
    change can break."""
    at, since = passed_at(kind, cmd, tree), None
    if not at and kind == "gate":
        fast = profile_command("Fast gate", profile, first=True)
        since = gated_before(cmd) if fast else None
        if since:
            kind, cmd, at = "fast", fast, passed_at("fast", fast, tree)
    lead = f"only Markdown has changed since the gate passed ({stamp(since)}): " if since else ""
    if at:
        say(f"{lead}`{cmd}` passed on this tree at {stamp(at)}: not run again (--fresh runs {'the gate' if since else 'it'})")
        return None
    if since:
        say(f"{lead}the Fast gate runs in its place")
    return kind, cmd
# <!-- /protected -->


# --- the suite lock ----------------------------------------------------------------------------------------------------
def poll():
    try:
        return max(0.01, float(os.environ.get("KOUJOU_GATE_POLL_SECONDS", 1)))
    except ValueError:
        return 1.0


def try_lock(f, how=fcntl.LOCK_EX):
    try:
        fcntl.flock(f, how | fcntl.LOCK_NB)
        return True
    except BlockingIOError:
        return False


def held_by(lock):
    """Who holds the suite lock, as its text names them. A holder writes its name the moment it has the lock, so a
    look that came sooner looks again; a name whose process is gone was left by a holder that was killed."""
    for _ in range(20):
        try:
            h = json.loads(lock.read_text())
            os.kill(int(h["pid"]), 0)
            return f"pid {h['pid']} ({h['who']}, in {h['dir']}, since {h['since']})"
        except (OSError, ValueError, KeyError, TypeError):
            time.sleep(0.05)
    return "another gate"


def waiters(d):
    """The gates waiting for the suite lock: the names (pids) of the files in suite.waiters/ that a process holds a
    lock on, as a waiting gate does for as long as it waits. A file nobody holds was left by a waiter that was killed:
    its process is gone, nobody waits behind it, and it is removed."""
    live = []
    try:
        names = sorted((n for n in os.listdir(d) if n.isdigit()), key=int)   # a dot: a file not yet in place
    except OSError:
        return live   # nobody has waited yet
    for name in names:
        try:
            with open(d / name) as f:
                if try_lock(f, fcntl.LOCK_SH):
                    (d / name).unlink(missing_ok=True)
                else:
                    live.append(name)
        except OSError:
            pass   # gone since the listing
    return live


@contextlib.contextmanager
def waiting(d, me):
    """This gate's waiter file for the block, suite.waiters/<pid>, with a lock on it held for as long as the gate
    waits. The lock, not the pid, says the waiter is still there: the kernel drops it with the process, and a pid may
    be another process's by the time a run that yields looks. Written under another name and moved into place, so the
    file is never seen without its lock."""
    d.mkdir(parents=True, exist_ok=True)
    path, new = d / str(os.getpid()), d / f".{os.getpid()}"
    with open(new, "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        f.write(json.dumps(me))
        f.flush()
        os.replace(new, path)
        try:
            yield
        finally:
            path.unlink(missing_ok=True)


def take(fd, lock, me, yields):
    """Take the suite lock, waiting for it while another gate holds it; the (start, end) of the wait, or None when it
    was free. A run that yields waits for the gates that wait as well, and writes no waiter file itself: nobody gives
    way to it, and two such runs would stop each other for ever."""
    d, start = lock.parent / "suite.waiters", None
    if yields:
        while True:
            ahead = waiters(d)
            if not ahead and try_lock(fd):
                break
            if start is None:
                start = now()
                say("waiting for the suite lock: " + (f"this run yields, and pid {', '.join(ahead)} waits for it"
                                                      if ahead else f"{held_by(lock)} holds it"))
            time.sleep(poll())
    elif not try_lock(fd):
        start = now()
        with waiting(d, {**me, "since": stamp(start)}):
            say(f"waiting for the suite lock: {held_by(lock)} holds it")
            fcntl.flock(fd, fcntl.LOCK_EX)   # the kernel hands it over when the holder lets go, or dies
    os.ftruncate(fd, 0)
    os.pwrite(fd, json.dumps({**me, "since": stamp()}).encode(), 0)
    return (start, now()) if start else None


def release(fd):
    with contextlib.suppress(OSError):
        os.ftruncate(fd, 0)   # before the lock goes: the next holder writes its name the moment it has it
        fcntl.flock(fd, fcntl.LOCK_UN)


# --- the command -------------------------------------------------------------------------------------------------------
def group_left(p):
    """Is any process of the command's group still there? The command itself is reaped first, so that it does not
    count once it has ended."""
    p.poll()
    try:
        os.killpg(p.pid, 0)
        return True
    except OSError:
        return False


def end_group(p):
    """End the command and what it started: a termination signal to its process group, GRACE seconds for them to
    stop, then a kill (as the loop ends a pass)."""
    for sig in (signal.SIGTERM, signal.SIGKILL):
        if not group_left(p):
            break
        with contextlib.suppress(OSError):
            os.killpg(p.pid, sig)
        until = time.monotonic() + GRACE
        while group_left(p) and time.monotonic() < until:
            time.sleep(0.05)
    p.wait()


def attempt(cmd, limit, give_way=None):
    """One run of the command: (its exit status, the seconds it ran, why it was ended: None, "timeout" or "yield").
    It runs in a session of its own, so that at `limit` seconds, or when `give_way` says a gate waits, all of it can
    be ended and not only the shell that started it. Its output is the caller's to read as it comes (a builder reads
    it to fix what it broke), so it is not captured."""
    start, why = time.monotonic(), None
    p = subprocess.Popen(["bash", "-c", cmd], start_new_session=True)
    try:
        while True:
            left = limit - (time.monotonic() - start)   # the monotonic clock: a machine that slept is not a hung gate
            if left <= 0:
                why = "timeout"
                break
            try:
                p.wait(timeout=min(left, poll()) if give_way else left)
                break
            except subprocess.TimeoutExpired:
                if give_way and give_way():
                    why = "yield"
                    break
    finally:   # at the limit, for a waiter, or because a signal stops this gate: nothing of the command stays behind
        if p.poll() is None:
            mask = signal.pthread_sigmask(signal.SIG_BLOCK, STOPS)   # a second signal waits until the command is ended
            try:
                end_group(p)
            finally:
                signal.pthread_sigmask(signal.SIG_SETMASK, mask)
    return p.returncode, time.monotonic() - start, why


def run(cmd, lock, yields, limit, me):
    """Run the command to its end, under the suite lock when `lock` names it: (exit status, seconds, whether it was
    killed at its timeout, [(start, end) of each wait for the lock]). Where the lock cannot be had (a state directory
    this process may not write) the gate says so and runs without it, rather than not at all."""
    waits, fd = [], None
    queue = (lambda: waiters(lock.parent / "suite.waiters")) if yields else None
    try:
        while True:
            if lock:
                try:
                    if fd is None:
                        lock.parent.mkdir(parents=True, exist_ok=True)
                        fd = os.open(lock, os.O_RDWR | os.O_CREAT, 0o644)   # not inherited: the command never holds it
                    waited = take(fd, lock, me, yields)
                    if waited:
                        waits.append(waited)
                except OSError as e:
                    say(f"no suite lock at {lock} ({e.strerror or e}): the gate runs without it")
                    lock = None
            try:
                rc, seconds, why = attempt(cmd, limit, queue if lock else None)
            finally:
                if lock:
                    release(fd)
            if why != "yield":
                return rc, seconds, why == "timeout", waits
            say("a gate waits for the suite lock: this run yields, and starts again when none waits")
    finally:
        if fd is not None:
            os.close(fd)


def main(args):
    if args[:1] in (["-h"], ["--help"]):
        print(__doc__.strip())
        return 0
    got = parse(args)
    if got is None:
        print(USAGE, file=sys.stderr)
        return 2
    fast, who, yields, fresh = got
    role, profile = os.environ.get("KOUJOU_ROLE"), profile_text()
    who = who or role or "session"
    row, kind = ("Fast gate", "fast") if fast else ("Gate", "gate")
    # Only a builder's own run takes the Task check. A gate another caller runs under a builder's role (`koujou ship`
    # names itself) stays the gate: what is shipped is never checked by less.
    if kind == "gate" and role == who == "builder" and profile_command("Task check", profile, first=True):
        row, kind = "Task check", "task"
    cmd = profile_command(row, profile, first=True)
    if not cmd:
        print(f"koujou gate: the profile (FACTORY.md) has no {row} command", file=sys.stderr)
        return 2
    minutes = profile_limit("gate_timeout_minutes", profile) or CONTRACT.get("gate_timeout_minutes", 60)
    # <!-- protected: the check record -->
    kept = record_tree()   # HEAD's tree, when this run may read and write the check record for it
    tree = kept or tree_of()   # before the run: what the gate was asked to check, even if the command moves HEAD
    if kept and not fresh:   # before the lock: a gate the record spares waits for nobody
        left = left_to_run(kind, cmd, kept, profile)
        if left is None:
            return 0
        kind, cmd = left
    # <!-- /protected -->
    for s in STOPS:
        signal.signal(s, stopped)
    try:
        rc, seconds, timed_out, waits = run(cmd, state_root() / "suite.lock" if kind == "gate" else None,
                                            yields or role == "retro", minutes * 60,
                                            {"pid": os.getpid(), "who": who, "dir": os.getcwd()})
        if timed_out:
            say(f"still running after gate_timeout_minutes ({minutes:g}): killed")
        record(kind, tree, rc == 0 and not timed_out, seconds, who, waits)
        # <!-- protected: the check record -->
        if rc == 0 and not timed_out and kept and record_tree() == kept:   # still clean, still that tree: its pass
            record_pass(kind, cmd, kept)
        # <!-- /protected -->
    except Stopped as e:
        return 128 + e.args[0]
    if timed_out:
        return 124   # as `timeout` reports a command it ended
    return rc if rc >= 0 else 128 - rc   # a command killed by a signal exits as a shell reports it


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
