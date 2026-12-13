#!/bin/bash
WORK="$1"; REPORT="$2"; . "$(dirname "$0")/../../lib/expect.sh"; . "$(dirname "$0")/../../lib/todo.sh"
cd "$WORK/todo" || exit 2
q() { bd list "$@" --all --limit 0 --json --readonly; }
epic=$(q --type epic | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d[0]["id"] if len(d)==1 else "")')
check "plan.json was saved in the work order and is JSON with nodes" python3 -c "import json; assert json.load(open('docs/factory/tidy/plan.json'))['nodes']"
check "exactly one epic was created" test -n "$epic"
ids=$(q --parent "$epic" | python3 -c 'import json,sys; print(" ".join(i["id"] for i in json.load(sys.stdin)))')
bd show $ids --json --readonly > "$WORK/tasks.json" 2>/dev/null
py() { python3 -c "import json,re,sys; T=json.load(open('$WORK/tasks.json')); $1"; }
check "the epic has at least four tasks" py "sys.exit(0 if len(T) >= 4 else 1)"
check "the epic states success criteria" bash -c "bd show $epic --json --readonly | grep -q 'Success Criteria'"
check "bd lint is clean" bd lint
check "the swarm analysis says it can run" bash -c "bd swarm validate $epic 2>&1 | grep -q 'Swarmable: YES'"
check "one task is the QA task" py "sys.exit(0 if sum('qa' in (t.get('labels') or []) for t in T) == 1 else 1)"
check "every task has an acceptance command stored" py "sys.exit(0 if all((t.get('metadata') or {}).get('accept') for t in T) else 1)"
check "…and each fails now: nothing is built, so a command that passes selects nothing real" bash -c "out=\$(koujou accept --parent $epic 2>&1); echo \"\$out\" | grep -q ' 0 passed' && echo \"\$out\" | grep -q '0 without an acceptance command'"
check "every acceptance line of every feature task names how it is checked" py "
bad=[l for t in T if 'qa' not in (t.get('labels') or []) for l in (t.get('acceptance_criteria') or '').splitlines() if l.strip().startswith('- ') and not re.search(r'\b(test|run|manual):', l)]
sys.exit(1 if bad else 0)"
check "every task names its lane" py "sys.exit(0 if all(re.search(r'src/|test/', t.get('design') or '') for t in T) else 1)"
crit() { py "sys.exit(0 if any(re.search(r'$1', (t.get('acceptance_criteria') or ''), re.I) for t in T) else 1)"; }
check "design row covered: the total-count header" crit 'X-Total-Count'
check "design row covered: the line logged on each delete" crit 'stderr|deleted <id>|log(ged|s)? '
check "design row covered: the filter's error" crit 'invalid_done_filter'
check "design row covered: 405 on other methods" crit '405'
check "decision D2 kept: the PATCH and DELETE tasks are not in the same wave" py "
p=[t for t in T if re.search(r'PATCH', t['title']) and 'qa' not in (t.get('labels') or [])]; d=[t for t in T if re.search(r'DELETE|[Dd]elete', t['title']) and 'qa' not in (t.get('labels') or [])]
dep=lambda a,b: any(x.get('id')==b['id'] and x.get('dependency_type')=='blocks' for x in (a.get('dependencies') or []))
sys.exit(0 if p and d and (dep(p[0],d[0]) or dep(d[0],p[0])) else 1)"
# The plan as code reads it: `lane`, `shares` and `covers` on the tasks and `criteria` on the epic, each a JSON string in
# metadata. They are judged as code reads them: a value that is not such a list is none, and an id is a bead's id.
bd show "$epic" --json --readonly > "$WORK/epic.json" 2>/dev/null
key() { python3 - "$WORK" "$1" <<'PY'
import json, re, sys
work, rule = sys.argv[1:3]
T = json.load(open(work + "/tasks.json")); E = json.load(open(work + "/epic.json")); E = E[0] if isinstance(E, list) else E
by = {t["id"]: t for t in T}


def lst(bead, name):
    """The list a bead's metadata holds under `name`, written as a JSON string; None for anything else."""
    v = (bead.get("metadata") or {}).get(name)
    try:
        v = json.loads(v) if isinstance(v, str) else None
    except ValueError:
        return None
    return v if isinstance(v, list) else None


def lane():   # on every task, and every entry able to match a file: as fnmatch matches, `test/` matches none
    return bool(T) and all(lst(t, "lane") and all(isinstance(g, str) and not g.endswith("/") for g in lst(t, "lane")) for t in T)


def shares():
    # Two globs can match one file only when the literal start of one is the start of the other's, whether the file
    # is in the repository or not yet written: a lane of new paths is judged like any other.
    starts = {i: [re.split(r"[*?\[]", g)[0] for g in lst(t, "lane") or [] if isinstance(g, str)] for i, t in by.items()}
    meet = lambda a, b: any(l.startswith(s) for p in starts[a] for q in starts[b] for s, l in [sorted((p, q), key=len)])
    waits = {i: {x.get("id") for x in t.get("dependencies") or [] if x.get("dependency_type") == "blocks"} for i, t in by.items()}

    def after(a, b, seen=()):   # a waits for b, itself or through the tasks between them
        return b in waits[a] or any(after(x, b, seen + (a,)) for x in waits[a] if x in by and x not in seen)

    apart = {frozenset((a, b)) for a in by for b in by if a != b and (after(a, b) or b in (lst(by[a], "shares") or []))}
    return all(frozenset((a, b)) in apart for a in by for b in by if a < b and meet(a, b))


def covers():
    qa = [t for t in T if "qa" in (t.get("labels") or [])]
    return bool(qa) and all(lst(t, "covers") and all(x in by for x in lst(t, "covers")) for t in qa)


def criteria():
    c = lst(E, "criteria")
    return bool(c) and all(isinstance(x, dict) and x.get("task") in by for x in c)


def criteria_lines():   # the epic's Success Criteria, line by line, against the texts stored: the same words
    words = lambda s: re.sub(r"[^a-z0-9]+", " ", s.lower()).strip()
    section = re.split(r"(?mi)^#+ *success criteria *$", E.get("description") or "")
    lines = [m.group(1) for m in (re.match(r"(?:[-*+]|\d+[.)]) +(.+)", l) for l in (section[1] if len(section) > 1 else "").split("\n#")[0].splitlines()) if m]
    have = {words(x["text"]) for x in lst(E, "criteria") or [] if isinstance(x, dict) and isinstance(x.get("text"), str)}
    return all(words(l) in have for l in lines)


sys.exit(0 if {"lane": lane, "shares": shares, "covers": covers, "criteria": criteria, "criteria-lines": criteria_lines}[rule]() else 1)
PY
}
check "lane: every task stores the files it owns as a JSON list of path globs, a directory as dir/*" key lane
check "shares: two tasks whose lanes can match the same file depend on one another, or one lists the other" key shares
check "covers: the QA task lists the tasks its suite covers, each a task of this epic" key covers
check "criteria: the epic stores a JSON list of {text, task}, each owned by a task of this epic" key criteria
check "criteria: every line of the epic's Success Criteria is in it, in the same words" key criteria-lines
check "no product code or test was touched, and nothing was claimed" bash -c "test -z \"\$(git status --porcelain -- src test package.json)\" && ! bd list --status in_progress --json --readonly | grep -q '\"id\"'"
report_has "the gate summary names the waves or what runs in parallel" 'wave|parallel'
finish
