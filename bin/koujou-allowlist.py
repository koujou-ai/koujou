#!/usr/bin/env python3
"""The project's permissions allow-list, for runs without a person to answer prompts (`koujou loop`).

  koujou-allowlist.py write   add the factory's allow-list to .claude/settings.json (merged into one that exists)
  koujou-allowlist.py check   exit 0 when the settings parse and have an allow-list, 1 with the reason
  koujou-allowlist.py trust   print how to trust the workspace when Claude Code has not (init); always exit 0

Headless Claude Code ignores a settings file it cannot parse, without a word, and `--permission-mode dontAsk` then
denies every tool the allow-list would have allowed: a typo stops a whole pass. So `check` runs before the first
pass. A workspace Claude Code has not trusted loses its allow-list too ("Ignoring N permissions.allow entries"), so
`check` also reads the trust flag from ~/.claude.json ($CLAUDE_CONFIG_DIR/.claude.json when that is set). Nothing
here ever bypasses permissions. Standard library only."""
import json
import os
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import koujou_lib as lib  # noqa: E402

SETTINGS = Path(".claude/settings.json")
LOCAL = Path(".claude/settings.local.json")
# The tool a session calls a saved workflow with (the wave at the build step, the panel at validate, the plan review).
# `write` puts it in the project's allow-list; a project set up before the wave has none, so the loop also gives it to
# every pass on its command line (headless), the way it gives every rule a settings file may lack.
WAVE = "Workflow"
# What a factory run needs: its tools, the tracker, git and GitHub, its own command, file edits in the repo and in
# the task worktrees (default root ../.factory-worktrees), and read-only shell commands.
BASE = [
    "Read", "Glob", "Grep", "Agent", "Task", "SendMessage", "Skill", "TodoWrite", WAVE,
    "Edit(/**)", "Write(/**)",  # the task worktrees are allowed by the loop driver, by absolute path (--allowedTools)
    "Bash(git *)", "Bash(gh *)", "Bash(bd *)", "Bash(koujou *)",
    "Bash(ls *)", "Bash(cat *)", "Bash(head *)", "Bash(tail *)", "Bash(wc *)", "Bash(grep *)", "Bash(find *)",
    "Bash(mkdir *)", "Bash(date *)", "Bash(timeout *)", "Bash(ps *)",
    "Bash(env *)", "Bash(curl *)", "Bash(sleep *)", "Bash(kill *)", "Bash(lsof *)", "Bash(cd *)", "Bash(pwd)", "Bash(diff *)",
]


def profile_commands(path=None):
    """Allow rules for the profile's gate and test commands: each simple command of a `## Commands` row named Gate,
    Test, Lint, Typecheck, Build or Worktree setup (a placeholder `<...>` is skipped). The profile is found as every
    helper finds it (a nested code repository reads the workspace's), not only in the current directory."""
    path = path or lib.profile_file() or Path("FACTORY.md")
    try:
        text = path.read_text()
    except OSError:
        return []
    rules = []
    for m in re.finditer(r"^\| *(Gate|Test[^|]*|Lint|Typecheck|Build|Worktree setup|Acceptance[^|]*) *\| *`([^`]+)`", text, re.M):
        cmd = m.group(2)
        if "<" in cmd:
            continue
        for part in re.split(r"&&|\|\||;|\|", cmd):
            part = part.strip()
            if part and not part.startswith("cd "):
                words = [w for w in part.split() if "=" not in w]  # PORT=3000 npm start → npm start
                rules += [f"Bash({part})", f"Bash({part} *)"] + ([f"Bash({words[0]} *)"] if words else [])
                if words and words[0] in ("npm", "npx", "yarn", "pnpm"):
                    rules.append("Bash(node *)")  # the project's own runtime: one test file, a script of the final check
                # the program itself (npm, node, pytest…): reviewers and validators run it in other forms in worktrees
    return rules


def headless(project):
    """(directories, allow rules) a headless pass gets on its command line, beyond the project's settings file (kj-2c4):
    the profile's commands as they read now (init wrote the settings before factory-setup filled the profile in, so a
    reviewer's test runs were refused), and, when the profile lives outside the project (a code repository nested in a
    workspace repository), that workspace's FACTORY.md, AGENTS.md and Docs map places: a project rule never reaches
    them, so closing docs, the report and the retro stayed in a scratch folder. Every pass gets the Workflow tool
    here too: any step may call a saved workflow, and a pass goes on from the step it starts at."""
    dirs, rules = [], profile_commands() + [WAVE]
    f = lib.profile_file()
    home = f.parent.resolve() if f else None
    if home and home != Path(project).resolve():
        dirs.append(str(home))
        rules += [f"Edit(/{home}/FACTORY.md)", f"Edit(/{home}/AGENTS.md)"]
        for loc in lib.profile_docs(f.read_text(errors="replace")):
            folder = loc.endswith("/") or "." not in loc.rsplit("/", 1)[-1]
            rules.append(f"Edit(/{home}/{loc.rstrip('/')}/**)" if folder else f"Edit(/{home}/{loc})")
    return dirs, list(dict.fromkeys(rules))


