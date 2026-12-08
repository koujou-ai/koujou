#!/bin/bash
# p2-plan-meta: factory-plan writes the plan as code reads it: `lane`, `shares` and `covers` on tasks and `criteria` on
# the epic, each a JSON string in metadata (docs/design/plan.md, phase 2). The skill shows each key written with
# --set-metadata in its shape, and the plan scenario's expectations ask for them. That scenario needs an agent (tier 2),
# so here its expectations judge a plan made by hand: whole, then with each key missing, one rule short, or wrong.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
SKILL="$TESTS_DIR/../skills/factory-plan/SKILL.md"; S="$TESTS_DIR/scenarios/plan-covers-design"

echo "  the skill"
shown() { # shown <key>: the skill's `bd update <bead> --set-metadata <key>='<json>'`, on the bead and in the shape the plan gives that key
  python3 - "$SKILL" "$1" <<'PY'
import json, re, sys
key = sys.argv[2]
rx = re.compile(r"bd update <([^>]+)> --set-metadata " + key + r"='([^']+)'")   # not `lane=direct`, the Direct marker
found = [(line, m) for line in open(sys.argv[1]) for m in [rx.search(line)] if m]
assert found, f"the skill has no bd update <bead> --set-metadata {key}='<json>'"
line, (bead, value) = found[0][0], (found[0][1].group(1), json.loads(found[0][1].group(2)))
assert isinstance(value, list) and value, value
strings = lambda v: all(isinstance(x, str) and x for x in v)
if key == "lane":   # path globs from the repository's top, matched as fnmatch does, so a directory is written dir/*
    assert "task" in bead and strings(value) and any("*" in g for g in value), (bead, value)
    assert not any(g.startswith(("/", "./", "~")) or ".." in g.split("/") or g.endswith("/") for g in value), value
    assert "fnmatch" in line and "repository's top" in line and "dir/*" in line, line
elif key == "shares":
    assert "task" in bead and strings(value), (bead, value)
elif key == "covers":
    assert "qa" in bead.lower() and strings(value), (bead, value)
else:
    assert "epic" in bead and all(isinstance(c, dict) and set(c) == {"text", "task"} and strings(c.values()) for c in value), (bead, value)
PY
}
check "p2-plan-meta: the skill shows a task's lane written with --set-metadata: a JSON list of path globs from the repository's top, matched as fnmatch does, a directory as dir/*" shown lane
check "p2-plan-meta: the skill shows a task's shares written with --set-metadata: a JSON list of task ids" shown shares
check "p2-plan-meta: the skill shows the qa task's covers written with --set-metadata: a JSON list of task ids" shown covers
check "p2-plan-meta: the skill shows the epic's criteria written with --set-metadata: a JSON list of {text, task}" shown criteria
# A pass's tasks and a backlog issue brought up to standard are not made from a graph: they come to the lane through what every task has.
check "p2-plan-meta: where the skill says what a task's lane is, it says the lane is stored as well, and where" grep -qE '^- \*\*design\*\* .*the lane: .*stored.*Create and verify' "$SKILL"

echo "  the scenario's expectations, on a plan made by hand"
command -v bd >/dev/null 2>&1 || { echo "  skip  bd (beads) is not installed: the scenario's expectations were not run"; finish; exit; }
todo_repo "$WORK/s" >/dev/null || fail "fixture repo"
# The plan is made as the skill makes one: the graph in one call, then the four keys written with the ids it gave.
C1="A todo can be marked done and deleted through the API"; C2="A client can list only open or only done todos"
cat > "$WORK/plan.json" <<J
{"nodes": [
  {"key": "epic", "title": "Finish and tidy a to-do list", "type": "epic", "description": "Serves R1 to R4.\n\n## Success Criteria\n- $C1\n- $C2"},
  {"key": "store", "title": "Store: setDone and remove", "type": "task", "parent_key": "epic"},
  {"key": "patch", "title": "PATCH /todos/<id>", "type": "task", "parent_key": "epic"},
  {"key": "delete", "title": "DELETE /todos/<id>", "type": "task", "parent_key": "epic"},
  {"key": "list", "title": "GET /todos: the done filter", "type": "task", "parent_key": "epic"},
  {"key": "qa", "title": "Acceptance suite", "type": "task", "parent_key": "epic", "labels": ["qa"]}],
 "edges": [{"from_key": "patch", "to_key": "store", "type": "blocks"}, {"from_key": "delete", "to_key": "patch", "type": "blocks"}]}
