"""What the koujou-*.py helpers share: the tracker (bd), times, the project profile (FACTORY.md), the contract with the
board, where koujou keeps its own state, and the record of the checks that passed. Each helper runs as
`python3 bin/koujou-<name>.py`, so `import koujou_lib` finds this file beside it. Standard library only."""
import contextlib
import fcntl
import functools
import hashlib
import importlib.util
import json
import os
import pathlib
import re
import subprocess
import sys
from datetime import datetime, timedelta, timezone

HERE = pathlib.Path(__file__).resolve().parent
# What koujou and the board (koujou-ui) must agree on; each repository's tests hold its copy equal to the other's.
CONTRACT = json.loads((HERE / "contract.json").read_text())
FMT = "%Y-%m-%dT%H:%M:%SZ"


def load(name):
    """A sibling helper as a module: load("spawned") is bin/koujou-spawned.py (a hyphen cannot be imported)."""
    spec = importlib.util.spec_from_file_location(f"koujou_{name}", HERE / f"koujou-{name}.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


# --- the tracker -----------------------------------------------------------------------------------------------------
def bd(*a, strict=True):
    """A read from beads, as JSON. A failed call ends the command with bd's own words, or returns [] when not strict."""
    out = subprocess.run(["bd", *a, "--json", "--readonly"], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    if out.returncode != 0:
        if strict:
            sys.exit(out.stderr.strip() or "bd failed")
        return []
    try:
        return json.loads(out.stdout or "[]") or []
    except ValueError:
        if strict:
            raise
        return []


def bd_write(*a):
    """A write to beads; the caller reads the result (returncode, stderr)."""
    return subprocess.run(["bd", *a], capture_output=True, text=True, stdin=subprocess.DEVNULL)


def export(strict=True):
    """Every issue, closed ones too, by id: one `bd export`, the cheapest way to read a whole project."""
    out = subprocess.run(["bd", "export", "--all", "--readonly"], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    if out.returncode != 0:
        if strict:
            sys.exit(out.stderr.strip() or "bd export failed")
        return {}
    issues = {}
    for line in out.stdout.splitlines():
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if isinstance(d, dict) and d.get("_type", "issue") == "issue" and d.get("id"):
            issues[d["id"]] = d
    return issues


def labels(d):
    return set((d or {}).get("labels") or [])


def meta(d):
    """An issue's metadata as a dict, whatever shape beads gave it."""
    m = (d or {}).get("metadata") or {}
    if isinstance(m, str):
        try:
            m = json.loads(m)
        except ValueError:
            m = {}
    return m if isinstance(m, dict) else {}


def covered(d):
    """The task that covers this issue (metadata `covered_by`), or "". factory-plan groups small issues into one task; a
    covered issue is then part of that task, not work of its own: it is not built, has no acceptance command and lands
    when its task lands (kj-pcx)."""
    return str(meta(d).get("covered_by") or "")


def num(v, default=0):
    try:
        return int(float(v))
    except (TypeError, ValueError):
        return default


# --- times -----------------------------------------------------------------------------------------------------------
def now():
    return datetime.now(timezone.utc)


def stamp(t=None):
    return (t or now()).strftime(FMT)


def ts(v):
    """A time beads or koujou wrote (ISO, with Z or an offset), in UTC when it names no zone; None when it is not one."""
    try:
        t = datetime.fromisoformat(str(v).replace("Z", "+00:00"))
    except (TypeError, ValueError):
        return None
    return t if t.tzinfo else t.replace(tzinfo=timezone.utc)


# --- the project and its profile -------------------------------------------------------------------------------------
def top(path=None):
    """The repository's top directory, from here or from `path`; None outside a repository."""
    out = subprocess.run(["git", *(["-C", str(path)] if path else []), "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    return out.stdout.strip() or None if out.returncode == 0 else None


def main_worktree(path=None):
    """The repository's main checkout (a task or epic worktree's profile and tracker live there when its own has none)."""
    out = subprocess.run(["git", *(["-C", str(path)] if path else []), "worktree", "list", "--porcelain"], capture_output=True, text=True)
    first = out.stdout.splitlines()[0] if out.returncode == 0 and out.stdout else ""
    return first[len("worktree "):] if first.startswith("worktree ") else None


def tree_of(path=None):
    """The tree of HEAD, here or at `path`: what a check ran on, so two runs on the same content can be told apart from
    two runs on the same commit name. None outside a repository (or before its first commit)."""
    out = subprocess.run(["git", *(["-C", str(path)] if path else []), "rev-parse", "HEAD^{tree}"], capture_output=True, text=True)
    return out.stdout.strip() or None if out.returncode == 0 else None


def profile_file(*tops):
    """The path of FACTORY.md, wherever the command runs: this checkout's, else the main checkout's, else the nearest
    one above the main checkout (a code repository nested in the workspace repository that holds the profile, as
    `koujou ship` finds it), or the first of the directories given. None when there is none."""
    here = (top(), main_worktree())
    for t in tops or here:
        if t and (pathlib.Path(t) / "FACTORY.md").is_file():
            return pathlib.Path(t) / "FACTORY.md"
    if tops:
        return None
    start = here[1] or here[0]
    if not start:
        return pathlib.Path("FACTORY.md") if pathlib.Path("FACTORY.md").is_file() else None
    for d in pathlib.Path(start).resolve().parents:
        if (d / "FACTORY.md").is_file():
            return d / "FACTORY.md"
    return None


def profile_text(*tops):
    """FACTORY.md's text, found as profile_file finds it; "" when there is none. A helper that read ./FACTORY.md found
    no profile from a subdirectory and silently fell back to its defaults."""
    f = profile_file(*tops)
    try:
        return f.read_text(errors="replace") if f else ""
    except OSError:
        return ""


def profile_limit(name, text=None):
    """A number from the profile's Limits (`max_agent_runs: 30`), or None."""
    m = re.search(rf"`?{re.escape(name)}`?\s*:\s*(\d+(?:\.\d+)?)", profile_text() if text is None else text)
    return float(m.group(1)) if m else None


def profile_base(*tops, default="main"):
    """The base branch the profile names (`- Base branch: \\`main\\``), else `default`."""
    m = re.search(r"^- Base branch:\s*`([^`]+)`", profile_text(*tops), re.M)
    return m.group(1) if m else default


def profile_command(row, text=None, first=False):
    """The command in a row of the profile's Commands table (`| Fast gate | \\`npm run lint\\` |`), as `koujou ship`
    reads it: the first `code` that has a space, else the first `code`. With `first`, the first `code` whatever it
    holds, as ship reads the Gate row: a gate is often one word (`tests/run.sh`), and the row may go on to name another
    command. None for a missing row, a cell that starts with "none", or a template placeholder nobody filled in
    (`<optional: …>`)."""
    m = re.search(rf"^\| {re.escape(row)} \|([^\n]*)", profile_text() if text is None else text, re.M)
    if not m or re.match(r"\s*none\b", m.group(1), re.I):
        return None
    codes = re.findall(r"`([^`]+)`", m.group(1))
    cmd = codes[0] if first and codes else next((c for c in codes if " " in c), codes[0] if codes else None)
    return None if not cmd or cmd.startswith("<") else cmd


def profile_worktree_root(default="../.factory-worktrees/<repo-name>"):
    m = re.search(r"Worktree root:\s*`([^`]+)`", profile_text())
    return m.group(1) if m else default


def worktree_root_path():
    """The profile's worktree root as an absolute path, from the repository's main checkout (not made if missing)."""
    main = pathlib.Path(main_worktree() or top() or os.getcwd()).resolve()
    return (main / os.path.expanduser(profile_worktree_root().replace("<repo-name>", main.name))).resolve()


def profile_docs(text=None):
    """The places the profile's `## Docs map` names, relative to the profile: a directory as `docs/factory/` (what
    precedes a `<placeholder>`), a file as itself. Skips `none`, absolute paths and anything that climbs out (`..`)."""
    text = profile_text() if text is None else text
    m = re.search(r"^## Docs map\s*$(.*?)(?=^## |\Z)", text, re.M | re.S)
    out = []
    for loc in re.findall(r"^\|[^|]*\|[^`|]*`([^`]+)`", m.group(1) if m else "", re.M):
        loc = loc.split("<", 1)[0].strip()
        if "<" in loc or not loc or loc.startswith(("/", "~")) or ".." in loc.split("/") or loc.lower() == "none":
            continue
        if loc not in out:
            out.append(loc)
    return out


# --- parks: an epic the loop stopped working on until the owner answers ------------------------------------------------
PARKED, RUN = CONTRACT["labels"]["parked"], CONTRACT["labels"]["run"]
PARK_KEY = CONTRACT["park"]["metadata"]


def park_holder(issues, sel):
    """The bead that carries a run's own state: the epic, or for a pass (`factory:pass-<n>`) its run record."""
    if str(sel).startswith("factory:pass-"):
        return next((d for d in issues.values() if sel in labels(d) and RUN in labels(d)), None)
    return issues.get(sel)


def holder_of(ref, issues=None):
    """The id of the bead that carries a run's own state, for a branch name or a bead id: `factory/<epic>` and an epic
    id are the epic; `factory/pass-<n>` is that pass's run record; `factory-task/<id>` and a task id are the task's run
    (its pass's run record when it carries a `factory:pass-<n>` label, else the epic above it); `direct/<id>` and a
    Direct bead are that bead. None when there is none. Reads the project once (`bd export`) unless `issues` is given."""
    ref = str(ref or "").removeprefix("refs/heads/")
    if not ref:
        return None
    issues = export(strict=False) if issues is None else issues
    if ref.startswith("factory/pass-"):
        d = park_holder(issues, "factory:" + ref[len("factory/"):])
        return d["id"] if d else None
    for prefix in ("factory/", "factory-task/", "direct/"):
        if ref.startswith(prefix):
            ref = ref[len(prefix):]
            break
    d = issues.get(ref)
    if d is None:
        return None
    if d.get("issue_type") == "epic" or "factory:direct" in labels(d) or str(meta(d).get("lane") or "").lower() == "direct":
        return d["id"]
    pass_label = next((l for l in sorted(labels(d)) if l.startswith("factory:pass-")), None)
    if pass_label:
        run = park_holder(issues, pass_label)
        return run["id"] if run else None
    seen = {d["id"]}   # a task's run is the nearest epic above it; the walk ends on a loop in the tracker's links
    while True:
        up = next((x.get("depends_on_id") for x in d.get("dependencies") or [] if x.get("type") == "parent-child"), None) or d.get("parent")
        if not up or up in seen or up not in issues:
            return None
        d = issues[up]
        if d.get("issue_type") == "epic":
            return d["id"]
        seen.add(up)


def parks(issues):
    """{epic id or pass label: {marker, arg, at, why, bead}} for every open run the loop has parked. A park is the
    label factory:parked and the metadata `parked` on the run's holder, so koujou next, the loop, koujou status and the
    board read one record; it once lived in a file beside the loop's lock, which only the loop and koujou next saw."""
    out = {}
    for d in issues.values():
        if PARKED not in labels(d) or d.get("status") == "closed":
            continue
        v = meta(d).get(PARK_KEY)
        if isinstance(v, str):
            try:
                v = json.loads(v)
            except ValueError:
                v = {"why": v}
        v = v if isinstance(v, dict) else {}
        sel = next((l for l in sorted(labels(d)) if l.startswith("factory:pass-")), d["id"]) if RUN in labels(d) else d["id"]
        out[sel] = {**v, "bead": d["id"]}
    return out


def park_write(bead, entry):
    return bd_write("update", bead, "--add-label", PARKED, "--set-metadata", f"{PARK_KEY}={json.dumps(entry)}")


def park_clear(bead):
    return bd_write("update", bead, "--remove-label", PARKED, "--unset-metadata", PARK_KEY)


# --- koujou's own state ----------------------------------------------------------------------------------------------
def state_root():
    """Where koujou keeps what is this machine's and not the project's: the project list, a loop's lock, log and passes."""
    return pathlib.Path(os.environ.get("KOUJOU_STATE") or pathlib.Path.home() / ".koujou")


def config():
    """The owner's settings for this machine: ${KOUJOU_STATE:-~/.koujou}/config.json, {} when there is none."""
    try:
        got = json.loads((state_root() / "config.json").read_text())
    except (OSError, ValueError):
        return {}
    return got if isinstance(got, dict) else {}


def project_key():
    """A short name for this project that every worktree of it shares: a hash of the main checkout's path, as the loop
    names its own directory from the project's, so a task's worktree and its epic's find the same files."""
    main = pathlib.Path(main_worktree() or top() or os.getcwd()).resolve()
    return hashlib.sha1(str(main).encode()).hexdigest()[:12]


def project_state():
    """This project's own files on this machine (check records, from phase 1), under the state root; made if missing."""
    d = state_root() / project_key()
    d.mkdir(parents=True, exist_ok=True)
    return d


def record_lock():
    """The file the record's writers lock: one per tracker, not per repository. Two code repositories can share one
    tracker (one nested in the workspace repository that holds .beads, which koujou finds through BEADS_DIR), and a
    lock per repository would let the loop in one and `koujou land` in the other append to one bead's list at once.
    Named after BEADS_DIR when it is set, else the main checkout's .beads, hashed as project_key hashes a project."""
    beads = os.environ.get("BEADS_DIR") or pathlib.Path(main_worktree() or top() or os.getcwd()) / ".beads"
    key = hashlib.sha1(str(pathlib.Path(beads).expanduser().resolve()).encode()).hexdigest()[:12]
    return state_root() / "trackers" / f"{key}.lock"


@contextlib.contextmanager
def flock(path):
    """Hold an exclusive lock on `path` (its directory made) for the block, waiting until it is free. The kernel frees
    it when the holder dies, so no stale lock is ever left to clear."""
    path = pathlib.Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "a") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(f, fcntl.LOCK_UN)


# <!-- protected: the check record -->
# --- the check record: a check that passed on a tree is not run again on that tree -----------------------------------
CHECK_RECORD_HOURS = CONTRACT["check_record_hours"]   # how long a pass spares the check; shared with the board


def record_tree(path=None):
    """The tree a run here (or at `path`) may read and write check records for: HEAD's tree, or None when it may use
    none. A builder's run (KOUJOU_ROLE=builder) uses none: what a builder found on its own work spares nobody else
    the check. Nor does a worktree with uncommitted or untracked unignored files, whose content HEAD's tree does not
    name, nor a directory that is no repository."""
    if os.environ.get("KOUJOU_ROLE") == "builder":
        return None
    tree = tree_of(path)
    if not tree:
        return None
    # --untracked-files: said here, so a git set to show none (status.showUntrackedFiles) hides no file from this
    out = subprocess.run(["git", *(["-C", str(path)] if path else []), "status", "--porcelain", "--untracked-files=normal"],
                         capture_output=True, text=True)
    return tree if out.returncode == 0 and not out.stdout.strip() else None


@functools.lru_cache(maxsize=None)
def _checks(here, state):
    """The project's check records, for the directory and the state root a command runs with. Found once: naming the
    project costs a git call, and a walk through a branch's history asks about one tree after another."""
    return project_state() / "checks"


def check_file(kind, command, tree, task=None):
    """Where the record of one check is kept: $KOUJOU_STATE/<project>/checks/<hash of kind, command, tree>. A check
    that is a task's own (its acceptance command, its red run) is hashed with the task as well: two tasks may carry
    the same command, and each has passed only when its own tests ran."""
    key = hashlib.sha1("\0".join((kind, command, tree, task or "")).encode()).hexdigest()
    return _checks(os.getcwd(), str(state_root())) / key


def passed_at(kind, command, tree, task=None):
    """When this check passed on this tree, where the record holds a pass younger than the contract's
    `check_record_hours`; else None. A record that cannot be read is no record, and the check runs."""
    try:
        at = ts(json.loads(check_file(kind, command, tree, task).read_text()).get("at"))
    except (OSError, ValueError, AttributeError):
        return None
    return at if at and now() - at < timedelta(hours=CHECK_RECORD_HOURS) else None


def record_pass(kind, command, tree, task=None):
    """Record that this check has just passed on this tree. Only a pass is ever recorded, and the caller passes the
    tree record_tree gave it. The file is written whole or not at all, so a reader never finds half a record, and
    the records too old to count are removed on the way. True when written; never raises: a record that cannot be
    written must not fail the command whose check passed."""
    try:
        f = check_file(kind, command, tree, task)
        f.parent.mkdir(parents=True, exist_ok=True)
        tmp = f.with_name(f"{f.name}.{os.getpid()}.tmp")
        tmp.write_text(json.dumps({"at": stamp(), "kind": kind, "command": command, "tree": tree, "task": task}))
        os.replace(tmp, f)
    except OSError:
        return False
    old = now().timestamp() - timedelta(hours=CHECK_RECORD_HOURS).total_seconds()
    with contextlib.suppress(OSError):
        for stale in list(f.parent.iterdir()):   # by the file's own time: a record past the limit is never read again
            with contextlib.suppress(OSError):   # another writer removed it first, or it is no file: on to the next
                if stale.stat().st_mtime < old:
                    stale.unlink()
    return True
# <!-- /protected -->


# --- the record: lists on a run's holder (check_log, waits, asks, deferred) ------------------------------------------
def append_list(bead, key, entry, keep=500):
    """Append `entry` to the list in the bead's metadata `key` (a JSON string; anything else counts as empty) and keep
    the newest `keep`. Read and write happen under one lock for the tracker, so writers side by side lose no entry.
    True when the write succeeded; never raises on a tracker failure: a record that cannot be written must not fail the
    command that was recording."""
    try:
        with flock(record_lock()):
            got = bd("show", str(bead), strict=False)
            d = got[0] if isinstance(got, list) and got else got if isinstance(got, dict) else {}
            if not isinstance(d, dict) or not d.get("id"):
                return False
            try:
                items = json.loads(meta(d).get(key))
            except (TypeError, ValueError):
                items = []
            items = (items if isinstance(items, list) else []) + [entry]
            return bd_write("update", str(bead), "--set-metadata", f"{key}={json.dumps(items[-keep:])}").returncode == 0
    except (OSError, ValueError):
        return False


def _record(holder, key, entry):
    if holder is None:
        return False
    return append_list(holder, key, {k: v for k, v in entry.items() if v is not None})


def _time(t):
    return stamp(t) if isinstance(t, datetime) else t


def log_check(holder, kind, tree, result, seconds, who, task=None):
    """A check run (kind gate, fast, accept or red; result pass or fail) onto the run's `check_log`. No-op for no run."""
    return _record(holder, "check_log", {"at": stamp(), "kind": kind, "tree": tree, "result": result,
                                         "seconds": None if seconds is None else round(float(seconds), 1), "who": who, "task": task})


def log_wait(holder, kind, start, end, id=None):
    """A time the run stood waiting (on CI, a deploy, a provider, a lock, the owner) onto its `waits`."""
    return _record(holder, "waits", {"kind": kind, "start": _time(start), "end": _time(end), "id": id})


def log_ask(holder, clause, marker, arg):
    """An ask of the owner (clause approval, R13a to R13e, control or none) onto the run's `asks`."""
    return _record(holder, "asks", {"at": stamp(), "clause": clause, "marker": marker, "arg": arg})
