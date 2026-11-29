#!/bin/bash
# Tier 1: the koujou command line against real beads in a throwaway directory. No model.
. "$(dirname "$0")/../lib/expect.sh"; . "$(dirname "$0")/../lib/todo.sh"
command -v bd >/dev/null 2>&1 || { echo "  skip  bd (beads) is not installed"; exit 0; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
export KOUJOU_STATE="$WORK/state"   # never the real ~/.koujou: init adds every project it sets up to the board

echo "  koujou init / doctor"
mkdir "$WORK/new" && cd "$WORK/new" && git init -q -b main
koujou init >/dev/null 2>&1
check "init creates .beads, FACTORY.md, AGENTS.md, CLAUDE.md" test -d .beads -a -f FACTORY.md -a -f AGENTS.md -a -f CLAUDE.md
check "AGENTS.md has exactly one factory block" test "$(grep -c 'BEGIN SOFTWARE FACTORY' AGENTS.md)" = 1
check "CLAUDE.md imports AGENTS.md" grep -qx '@AGENTS.md' CLAUDE.md
check "init leaves the factory's own files uncommitted" bash -c 'git status --porcelain | grep -q "FACTORY.md" && git status --porcelain | grep -q "AGENTS.md"'
check "init adds no beads blocks or other tools' files (bd init --skip-agents)" bash -c '! grep -q "BEGIN BEADS" AGENTS.md CLAUDE.md && test ! -e .codex -a ! -e .cursor -a ! -e .agents'
check "init installs the bd prime session hook" grep -q 'bd prime' .claude/settings.json
check "init names the identity bd committed with" bash -c 'd=$(mktemp -d) && cd "$d" && git init -q && KOUJOU_STATE="$d/state" "$0" init 2>&1 | grep -q "bd committed .* as "' "$TESTS_DIR/../bin/koujou"
koujou init >/dev/null 2>&1
check "init twice leaves one session hook" test "$(grep -c 'bd prime' .claude/settings.json)" = 1
check "init twice leaves one block and one import" test "$(grep -c 'BEGIN SOFTWARE FACTORY' AGENTS.md)$(grep -cx '@AGENTS.md' CLAUDE.md)" = 11
check "doctor fails while FACTORY.md is still the template" bash -c '! "$0" doctor' "$TESTS_DIR/../bin/koujou"
check "doctor says what to run" bash -c '"$0" doctor 2>&1 | grep -q "/factory-setup"' "$TESTS_DIR/../bin/koujou"
echo "kept" > "$WORK/keep" && mkdir "$WORK/has" && cd "$WORK/has" && git init -q -b main && printf '# Mine\n\nmy rules\n' > CLAUDE.md && printf '# Mine\n' > FACTORY.md
koujou init >/dev/null 2>&1
check "init keeps an existing FACTORY.md" test "$(cat FACTORY.md)" = "# Mine"
check "init keeps existing CLAUDE.md rules" grep -q 'my rules' CLAUDE.md

cd "$TESTS_DIR/fixtures/todo"
check "doctor accepts a current profile" bash -c '"$0" doctor 2>&1 | grep -q "ok    FACTORY.md"' "$TESTS_DIR/../bin/koujou"
mkdir "$WORK/old" && cd "$WORK/old" && git init -q -b main && koujou init >/dev/null 2>&1
grep -v -e '^## Security review' -e 'max_rebases' "$TESTS_DIR/fixtures/todo/FACTORY.md" > FACTORY.md
check "doctor flags a profile from an older factory, naming what is missing" bash -c '"$0" doctor 2>&1 | grep -q "predates.*Security review.*max_rebases"' "$TESTS_DIR/../bin/koujou"

grep -v -e '^## Test map' "$TESTS_DIR/fixtures/todo/FACTORY.md" > FACTORY.md
check "doctor flags a profile with no Test map" bash -c '"$0" doctor 2>&1 | grep -q "predates.*Test map"' "$TESTS_DIR/../bin/koujou"

echo "  koujou awake"
export KOUJOU_STATE="$WORK/state"
mkdir -p "$WORK/fakebin"; printf '#!/bin/bash\nexec sleep 300\n' > "$WORK/fakebin/caffeinate"; chmod +x "$WORK/fakebin/caffeinate"
check "awake start keeps the machine awake and records the pid" bash -c 'PATH="$0:$PATH" koujou awake start | grep -q "keeping this machine awake" && kill -0 "$(cat "$KOUJOU_STATE/awake.pid")"' "$WORK/fakebin"
check "awake start twice does not start a second keeper" bash -c 'PATH="$0:$PATH" koujou awake start | grep -q "already"' "$WORK/fakebin"
check "awake status reports it" bash -c 'koujou awake status | grep -q "awake (pid"'
check "awake stop ends it" bash -c 'p=$(cat "$KOUJOU_STATE/awake.pid"); koujou awake stop | grep -q "stopped" && sleep 0.2 && ! kill -0 "$p" 2>/dev/null && test ! -e "$KOUJOU_STATE/awake.pid"'
unset KOUJOU_STATE

echo "  koujou accept"
todo_repo "$WORK/a" >/dev/null || fail "fixture repo"
good=$(new_task "passes" "d" "- x — test: unit" "Lane: test/")
empty=$(new_task "selects nothing" "d" "- x — test: unit" "Lane: test/")
red=$(new_task "fails" "d" "- x — test: unit" "Lane: test/")
none=$(new_task "has no command" "d" "- x — test: unit" "Lane: test/")
cat > test/accept.test.js <<JS
import test from 'node:test';
import assert from 'node:assert/strict';
test('$good: holds', () => assert.equal(1, 1));
test('$red: does not hold', () => assert.equal(1, 2));
JS
for t in $good $empty $red; do bd update $t --set-metadata accept="node --test --test-name-pattern \"$t\"" >/dev/null; done
check "a passing acceptance command passes" koujou accept $good
check "a failing one fails" bash -c '! "$0" accept "$1"' "$TESTS_DIR/../bin/koujou" $red
check "a command that selects no tests fails" bash -c '! "$0" accept "$1"' "$TESTS_DIR/../bin/koujou" $empty
check "…and says why" bash -c '"$0" accept "$1" | grep -q "no test named"' "$TESTS_DIR/../bin/koujou" $empty
quiet=$(new_task "prints only where it ran" "d" "- x — test: unit" "Lane: test/")
bd update $quiet --set-metadata accept="pwd" >/dev/null
mkdir -p "wt/$quiet"
check "the id in the worktree's path is not a test name" bash -c 'cd "wt/$1" && ! "$0" accept "$1"' "$TESTS_DIR/../bin/koujou" $quiet
check "a task without a command fails the run" bash -c '! "$0" accept "$1"' "$TESTS_DIR/../bin/koujou" $none
check "an unknown id is an error" bash -c '! "$0" accept td-nope' "$TESTS_DIR/../bin/koujou"

echo "  koujou accept from a second repository (code and tracker apart)"
# The second real project keeps beads in a workspace repository and the code in another git repository checked out
# inside it: from a code worktree bd finds no database unless BEADS_DIR says where it is.
TRACKER="$PWD"; mkdir -p "$WORK/code/test" && (cd "$WORK/code" && git init -q -b main && cp "$TRACKER/test/accept.test.js" test/ && printf '{"type":"module"}' > package.json)
check "without BEADS_DIR the code repository cannot see the task" bash -c 'cd "$1" && ! "$0" accept "$2" 2>/dev/null' "$TESTS_DIR/../bin/koujou" "$WORK/code" $good
check "with BEADS_DIR the task's tests run where the code is" bash -c 'cd "$1" && BEADS_DIR="$3/.beads" "$0" accept "$2"' "$TESTS_DIR/../bin/koujou" "$WORK/code" $good "$TRACKER"

echo "  koujou ready"
repic=$(bd create "a run that closes on merge" -t epic -d "x

## Success Criteria
- y" --silent)
ra=$(bd create "first" -t task --parent $repic -d d --acceptance "- x" --silent)
rb=$(bd create "second, needs first" -t task --parent $repic -d d --acceptance "- x" --silent)
rc=$(bd create "third, needs second" -t task --parent $repic -d d --acceptance "- x" --silent)
rd=$(bd create "for later" -t task --parent $repic -l factory:deferred -d d --acceptance "- x" --silent)
bd dep add $rb $ra >/dev/null; bd dep add $rc $rb >/dev/null
K="$TESTS_DIR/../bin/koujou"
check "at the start only the task with no dependency is ready" bash -c 'test "$("$0" ready "$1" 2>/dev/null | grep -c .)" = 1 && "$0" ready "$1" 2>/dev/null | grep -q "^$2 "' "$K" $repic $ra
bd update $ra --claim >/dev/null
check "a claimed task is in flight, and nothing is ready behind it" bash -c 'test -z "$("$0" ready "$1" 2>/dev/null)" && "$0" ready "$1" 2>&1 | grep -q "0 ready, 1 in flight, 2 waiting"' "$K" $repic
bd update $ra --add-label factory:awaiting-merge >/dev/null
check "landed and awaiting merge counts as done: its dependent is ready" bash -c '"$0" ready "$1" 2>/dev/null | grep -q "^$2 "' "$K" $repic $rb
check "…where bd ready alone still shows nothing" bash -c '! bd ready --parent "$1" --exclude-type epic --json | grep -q "$2"' _ $repic $rb
check "the task two steps behind still waits, and says on what" bash -c '"$0" ready "$1" 2>&1 | grep -q "$2 waits on $3"' "$K" $repic $rc $rb
check "a deferred task is never offered" bash -c '! "$0" ready "$1" 2>/dev/null | grep -q "^$2 "' "$K" $repic $rd
old() { python3 -c "from datetime import datetime, timedelta, timezone; import sys; print((datetime.now(timezone.utc)-timedelta(seconds=int(sys.argv[1]))).strftime('%Y-%m-%dT%H:%M:%SZ'))" "$1"; }
bd update $ra --set-metadata claimed_at=$(old 4000) --set-metadata built_at=$(old 3880) >/dev/null   # a 2 minute build, long ago
bd update $rb --claim --set-metadata claimed_at=$(old 120) >/dev/null
check "a task building for two minutes is in flight and not flagged" bash -c '"$0" ready "$1" 2>&1 | grep "$2 building" | grep -vq QUIET' "$K" $repic $rb
bd update $rb --set-metadata claimed_at=$(old 2700) >/dev/null
check "a task building far longer than any build so far is flagged quiet" bash -c '"$0" ready "$1" 2>&1 | grep "$2 building for 45m" | grep -q "QUIET"' "$K" $repic $rb
bd close $rb --reason done --force >/dev/null 2>&1
check "a closed dependency frees its dependent too" bash -c '"$0" ready "$1" 2>/dev/null | grep -q "^$2 "' "$K" $repic $rc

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

echo "  koujou spawned --role / reported / status"
bd update $epic --set-metadata agent_budget=100 --set-metadata time_budget_h=100 >/dev/null
r1=$(bd create "role task" -t task --parent $epic -d d --acceptance "- x" --silent)
check "spawned --role marks the agent live" bash -c '"$0" spawned "$1" --role reviewer >/dev/null; bd show "$1" --json | grep -q "agent_live.*reviewer@"' "$K" $r1
check "an unknown role is an error" bash -c '! "$0" spawned "$1" --role wizard 2>/dev/null' "$K" $r1
check "status lists the live agent" bash -c '"$0" status "$1" | grep -q "agent  $2 reviewer for"' "$K" $epic $r1
old=$(python3 -c "from datetime import datetime, timedelta, timezone; print((datetime.now(timezone.utc)-timedelta(minutes=45)).strftime('%Y-%m-%dT%H:%M:%SZ'))")
bd update $r1 --set-metadata agent_live=reviewer@$old >/dev/null
check "a reviewer past its 30-minute box is flagged in status" bash -c '"$0" status "$1" | grep -q "$2 reviewer for 45m  OVER BOX (30m)"' "$K" $epic $r1
check "…and in ready" bash -c '"$0" ready "$1" 2>&1 | grep -q "$2 reviewer live for 45m  OVER BOX"' "$K" $epic $r1
check "reported takes it off the live list" bash -c '"$0" reported "$1" --role reviewer >/dev/null; ! "$0" status "$2" | grep -q "agent  $1"' "$K" $r1 $epic
bd update $r1 --set-metadata agent_live=builder@$old --set-metadata built_at=$(date -u +%FT%TZ) >/dev/null
check "reported with neither --role nor --all is a usage error" bash -c '! "$0" reported "$1" 2>/dev/null && ! "$0" reported 2>/dev/null' "$K" $r1
check "spawned --resumed marks the agent live without counting a run" bash -c 'n=$(bd show "$1" --json | python3 -c "import json,sys; print(json.load(sys.stdin)[0][\"metadata\"][\"agent_runs\"])"); "$0" spawned "$1" --role builder --resumed >/dev/null; m=$(bd show "$1" --json | python3 -c "import json,sys; print(json.load(sys.stdin)[0][\"metadata\"][\"agent_runs\"])"); [ "$n" = "$m" ] && "$0" status "$2" | grep -q "agent  $1 builder"' "$K" $r1 $epic
"$K" reported $r1 --all >/dev/null
check "status --label with no label is a usage error" bash -c '"$0" status --label 2>&1 | grep -q "^usage"' "$K"
check "a builder whose built_at is stamped is not live, without reported" bash -c '! "$0" status "$2" | grep -q "agent  $1"' "$K" $r1 $epic
r2=$(bd create "brief task" -t task --parent $epic -d d --acceptance "- x" --silent)
logof() { bd show "$1" --json | python3 -c "import json,sys; m=json.load(sys.stdin)[0]['metadata']; print(json.dumps(json.loads(m.get('agent_log') or '[]')))"; }
check "kj-xfm.18: spawned --for stores the brief and status shows it under the live agent" bash -c '"$0" spawned "$1" --role builder --for "build the agent log, then test it" >/dev/null; "$0" status "$2" | grep -A1 "agent  $1 builder for" | grep -q "for: build the agent log, then test it"' "$K" $r2 $epic
check "kj-xfm.18: agent_live keeps its role@time format beside the brief" bash -c 'bd show "$0" --json | python3 -c "import json,sys,re; m=json.load(sys.stdin)[0][\"metadata\"]; assert re.fullmatch(r\"builder@[0-9T:Z-]+\", m[\"agent_live\"]), m"' $r2
check "kj-xfm.18: --for without --role is an error, and counts nothing" bash -c 'out=$("$0" spawned "$1" --for "x" 2>&1); [ $? != 0 ] && echo "$out" | grep -q "needs --role" && bd show "$1" --json | grep -q "\"agent_runs\": *1"' "$K" $r2
check "kj-xfm.18: reported --outcome logs the agent with its role, brief, start, end and outcome" bash -c '"$0" reported "$1" --role builder --outcome blocked >/dev/null; '"$(declare -f logof)"'; logof "$1" | python3 -c "import json,sys; l=json.load(sys.stdin); assert len(l)==1 and l[0][\"role\"]==\"builder\" and l[0][\"outcome\"]==\"blocked\" and l[0][\"brief\"].startswith(\"build the agent log\") and l[0][\"start\"] and l[0][\"end\"], l"' "$K" $r2
check "kj-xfm.18: an unknown --outcome is an error" bash -c '"$0" spawned "$1" --role reviewer >/dev/null; out=$("$0" reported "$1" --role reviewer --outcome maybe 2>&1); rc=$?; "$0" reported "$1" --role reviewer >/dev/null; [ $rc != 0 ] && echo "$out" | grep -q "outcome is one of"' "$K" $r2
check "kj-xfm.18: reported without --outcome logs it as reported" bash -c "$(declare -f logof)"'; logof "$0" | python3 -c "import json,sys; l=json.load(sys.stdin); assert [e[\"outcome\"] for e in l]==[\"blocked\",\"reported\"], l"' $r2
check "kj-xfm.18: a resumed agent keeps its brief, is logged once more as resumed, and is not counted as a run" bash -c 'n=$(bd show "$1" --json | python3 -c "import json,sys; print(json.load(sys.stdin)[0][\"metadata\"][\"agent_runs\"])"); "$0" spawned "$1" --role builder --resumed >/dev/null; "$0" status "$2" | grep -q "for: build the agent log"; "$0" reported "$1" --role builder --outcome done >/dev/null; m=$(bd show "$1" --json | python3 -c "import json,sys; print(json.load(sys.stdin)[0][\"metadata\"][\"agent_runs\"])"); [ "$n" = "$m" ] && '"$(declare -f logof)"'; logof "$1" | python3 -c "import json,sys; l=json.load(sys.stdin); assert len(l)==3 and l[2][\"resumed\"] and l[2][\"outcome\"]==\"done\" and not l[0].get(\"resumed\"), l"' "$K" $r2 $epic
bd update $r2 --set-metadata agent_live=builder@$old --set-metadata built_at=$(date -u +%FT%TZ) >/dev/null
check "kj-xfm.18: an agent ended by its stage stamp is logged once, however often it is rewritten" bash -c '"$0" spawned "$1" --role reviewer >/dev/null; "$0" reported "$1" --role reviewer >/dev/null; '"$(declare -f logof)"'; logof "$1" | python3 -c "import json,sys; l=json.load(sys.stdin); b=[e for e in l if e[\"outcome\"]==\"built\"]; assert len(b)==1 and len(l)==5, l"' "$K" $r2
check "kj-xfm.18: times lists each finished agent with its outcome and brief" bash -c '"$0" times "$2" | grep -q "agents finished:" && "$0" times "$2" | grep "$1" | grep -q "builder .*blocked .*build the agent log"' "$K" $r2 $epic
r3=$(bd create "old task" -t task --parent $epic -d d --acceptance "- x" --silent)
bd update $r3 --set-metadata agent_live=reviewer@$(date -u +%FT%TZ),bogus >/dev/null
check "kj-xfm.18: an old agent_live with no brief or log still reads, and reports into a new log" bash -c '"$0" status "$2" | grep -q "agent  $1 reviewer for" && "$0" reported "$1" --role reviewer >/dev/null && bd show "$1" --json | grep -q "agent_log.*reviewer"' "$K" $r3 $epic
check "status shows what waits on the user and the machine" bash -c 'o=$("$0" status); echo "$o" | grep -q "^waiting on you:" && echo "$o" | grep -q "^machine:"' "$K"

echo "  koujou board"
check "init puts the project on the board's list" bash -c 'd=$(mktemp -d) && cd "$d" && git init -q && KOUJOU_STATE="$d/state" "$0" init >/dev/null 2>&1 && grep -qx "$(pwd)" "$d/state/projects"' "$K"
check "board runs koujou-ui, or says how to install it" bash -c 'out=$("$0" board list 2>&1); rc=$?; [ $rc = 0 ] || echo "$out" | grep -q "npm install -g ."' "$K"

echo "  koujou accept --red"
R="$WORK/red"; mkdir -p "$R/test" && cd "$R" && git init -q -b main
bd init --non-interactive --prefix rd >/dev/null 2>&1
printf '{"type":"module"}' > package.json
printf 'export const add = (a, b) => 0;\n' > math.js
git add -A && git commit -qm base && git branch base
redt=$(bd create "add adds" -t task -d d --acceptance "- x" --silent)
bd update $redt --set-metadata accept="node --test --test-reporter=spec --test-name-pattern $redt test/*.test.js" >/dev/null
git checkout -qb work
printf 'export const add = (a, b) => a + b;\n' > math.js
printf "import { test } from 'node:test'; import assert from 'node:assert'; import { add } from '../math.js';\ntest('$redt: add adds', () => assert.equal(add(2, 3), 5));\n" > test/math.test.js
git add -A && git commit -qm change
check "red: tests that fail without the change pass the check" bash -c '"$0" accept --red "$1" --base base | grep -q "^  red   $1"' "$K" $redt
check "red: the branch is restored afterwards" bash -c 'grep -q "a + b" math.js && test -z "$(git status --porcelain)"'
printf "import { test } from 'node:test'; import assert from 'node:assert';\ntest('$redt: add adds', () => assert.ok(true));\n" > test/math.test.js
git commit -qam hollow
check "red: a hollow test that passes without the change fails the check" bash -c '! "$0" accept --red "$1" --base base >/dev/null && "$0" accept --red "$1" --base base | grep -q "pass without the change"' "$K" $redt
printf 'export const sub = (a, b) => a - b;\n' > extra.js && git add -A && git commit -qm added
check "red: a file the branch added is removed for the check and restored after" bash -c '"$0" accept --red "$1" --base base >/dev/null; test -f extra.js && test -z "$(git status --porcelain)"' "$K" $redt
echo dirty >> math.js
check "red: refuses a dirty worktree" bash -c '! "$0" accept --red "$1" --base base 2>/dev/null' "$K" $redt
git checkout -q -- math.js
bd update $redt --set-metadata accept="node --test --test-name-pattern $redt no-such-dir/" >/dev/null
check "red: a command that runs no test at all is not taken as red" bash -c '! "$0" accept --red "$1" --base base >/dev/null && "$0" accept --red "$1" --base base | grep -q "proves nothing"' "$K" $redt

echo "  koujou direct / demo / ship"
K="$TESTS_DIR/../bin/koujou"
"$K" demo "$WORK/demo" dm >/dev/null 2>&1; cd "$WORK/demo"
check "demo seeds epics, a live agent, blocked work, an ask and closed work" bash -c 'test -d .beads && bd list --all --json | python3 -c "
import json,sys
d=json.load(sys.stdin)
st=[x[\"status\"] for x in d]
assert sum(x[\"issue_type\"]==\"epic\" for x in d)==2, \"epics\"
assert \"closed\" in st and \"in_progress\" in st, st
assert any(\"agent_live\" in (x.get(\"metadata\") or {}) for x in d), \"no live agent\"
assert any(\"factory:needs-user\" in (x.get(\"labels\") or []) for x in d), \"no ask\"
assert any(x.get(\"dependency_count\",0)>0 for x in d), \"no blocked task\"
"'
check "demo puts the project on no board" bash -c '! grep -qs "$0" "${KOUJOU_STATE:-$HOME/.koujou}/projects"' "$WORK/demo"
check "demo refuses a folder that is not empty" bash -c '! "$0" demo "$1"' "$K" "$WORK/demo"
did=$("$K" direct start "Fix the deploy hook" --no-branch)
check "direct start makes a claimed bead labelled factory:direct" bash -c 'bd show "$0" --json | python3 -c "
import json,sys
d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d
assert d[\"status\"]==\"in_progress\" and \"factory:direct\" in d[\"labels\"] and d[\"metadata\"][\"claimed_at\"]
"' "$did"
"$K" direct done "$did" --pr https://example.test/pr/1 --note "hook fixed" >/dev/null
check "direct done closes it with the pull request and the time" bash -c 'bd show "$0" --json | python3 -c "
import json,sys
d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d
m=d[\"metadata\"]
assert d[\"status\"]==\"closed\" and m[\"pr\"]==\"https://example.test/pr/1\" and m[\"shipped_at\"] and m[\"pr_merged_at\"], m
assert \"hook fixed\" in d[\"close_reason\"] and \"example.test\" in d[\"close_reason\"], d[\"close_reason\"]
"' "$did"
printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | `test -f x.txt && touch gate-ran` |\n| Deploy | merge to `trunk`, then `make release` in the main checkout (serves `dist/`) |\n\n## Git policy\n- Base branch: `trunk`\n- Merge: factory, as soon as the pull request is mergeable; method: rebase.\n' > FACTORY.md
git add -A >/dev/null 2>&1; git -c user.name=t -c user.email=t@example.test commit -qm "profile" >/dev/null 2>&1; git branch -M trunk
check "ship refuses on the base branch" bash -c '! "$0" ship --dry-run >/dev/null 2>&1 && "$0" ship --dry-run 2>&1 | grep -q "not the base (trunk)"' "$K"
git checkout -q -b small-fix; echo x > x.txt; git add x.txt; git -c user.name=t -c user.email=t@example.test commit -qm "Add x" >/dev/null
check "ship --dry-run reads the base, gate, method and deploy command from the profile and runs nothing" bash -c 'o=$("$0" ship --dry-run --bead dm-1) && echo "$o" | grep -q "run the gate: test -f x.txt" && test ! -e gate-ran && echo "$o" | grep -q "into trunk: Add x" && echo "$o" | grep -q -- "--rebase" && echo "$o" | grep -q "make release" && echo "$o" | grep -q "close dm-1" && test "$(git branch --show-current)" = small-fix' "$K"
echo dirty >> FACTORY.md
check "ship refuses a dirty tree" bash -c '! "$0" ship --dry-run >/dev/null 2>&1' "$K"
git checkout -q -- FACTORY.md
sed -i.bak 's/Merge: factory.*/Merge: user; method: squash/' FACTORY.md && rm -f FACTORY.md.bak && git -c user.name=t -c user.email=t@example.test commit -qam "user merges" >/dev/null
check "ship stops at the pull request when the profile says the user merges" bash -c '"$0" ship --dry-run | grep -q "the user merges" && ! "$0" ship --dry-run | grep -q "would: merge"' "$K"

# The real path, against a local remote and a stand-in for gh that records what it was asked to do.
git checkout -q small-fix 2>/dev/null; git checkout -q -- . ; git reset -q --hard HEAD~1   # back to: factory merges, method rebase
git init -q --bare "$WORK/origin.git" && git remote add origin "$WORK/origin.git" && git push -q -u origin trunk
mkdir -p "$WORK/ghbin"; cat > "$WORK/ghbin/gh" <<GH
#!/bin/bash
echo "\$*" >> "$WORK/gh.log"
case "\$1 \$2" in "pr create") echo "https://example.test/pr/7";; "pr checks") exit 1;; esac
GH
chmod +x "$WORK/ghbin/gh"; echo gate-ran >> .git/info/exclude
git rm -q --cached x.txt && git -c user.name=t -c user.email=t@example.test commit -qm "Drop x" && rm -f x.txt
check "ship stops on a red gate, before anything is pushed" bash -c '! PATH="$1:$PATH" "$0" ship >/dev/null 2>&1 && PATH="$1:$PATH" "$0" ship 2>&1 | grep -q "gate is red" && ! git ls-remote --heads origin | grep -q small-fix && test ! -s "$2/gh.log"' "$K" "$WORK/ghbin" "$WORK"
echo x > x.txt; git add x.txt; git -c user.name=t -c user.email=t@example.test commit -qm "Add x again" >/dev/null
bid=$("$K" direct start "Ship the small fix" --no-branch)
head=$(git rev-parse HEAD)
PATH="$WORK/ghbin:$PATH" "$K" ship --bead "$bid" > "$WORK/ship.out" 2>&1
check "ship ran the gate, opened the pull request into the base and merged it by the profile's method at the pushed commit" bash -c 'test -e gate-ran && grep -q "pr create --base trunk --head small-fix" "$0/gh.log" && grep -q "pr merge https://example.test/pr/7 --rebase --match-head-commit $1" "$0/gh.log"' "$WORK" "$head"
check "ship pushed the branch, then deleted it on the remote" bash -c 'grep -q "merged (--rebase)" "$0/ship.out" && ! git ls-remote --heads origin | grep -q small-fix' "$WORK"
check "ship from the main checkout goes back to the base branch" test "$(git branch --show-current)" = trunk
check "ship closed its bead with the pull request" bash -c 'bd show "$0" --json | python3 -c "
import json,sys
d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d
assert d[\"status\"]==\"closed\" and d[\"metadata\"][\"pr\"]==\"https://example.test/pr/7\", d
"' "$bid"
check "ship names the deploy command and does not run it unasked" grep -q "deploy (in .*): make release" "$WORK/ship.out"
nid=$("$K" direct start "Work that starts on the base" 2>/dev/null)
check "direct start on the base branch makes a branch for the work" test "$(git branch --show-current)" = "direct/$nid"
git checkout -q trunk

echo "  koujou tidy"
# Work ships while nobody updates the tracker (Orbitary: an issue shipped and stayed open, a merged set waited two days).
K="$TESTS_DIR/../bin/koujou"
mkdir -p "$WORK/tidy" && cd "$WORK/tidy" && git init -q -b main && git config user.name t && git config user.email t@example.test
bd init --non-interactive --skip-agents --prefix ty >/dev/null 2>&1
tmk() { bd create "$@" --silent; }
mkdir -p "$WORK/tidybin"; printf '#!/bin/bash\nexit 1\n' > "$WORK/tidybin/gh"; chmod +x "$WORK/tidybin/gh"
# Not stale: an open epic with an open child, a task in progress with a live agent, a closed task a commit names.
lepic=$(tmk "Live epic" -t epic); lkid=$(tmk "Its open child" -t task --parent "$lepic")
busy=$(tmk "Being built" -t task); bd update "$busy" -s in_progress --set-metadata agent_live="builder@$(date -u +%FT%TZ)" >/dev/null
done1=$(tmk "Done and closed" -t task); bd close "$done1" -r done >/dev/null
git commit -q --allow-empty -m "Finish the closed one ($done1)"
check "kj-xfm.23: a clean project reports nothing" bash -c 'PATH="$1:$PATH" "$0" tidy | grep -qx "nothing looks stale"' "$K" "$WORK/tidybin"
# 1. open, but a commit on the base branch names it
shipped=$(tmk "Shipped by hand" -t task)
git commit -q --allow-empty -m "Fix the export" -m "Closes $shipped."
# 2. an epic whose children are all closed
depic=$(tmk "Finished epic" -t epic); d1=$(tmk "a" -t task --parent "$depic"); d2=$(tmk "b" -t task --parent "$depic")
bd close "$d1" "$d2" -r done >/dev/null
# 3. in progress, no lease and no live agent
gone=$(tmk "Abandoned claim" -t task); bd update "$gone" -s in_progress >/dev/null
# 4. an awaiting-merge set whose pull request merged
mepic=$(tmk "Merged epic" -t epic); m1=$(tmk "built" -t task --parent "$mepic"); bd update "$m1" -s in_progress --add-label factory:awaiting-merge >/dev/null
# 5. covered by a task that is closed
cover=$(tmk "Covering task" -t task); bd close "$cover" -r done >/dev/null
covd=$(tmk "Covered issue" -t bug); bd update "$covd" --set-metadata covered_by="$cover" >/dev/null
cat > "$WORK/tidybin/gh" <<GH
#!/bin/bash
[[ "\$*" == *"--head factory/$mepic"* ]] && echo '[{"number":9,"url":"https://example.test/pr/9","mergedAt":"2026-11-26T10:00:00Z"}]' || echo '[]'
GH
before=$(bd export --readonly | python3 -c 'import sys; print("".join(sorted(sys.stdin)))'); head=$(git rev-parse HEAD)
PATH="$WORK/tidybin:$PATH" "$K" tidy > "$WORK/tidy.out" 2>&1
after=$(bd export --readonly | python3 -c 'import sys; print("".join(sorted(sys.stdin)))')
check "kj-xfm.23: an open bead named in a commit on the base branch is reported with the commit and a close command" bash -c 'grep -A3 "^$1 " "$0" | grep -q "commit on main: [0-9a-f]* Fix the export" && grep -A3 "^$1 " "$0" | grep -q "fix  bd close $1 -r"' "$WORK/tidy.out" "$shipped"
check "kj-xfm.23: an epic whose children are all closed is reported" bash -c 'grep -A3 "^$1 " "$0" | grep -q "all 2 children closed" && grep -A3 "^$1 " "$0" | grep -q "fix  bd close $1"' "$WORK/tidy.out" "$depic"
check "kj-xfm.23: an in-progress bead with no lease and no live agent is reported, with how long" bash -c 'grep -A3 "^$1 " "$0" | grep -q "no lease for [0-9]*m, no live agent" && grep -A3 "^$1 " "$0" | grep -q "fix  bd update $1 --status open"' "$WORK/tidy.out" "$gone"
check "kj-xfm.23: an awaiting-merge set whose pull request merged is reported with the pull request" bash -c 'grep -A3 "^$1 " "$0" | grep -q "factory/$2 merged .*example.test/pr/9" && grep -A3 "^$1 " "$0" | grep -q "remove-label factory:awaiting-merge && bd close $1 $2"' "$WORK/tidy.out" "$m1" "$mepic"
check "kj-xfm.23: a bead covered by a closed task is reported" bash -c 'grep -A3 "^$1 " "$0" | grep -q "covered by $2, which is closed"' "$WORK/tidy.out" "$covd" "$cover"
check "kj-xfm.23: nothing else is reported (live agent, open child, closed bead, awaiting-merge set held to its PR only)" bash -c 'test "$(grep -c "^ty-" "$0")" = 5 && grep -q "^5 bead(s) look stale" "$0"' "$WORK/tidy.out"
check "kj-xfm.23: tidy changes nothing (tracker and git identical before and after)" test "$before" = "$after" -a "$head" = "$(git rev-parse HEAD)" -a -z "$(git status --porcelain)"
printf '#!/bin/bash\nexit 1\n' > "$WORK/tidybin/gh"
check "kj-xfm.23: without a working gh the merged-set check is skipped with a note, and the rest still runs" bash -c 'o=$(PATH="$1:$PATH" "$0" tidy) && echo "$o" | grep -q "note: gh pr list failed for factory/" && echo "$o" | grep -q "^4 bead(s) look stale"' "$K" "$WORK/tidybin"
mkdir -p "$WORK/tidycode" && (cd "$WORK/tidycode" && git init -q -b trunk && git -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m "Land $gone in the product repo")
printf -- '- Base branch: `trunk`\n' > FACTORY.md
check "kj-xfm.23: --repo reads the commits of another repository, on the base branch FACTORY.md names" bash -c 'PATH="$1:$PATH" "$0" tidy --repo "$2" | grep -A3 "^$3 " | grep -q "commit on trunk: .* Land $3"' "$K" "$WORK/tidybin" "$WORK/tidycode" "$gone"
rm -f FACTORY.md
# An epic branch held by its own worktree, a deploy that is a CI run on the base, and a live check after it.
echo "  koujou ship (epic branch)"
E="$WORK/epic"; mkdir "$E" && cd "$E" && git init -q -b main
printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | `test -f epic.txt && touch gate-ran` |\n| Deploy | merge to `main`: `.github/workflows/deploy.yml` deploys it |\n| Watch a deploy | `gh run watch <id> --exit-status` |\n\n## Git policy\n- Base branch: `main`\n- Merge: factory, as soon as the pull request is mergeable; method: merge.\n' > FACTORY.md
git add -A && git -c user.name=t -c user.email=t@example.test commit -qm "profile"; echo gate-ran >> .git/info/exclude
git init -q --bare "$WORK/epic-origin.git" && git remote add origin "$WORK/epic-origin.git" && git push -q -u origin main
git worktree add -q -b factory/ep-1 "$WORK/epic-wt" && cd "$WORK/epic-wt"
mkdir -p .github/workflows && echo "on: push" > .github/workflows/deploy.yml && echo e > epic.txt && git add -A && git -c user.name=t -c user.email=t@example.test commit -qm "Epic work"
ehead=$(git rev-parse HEAD); cd "$E"; printf 'What changed for users.\n' > "$WORK/pr.md"
mkdir -p "$WORK/ghepic"; cat > "$WORK/ghepic/gh" <<GH
#!/bin/bash
L="$WORK/ghe.log"; echo "\$*" >> "\$L"
case "\$1 \$2" in
  "pr create") echo "https://example.test/pr/11";;
  "pr checks") echo "ci	pass"; [[ "\$*" == *--watch* && -n "\$GH_CHECKS_FAIL" ]] && exit 1; exit 0;;
  "pr view") echo "feedc0de";;
  "run list") n=\$(grep -c "^run list" "\$L"); [[ \$n -ge 2 ]] && echo 42; exit 0;;
  "run watch") exit 0;;
esac
GH
chmod +x "$WORK/ghepic/gh"
check "ship --branch refuses a branch checked out nowhere unless its gate already passed (--no-gate)" bash -c 'git branch -q loose && ! "$0" ship --branch loose --dry-run >/dev/null 2>&1 && "$0" ship --branch loose --dry-run --no-gate | grep -q "push loose"' "$K"
vc="$WORK/verify-count"
GH_CHECKS_FAIL=1 PATH="$WORK/ghepic:$PATH" "$K" ship --branch factory/ep-1 --body-file "$WORK/pr.md" > "$WORK/ship-red.out" 2>&1; red=$?
check "kj-xfm.19: ship does not merge when the pull request's checks fail" bash -c 'test "$1" != 0 && grep -q "checks failed: not merged" "$0/ship-red.out" && ! grep -q "^pr merge" "$0/ghe.log"' "$WORK" "$red"
: > "$WORK/ghe.log"
KOUJOU_SHIP_POLL=0 KOUJOU_VERIFY_EVERY=1 PATH="$WORK/ghepic:$PATH" "$K" ship --branch factory/ep-1 --title "Epic outcome" --body-file "$WORK/pr.md" \
  --verify "echo verify >> $WORK/ghe.log; echo . >> $vc; test \$(wc -l < $vc) -ge 3" --verify-for 0.2 > "$WORK/ship-epic.out" 2>&1; rc=$?
check "kj-xfm.19: ship --branch factory/<id> runs the gate in the epic worktree and opens the pull request with the body file" bash -c 'test "$1" = 0 && test -e "$0/epic-wt/gate-ran" && grep -q "^pr create --base main --head factory/ep-1 --title Epic outcome --body-file $0/pr.md" "$0/ghe.log"' "$WORK" "$rc"
check "kj-xfm.19: ship waits for the checks, then merges at the head commit they passed on and deletes the remote branch" bash -c 'grep -q "^pr checks https://example.test/pr/11 --watch" "$0/ghe.log" && grep -q "^pr merge https://example.test/pr/11 --merge --match-head-commit $1" "$0/ghe.log" && test "$(grep -n "^pr checks.*--watch" "$0/ghe.log" | cut -d: -f1)" -lt "$(grep -n "^pr merge" "$0/ghe.log" | cut -d: -f1)" && ! git ls-remote --heads origin | grep -q factory/ep-1' "$WORK" "$ehead"
check "kj-xfm.19: ship watches the deploy run for the merge commit on the base, waiting for it to start" bash -c 'grep -q "^run list --branch main --commit feedc0de --workflow deploy.yml" "$0/ghe.log" && test "$(grep -c "^run list" "$0/ghe.log")" = 2 && grep -q "^run watch 42 --exit-status" "$0/ghe.log" && grep -q "deployed: run 42 passed" "$0/ship-epic.out"' "$WORK"
check "kj-xfm.19: --verify runs after the deploy and passes on the third try" bash -c 'test "$(grep -n "^run watch" "$0/ghe.log" | cut -d: -f1)" -lt "$(grep -n "^verify" "$0/ghe.log" | head -1 | cut -d: -f1)" && test "$(grep -c "^verify" "$0/ghe.log")" = 3 && grep -q "attempt 2 failed" "$0/ship-epic.out" && grep -q "passed on attempt 3" "$0/ship-epic.out"' "$WORK"
check "kj-xfm.19: ship from the main checkout with --branch leaves it on its own branch and closes no bead" bash -c 'test "$(git branch --show-current)" = main && ! grep -q "closed" "$0/ship-epic.out"' "$WORK"
t0=$SECONDS
KOUJOU_SHIP_POLL=0 KOUJOU_VERIFY_EVERY=1 PATH="$WORK/ghepic:$PATH" "$K" ship --branch factory/ep-1 --body-file "$WORK/pr.md" --verify false --verify-for 0.05 > "$WORK/ship-never.out" 2>&1; rc=$?
check "kj-xfm.19: a --verify that never passes fails the ship within its limit, saying so" bash -c 'test "$1" != 0 && test "$2" -le 15 && grep -q "never passed within 0.05 min" "$0/ship-never.out" && grep -q "attempt 2 failed: false" "$0/ship-never.out"' "$WORK" "$rc" "$((SECONDS - t0))"

echo "  the tracker found from a nested code repository and its worktrees (kj-xfm.4)"
# The second real project's shape: beads in a workspace repository, the product a git repository of its own inside it,
# and that product's worktrees anywhere. bd looks only in the current repository; every koujou command must look further.
K="$TESTS_DIR/../bin/koujou"; NEST="$WORK/ws"; unset BEADS_DIR
mkdir -p "$NEST" && cd "$NEST" && git init -q -b main && bd init --non-interactive --skip-agents --prefix ws >/dev/null 2>&1
git -c user.name=t -c user.email=t@example.test add -A >/dev/null 2>&1; git -c user.name=t -c user.email=t@example.test commit -qm tracker >/dev/null 2>&1
nepic=$(bd create "a run in the workspace" -t epic -d "x

## Success Criteria
- y" --silent)
ntask=$(bd create "a task in the workspace" -t task --parent $nepic -d d --acceptance "- x" --silent)
mkdir -p "$NEST/packages/prod" && cd "$NEST/packages/prod" && git init -q -b main && git -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m init
git worktree add -q "$WORK/elsewhere/prod-wt" -b factory/x 2>/dev/null
git worktree add -q "$NEST/packages/.factory-worktrees/prod-near" -b factory/y 2>/dev/null
for where in "$NEST/packages/prod" "$WORK/elsewhere/prod-wt"; do
  check "kj-xfm.4: from ${where#$WORK/} bd alone finds no tracker (the situation is real)" bash -c 'cd "$0" && ! bd show "$1" >/dev/null 2>&1' "$where" $ntask
done
for where in "$NEST/packages/prod" "$WORK/elsewhere/prod-wt" "$NEST/packages/.factory-worktrees/prod-near"; do
  name="${where#$WORK/}"
  check "kj-xfm.4: ready works from $name" bash -c 'cd "$1" && "$0" ready "$2" 2>/dev/null | grep -q "^$3 "' "$K" "$where" $nepic $ntask
  check "kj-xfm.4: spawned works from $name" bash -c 'cd "$1" && "$0" spawned "$2" | grep -q "^$2: [0-9]* agent run"' "$K" "$where" $ntask
  check "kj-xfm.4: budget works from $name" bash -c 'cd "$1" && "$0" budget "$2" | grep -q "^within budget"' "$K" "$where" $nepic
done
check "kj-xfm.4: the three spawns were counted in the workspace's tracker" bash -c 'cd "$0" && bd show "$1" --json | grep -q "\"agent_runs\": *\"\{0,1\}3"' "$NEST" $ntask
cd "$NEST" && git worktree add -q "$WORK/elsewhere/ws-wt" -b factory/z 2>/dev/null
check "kj-xfm.4: a worktree of the tracker repository itself still uses bd's own redirect" bash -c 'cd "$1" && "$0" ready "$2" 2>/dev/null | grep -q "^$3 "' "$K" "$WORK/elsewhere/ws-wt" $nepic $ntask
check "kj-xfm.4: a BEADS_DIR already set wins" bash -c 'cd "$1" && ! BEADS_DIR="$1/nowhere/.beads" "$0" ready "$2" >/dev/null 2>&1' "$K" "$NEST/packages/prod" $nepic
mkdir -p "$WORK/declared" && cd "$WORK/declared" && git init -q -b main && git -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m init
git worktree add -q "$WORK/elsewhere/declared-wt" -b factory/d 2>/dev/null
check "kj-xfm.4: a code repository apart from the tracker does not find it by walking" bash -c 'cd "$1" && ! "$0" ready "$2" >/dev/null 2>&1' "$K" "$WORK/declared" $nepic
printf '# Factory profile\n\n## Beads\n\n- Prefix: `ws`\n- Tracker: `../ws` (the workspace repository holds beads; this one holds the code)\n' > FACTORY.md
check "kj-xfm.4: FACTORY.md's Tracker line points the code repository at it" bash -c 'cd "$1" && "$0" ready "$2" 2>/dev/null | grep -q "^$3 "' "$K" "$WORK/declared" $nepic $ntask
check "kj-xfm.4: …and its worktrees, the path read from the main checkout" bash -c 'cd "$1" && "$0" budget "$2" | grep -q "^within budget"' "$K" "$WORK/elsewhere/declared-wt" $nepic
check "kj-xfm.4: doctor names the tracker it found" bash -c 'cd "$1" && "$0" doctor 2>&1 | grep -q "ok    tracker: .*ws/.beads"' "$K" "$NEST/packages/prod"

echo "  koujou doctor: a stale profile (kj-xfm.2)"
mkdir -p "$WORK/stale" && cd "$WORK/stale" && git init -q -b main
sed -e 's/^- Merge: .*/- Merge: factory, after the user approves each time; method: squash/' \
    -e 's#^| Deploy | .*#| Deploy | `bash apps/x/scripts/deploy.sh` then `infra/scripts/smoke.sh --prod` |#' "$TESTS_DIR/fixtures/todo/FACTORY.md" > FACTORY.md
mline=$(grep -n '^- Merge:' FACTORY.md | cut -d: -f1); dline=$(grep -n '^| Deploy |' FACTORY.md | cut -d: -f1)
check "kj-xfm.2: doctor warns that the merge line contradicts the standing rule, with its line" bash -c '"$0" doctor 2>&1 | grep -q "WARN  FACTORY.md:$1: .*after the user approves"' "$K" "$mline"
check "kj-xfm.2: doctor warns about each script a deploy row names that does not exist, with its line" bash -c 'o=$("$0" doctor 2>&1); echo "$o" | grep -q "WARN  FACTORY.md:$1: .*apps/x/scripts/deploy.sh" && echo "$o" | grep -q "WARN  FACTORY.md:$1: .*infra/scripts/smoke.sh"' "$K" "$dline"
mkdir -p apps/x/scripts infra/scripts && touch apps/x/scripts/deploy.sh infra/scripts/smoke.sh
check "kj-xfm.2: once the scripts exist the deploy row is not flagged" bash -c '! "$0" doctor 2>&1 | grep -q "WARN.*scripts/"' "$K"
sed -i.bak 's/^- Merge: .*/- Merge: user; method: squash/' FACTORY.md && rm -f FACTORY.md.bak
check "kj-xfm.2: a profile where the user merges is flagged too" bash -c '"$0" doctor 2>&1 | grep -q "WARN  FACTORY.md:$1: .*Merge: user"' "$K" "$mline"
cd "$TESTS_DIR/fixtures/todo"
check "kj-xfm.2: a current profile passes with no warning" bash -c 'o=$("$0" doctor 2>&1); echo "$o" | grep -q "ok    FACTORY.md" && ! echo "$o" | grep -q WARN' "$K"
cd "$WORK/stale"
check "kj-xfm.2: warnings are not things to fix: doctor does not fail the profile for them" bash -c 'o=$("$0" doctor 2>&1); echo "$o" | grep -q WARN && ! echo "$o" | grep -q "FIX   FACTORY"' "$K"


echo "  found by the demo of improve/kj-xfm: local merge, outcome after a stamp, a validated epic"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
L="$WORK/localship"; mkdir "$L" && cd "$L" && git init -q -b main
printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | `test -f done.txt` |\n\n## Git policy\n\n- Base branch: `main`\n- Push: never (no remote)\n- Integration: local merge into base\n- Merge: factory; method: merge.\n' > FACTORY.md
git add -A && git -c user.name=t -c user.email=t@example.test commit -qm profile
git worktree add -q -b factory/lm-1 "$WORK/localship-wt" && cd "$WORK/localship-wt" && echo d > done.txt && git add -A && git -c user.name=t -c user.email=t@example.test commit -qm "Local work" && cd "$L"
check "demo: ship --dry-run with no remote says it will merge locally, not push" bash -c '"$0" ship --branch factory/lm-1 --dry-run | grep -q "would: merge factory/lm-1 into main" && ! "$0" ship --branch factory/lm-1 --dry-run | grep -q "would: push"' "$K"
check "demo: ship with no remote runs the gate and merges into the base in the main checkout" bash -c 'PATH="/nonexistent-gh:$PATH" "$0" ship --branch factory/lm-1 --verify "test -f done.txt" --verify-for 0.05 | grep -q "merged factory/lm-1 into main locally" && test -f done.txt && git log -1 --format=%s | grep -q "^Merge factory/lm-1"' "$K"
D="$WORK/demofix"; mkdir "$D" && cd "$D" && git init -q -b main && bd init --non-interactive --skip-agents --prefix df >/dev/null 2>&1
dt=$(bd create "built then reported" -t task --silent)
"$K" spawned "$dt" --role builder --for "build it" >/dev/null; bd update "$dt" --set-metadata built_at=$(date -u +%FT%TZ) >/dev/null
check "demo: reported --outcome after the built_at stamp replaces the logged outcome" bash -c '"$0" reported "$1" --role builder --outcome blocked | grep -q "logged outcome is now blocked" && bd show "$1" --json | python3 -c "import json,sys; log=json.loads(json.load(sys.stdin)[0][\"metadata\"][\"agent_log\"]); assert len(log)==1 and log[0][\"outcome\"]==\"blocked\", log"' "$K" "$dt"
ve=$(bd create "validated epic" -t epic --silent); vk=$(bd create "its task" -t task --parent "$ve" --silent); bd close "$vk" -r done >/dev/null
bd update "$ve" -s in_progress --set-metadata validated_at=$(date -u +%FT%TZ) >/dev/null
check "demo: tidy says a validated, unshipped epic needs shipping, not closing" bash -c '"$0" tidy > "$2/tidy-v.out" 2>&1; grep -A3 "^$1 " "$2/tidy-v.out" | grep -q "validated but not shipped" && ! grep -A3 "^$1 " "$2/tidy-v.out" | grep -q "bd close $1"' "$K" "$ve" "$WORK"


echo "  the last four lessons (kj-af1, kj-vfd)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
F4="$WORK/four"; mkdir "$F4" && cd "$F4" && git init -q -b main && bd init --non-interactive --skip-agents --prefix fo >/dev/null 2>&1
fep=$(bd create "four" -t epic --silent); bd update "$fep" -s in_progress >/dev/null
race=$(bd create "stamped then resumed in the same second" -t task --parent "$fep" --silent); bd update "$race" -s in_progress >/dev/null
"$K" spawned "$race" --role builder >/dev/null; bd update "$race" --set-metadata built_at=$(date -u -v+5S +%FT%TZ 2>/dev/null || date -u -d '+5 seconds' +%FT%TZ) >/dev/null
check "kj-af1: a builder resumed at or before its built_at stamp is live, not ended at once" bash -c '"$0" spawned "$1" --role builder --resumed >/dev/null && "$0" status "$2" 2>/dev/null | grep -q "agent  $1 builder"' "$K" "$race" "$fep"
wd=$(bd create "continued, then not used" -t task --parent "$fep" --silent)
"$K" spawned "$wd" --role builder --for "fix it" >/dev/null
check "kj-vfd: reported --outcome withdrawn logs a continued agent that was not used" bash -c '"$0" reported "$1" --role builder --outcome withdrawn >/dev/null && bd show "$1" --json | grep -q "withdrawn" && "$0" times "$2" 2>/dev/null | grep -q withdrawn' "$K" "$wd" "$fep"

finish
