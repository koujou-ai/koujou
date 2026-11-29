#!/usr/bin/env python3
"""sections.py <test script> <regex>: print the script with only the sections a filtered run needs.

A section starts at a line `echo "  <name>"` in column 0; the lines before the first one (the setup) always run, and a
closing `finish` line is kept. A section is kept when one of its `check "<name>"` lines matches the regex (the same
test expect.sh's check() applies), and so is every section a kept one leans on:
  - one that defines a variable, function or $WORK path the kept section uses before defining it itself;
  - the section before, when the kept one starts working before it changes directory (it runs where that one ended).
The analysis is a shell reading, not a parser, so it errs towards keeping more; the test script re-runs every section
when a filtered run fails, so a section missed here costs time, never a false FAIL. Standard library only."""
import re
import sys

HEAD = re.compile(r'^echo "  ')
CHECK = re.compile(r'^\s*check "((?:[^"\\]|\\.)*)"', re.M)
ASSIGN = re.compile(r'(?:^|[\s;&|(])(?:export\s+|local\s+)?([A-Za-z_][A-Za-z0-9_]*)=')
FUNC = re.compile(r'(?:^|[\s;&|(])([A-Za-z_][A-Za-z0-9_]*)\(\)\s*\{')
LOOPVAR = re.compile(r'\b(?:for|read(?:\s+-\w+)*)\s+([A-Za-z_][A-Za-z0-9_]*)')
SHELL = {"PATH", "HOME", "PWD", "SECONDS", "RANDOM", "BASH_SOURCE", "TESTS_DIR", "WORK"}  # set by bash or the setup
UNSET = re.compile(r'\bunset\s+((?:[A-Za-z_][A-Za-z0-9_]*\s*)+)')
USE = re.compile(r'\$\{?([A-Za-z_][A-Za-z0-9_]*)')
CALL = re.compile(r'(?:^|[;&|(`]|\bthen|\bdo|\$\()\s*([A-Za-z_][A-Za-z0-9_]*)', re.M)  # a word in command position
EXPORT = re.compile(r'\bexport\s+([A-Za-z_][A-Za-z0-9_]*)')
PATH = re.compile(r'\$\{?WORK\}?/([A-Za-z0-9_.-]+)')
CD = re.compile(r'(?:^|[;&|]\s*)(?:cd|todo_repo)\s')
BARE = re.compile(r'^(?:export\s+|unset\s+)?[A-Za-z_][A-Za-z0-9_]*(?:=(?:"[^"]*"|[^\s"]*))?$')


