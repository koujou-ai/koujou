#!/bin/bash
# p0-loop-record: the loop records each session, each wait and each ask on the epic's run (plan.md, the record).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude; loop_project "$WORK/loop" || exit 1

newepic() { local e; e=$(bd create "$1" -t epic --silent); bd update "$e" -s in_progress --set-metadata plan_approved_at=2026-11-29T00:00:00Z >/dev/null; bd create "a task of $1" -t task --parent "$e" --silent >/dev/null; echo "$e"; }
rec() { # rec <bead> <key>: the list the record keeps there, as JSON ([] when there is none)
  bd show "$1" --json | python3 -c 'import json,sys; m=json.load(sys.stdin)[0].get("metadata") or {}; v=m.get(sys.argv[1]); print(v if isinstance(v, str) else json.dumps(v or []))' "$2"; }
costly() { printf '{"type":"result","subtype":"success","is_error":false,"total_cost_usd":%s,"usage":{"input_tokens":100,"output_tokens":20,"cache_read_input_tokens":3000,"cache_creation_input_tokens":400},"result":"pass over","structured_output":{"marker":"%s","arg":"%s"}}' "$1" "$2" "$3"; }
clauses() { rec "$1" asks | python3 -c 'import json,sys; print(",".join(a["clause"] + ":" + a["marker"] for a in json.load(sys.stdin)))'; }
kinds() { rec "$1" waits | python3 -c 'import json,sys; print(",".join(e["kind"] for e in json.load(sys.stdin)))'; }

echo "  sessions"
LOOP_EPIC=$(newepic "an epic of two sessions"); s1=$LOOP_EPIC
script "$(costly 1.25 CONTINUE "$s1")" "$(mark DONE "$s1")"; runloop
rec "$s1" session_log > "$WORK/s1.json"; koujou loop status > "$WORK/s1.status" 2>&1
check "p0-loop-record: each session is on the run with its step, times, outcome and cost" python3 - "$WORK/s1.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))
assert [e["outcome"] for e in s] == ["CONTINUE", "DONE"], s
assert all(e["step"] and e["start"] <= e["end"] for e in s), s
assert s[0]["start"] <= s[1]["start"], s
assert s[0]["cost_usd"] == 1.25 and s[0]["tokens"] == 3520, s
assert "cost_usd" not in s[1] and "tokens" not in s[1], s   # a result that names neither records neither
PY
check "p0-loop-record: a session is not an agent: the run has no agent_log and loop status counts 0 agents today" bash -c '[ "$(python3 -c "import json,sys; print(len(json.load(open(sys.argv[1]))))" "$0")" = 2 ] && [ "$1" = "[]" ] && grep -q "^today: 2 passes, 0 agents" "$2"' "$WORK/s1.json" "$(rec "$s1" agent_log)" "$WORK/s1.status"

echo "  waits"
LOOP_EPIC=$(newepic "an epic that waits"); w1=$LOOP_EPIC
script "$(mark WAIT "$w1" '{"kind":"ci","id":"4242"}')" '{"type":"result","subtype":"success","is_error":true,"result":"API Error: 429 rate limit exceeded"}' \
  "$(mark WAIT "$w1" '{"kind":"time","id":"2020-01-01T00:00:00Z"}')" "$(mark DONE "$w1")"
echo 1 > "$FC/2.rc"; runloop
rec "$w1" waits > "$WORK/w1.json"; rec "$w1" session_log > "$WORK/w1s.json"
check "p0-loop-record: a CI wait and a provider wait have a start and an end" python3 - "$WORK/w1.json" <<'PY'
import json, sys
w = json.load(open(sys.argv[1]))
assert [(e["kind"], e.get("id")) for e in w] == [("ci", "4242"), ("provider", None), ("time", "2020-01-01T00:00:00Z")], w
assert all(e["start"] and e["end"] and e["start"] <= e["end"] for e in w), w
PY
check "p0-loop-record: a limited session is on the run with outcome limited" python3 -c 'import json,sys; s=json.load(open(sys.argv[1])); assert [e["outcome"] for e in s] == ["WAIT", "limited", "WAIT", "DONE"], s' "$WORK/w1s.json"

echo "  asks"
LOOP_EPIC=$(newepic "an epic whose plan waits"); a1=$LOOP_EPIC
script "$(mark AWAITING-APPROVAL "$a1")"; runloop
check "p0-loop-record: a park for approval records clause approval" test "$(clauses "$a1")" = "approval:AWAITING-APPROVAL"

