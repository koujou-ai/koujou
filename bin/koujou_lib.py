"""What the koujou-*.py helpers share: the tracker (bd), times, the project profile (FACTORY.md), the contract with the
board, and where koujou keeps its own state. Each helper runs as `python3 bin/koujou-<name>.py`, so `import koujou_lib`
finds this file beside it. Standard library only."""
import importlib.util
import json
import os
import pathlib
import re
import subprocess
import sys
from datetime import datetime, timezone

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


def profile_command(row, text=None):
    """The command in a row of the profile's Commands table (`| Fast gate | \\`npm run lint\\` |`), as `koujou ship`
    reads it: the first `code` that has a space, else the first `code`. None for a missing row, a cell that starts
    with "none", or a template placeholder nobody filled in (`<optional: …>`)."""
    m = re.search(rf"^\| {re.escape(row)} \|([^\n]*)", profile_text() if text is None else text, re.M)
    if not m or re.match(r"\s*none\b", m.group(1), re.I):
        return None
    codes = re.findall(r"`([^`]+)`", m.group(1))
    cmd = next((c for c in codes if " " in c), codes[0] if codes else None)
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