J
bd create --graph "$WORK/plan.json" --json > "$WORK/ids.json" 2>/dev/null || fail "the plan's graph"
bead() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["ids"][sys.argv[2]])' "$WORK/ids.json" "$1"; }   # bead <key>: the id of the bead made for that node
E=$(bead epic); ST=$(bead store); PA=$(bead patch); DE=$(bead delete); LI=$(bead list); QA=$(bead qa)
list() { local out="" x; for x in "$@"; do out="$out${out:+, }\"$x\""; done; printf '[%s]' "$out"; }   # list <item>...: a JSON list of strings
crit() { printf '[{"text": "%s", "task": "%s"}, {"text": "%s", "task": "%s"}]' "$C1" "$1" "$C2" "$2"; }   # crit <task> <task>: both success criteria, each with its owner
# Three tasks own src/server.js. DELETE waits for PATCH; the list task waits for neither and shares the file with both.
# One of two listing the other is all code asks: PATCH lists the list task, and the list task lists DELETE.
bd update "$ST" --set-metadata lane='["src/store.js", "test/store*.test.js"]' >/dev/null
bd update "$PA" --set-metadata lane='["src/server.js", "test/server*.test.js"]' --set-metadata shares="$(list "$LI")" >/dev/null
bd update "$DE" --set-metadata lane='["src/server.js", "test/server*.test.js"]' >/dev/null
bd update "$LI" --set-metadata lane='["src/server.js", "test/list*.test.js"]' --set-metadata shares="$(list "$DE")" >/dev/null
bd update "$QA" --set-metadata lane='["test/acceptance/*"]' --set-metadata covers="$(list "$ST" "$PA" "$DE" "$LI")" >/dev/null
bd update "$E" --set-metadata criteria="$(crit "$DE" "$LI")" >/dev/null
judge() { # judge <name>: the scenario's expectations for the four keys, on the plan as it stands; what they print goes to $WORK/<name>.out
  KOUJOU_CHECK='^(lane|shares|covers|criteria): ' bash "$S/expect.sh" "$WORK/s" /dev/null > "$WORK/$1.out" 2>&1; }
says() { # says <name> <ok|FAIL> <how a check's name starts>...: that run printed each of these lines
  local out="$WORK/$1.out"; shift
  while [ $# -ge 2 ]; do grep -q "^    $1  *$2" "$out" || return 1; shift 2; done; }
judge whole
check "p2-plan-meta: the scenario's expectations pass a plan that carries the four keys" says whole ok "lane: " ok "shares: " ok "covers: " ok "criteria: the epic stores" ok "criteria: every line"

echo "  … with each key missing"
bd update "$ST" --unset-metadata lane >/dev/null; bd update "$PA" --unset-metadata shares >/dev/null; bd update "$LI" --unset-metadata shares >/dev/null
bd update "$QA" --unset-metadata covers >/dev/null; bd update "$E" --unset-metadata criteria >/dev/null
judge missing
check "p2-plan-meta: a task with no lane fails the lane expectation" says missing FAIL "lane: "
check "p2-plan-meta: two lanes on one file with neither a dependency nor shares fail the shares expectation" says missing FAIL "shares: "
check "p2-plan-meta: a qa task that does not say what it covers fails the covers expectation" says missing FAIL "covers: "
check "p2-plan-meta: an epic with no criteria fails both criteria expectations" says missing FAIL "criteria: the epic stores" FAIL "criteria: every line"

echo "  … with a dependency in place of shares, and each other key one rule short"
bd update "$ST" --set-metadata lane='["src/store.js", "docs/"]' >/dev/null
bd dep add "$LI" "$DE" >/dev/null   # the list task waits for DELETE, and through it for PATCH
bd update "$QA" --set-metadata covers='[]' >/dev/null
bd update "$E" --set-metadata criteria="[{\"text\": \"$C1\", \"task\": \"$DE\"}]" >/dev/null
judge short
check "p2-plan-meta: a lane that names a bare directory, which matches no file, fails the lane expectation" says short FAIL "lane: "
check "p2-plan-meta: two lanes on one file pass the shares expectation when one task waits for the other, also through a third" says short ok "shares: "
check "p2-plan-meta: covers that list nothing fail the covers expectation" says short FAIL "covers: "
check "p2-plan-meta: a success criterion left out of criteria fails the second criteria expectation, and only that one" says short ok "criteria: the epic stores" FAIL "criteria: every line"

echo "  … with a lane that is not a JSON list, a file in two lanes through a glob, and the plan's keys where ids belong"
bd update "$ST" --set-metadata lane='src/store.js' >/dev/null
bd update "$QA" --set-metadata lane='["test/acceptance/*", "test/list.test.js"]' --set-metadata covers='["store", "patch", "delete", "list"]' >/dev/null   # the list task's lane holds test/list*.test.js
bd update "$E" --set-metadata criteria="$(crit "$DE" list)" >/dev/null
judge wrong
check "p2-plan-meta: a lane that is not a JSON list fails the lane expectation" says wrong FAIL "lane: "
check "p2-plan-meta: a file not yet in the repository, which one lane names and another's glob matches, fails the shares expectation" says wrong FAIL "shares: "
check "p2-plan-meta: covers that hold the plan's keys, not ids, fail the covers expectation" says wrong FAIL "covers: "
check "p2-plan-meta: a criterion whose task is no task of the epic fails the first criteria expectation, and only that one" says wrong FAIL "criteria: the epic stores" ok "criteria: every line"

finish