LOOP_EPIC=$(newepic "an epic that needs a key"); a2=$LOOP_EPIC
nu=$(bd create "A Stripe test key" -t task --parent "$a2" -l factory:needs-user -d "Put STRIPE_KEY in .env.local" --silent)
script "$(mark BLOCKED "$nu")"; runloop
check "p0-loop-record: a park on a factory:needs-user bead records R13a" test "$(clauses "$a2")" = "R13a:BLOCKED"

LOOP_EPIC=$(newepic "an epic with a one-way change"); a3=$LOOP_EPIC
ow=$(bd create "Drop the legacy column" -t decision --parent "$a3" -l factory:decision,factory:one-way --silent)
script "$(mark BLOCKED "$ow")"; runloop
check "p0-loop-record: a park on a one-way hold records R13b" test "$(clauses "$a3")" = "R13b:BLOCKED"

LOOP_EPIC=$(newepic "an epic whose pull request waits"); a4=$LOOP_EPIC
bd update "$a4" --set-metadata "pr_waits_for=merge: user" >/dev/null
script "$(mark BLOCKED "$a4")"; runloop
check "p0-loop-record: a park on a pull request that waits for a person records R13e" test "$(clauses "$a4")" = "R13e:BLOCKED"

LOOP_EPIC=$(newepic "an epic whose sessions fail"); a5=$LOOP_EPIC
script "" ""; runloop
check "p0-loop-record: two failed sessions record clause none" bash -c '[ "$1" = "none:FAILED" ] && [ "$(cat "$0")" = 1 ]' "$WORK/loop.rc" "$(clauses "$a5")"

LOOP_EPIC=$(newepic "an epic over budget"); a6=$LOOP_EPIC
script "$(mark STOP "over budget")"; runloop
check "p0-loop-record: a STOP over the budget records R13c" test "$(clauses "$a6")" = "R13c:STOP"

LOOP_EPIC=$(newepic "an epic whose run cannot be watched"); a7=$LOOP_EPIC
mkdir -p "$WORK/ghbad"; printf '#!/bin/bash\necho "HTTP 404: Not Found" >&2; exit 1\n' > "$WORK/ghbad/gh"; chmod +x "$WORK/ghbad/gh"
script "$(mark WAIT "$a7" '{"kind":"ci","id":"88"}')"
# The loop takes a gh that fails within KOUJOU_LOOP_WATCH_FAST seconds (10) as one that cannot watch the run. This gh fails
# as soon as it starts, which on a busy machine can be later than that; so the bound is the limit, which only stops a hang.
PATH="$WORK/ghbad:$FC/bin:$PATH" KOUJOU_LOOP_WAIT_MAX=1 KOUJOU_LOOP_WATCH_FAST=300 timeout 300 "$TESTS_DIR/../bin/koujou" loop start --epic "$a7" --foreground > "$WORK/loop.out" 2>&1
check "p0-loop-record: a STOP the loop raised because it cannot watch a run records control" bash -c '[ "$0" = "control:STOP" ] && [ "$1" = ci ]' "$(clauses "$a7")" "$(kinds "$a7")"

echo "  the owner's wait"
at=$(python3 "$TESTS_DIR/lib/park.py" get "$a1" 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["at"])')
koujou loop resume "$a1" > "$WORK/resume.out" 2>&1
check "p0-loop-record: an answered park records an owner wait from the park to the answer" python3 - "$(rec "$a1" waits)" "$at" <<'PY'
import json, sys
w = json.loads(sys.argv[1])
assert [e["kind"] for e in w] == ["owner"], w
assert w[0]["start"] == sys.argv[2] and w[0]["start"] <= w[0]["end"], (w, sys.argv[2])
PY
python3 "$TESTS_DIR/lib/park.py" set "$a6" AWAITING-APPROVAL "$s1"   # s1's plan is approved: the park's question is answered
koujou loop status > /dev/null 2>&1
check "p0-loop-record: a park dropped because its question was answered elsewhere records an owner wait" test "$(kinds "$a6")" = owner

echo "  a record that cannot be written"
LOOP_EPIC=zz-not-a-bead; script "$(mark CONTINUE zz)" "$(mark DONE zz)"; runloop
check "p0-loop-record: on an epic that is not a bead the loop runs and ends as before, and records nothing" bash -c '[ "$(cat "$0")" = 0 ] && [ "$(cat "$1/count")" = 2 ] && ! grep -q "Traceback" "$2" && [ -n "$3" ] && [ "$3" != "[]" ]' "$WORK/loop.rc" "$FC" "$WORK/loop.out" "$(rec "$s1" session_log)"
finish
