#!/bin/bash
# Tier 1: one run's accounting on one epic: koujou times, budget, wait and converge. Each section builds on the epic, its
# task's agent count and the FACTORY.md the one before left.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
todo_repo "$WORK/a" >/dev/null || fail "fixture repo"

echo "  koujou times"
epic=$(bd create "an epic" -t epic -d "x

## Success Criteria
- y" --silent)
t1=$(bd create "timed task" -t task --parent $epic -d d --acceptance "- x" --silent)
bd update $epic --claim >/dev/null; bd update $t1 --claim >/dev/null
start=$(bd show $t1 --json | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["started_at"])')
plus() { python3 -c "from datetime import datetime, timedelta; import sys; print((datetime.fromisoformat(sys.argv[1].replace('Z','+00:00'))+timedelta(seconds=int(sys.argv[2]))).strftime('%Y-%m-%dT%H:%M:%SZ'))" "$start" "$1"; }
bd update $t1 --set-metadata built_at=$(plus 90) --set-metadata reviewed_at=$(plus 150) --set-metadata merged_at=$(plus 160) --set-metadata agent_runs=3 --set-metadata fix_attempts=1 >/dev/null
out=$(koujou times $epic)
check "times shows build, review and queue durations" bash -c 'echo "$0" | grep -Eq "1m30s +1m00s +10s +2m40s +1 +0 +3"' "$out"
bd update $t1 --set-metadata claimed_at=$(plus 60) >/dev/null
check "times prefers the run's own claim stamp over an older claim" bash -c '"$0" times "$1" | grep -Eq "30s +1m00s +10s +1m40s"' "$TESTS_DIR/../bin/koujou" $epic
check "times totals the agents" bash -c 'echo "$0" | grep -q "agents spawned: 3"' "$out"
check "spawned adds one to a task's count" bash -c '"$0" spawned "$1" | grep -q "$1: 4 agent runs"' "$TESTS_DIR/../bin/koujou" $t1
koujou spawned $epic >/dev/null; koujou spawned $epic >/dev/null
check "spawned on the epic counts agents no task owns, and times adds them" bash -c '"$0" times "$1" | grep -q "agents spawned: 6 (4 on tasks, 2 for the run"' "$TESTS_DIR/../bin/koujou" $epic
check "spawned on an unknown id is an error" bash -c '! "$0" spawned td-nope 2>/dev/null' "$TESTS_DIR/../bin/koujou"
echo "  koujou budget"
check "a run inside its budget says so" bash -c '"$0" budget "$1" | grep -q "^within budget: 6 of 10 agents"' "$TESTS_DIR/../bin/koujou" $epic
check "spawned reports the run's budget after counting" bash -c '"$0" spawned "$1" | grep -q "^within budget: 7 of 10 agents"' "$TESTS_DIR/../bin/koujou" $t1
bd update $epic --set-metadata agent_budget=5 >/dev/null
check "over the agent budget, budget exits 1 and says what to do" bash -c '! "$0" budget "$1" >/dev/null && "$0" budget "$1" | grep -q "^OVER BUDGET: 7 agents, budget 5.*ask whether to go on"' "$TESTS_DIR/../bin/koujou" $epic
check "over the budget, spawned still counts but exits 3" bash -c '"$0" spawned "$1" >/dev/null; [ $? = 3 ] && bd show "$1" --json | grep -q "\"agent_runs\": *6"' "$TESTS_DIR/../bin/koujou" $t1
bd update $epic --set-metadata agent_budget=100 --set-metadata time_budget_h=4 --set-metadata claimed_at=$(python3 -c "from datetime import datetime, timedelta, timezone; print((datetime.now(timezone.utc)-timedelta(hours=5)).strftime('%Y-%m-%dT%H:%M:%SZ'))") >/dev/null
check "over the time budget is over too" bash -c '"$0" budget "$1" | grep -q "^OVER BUDGET: 5.0h working, budget 4h"' "$TESTS_DIR/../bin/koujou" $epic
bd update $epic --set-metadata waited_s=7200 >/dev/null
check "time spent waiting on the user does not count" bash -c '"$0" budget "$1" | grep -q "^within budget: .*3.0h of 4h"' "$TESTS_DIR/../bin/koujou" $epic
bd update $epic --set-metadata time_budget_h=100 --set-metadata waited_s=0 >/dev/null
koujou wait $epic start >/dev/null
check "wait start stamps waiting_since" bash -c 'bd show "$0" --json | grep -q waiting_since' $epic
check "a second start keeps the first stamp" bash -c '"$0" wait "$1" start | grep -q "already waiting"' "$TESTS_DIR/../bin/koujou" $epic
bd update $epic --set-metadata waiting_since=$(python3 -c "from datetime import datetime, timedelta, timezone; print((datetime.now(timezone.utc)-timedelta(seconds=7200)).strftime('%Y-%m-%dT%H:%M:%SZ'))") >/dev/null
check "times counts a wait that is still open" bash -c '"$0" times "$1" | grep -Eq "waiting on the user: 2h0[0-9]m"' "$TESTS_DIR/../bin/koujou" $epic
koujou wait $epic end >/dev/null
check "wait end clears the stamp and keeps the total" bash -c 'bd show "$0" --json | python3 -c "import json,sys; m=json.load(sys.stdin)[0][\"metadata\"]; sys.exit(0 if \"waiting_since\" not in m and int(m[\"waited_s\"])>=7200 else 1)"' $epic
check "times reports the finished wait" bash -c '"$0" times "$1" | grep -Eq "waiting on the user: 2h0[0-9]m"' "$TESTS_DIR/../bin/koujou" $epic
check "wait end when not waiting says so" bash -c '"$0" wait "$1" end | grep -q "was not waiting"' "$TESTS_DIR/../bin/koujou" $epic
check "wait on an unknown id is an error" bash -c '! "$0" wait td-nope start' "$TESTS_DIR/../bin/koujou"
check "times on an unknown id is an error" bash -c '! "$0" times td-nope' "$TESTS_DIR/../bin/koujou"

echo "  koujou converge"
K="$TESTS_DIR/../bin/koujou"
bug() { bd create "$1" -t bug --parent $epic -d d --acceptance "- x" --silent; }
b1=$(bug "bug one"); b2=$(bug "bug two"); b3=$(bug "bug three")
check "round 1 with three bugs goes on" bash -c '"$0" converge "$1" --record | grep -q "^continue: 3 open"' "$K" $epic
bd close $b1 --reason fixed >/dev/null; bd close $b2 --reason fixed >/dev/null
check "a round that closes bugs goes on, however many rounds" bash -c '"$0" converge "$1" --record | grep -q "after each round: 3, 1"' "$K" $epic
check "without --record nothing is written" bash -c '"$0" converge "$1" >/dev/null; "$0" converge "$1" | grep -q "after each round: 3, 1;"' "$K" $epic
check "a deferred bug is not counted" bash -c 'x=$(bd create "later" -t bug --parent "$1" -l factory:deferred -d d --acceptance "- x" --silent); "$0" converge "$1" | grep -q "^continue: 1 open"' "$K" $epic
check "a landed bug waiting for the merge is not counted" bash -c 'x=$(bd create "landed" -t bug --parent "$1" -l factory:awaiting-merge -d d --acceptance "- x" --silent); bd update $x --claim >/dev/null; "$0" converge "$1" | grep -q "^continue: 1 open"' "$K" $epic
"$K" converge $epic --record >/dev/null
check "two rounds without the number falling stops the loop" bash -c '! "$0" converge "$1" --record' "$K" $epic
check "…and says what the numbers were" bash -c '"$0" converge "$1" | grep -q "stop: no progress.*3, 1, 1, 1"' "$K" $epic
bd update $epic --set-metadata round_open=3 >/dev/null
bd update $b3 --set-metadata reopened=2 >/dev/null
b4=$(bug "bug four")
check "a bug whose fix failed twice is stuck; the rest go on" bash -c 'o=$("$0" converge "$1"); echo "$o" | grep -q "^stuck $2: its fix has failed validation twice" && echo "$o" | grep -q "^continue: 1 open"' "$K" $epic $b3
bd close $b4 --reason fixed >/dev/null
check "when every open bug is stuck the loop stops" bash -c '! "$0" converge "$1" >/dev/null && "$0" converge "$1" | grep -q "stop: every open bug is stuck"' "$K" $epic
bd update $b3 --set-metadata reopened=0 >/dev/null
c1=$(bug "under 1"); c2=$(bug "under 2"); c3=$(bug "under 3")
bd dep add $b3 $c1 >/dev/null; bd dep add $c1 $c2 >/dev/null
check "a chain three deep is allowed" bash -c 'o=$("$0" converge "$1"); echo "$o" | grep -q "^continue: 4 open" && ! echo "$o" | grep -q "^stuck"' "$K" $epic
bd dep add $c2 $c3 >/dev/null
check "a chain four deep marks its top stuck" bash -c '"$0" converge "$1" | grep -q "^stuck $2: fixing it has uncovered a chain of 4"' "$K" $epic $b3
bd close $c3 --reason fixed >/dev/null
check "…and it is unstuck when the bottom closes" bash -c '! "$0" converge "$1" | grep -q "^stuck"' "$K" $epic
printf -- '- `max_agent_runs`: 2\n' >> FACTORY.md
bd update $epic --set-metadata agent_budget=0 >/dev/null
check "over the agent budget stops the loop" bash -c '! "$0" converge "$1" >/dev/null && "$0" converge "$1" | grep -Eq "stop: budget: [0-9]+ agent runs so far, limit 2"' "$K" $epic
bd update $epic --set-metadata agent_budget=50 >/dev/null
check "the user's raise on the epic beats the profile's limit" bash -c '"$0" budget "$1" | grep -Eq "^within budget: [0-9]+ of 50 agents"' "$K" $epic
check "…in converge too" bash -c '"$0" converge "$1" | grep -Eq "of 50 agent runs used"' "$K" $epic
check "budget reads FACTORY.md from the repository root, wherever it runs" bash -c 'mkdir -p sub && cd sub && bd update "$1" --set-metadata agent_budget=0 >/dev/null && "$0" budget "$1" | grep -Eq "^OVER BUDGET: [0-9]+ agents, budget 2"' "$K" $epic
bd update $epic --set-metadata time_budget_h=0.5 >/dev/null
check "a fractional time budget is kept" bash -c '"$0" budget "$1" | grep -q "budget 0.5h\|of 0.5h"' "$K" $epic
check "converge on an unknown id is an error" bash -c '! "$0" converge td-nope' "$K"

finish