def load(path):
    """(settings, error)"""
    try:
        text = path.read_text()
    except OSError:
        return None, f"no {path}"
    try:
        s = json.loads(text)
    except ValueError as e:
        return None, f"{path} does not parse: {e}"
    if not isinstance(s, dict):
        return None, f"{path} is not a JSON object"
    return s, None


def untrusted():
    """None when Claude Code has accepted the trust dialog for this repository, else how to fix it."""
    r = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    top = r.stdout.strip() if r.returncode == 0 else os.getcwd()
    cfg = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home()) / ".claude.json"
    try:
        projects = json.loads(cfg.read_text()).get("projects") or {}
    except (OSError, ValueError, AttributeError):
        projects = {}
    for key in dict.fromkeys((top, os.path.realpath(top))):
        p = projects.get(key) if isinstance(projects, dict) else None
        if isinstance(p, dict) and p.get("hasTrustDialogAccepted") is True:
            return None
    return (f"Claude Code has not trusted {top}, so headless runs ignore its allow-list: open Claude Code there once "
            f"and accept the trust prompt, or set projects[\"{top}\"].hasTrustDialogAccepted to true in {cfg}")


def check(headless=False):
    """The settings file parses and holds an allow-list, and Claude Code trusts the workspace. With `headless` (what
    `koujou loop` asks before its first pass) trust is noted, not required: a pass is given this file with --settings,
    and Claude Code counts rules given that way whether or not it trusts the workspace. A real run showed both halves:
    the same file was ignored where it was only found in an untrusted project, and counted where it was passed."""
    s, err = load(SETTINGS)
    if err:
        return fail(err + " (run: koujou init)")
    if LOCAL.exists():
        _, lerr = load(LOCAL)
        if lerr:
            return fail(lerr)
    perms = s.get("permissions")
    allow = perms.get("allow") if isinstance(perms, dict) else None
    if not isinstance(allow, list) or not allow:
        return fail(f"{SETTINGS} has no permissions allow-list (run: koujou init)")
    if not all(isinstance(r, str) and r.strip() for r in allow):
        return fail(f"{SETTINGS}: every allow rule must be a non-empty string")
    if perms.get("defaultMode") == "bypassPermissions" or s.get("defaultMode") == "bypassPermissions":
        return fail(f"{SETTINGS} bypasses permissions; the factory never runs that way")
    why = untrusted()
    if why and not headless:
        return fail(why)
    print(f"ok    {SETTINGS}: {len(allow)} allow rules")
    if why:
        print(f"  note  {why.split(', so ')[0]}: a loop pass is given this file with --settings, so its rules count; "
              "a session you open here has them only once you accept the trust prompt")
    return 0


def write():
    rules = BASE + profile_commands()
    if SETTINGS.exists():
        s, err = load(SETTINGS)
        if err:
            print(f"  skip  allow-list: {err}; left as it is, fix it and run koujou init again")
            return 0
    else:
        s = {}
    perms = s.setdefault("permissions", {})
    if not isinstance(perms, dict) or not isinstance(perms.get("allow", []), list):
        print(f"  skip  allow-list: permissions in {SETTINGS} is not the usual shape; left as it is")
        return 0
    allow = perms.setdefault("allow", [])
    had = len(allow)
    added = [r for r in dict.fromkeys(rules) if r not in allow]
    allow += added
    if added:
        SETTINGS.parent.mkdir(exist_ok=True)
        SETTINGS.write_text(json.dumps(s, indent=2) + "\n")
    if not had:
        print(f"  new   {SETTINGS} permissions allow-list ({len(added)} rules for factory runs)")
    elif added:
        print(f"  new   {SETTINGS} allow-list: kept your {had} rules, added {len(added)} the factory needs")
    else:
        print(f"  ok    {SETTINGS} allow-list (kept as it is)")
    return 0


def fail(reason):
    print(f"FAIL  {reason}")
    return 1


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "trust":
        why = untrusted()
        print(f"  note  {why}" if why else "  ok    Claude Code trusts this workspace")
        sys.exit(0)
    if cmd not in ("write", "check") or sys.argv[2:] not in ([], ["--headless"]) or (cmd == "write" and sys.argv[2:]):
        print("usage: koujou allowlist check [--headless]")
        sys.exit(2)
    sys.exit(write() if cmd == "write" else check(headless="--headless" in sys.argv[2:]))
