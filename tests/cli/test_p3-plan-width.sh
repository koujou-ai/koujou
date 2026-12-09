#!/bin/bash
# p3-plan-width: the planner cuts for elapsed time, and a plan is reviewed by fresh agents before its owner approves it.
# The skill's rules are prose, so they are read. The workflow (workflows/koujou-plan-review.js) is run under the Node
# stand-in for Claude Code's Workflow tool (tests/lib/workflow.mjs), its agents played by
# tests/lib/players/plan-review/general-purpose.sh: a reviewer per question, a checker per fail, no model.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
SKILL="$TESTS_DIR/../skills/factory-plan/SKILL.md"; WF="$TESTS_DIR/../workflows/koujou-plan-review.js"
STANDIN="$TESTS_DIR/lib/workflow.mjs"; PLAYERS="$TESTS_DIR/lib/players/plan-review"

echo "  the plan skill"
rule() { grep -Eq -- "$1" "$SKILL"; }   # rule <extended regex>: a line of the skill says it
check "p3-plan-width: the plan skill sizes a task as one lane that one builder builds and proves alone in about twenty to thirty minutes" rule 'one lane that one builder can build and prove alone in about twenty to thirty minutes'
check "p3-plan-width: the plan skill has a first task lay every seam the others share, so the rest fan out" rule 'first task lays every seam the others share.*so the rest fan out'
check "p3-plan-width: the plan skill keeps a dependency only where code calls code that does not exist yet" rule 'an edge only where code calls code that does not exist yet'
check "p3-plan-width: the plan skill never cuts a lane into a chain, and makes one task of two that would change one function" bash -c 'grep -q "lane is never cut into a chain" "$0" && grep -q "same function, the same block or the same contract are one task" "$0"' "$SKILL"
check "p3-plan-width: the plan skill fills the pool: as many tasks ready at once as the run has slots" rule 'as many tasks ready at once as the run has slots'
check "p3-plan-width: the plan skill no longer states the rule it replaces: few, larger tasks of up to an hour, an edge for the order of work" bash -c 'test -f "$0" && ! grep -Eqi "larger tasks|not many small ones|up to about an hour|usually two to five tasks|^- Add an edge" "$0"' "$SKILL"
plan_checked() { # code's check of the plan is run where the graph is made: before the fresh agents are asked, and before the owner is
  python3 - "$SKILL" <<'PY'
import sys
text = open(sys.argv[1]).read()
made, review = text.index("\n## Create and verify"), text.index("\n## Review")
section = text[made:review]
block = section.split("```bash", 1)[1].split("```", 1)[0]
assert "\nkoujou plan-check <epic-id>" in block and block.index("bd create --graph") < block.index("koujou plan-check"), block
said = section.split("```", 2)[2]
assert "`koujou plan-check` refuses" in said and "Put right what it names" in said and "Test map row" in said, said
PY
}
check "p3-plan-width: the plan skill runs koujou plan-check once the graph is made, before the review and the approval, and puts right what it refuses" plan_checked
before_gate() { # the call stands after the graph is made and before the approval, with the args the workflow reads and what the planner does with its answer
  python3 - "$SKILL" <<'PY'
import sys
text = open(sys.argv[1]).read()
made, call, gate = text.index("\n## Create and verify"), text.index("workflow `koujou-plan-review`"), text.index("\n## Gate")
assert made < call < gate, (made, call, gate)
assert "run `koujou approve" in text[gate:] and "run `koujou approve" not in text[:call], "the planner is told to approve before the review"
said = text[call:gate]
assert all(f'"{key}":' in said for key in ("repo", "plan", "documents")), said
assert "`standing`" in said and "`unanswered`" in said, said
PY
}
check "p3-plan-width: the plan skill calls the workflow koujou-plan-review after the graph is made and before the approval, and acts only on the fails it returns as standing" before_gate
no_document() { # every path is the caller's: the script names no file of any project, and takes what it reads from args
  test -f "$WF" && ! grep -Eq '\.md\b|docs/|/(tmp|Users|home)/|~/' "$WF" && grep -q 'args' "$WF" && grep -q 'input\.documents' "$WF"; }
check "p3-plan-width: the workflow names no document and no path of its own: what its agents read is in args" no_document

echo "  the workflow, under the Node stand-in"
ARGS='{"repo": "/srv/shop", "plan": "work/wo-7/plan.json", "documents": [{"path": "work/wo-7/requirements.txt", "what": "the approved requirements"}, "work/wo-7/design.txt"], "epic": "sh-42"}'
review() { # review <name> [<args>]: one run of the workflow, its players directed by $WORK/<name>; what it printed in $WORK/<name>.json, its status in $WORK/<name>.rc
  mkdir -p "$WORK/$1"
  PLAY="$WORK/$1" timeout 300 node "$STANDIN" "$WF" --args "${2:-$ARGS}" --players "$PLAYERS" > "$WORK/$1.json" 2> "$WORK/$1.err"; echo $? > "$WORK/$1.rc"; }
