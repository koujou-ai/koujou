#!/bin/bash
# p4-panel: koujou panel open|vote|tally decide what becomes of a stuck task by three blind votes, counted and applied
# by code (retry: one more attempt; set-aside: out of the epic, which goes on), recorded on the run's asks with the
# clause panel; workflows/koujou-panel.js starts the three seats, none of which sees another's vote.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
pn() { "$K" panel "$@"; }
js() { python3 -c 'import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1], {"d": d, "json": json}))' "$1"; }   # js <expression over d>: read from stdin
notes() { bd show "$1" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print(d.get("notes") or "")'; }
mt() { bd show "$1" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print((d.get("metadata") or {}).get(sys.argv[1], ""))' "$2"; }
has() { bd show "$1" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; sys.exit(0 if sys.argv[1] in (d.get("labels") or []) else 1)' "$2"; }
st() { bd show "$1" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print(d.get("status"), "|", d.get("assignee") or "", "|", d.get("parent") or "")'; }
step() { "$K" next "$1" --json | js 'd["step"]'; }
asks() { mt "$1" asks | python3 -c 'import json,sys; print(" ".join("%s:%s:%s" % (a["clause"], a["marker"], a["arg"]) for a in json.loads(sys.stdin.read() or "[]")))'; }
export K; export -f pn js notes mt has st step asks

P="$WORK/p"; mkdir -p "$P" && cd "$P" && git init -q -b main && bd init --non-interactive --skip-agents --prefix pn >/dev/null 2>&1 || exit 1
epic() { # epic <title>: an approved epic; its id
  local e; e=$(bd create "$1" -t epic --silent) && bd update "$e" --set-metadata plan_approved_at=2026-12-01T00:00:00Z >/dev/null && echo "$e"; }
stuck() { # stuck <epic> <title>: a claimed task of the epic that koujou land returned to its limit, labelled factory:stuck; its id
  local t; t=$(bd create "$2" -t task --parent "$1" --acceptance "- it works" --silent) &&
    bd update "$t" --claim --add-label factory:stuck --append-notes "land 3: its acceptance tests fail on the rebased branch" >/dev/null && echo "$t"; }
opened() { pn open "$1" --question "retry it once another way, or set it aside?" "${@:2}" | js 'd["panel"]'; }
vote() { pn vote "$1" --seat "$2" --choice "$3" --reason "reason of seat $2"; }
export -f vote

echo "  two seats decide; the tally is applied once"
e1=$(epic "an epic with a stuck task"); a=$(stuck "$e1" "the stuck task"); b=$(bd create "a task behind it" -t task --parent "$e1" --silent); bd dep add "$b" "$a" >/dev/null
free=$(bd create "a task that is not stuck" -t task --parent "$e1" --silent); bd update "$free" --claim >/dev/null
check "p4-panel: open refuses a task that is not stuck, and writes no panel on it" bash -c 'pn open "$0" --question "set it aside?" >/dev/null 2>&1; [ $? = 2 ] && [ -z "$(mt "$0" panel)" ]' "$free"
bd close "$free" -r landed >/dev/null
pn open "$a" --question "retry it once another way, or set it aside?" > "$WORK/open.json"; p1=$(js 'd["panel"]' < "$WORK/open.json")
check "p4-panel: open prints the panel's id with the task, the question, the choices retry and set-aside, and where the evidence is" bash -c '[ -n "$1" ] &&
  [ "$(js "d[\"task\"] + \" | \" + d[\"question\"] + \" | \" + \",\".join(d[\"choices\"])" < "$2/open.json")" = "$0 | retry it once another way, or set it aside? | retry,set-aside" ] &&
  js "d[\"evidence\"]" < "$2/open.json" | grep -q "bd show $0"' "$a" "$p1" "$WORK"
check "p4-panel: open on a task whose panel is undecided answers that panel again" bash -c '[ "$(pn open "$0" --question "another question" | js "d[\"panel\"]")" = "$1" ]' "$a" "$p1"
check "p4-panel: a vote names a seat from 1 to 3, a choice of the panel and a reason, or the call is wrong" bash -c '
  pn vote "$0" --seat 4 --choice retry --reason r >/dev/null 2>&1; [ $? = 2 ] || exit 1
  pn vote "$0" --seat 1 --choice split --reason r >/dev/null 2>&1; [ $? = 2 ] || exit 1
  pn vote "$0" --seat 1 --choice retry >/dev/null 2>&1; [ $? = 2 ] || exit 1
  pn vote "$0-no" --seat 1 --choice retry --reason r >/dev/null 2>&1; [ $? = 2 ]' "$p1"
vote "$p1" 1 retry > "$WORK/v1.json"; vote "$p1" 1 set-aside > "$WORK/v1b.json"; vote "$p1" 2 retry >/dev/null
check "p4-panel: a seat's first vote stands: its second is not counted" bash -c '[ "$(js "d[\"voted\"]" < "$0/v1.json")" = True ] && [ "$(js "(d[\"voted\"], d[\"choice\"])" < "$0/v1b.json")" = "(False, '"'"'retry'"'"')" ]' "$WORK"
check "p4-panel: before the tally nothing on the task shows a vote" bash -c '! bd show "$0" --json | grep -q "reason of seat"' "$a"
check "p4-panel: before the tally the task is stuck and claimed, and the epic is blocked behind it" bash -c 'has "$0" factory:stuck && st "$0" | grep -q "^in_progress" && [ "$(step "$1")" = blocked ]' "$a" "$e1"
d1=$(pn tally "$p1" | js 'd["decision"]')
check "p4-panel: two seats on one choice decide it: the tally answers retry" test "$d1" = retry
check "p4-panel: retry takes the factory:stuck label off and releases the claim, and the task stays in its epic" bash -c '! has "$0" factory:stuck && st "$0" | grep -q "^open |  | $1\$"' "$a" "$e1"
check "p4-panel: after a retry the epic has the task ready to build again" bash -c '"$K" next "$1" --json | js "d[\"step\"] + \" \" + \" \".join(d[\"ready\"])" | grep -q "^wave $0\$"' "$a" "$e1"
check "p4-panel: the agreeing seats' reasons are on the task's notes for its next builder, and the votes on its panel record" bash -c 'notes "$0" | grep -q "panel $1: retry (seat 1 retry: reason of seat 1; seat 2 retry: reason of seat 2)" &&
  [ "$(mt "$0" panel | js "(d[0][\"decision\"], len(d[0][\"votes\"]))")" = "('"'"'retry'"'"', 2)" ]' "$a" "$p1"
check "p4-panel: the decision is in the run's asks list with the clause panel" bash -c '[ "$(asks "$1")" = "panel:retry:$0" ]' "$a" "$e1"
check "p4-panel: the owner is told of the decision" grep -q "a panel decided.*$a .*retry" "$KOUJOU_STATE/notifications.log"
vote "$p1" 3 set-aside > "$WORK/v3.json"; d1b=$(pn tally "$p1" | js 'd["decision"]')
check "p4-panel: a third vote does not change a tally already applied: the vote is not counted, the tally answers retry again and applies nothing" bash -c '
  [ "$(js "(d[\"voted\"], d[\"decision\"])" < "$3/v3.json")" = "(False, '"'"'retry'"'"')" ] && [ "$2" = retry ] && ! has "$0" factory:stuck && st "$0" | grep -q "^open |  | $1\$" &&
  [ "$(asks "$1")" = "panel:retry:$0" ] && [ "$(mt "$0" panel | js "len(d[0][\"votes\"])")" = 2 ]' "$a" "$e1" "$d1b" "$WORK"

echo "  after a retry a panel can only set the task aside"
bd update "$a" --claim --add-label factory:stuck >/dev/null
pn open "$a" --question "retry it once more, or set it aside?" > "$WORK/open2.json"; p2=$(js 'd["panel"]' < "$WORK/open2.json")
check "p4-panel: a second panel for the same task after a retry is a new one whose only choice is set-aside" bash -c '[ "$1" != "$2" ] && [ "$(js "d[\"choices\"]" < "$0/open2.json")" = "['"'"'set-aside'"'"']" ]' "$WORK" "$p1" "$p2"
check "p4-panel: on it a vote for retry is refused" bash -c 'vote "$0" 1 retry >/dev/null 2>&1; [ $? = 2 ]' "$p2"
vote "$p2" 1 retry >/dev/null 2>&1; vote "$p2" 2 retry >/dev/null 2>&1
d2=$(pn tally "$p2" | js 'd["decision"]')
check "p4-panel: and its tally can only set the task aside" test "$d2" = set-aside
check "p4-panel: set-aside moves the task out of the epic as koujou defer does: no parent, factory:deferred, still factory:stuck, its claim released, on the run's deferred" bash -c '
  has "$0" factory:deferred && has "$0" factory:stuck && st "$0" | grep -q "^open |  | \$" && mt "$1" deferred | grep -q "\"$0\""' "$a" "$e1"
check "p4-panel: the task that waited behind it leaves the epic with it" bash -c 'has "$0" factory:deferred && st "$0" | grep -q "^open |  | \$" && mt "$1" deferred | grep -q "\"$0\""' "$b" "$e1"
check "p4-panel: the set-aside is the decision on the task's own record, beside the retry before it" bash -c '[ "$(mt "$0" panel | js "[p[\"decision\"] for p in d]")" = "['"'"'retry'"'"', '"'"'set-aside'"'"']" ]' "$a"
check "p4-panel: after a set-aside the epic's koujou next goes on, to the final check" test "$(step "$e1")" = validate
check "p4-panel: both decisions are on the run's asks, each with the clause panel" bash -c '[ "$(asks "$1")" = "panel:retry:$0 panel:set-aside:$0" ]' "$a" "$e1"

echo "  no two seats agree"
e2=$(epic "an epic with two stuck tasks"); c=$(stuck "$e2" "three seats, three choices"); n=$(stuck "$e2" "a seat that never votes"); k=$(stuck "$e2" "two seats, the third silent")
bd close "$(bd create "a landed task" -t task --parent "$e2" --silent)" -r landed >/dev/null
p3=$(opened "$c" --choices retry,split,set-aside); vote "$p3" 1 retry >/dev/null; vote "$p3" 2 split >/dev/null; vote "$p3" 3 set-aside >/dev/null
check "p4-panel: three different choices set the task aside" bash -c '[ "$(pn tally "$1" | js "d[\"decision\"]")" = set-aside ] && has "$0" factory:deferred && st "$0" | grep -q "^open |  | \$"' "$c" "$p3"
p4=$(opened "$n"); vote "$p4" 1 retry >/dev/null; vote "$p4" 3 set-aside >/dev/null
check "p4-panel: a seat that never votes, with the other two apart, sets the task aside" bash -c '[ "$(pn tally "$1" | js "d[\"decision\"]")" = set-aside ] && has "$0" factory:deferred && st "$0" | grep -q "^open |  | \$"' "$n" "$p4"
check "p4-panel: with tasks set aside and one still stuck, the epic stays blocked behind the stuck one" bash -c '"$K" next "$1" --json | js "d[\"step\"] + \" \" + \" \".join(d[\"blocked_by\"])" | grep -q "^blocked $0\$"' "$k" "$e2"
p5=$(opened "$k"); vote "$p5" 2 retry >/dev/null; vote "$p5" 3 retry >/dev/null
check "p4-panel: two seats on one choice decide it though the third never votes" bash -c '[ "$(pn tally "$1" | js "d[\"decision\"]")" = retry ] && ! has "$0" factory:stuck && [ "$(step "$2")" = wave ]' "$k" "$p5" "$e2"
p6=$(opened "$(stuck "$e2" "a panel nobody sat on")")
check "p4-panel: a panel no seat voted on sets the task aside, and says so in the record" bash -c '[ "$(pn tally "$0" | js "d[\"decision\"]")" = set-aside ] && notes "${0%:*}" | grep -q "no seat voted"' "$p6"

echo "  a one-way decision is not set aside"
e4=$(epic "an epic with a hold behind its stuck task"); s4=$(stuck "$e4" "the migration, stuck"); t4=$(bd create "a task behind the migration" -t task --parent "$e4" --silent); bd dep add "$t4" "$s4" >/dev/null
hold=$(bd create "drop the legacy column once the migration is in" -t decision --parent "$e4" -l factory:decision,factory:one-way --silent); bd dep add "$hold" "$s4" >/dev/null
bd gate create --blocks "$hold" --reason "one-way: drops a column" >/dev/null
pn tally "$(opened "$s4")" >/dev/null
check "p4-panel: an open one-way decision that waits behind a task set aside stays in the epic, where koujou ship looks for a hold; the task behind it goes" bash -c '
  has "$2" factory:deferred && ! has "$0" factory:deferred && st "$0" | grep -q "^open |  | $1\$" &&
  bd list --parent "$1" --label factory:one-way --status open --json | grep -q "\"$0\"" && ! mt "$1" deferred | grep -q "\"$0\""' "$hold" "$e4" "$t4"

echo "  the workflow starts three blind seats"
WF="$TESTS_DIR/../workflows/koujou-panel.js"; RUN="$TESTS_DIR/lib/workflow.mjs"
if ! command -v node >/dev/null 2>&1; then
  for name in "the workflow parses and its meta is a literal named koujou-panel" "under the Node stand-in the workflow starts three seats side by side and returns their choices" \
              "no seat is given, or can read on the task, another seat's vote" "the votes the seats cast decide the task at the tally" \
              "a seat that dies does not end the workflow: it returns no choice for that seat, and the tally sets the task aside"; do echo "    skip  p4-panel: $name (node is not installed)"; done
  finish; exit
fi
check "p4-panel: the workflow parses and its meta is a literal named koujou-panel" bash -c '[ "$(node "$1" "$0" --meta | js "d[\"name\"]")" = koujou-panel ]' "$WF" "$RUN"
e3=$(epic "an epic whose stuck task goes to the workflow"); w=$(stuck "$e3" "decided by three seats")
mkdir -p "$WORK/players" "$WORK/seats"; cp "$TESTS_DIR/lib/players/panel-seat.sh" "$WORK/players/agent.sh"   # a seat names no agent type
pn open "$w" --question "retry it once another way, or set it aside?" > "$WORK/open3.json"; pw=$(js 'd["panel"]' < "$WORK/open3.json")
SEAT_LOG="$WORK/seats" SEAT_CHOICES="retry set-aside retry" timeout 600 node "$RUN" "$WF" --args "$(cat "$WORK/open3.json")" --players "$WORK/players" > "$WORK/wf.json" 2> "$WORK/wf.err"
check "p4-panel: under the Node stand-in the workflow starts three seats side by side and returns their choices" bash -c '
  [ "$(js "(d[\"agents\"], d[\"peak\"])" < "$0/wf.json")" = "(3, 3)" ] &&
  [ "$(js "[(c[\"seat\"], c[\"choice\"]) for c in d[\"result\"][\"choices\"]]" < "$0/wf.json")" = "[(1, '"'"'retry'"'"'), (2, '"'"'set-aside'"'"'), (3, '"'"'retry'"'"')]" ]' "$WORK"
# Each seat player kept its brief, and what it could read of the task once all three had voted (panel-seat.sh).
check "p4-panel: no seat is given, or can read on the task, another seat's vote" bash -c '
  for n in 1 2 3; do
    grep -q "seat $n" "$0/seats/seat-$n.prompt" && grep -q "$1" "$0/seats/seat-$n.task" || exit 1
    for m in 1 2 3; do [ "$m" = "$n" ] || ! grep -q "the reason of seat $m" "$0/seats/seat-$n.prompt" "$0/seats/seat-$n.task" || exit 1; done
  done' "$WORK" "$w"
check "p4-panel: the votes the seats cast decide the task at the tally" bash -c '[ "$(pn tally "$1" | js "d[\"decision\"]")" = retry ] && ! has "$0" factory:stuck &&
  notes "$0" | grep -q "seat 1 retry: the reason of seat 1; seat 2 set-aside: the reason of seat 2; seat 3 retry: the reason of seat 3"' "$w" "$pw"
x=$(stuck "$e3" "a seat dies"); mkdir -p "$WORK/seats2"; pn open "$x" --question "retry it once another way, or set it aside?" > "$WORK/open4.json"; px=$(js 'd["panel"]' < "$WORK/open4.json")
SEAT_LOG="$WORK/seats2" SEAT_CHOICES="retry - set-aside" timeout 600 node "$RUN" "$WF" --args "$(cat "$WORK/open4.json")" --players "$WORK/players" > "$WORK/wf2.json" 2> "$WORK/wf2.err"
check "p4-panel: a seat that dies does not end the workflow: it returns no choice for that seat, and the tally sets the task aside" bash -c '
  [ "$(js "[c[\"choice\"] for c in d[\"result\"][\"choices\"]]" < "$2/wf2.json")" = "['"'"'retry'"'"', None, '"'"'set-aside'"'"']" ] &&
  [ "$(pn tally "$1" | js "d[\"decision\"]")" = set-aside ] && has "$0" factory:deferred' "$x" "$px" "$WORK"
finish