def view(lines, exported=()):
    """The lines as this shell sees them: what is in single quotes or a quoted here-document runs in another process
    (bash -c '...', a script written to a file), so only the exported variables it names are left of it; an unquoted
    here-document keeps only its variables; comments go. Returns (lines, here-document line numbers)."""
    out, inside, state, heredoc = [], set(), "", None
    keep = lambda text, every: " ".join("$" + n for n in USE.findall(text) if every or n in exported)
    for i, line in enumerate(lines):
        if heredoc:
            inside.add(i)
            if line.strip() == heredoc[0]:
                heredoc = None
                out.append("\n")
            else:
                out.append(keep(line, not heredoc[1]) + "\n")
            continue
        res, k, quoted, pending = [], 0, "", None
        while k < len(line):
            c = line[k]
            if state == "'":
                if c == "'":
                    state = ""
                    res.append(keep(quoted, False) + " ")
                    quoted = ""
                else:
                    quoted += c
            elif c == "\\" and k + 1 < len(line):
                res.append(line[k:k + 2])
                k += 1
            elif state == '"':
                state = "" if c == '"' else state
                res.append(c)
            elif c == "'":
                state = "'"
            elif c == '"':
                state = '"'
                res.append(c)
            elif c == "#" and (k == 0 or line[k - 1] in " \t;"):
                break
            elif line.startswith("<<", k) and not line.startswith("<<<", k):
                m = re.match(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1", line[k:])
                if m:
                    pending = (m.group(2), bool(m.group(1)))
                    res.append(" ")
                    k += m.end()
                    continue
                res.append(c)
            else:
                res.append(c)
            k += 1
        if state == "'":
            res.append(keep(quoted, False))
        out.append("".join(res).rstrip("\n") + "\n")
        heredoc = pending or heredoc
    return out, inside


def split(lines):
    _, inside = view(lines)
    starts = [i for i, line in enumerate(lines) if HEAD.match(line) and i not in inside]  # here-document lines are data
    if not starts:
        return lines, [], []
    head, body = lines[:starts[0]], []
    for k, s in enumerate(starts):
        body.append(lines[s:starts[k + 1] if k + 1 < len(starts) else len(lines)])
    tail = []
    while body[-1] and body[-1][-1].strip() in ("", "finish"):
        tail.insert(0, body[-1].pop())
    return head, body, tail


def defines(text):
    """{name: first offset} for variables and functions the text sets (or unsets)."""
    out = {}
    for m in ASSIGN.finditer(text):
        out.setdefault(m.group(1), m.start(1))
    for m in FUNC.finditer(text):
        out.setdefault(m.group(1), m.start(1))
    for m in LOOPVAR.finditer(text):
        out.setdefault(m.group(1), m.start(1))
    for m in UNSET.finditer(text):
        for n in m.group(1).split():
            out.setdefault(n, m.start(1))
    return out


def owns_cwd(code):
    """Does the section (its code view, name line left out) change directory before it runs anything that depends on
    where it is?"""
    for line in code:
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        if CD.search(s):
            return True
        if all(BARE.match(p.strip()) for p in s.split(";") if p.strip()) or re.match(r'^[A-Za-z_][A-Za-z0-9_]*\(\)\s*\{.*\}\s*;?\s*$', s):
            continue  # assignments and one-line function definitions run nowhere in particular
        return False
    return True


def plan(lines, pattern):
    head, body, tail = split(lines)
    rx = re.compile(pattern)
    raw = ["".join(s[1:]) for s in body]  # the echo line is the section's name, not code
    exported = {m.group(1) for t in [*head, *raw] for m in EXPORT.finditer(t)}
    codes = [view(s[1:], exported)[0] for s in body]
    texts = ["".join(c) for c in codes]
    defs = [defines(t) for t in texts]
    paths = [{m.group(1) for m in PATH.finditer(t)} for t in texts]
    funcs = {m.group(1) for t in texts for m in FUNC.finditer(t)}
    keep = {i for i, t in enumerate(raw) if any(rx.search(n) for n in CHECK.findall(t))}
    todo = sorted(keep)
    while todo:
        i = todo.pop()
        need = set()
        if i > 0 and not owns_cwd(codes[i]):
            need.add(i - 1)
        t = texts[i]
        used = {m.group(1): m.start() for m in USE.finditer(t)}
        for m in CALL.finditer(t):
            if m.group(1) in funcs:
                used.setdefault(m.group(1), m.start(1))
        for n, at in used.items():
            if n in SHELL or n in defs[i] and defs[i][n] <= at:
                continue  # set here before it is used
            for j in range(i - 1, -1, -1):
                if n in defs[j]:
                    need.add(j)
                    break
        for p in paths[i]:
            for j in range(i):
                if p in paths[j]:
                    need.add(j)
                    break
        for j in need - keep:
            keep.add(j)
            todo.append(j)
    out = head + [line for i, s in enumerate(body) if i in keep for line in s] + tail
    return out, len(keep), len(body)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__.splitlines()[0])
    with open(sys.argv[1]) as f:
        src = f.readlines()
    out, kept, total = plan(src, sys.argv[2])
    sys.stdout.write("".join(out))
    sys.stderr.write(f"  KOUJOU_CHECK: running {kept} of {total} sections\n")
