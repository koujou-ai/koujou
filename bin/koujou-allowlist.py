#!/usr/bin/env python3
"""The project's permissions allow-list, for runs without a person to answer prompts (`koujou loop`).

  koujou-allowlist.py write   add the factory's allow-list to .claude/settings.json (merged into one that exists)
  koujou-allowlist.py check   exit 0 when the settings parse and have an allow-list, 1 with the reason

Headless Claude Code ignores a settings file it cannot parse, without a word, and `--permission-mode dontAsk` then
denies every tool the allow-list would have allowed: a typo stops a whole pass. So `check` runs before the first
pass. Nothing here ever bypasses permissions. Standard library only."""
import json
import re
import sys
from pathlib import Path

SETTINGS = Path(".claude/settings.json")
LOCAL = Path(".claude/settings.local.json")
# What a factory run needs: its tools, the tracker, git and GitHub, its own command, file edits in the repo and in
# the task worktrees (default root ../.factory-worktrees), and read-only shell commands.
BASE = [
    "Read", "Glob", "Grep", "Agent", "Task", "SendMessage", "Skill", "TodoWrite",
    "Edit(/**)", "Write(/**)",  # the task worktrees are allowed by the loop driver, by absolute path (--allowedTools)
    "Bash(git *)", "Bash(gh *)", "Bash(bd *)", "Bash(koujou *)",
    "Bash(ls *)", "Bash(cat *)", "Bash(head *)", "Bash(tail *)", "Bash(wc *)", "Bash(grep *)", "Bash(find *)",
    "Bash(mkdir *)", "Bash(date *)", "Bash(timeout *)", "Bash(ps *)",
    "Bash(env *)", "Bash(curl *)", "Bash(sleep *)", "Bash(kill *)", "Bash(lsof *)", "Bash(cd *)", "Bash(pwd)", "Bash(diff *)",
]


def profile_commands(path=Path("FACTORY.md")):
    """Allow rules for the profile's gate and test commands: each simple command of a `## Commands` row named Gate,
    Test, Lint, Typecheck, Build or Worktree setup (a placeholder `<...>` is skipped)."""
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
                # the program itself (npm, node, pytest…): reviewers and validators run it in other forms in worktrees
    return rules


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


def check():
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
    print(f"ok    {SETTINGS}: {len(allow)} allow rules")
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
    if cmd not in ("write", "check"):
        print("usage: koujou allowlist check")
        sys.exit(2)
    sys.exit(write() if cmd == "write" else check())