show() { # show <name> <key>: that list of what the run returned, one line an entry (a fail: its question, id, whether it stands and why)
  python3 - "$WORK/$1.json" "$2" 2>/dev/null <<'PY'   # a run that returned nothing shows nothing, and its check says so
import json, sys
for entry in json.load(open(sys.argv[1]))["result"][sys.argv[2]]:
    print(entry if isinstance(entry, str) else " | ".join(str(entry[k]) for k in ("question", "id", "stands", "why") if k in entry))
PY
}
played() { sort "$WORK/$1/log" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }   # played <name>: the agents that run started, by label
is() { local want="$1"; shift; test "$("$@")" = "$want"; }   # is <expected> <command>...: what the command prints
# Node is a need of these checks only. Where it is not installed, each is skipped by its name and no run is started.
command -v node >/dev/null 2>&1 || {
  check() { [[ -n "${KOUJOU_CHECK:-}" && ! "$1" =~ $KOUJOU_CHECK ]] || echo "    skip  $1 (node is not installed)"; }
  review() { :; }; show() { :; }; played() { :; }
}
QUESTIONS="check:buildable check:contradictions check:coverage check:lanes check:order"
meta() { node "$STANDIN" "$WF" --meta > "$WORK/meta.json" && python3 -c '
import json, sys
meta = json.load(open(sys.argv[1]))
assert meta["name"] == "koujou-plan-review" and meta["description"], meta
assert [p["title"] for p in meta["phases"]] == ["Check", "Verify"], meta' "$WORK/meta.json"; }
check "p3-plan-width: the workflow parses, and its meta is a pure literal with the name koujou-plan-review" meta

echo "  … one question fails and its checker confirms it"
mkdir -p "$WORK/one" && echo "store+patch" > "$WORK/one/fail-lanes"
review one
check "p3-plan-width: with one question failed and the rest passed, the workflow returns exactly that fail, after its checker confirms it" is "lanes | store+patch | True | confirmed store+patch" show one standing
check "p3-plan-width: one agent a question and one checker a fail: five questions are asked, and a checker starts only for the fail" is "$QUESTIONS verify:lanes:1" played one
fix_kept() { python3 -c '
import json, sys
(fail,) = json.load(open(sys.argv[1]))["result"]["standing"]
assert fail["evidence"] == "lanes: what store+patch says" and fail["fix"] == "change store+patch", fail' "$WORK/one.json"; }
check "p3-plan-width: a standing fail reaches the planner with its reviewer's evidence and the change that would make it pass" fix_kept
from_args() { # every agent, reviewer and checker, is told the repository, the plan, the documents and the epic the caller named
  local f; ls "$WORK/one"/brief-check-* "$WORK/one"/brief-verify-* >/dev/null || return 1
  for f in "$WORK/one"/brief-*; do
    grep -qF "/srv/shop" "$f" && grep -qF "work/wo-7/plan.json" "$f" && grep -qF "work/wo-7/requirements.txt: the approved requirements" "$f" &&
      grep -qF "work/wo-7/design.txt" "$f" && grep -qF "sh-42" "$f" || return 1
  done; }
check "p3-plan-width: the workflow reads its documents from args: every agent's brief names the repository, the plan, each document and the epic the caller gave" from_args

echo "  … a checker overturns a fail"
mkdir -p "$WORK/over" && printf 'list\ndelete\n' > "$WORK/over/fail-order" && echo "list" > "$WORK/over/overturn"
review over
check "p3-plan-width: a fail its checker overturns is dropped: of two fails of one question, the workflow returns the one that stands" is "order | delete | True | confirmed delete" show over standing
check "p3-plan-width: an overturned fail is counted, with the checker's reason, and is not among the standing" is "order | list | overturned list" show over overturned

echo "  … an agent dies"
mkdir -p "$WORK/dead" && echo "list" > "$WORK/dead/fail-order" && touch "$WORK/dead/die-verify-order-1" "$WORK/dead/die-check-coverage"
review dead
check "p3-plan-width: only a checker's answer overturns a fail: one whose checker died stands" is "order | list | None | the checker did not finish" show dead standing
check "p3-plan-width: a question whose agent died is returned as unanswered, not as passed" is "coverage" show dead unanswered

echo "  … the call"
review bare '{"repo": "/srv/shop", "plan": "work/wo-7/plan.json"}'
check "p3-plan-width: a call that names no documents ends with an error before any agent starts" bash -c 'test "$(cat "$0/bare.rc")" != 0 && grep -q "documents" "$0/bare.err" && ! test -e "$0/bare/log"' "$WORK"
shown() { # the args the skill shows, as a planner would pass them
  python3 - "$SKILL" <<'PY'
import json, re, sys
found = re.search(r"workflow `koujou-plan-review`[^\n]*? with `args` `(\{.*?\})`", open(sys.argv[1]).read())
print(json.dumps(json.loads(found.group(1))))
PY
}
review skill "$(shown)"
check "p3-plan-width: the call the skill shows is one the workflow takes: every question is asked and answered" bash -c 'test "$(cat "$0/skill.rc")" = 0 && test "$1" = "$2" && test -z "$3"' "$WORK" "$(played skill)" "$QUESTIONS" "$(show skill unanswered)"

finish
