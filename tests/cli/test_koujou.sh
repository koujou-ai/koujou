#!/bin/bash
# Tier 1: the koujou command line against real beads in a throwaway directory. No model.
. "$(dirname "$0")/../lib/expect.sh"; . "$(dirname "$0")/../lib/todo.sh"
command -v bd >/dev/null 2>&1 || { echo "  skip  bd (beads) is not installed"; exit 0; }
only_sections "$0"   # KOUJOU_CHECK=<regex>: only the sections its checks need (kj-1vg.3)
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
export KOUJOU_STATE="$WORK/state"   # never the real ~/.koujou: init adds every project it sets up to the board
# A section that needs its own state sets another temp directory and goes back to this one; none unsets it (kj-0g3).
# The koujou under test is this checkout's also inside `bash -c`, where todo.sh's function does not reach (kj-372).
export PATH="$TESTS_DIR/../bin:$PATH"
# never the owner's ~/.claude.json (Claude Code reads $CLAUDE_CONFIG_DIR/.claude.json), nor desktop notifications
export CLAUDE_CONFIG_DIR="$WORK/claude-config" KOUJOU_NOTIFY=log
trust() { python3 - "$CLAUDE_CONFIG_DIR/.claude.json" "$@" <<'PY'
import json, os, sys
p = sys.argv[1]; os.makedirs(os.path.dirname(p), exist_ok=True)
try: c = json.load(open(p))
except (OSError, ValueError): c = {}
for d in sys.argv[2:]:
    c.setdefault("projects", {}).setdefault(os.path.realpath(d), {})["hasTrustDialogAccepted"] = True
json.dump(c, open(p, "w"))
PY
}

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

mkdir -p "$WORK/prof/src/deep" && cd "$WORK/prof" && git init -q -b trunk && printf -- '- Base branch: `trunk`\n\n## Limits\n- max_agent_runs: 7\n- max_fix_depth: 2\n' > FACTORY.md
check "the helpers read FACTORY.md from the repository's top whatever directory they run in (koujou next and converge read ./FACTORY.md and fell back to defaults)" bash -c 'cd src/deep && test "$(PYTHONPATH="$0" python3 -c "import koujou_lib as l; print(l.profile_base(), int(l.profile_limit(\"max_agent_runs\")), int(l.profile_limit(\"max_fix_depth\")))")" = "trunk 7 2"' "$TESTS_DIR/../bin"
git worktree add -q "$WORK/prof-wt" -b side 2>/dev/null || { git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init && git worktree add -q "$WORK/prof-wt" -b side; }
check "…and from a worktree whose checkout has no profile, the main checkout's" bash -c 'cd "$1" && test "$(PYTHONPATH="$0" python3 -c "import koujou_lib as l; print(l.profile_base())")" = trunk' "$TESTS_DIR/../bin" "$WORK/prof-wt"

check "kj-0g3: no section of this suite unsets the state directory" bash -c '! grep -nE "^unset ([A-Z_]+ )*KOUJOU_STAT[E]" "$0"' "$TESTS_DIR/cli/test_koujou.sh"
check "kj-372: a bare koujou inside bash -c is the checkout under test" bash -c 'test "$(command -v koujou)" -ef "$0/../bin/koujou"' "$TESTS_DIR"
echo "  koujou awake"
export KOUJOU_STATE="$WORK/state"
mkdir -p "$WORK/fakebin"; printf '#!/bin/bash\nexec sleep 300\n' > "$WORK/fakebin/caffeinate"; chmod +x "$WORK/fakebin/caffeinate"
check "awake start keeps the machine awake and records the pid" bash -c 'PATH="$0:$PATH" koujou awake start | grep -q "keeping this machine awake" && kill -0 "$(cat "$KOUJOU_STATE/awake.pid")"' "$WORK/fakebin"
check "awake start twice does not start a second keeper" bash -c 'PATH="$0:$PATH" koujou awake start | grep -q "already"' "$WORK/fakebin"
check "awake status reports it" bash -c 'koujou awake status | grep -q "awake (pid"'
check "awake stop ends it" bash -c 'p=$(cat "$KOUJOU_STATE/awake.pid"); koujou awake stop | grep -q "stopped" && sleep 0.2 && ! kill -0 "$p" 2>/dev/null && test ! -e "$KOUJOU_STATE/awake.pid"'
export KOUJOU_STATE="$WORK/state"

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
tk=$(bd create "token task" -t task --parent $epic -d d --acceptance "- x" --silent)
"$K" spawned $tk --role builder >/dev/null; "$K" reported $tk --role builder --outcome done --tokens 41250 >/dev/null
"$K" spawned $tk --role reviewer >/dev/null; bd update $tk --set-metadata reviewed_at=2999-01-01T00:00:00Z >/dev/null; "$K" reported $tk --role reviewer --tokens 8750 >/dev/null
check "kj-tok: reported --tokens is kept on the agent's log entry, also for an agent its stage stamp had ended" bash -c "$(declare -f logof)"'; logof "$0" | python3 -c "import json,sys; l=json.load(sys.stdin); assert [e.get(\"tokens\") for e in l]==[41250,8750] and l[0][\"outcome\"]==\"done\", l"' $tk
check "kj-tok: koujou times adds up the tokens the agents reported and says how many gave none" bash -c 'o=$("$0" times "$1"); echo "$o" | grep -q "^  agent tokens: 50,000 ([0-9]* agent(s) not recorded)" && echo "$o" | grep -q "builder .* 41,250 tok"' "$K" $epic
check "kj-tok: --tokens that is not a whole number, or without --role, is an error" bash -c '! "$0" reported "$1" --role builder --tokens lots 2>/dev/null && ! "$0" reported "$1" --all --tokens 5 2>/dev/null' "$K" $tk
check "kj-esc: an epic that has not shipped has no escaped line" bash -c '! "$0" times "$1" | grep -q "escaped since shipping"' "$K" $epic
before=$(bd create "found during the run" -t bug -p 3 --deps discovered-from:$tk -d d --silent)
sleep 1; bd update $epic --set-metadata shipped_at=$(date -u +%FT%TZ) >/dev/null; sleep 2
late=$(bd create "found in use after it shipped" -t bug -p 2 --deps discovered-from:$tk -d d --silent)
other=$(bd create "a bug from somewhere else" -t bug -p 2 -d d --silent)
check "kj-esc: koujou times counts the bugs discovered from the epic's work after it shipped, and no others" bash -c '"$0" times "$1" | grep -qx "  escaped since shipping: 1 bug(s): $2"' "$K" $epic $late
bd update $epic --unset-metadata shipped_at >/dev/null 2>&1 || bd update $epic --set-metadata shipped_at= >/dev/null
bd close $before $late $other -r "test fixture" >/dev/null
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

echo "  koujou land: a finished branch lands by code, a failing one goes back"
L="$WORK/land"; mkdir -p "$L/test" && cd "$L" && git init -q -b main
git config user.name "koujou test" && git config user.email "test@koujou.invalid"
bd init --non-interactive --prefix ln >/dev/null 2>&1
printf '{"type":"module"}' > package.json
for f in math:add sub:sub mul:mul div:div; do printf 'export const %s = (a, b) => 0;\n' "${f#*:}" > "${f%:*}.js"; done   # each lane changes a file that exists: a test cannot be red on a module that is gone
printf '## Commands\n\n| Purpose | Command |\n|---|---|\n| Fast gate | `test ! -e broken.flag` |\n\n## Limits\n- max_rebases: 2\n' > FACTORY.md
git add -A && git commit -qm base
lepic=$(bd create "landing" -t epic -d "x

## Success Criteria
- y" --silent)
git checkout -qb factory/$lepic
lane() { # lane <title>: a claimed task under the epic with its branch and worktree; sets $t and $w
  t=$(bd create "$1" -t task --parent $lepic -d d --acceptance "- x" --silent)
  bd update $t --claim --set-metadata accept="node --test --test-reporter=spec --test-name-pattern $t test/*.test.js" >/dev/null
  w="$WORK/land-wt/$t"; git worktree add -q "$w" -b factory-task/$t factory/$lepic
}
built() { # built <name> <code line> <assertion>: the lane's code and a test named with its task, committed
  mkdir -p "$w/test" && printf '%s\n' "$2" > "$w/$1.js"
  printf "import { test } from 'node:test'; import assert from 'node:assert'; import * as m from '../$1.js';\ntest('$t: $1', () => $3);\n" > "$w/test/$t.test.js"
  git -C "$w" add -A && git -C "$w" commit -qm "$1 ($t)"
}
lane "add adds";             la=$t; built math 'export const add = (a, b) => a + b;' 'assert.equal(m.add(2, 3), 5)'
lane "sub subtracts";        lb=$t; wb=$w; built sub 'export const sub = (a, b) => a - b;' 'assert.equal(m.sub(5, 3), 2)'
lane "a hollow test";        lc=$t; wc=$w; built mul 'export const mul = (a, b) => a * b;' 'assert.ok(true)'
lane "the same line as add"; ld=$t; wd=$w; built math 'export const add = (a, b) => b + a;' 'assert.equal(m.add(2, 3), 5)'
lane "breaks the fast gate"; lf=$t; touch "$w/broken.flag"; built div 'export const div = (a, b) => a / b;' 'assert.equal(m.div(6, 3), 2)'
lane "still building";       le=$t
koujou land $la $lb $lc $ld $lf > "$WORK/land.out" 2>&1; echo $? > "$WORK/land.rc"
meta_of() { bd show "$1" --json | python3 -c 'import json,sys; print((json.load(sys.stdin)[0].get("metadata") or {}).get(sys.argv[1], ""))' "$2"; }
check "land: exits 1 when a branch of the batch was returned" test "$(cat "$WORK/land.rc")" = 1
check "land: a branch whose checks pass is merged into the epic branch" bash -c 'git merge-base --is-ancestor "factory-task/$1" HEAD && grep -q "^  landed    $1 .*accept, red, fast gate" "$2"' _ $la "$WORK/land.out"
check "land: …and stamped reviewed_at and merged_at" test -n "$(meta_of $la reviewed_at)" -a -n "$(meta_of $la merged_at)"
check "land: the next branch of the batch is rebased onto what just landed, then merged" bash -c 'grep -q "a + b" "$1/math.js" && git merge-base --is-ancestor "factory-task/$2" HEAD && grep -q "a - b" sub.js' _ "$wb" $lb
check "land: tests that pass without the change send the branch back, unmerged" bash -c 'grep -q "^  returned  $1 .*do not fail without its change" "$2" && ! git merge-base --is-ancestor "factory-task/$1" HEAD && grep -q "=> 0" mul.js' _ $lc "$WORK/land.out"
check "land: …counted as a fix attempt, with no landing stamp, its worktree as the builder left it" bash -c 'test "$1" = 1 -a -z "$2" && test -z "$(git -C "$3" status --porcelain)" && grep -q "a \* b" "$3/mul.js"' _ "$(meta_of $lc fix_attempts)" "$(meta_of $lc merged_at)" "$wc"
check "land: a conflict sends the branch back, counted in rebases against the profile's limit" bash -c 'grep -q "^  returned  $1 .*conflicts with factory/.* in math.js.*rebases 1 of 2" "$2"' _ $ld "$WORK/land.out"
check "land: …and the rebase is aborted, not left half done" bash -c 'test -z "$(git -C "$1" status --porcelain)" && ! git -C "$1" status | grep -q "rebase in progress" && grep -q "b + a" "$1/math.js"' _ "$wd"
check "land: a branch that breaks the profile's Fast gate goes back" bash -c 'grep -q "^  returned  $1 .*fast gate fails" "$2" && test ! -e broken.flag' _ $lf "$WORK/land.out"
check "land: a sibling still building is told in its mailbox where the epic branch is" bash -c 'bd comments "$1" --json | grep -q "\[from orchestrator\] factory/.* is now at .*$2 landed, touching math.js"' _ $le $la
check "land: …the branches of the batch are not, they are rebased here" bash -c '! bd comments "$1" --json | grep -q "landed"' _ $lb
check "land: says how the batch went" grep -q "2 landed, 3 returned; factory/$lepic is at " "$WORK/land.out"
check "land: a second conflict reaches the limit and says the task is stuck" bash -c 'koujou land "$1" | grep -q "rebases 2 of 2; at its limit: stuck"' _ $ld
check "land: a branch already landed is not landed twice" bash -c 'koujou land "$1" | grep -q "^  landed    $1  already on factory/" && test "$(git rev-list --merges --count main..HEAD)" = 2' _ $la
printf "import { test } from 'node:test'; import assert from 'node:assert'; import * as m from '../mul.js';\ntest('$lc: mul', () => assert.equal(m.mul(2, 3), 6));\n" > "$wc/test/$lc.test.js"; git -C "$wc" commit -qam "a real test ($lc)"
check "land: the returned branch lands once its builder has fixed it" bash -c 'koujou land "$1" >/dev/null && grep -q "a \* b" mul.js' _ $lc
echo "uncommitted" >> "$WORK/land-wt/$lf/div.js"
rv=$(bd create "has a reviewer" -t task --parent $lepic -d d --acceptance "- x" --silent); bd update $rv --claim --set-metadata accept="node --test --test-reporter=spec --test-name-pattern $rv test/*.test.js" --set-metadata built_at=2026-11-01T10:00:00Z --set-metadata reviewed_at=2026-11-01T10:20:00Z >/dev/null
t=$rv; w="$WORK/land-wt/$rv"; git worktree add -q "$w" -b factory-task/$rv factory/$lepic; built div 'export const div = (a, b) => a / b;' 'assert.equal(m.div(6, 3), 2)'
(cd / && koujou land -C "$L" $rv > "$WORK/land.out4" 2>&1)
check "land: -C names the epic worktree from anywhere, and a reviewer's verdict on this build keeps its time" bash -c 'grep -q "^  landed    $1  at " "$2" && test "$3" = 2026-11-01T10:20:00Z' _ $rv "$WORK/land.out4" "$(meta_of $rv reviewed_at)"
check "land: a worktree with uncommitted work is not landed" bash -c '! koujou land "$1" > "$2" && grep -q "uncommitted changes" "$2"' _ $lf "$WORK/land.out2"
git checkout -q main
check "land: refuses any branch but the epic branch, and merges nothing" bash -c 'koujou land "$1" > "$2"; test $? = 2 && grep -q "runs on the epic branch" "$2" && grep -q "=> 0" sub.js' _ $lb "$WORK/land.out3"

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
# koujou's own profile: a Push line that names a remote and also says task branches are "never" pushed, a Gate row
# with two commands, a Deploy row that says none and quotes a command in its explanation (kj-jrh).
cp "$TESTS_DIR/../FACTORY.md" FACTORY.md; git -c user.name=t -c user.email=t@example.test commit -qam "koujou's own profile" >/dev/null
git branch -q main trunk 2>/dev/null
check "kj-jrh: a Push line that names a remote is pushed and opened as a pull request, not merged locally" bash -c 'o=$("$0" ship --dry-run) && echo "$o" | grep -q "would: push small-fix" && echo "$o" | grep -q "open a pull request into main" && ! echo "$o" | grep -q "merges locally"' "$K"
check "kj-jrh: a Gate row with two commands gates on the first" bash -c '"$0" ship --dry-run | grep -qx "would: run the gate: tests/run.sh"' "$K"
check "kj-jrh: a Deploy row that says none has no deploy command" bash -c '! "$0" ship --dry-run | grep -q "deploy"' "$K"
git branch -q -D main 2>/dev/null; git reset -q --hard HEAD~1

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
  "pr list") [[ -n "\$GH_PR_OPEN" ]] && echo "https://example.test/pr/11"; exit 0;;
  "pr checks") [[ -n "\$GH_CHECKS_NONE" ]] && exit 1; [[ -n "\$GH_CHECKS_AFTER" && \$(grep -c "^pr checks" "\$L") -lt \$GH_CHECKS_AFTER ]] && exit 1
    if [[ -n "\$GH_CHECKS_MANY" ]]; then echo "ci 1	pass"; sleep 0.3; for i in 2 3 4 5 6 7 8 9 10 11 12 13; do echo "ci \$i	pass"; done; exit 0; fi
    echo "ci	pass"; [[ "\$*" == *--watch* && -n "\$GH_CHECKS_FAIL" ]] && exit 1; exit 0;;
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
(cd "$WORK/epic-wt" && echo "on: pull_request" > .github/workflows/ci.yml && git add -A && git -c user.name=t -c user.email=t@example.test commit -qm "CI on pull requests")
: > "$WORK/ghe.log"
GH_CHECKS_NONE=1 KOUJOU_SHIP_POLL=1 KOUJOU_SHIP_CHECKS_WAIT=2 PATH="$WORK/ghepic:$PATH" "$K" ship --branch factory/ep-1 --body-file "$WORK/pr.md" > "$WORK/ship-nocheck.out" 2>&1; rc=$?
check "kj-750: a branch whose workflows run on pull requests is not merged while no check has appeared" bash -c 'test "$1" != 0 && grep -q "no check appeared in 2s.*not merged" "$0/ship-nocheck.out" && ! grep -q "^pr merge" "$0/ghe.log"' "$WORK" "$rc"
: > "$WORK/ghe.log"
GH_CHECKS_AFTER=3 KOUJOU_SHIP_POLL=1 KOUJOU_VERIFY_EVERY=1 PATH="$WORK/ghepic:$PATH" "$K" ship --branch factory/ep-1 --body-file "$WORK/pr.md" > "$WORK/ship-late.out" 2>&1; rc=$?
check "kj-750: a check that registers late is waited for, watched, and only then is the pull request merged" bash -c 'test "$1" = 0 && grep -q "checks passed" "$0/ship-late.out" && test "$(grep -n "^pr checks.*--watch" "$0/ghe.log" | cut -d: -f1)" -lt "$(grep -n "^pr merge" "$0/ghe.log" | cut -d: -f1)"' "$WORK" "$rc"
(cd "$WORK/epic-wt" && echo more >> epic.txt && git add -A && git -c user.name=t -c user.email=t@example.test commit -qm "More epic work")
: > "$WORK/ghe.log"
GH_CHECKS_MANY=1 GH_PR_OPEN=1 KOUJOU_SHIP_POLL=1 KOUJOU_SHIP_CHECKS_WAIT=2 KOUJOU_VERIFY_EVERY=1 PATH="$WORK/ghepic:$PATH" "$K" ship --branch factory/ep-1 --body-file "$WORK/pr.md" > "$WORK/ship-many.out" 2>&1; rc=$?
check "kj-dea: a pull request with many checks is seen to have them (gh killed by a closed pipe is not 'no check'), watched and merged" bash -c 'test "$1" = 0 && grep -q "checks passed" "$0/ship-many.out" && grep -q "^pr merge" "$0/ghe.log"' "$WORK" "$rc"
check "kj-dea: run again on a branch whose pull request is open, ship takes that one up and creates none" bash -c 'grep -q "already open.*example.test/pr/11" "$0/ship-many.out" && ! grep -q "^pr create" "$0/ghe.log" && grep -q "^pr merge https://example.test/pr/11" "$0/ghe.log"' "$WORK"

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
check "kj-2c4: with no profile in the code repository or above it, ship says so (the situation is real)" bash -c 'cd "$1" && "$0" ship --dry-run 2>&1 | grep -q "no FACTORY.md"' "$K" "$WORK/elsewhere/prod-wt"
cp "$TESTS_DIR/fixtures/todo/FACTORY.md" "$NEST/FACTORY.md"
for where in "$WORK/elsewhere/prod-wt" "$NEST/packages/.factory-worktrees/prod-near"; do
  check "kj-2c4: ship from ${where#$WORK/} reads the workspace's profile, above the code repository" bash -c 'cd "$1" && "$0" ship --dry-run 2>&1 | grep -q "would: run the gate: "' "$K" "$where"
done
# kj-2c4 parts 1 and 4: what a headless pass is allowed beyond the project's settings, read from the workspace's profile
printf '| Decision log | `docs/decisions.md` |\n| Plans | `implementation` |\n| Roadmap | `<path or none>` |\n| Outside | `../other/` |\n' > "$WORK/docsrows"
python3 - "$NEST/FACTORY.md" "$WORK/docsrows" <<'PY'
import sys
p, rows = sys.argv[1], open(sys.argv[2]).read()
t = open(p).read(); a = "| Work orders | `docs/factory/<slug>/` |\n"; assert a in t
open(p, "w").write(t.replace(a, a + rows))
PY
hl() { ( cd "$1" && python3 -c 'import sys, os; sys.path.insert(0, sys.argv[1]); import koujou_lib as l; d, r = l.load("allowlist").headless(os.getcwd()); print("DIRS", *d); print("\n".join(r))' "$TESTS_DIR/../bin" ); }
NP="$(cd "$NEST" && pwd -P)"; hl "$NEST/packages/prod" > "$WORK/hl.nested"; hl "$NEST" > "$WORK/hl.ws"
check "kj-2c4: a pass in a nested code repository may edit the workspace's FACTORY.md, AGENTS.md and Docs map places (folder, file, bare folder name)" bash -c 'grep -qx "DIRS $1" "$0" && for r in FACTORY.md AGENTS.md "docs/factory/**" docs/decisions.md "implementation/**"; do grep -qxF "Edit(/$1/$r)" "$0" || exit 1; done' "$WORK/hl.nested" "$NP"
check "kj-2c4: a Docs map placeholder or a path that climbs out of the workspace gives no rule" bash -c '! grep -q "other\|none\|<" "$0" && [ "$(grep -c "^Edit" "$0")" = 5 ]' "$WORK/hl.nested"
check "kj-2c4: the pass is allowed the profile's test commands as they read now, found from the nested repository" bash -c 'grep -qxF "Bash(npm run gate)" "$0" && grep -qxF "Bash(npm *)" "$0"' "$WORK/hl.nested"
check "kj-2c4: where the profile is in the project itself, no directory and no Edit rule is added (the settings' Edit(/**) covers it)" bash -c 'grep -qx "DIRS" "$0" && ! grep -q "^Edit" "$0" && grep -qxF "Bash(npm run gate)" "$0"' "$WORK/hl.ws"
# kj-2c4 part 3: koujou clean removes the run's scratch folders and nothing else
SCR="$NP/packages/.factory-worktrees/prod/_scratch"; mkdir -p "$SCR/$nepic/node_modules" "$SCR/$ntask" "$SCR/other-run" "$WORK/precious"; touch "$WORK/precious/keep"
ntask2=$(cd "$NEST" && bd create "a second task" -t task --parent $nepic --silent); ln -s "$WORK/precious" "$SCR/$ntask2"
check "kj-2c4: clean --dry-run names the run's scratch folders and removes nothing" bash -c 'cd "$1" && o=$("$0" clean "$2" --dry-run) && echo "$o" | grep -q "2 scratch folder(s) to remove" && test -d "$3/$2/node_modules"' "$K" "$NEST/packages/prod" $nepic "$SCR"
check "kj-2c4: clean removes the epic's and its tasks' scratch folders, from the code repository" bash -c 'cd "$1" && "$0" clean "$2" | grep -q "2 scratch folder(s) removed" && test ! -e "$4/$2" -a ! -e "$4/$3"' "$K" "$NEST/packages/prod" $nepic $ntask "$SCR"
check "kj-2c4: clean leaves another run's scratch folder, and never follows a link out of the scratch folder" test -d "$SCR/other-run" -a -L "$SCR/$ntask2" -a -e "$WORK/precious/keep"
check "kj-2c4: clean with no argument prints its usage; an unknown epic is an error" bash -c 'cd "$1" && "$0" clean 2>&1 | grep -q "^usage: koujou clean" && ! "$0" clean ws-nope 2>/dev/null' "$K" "$NEST/packages/prod"
rm -f "$NEST/FACTORY.md"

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


echo "  kj-po8.4: the allow-list, pinning and the loosening check"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
export KOUJOU_STATE="$WORK/pin-state"
AL="$WORK/allow"; mkdir "$AL" && cd "$AL" && git init -q -b main && trust "$AL"
printf '# Factory profile\n\n## Commands\n\n| Purpose | Command |\n|---|---|\n| Gate | `npm run lint && npm test` |\n' > FACTORY.md
"$K" init >/dev/null 2>&1
check "kj-po8.4: init writes an allow-list for the factory and the profile's gate, never bypassing" python3 -c 'import json; s=json.load(open(".claude/settings.json")); a=s["permissions"]["allow"]; assert all(r in a for r in ["Bash(git *)","Bash(gh *)","Bash(bd *)","Bash(koujou *)","Edit(/**)","Bash(npm test *)","Bash(npm run lint *)"]), a; assert "bypass" not in json.dumps(s); assert "bd prime" in json.dumps(s)'
check "kj-po8.4: allowlist check passes the settings init wrote" bash -c '"$0" allowlist check | grep -q "allow rules"' "$K"
"$K" init >/dev/null 2>&1
check "kj-po8.4: init twice adds no rule twice" python3 -c 'import json; a=json.load(open(".claude/settings.json"))["permissions"]["allow"]; assert len(a)==len(set(a))'
mkdir "$WORK/allow-mine" && cd "$WORK/allow-mine" && git init -q -b main && mkdir .claude
printf '{"model": "mine", "permissions": {"allow": ["Bash(make *)"], "deny": ["Bash(rm *)"]}}' > .claude/settings.json
check "kj-po8.4: init merges into an existing allow-list and says so" bash -c '"$0" init 2>&1 | grep -q "kept your 1 rules"' "$K"
check "kj-po8.4: …keeping the owner's rules, deny list and other settings" python3 -c 'import json; s=json.load(open(".claude/settings.json")); p=s["permissions"]; assert s["model"]=="mine" and p["allow"][0]=="Bash(make *)" and p["deny"]==["Bash(rm *)"] and "Bash(git *)" in p["allow"]'
mkdir "$WORK/allow-bad" && cd "$WORK/allow-bad" && git init -q -b main && mkdir .claude
printf '{"permissions": {"allow": ["Bash(git *)",]}}' > .claude/settings.json; cp .claude/settings.json "$WORK/bad.json"
check "kj-po8.4: init leaves settings that do not parse as they are, and says so" bash -c '"$0" init 2>&1 | grep -q "does not parse" && cmp -s .claude/settings.json "$1"' "$K" "$WORK/bad.json"
check "kj-po8.4: allowlist check fails settings that do not parse, with the reason" bash -c 'o=$("$0" allowlist check); test $? = 1 && echo "$o" | grep -q "does not parse"' "$K"
printf '{"hooks": {}}' > .claude/settings.json
check "kj-po8.4: allowlist check fails settings with no allow-list" bash -c 'o=$("$0" allowlist check); test $? = 1 && echo "$o" | grep -q "no permissions allow-list"' "$K"
printf '{"permissions": {"allow": ["Read"], "defaultMode": "bypassPermissions"}}' > .claude/settings.json
check "kj-po8.4: allowlist check fails settings that bypass permissions" bash -c '! "$0" allowlist check' "$K"
rm .claude/settings.json
check "kj-po8.4: allowlist check fails when there are no settings" bash -c 'o=$("$0" allowlist check); test $? = 1 && echo "$o" | grep -q "no .claude/settings.json"' "$K"

# koujou update from a copy of the factory that is not a git checkout, with HOME in the test: nothing real is relinked
KC="$WORK/kc"; mkdir -p "$KC" "$WORK/home" && cp -R "$TESTS_DIR/../bin" "$TESTS_DIR/../skills" "$TESTS_DIR/../agents" "$KC/"
PB="$WORK/pinned"; mkdir "$PB" && cd "$PB" && git init -q -b main && bd init --non-interactive --skip-agents --prefix pn >/dev/null 2>&1
pe=$(bd create "an epic mid-run" -t epic --silent); pt=$(bd create "its task" -t task --parent "$pe" --silent)
bd update "$pe" -s in_progress >/dev/null
mkdir -p "$KOUJOU_STATE" && printf '%s\n' "$PB" > "$KOUJOU_STATE/projects"
check "kj-po8.4: update goes ahead when no epic has live agents" bash -c 'HOME="$1" "$0" update | grep -q "nothing to pull"' "$KC/bin/koujou" "$WORK/home"
bd update "$pt" --claim --set-metadata agent_live=builder@$(date -u +%FT%TZ) >/dev/null
check "kj-po8.4: update refuses while an epic is in progress with a live agent, naming it" bash -c 'o=$(HOME="$1" "$0" update); test $? = 1 && echo "$o" | grep -q "$2: epic $3 in progress" && ! echo "$o" | grep -q "nothing to pull"' "$KC/bin/koujou" "$WORK/home" "$PB" "$pe"
check "kj-po8.4: update --force goes ahead mid-epic" bash -c 'HOME="$1" "$0" update --force | grep -q "nothing to pull"' "$KC/bin/koujou" "$WORK/home"
bd update "$pt" --set-metadata agent_live= >/dev/null
mkdir -p "$KOUJOU_STATE/loop/abc"; printf '{"project": "%s", "pid": %s}' "$PB" $$ > "$KOUJOU_STATE/loop/abc/lock"
check "kj-po8.4: update refuses while a loop is running, naming its project" bash -c 'o=$(HOME="$1" "$0" update); test $? = 1 && echo "$o" | grep -q "$2: koujou loop running"' "$KC/bin/koujou" "$WORK/home" "$PB"
printf '{"project": "%s", "pid": 999999}' "$PB" > "$KOUJOU_STATE/loop/abc/lock"
check "kj-po8.4: a lock left by a loop that is gone does not hold update" bash -c 'HOME="$1" "$0" update | grep -q "nothing to pull"' "$KC/bin/koujou" "$WORK/home"
export KOUJOU_STATE="$WORK/state"

LC="$WORK/loosen"; mkdir -p "$LC/skills/x" && cd "$LC" && git init -q -b main
printf -- '---\nname: x\n---\nIntro.\n\n<!-- protected: budgets -->\nAt most 3 builders.\n<!-- /protected -->\n\nkoujou spawned <task> --role builder\nkoujou spawned <epic> --role validator\nEach reviewer has a time box of 30 minutes.\nPlain words.\n' > skills/x/SKILL.md
git add -A && git -c user.name=t -c user.email=t@example.test commit -qm base
lc_try() { git checkout -q -B "$1" main && sed -i.bak "$2" skills/x/SKILL.md && rm -f skills/x/SKILL.md.bak && git -c user.name=t -c user.email=t@example.test commit -qam "$1"; }
lc_try protected 's/At most 3 builders/At most 5 builders/'
lc_try spawn '/role validator/d'
lc_try lowered 's/30 minutes/20 minutes/'
lc_try neutral 's/Plain words./Plainer words, said once./'
LS="$TESTS_DIR/../scripts/loosening-check.sh"
check "kj-po8.4: the loosening check flags an edit inside a protected section" bash -c 'o=$(bash "$0" main protected); test $? = 1 && echo "$o" | grep -q "protected section changed: skills/x/SKILL.md:7"' "$LS"
check "kj-po8.4: the loosening check flags a removed koujou spawned line" bash -c 'o=$(bash "$0" main spawn); test $? = 1 && echo "$o" | grep -q "koujou spawned lines 2 -> 1"' "$LS"
check "kj-po8.4: the loosening check flags a lowered time box" bash -c 'o=$(bash "$0" main lowered); test $? = 1 && echo "$o" | grep -q "a limit lowered"' "$LS"
check "kj-po8.4: the loosening check passes a neutral edit" bash -c 'bash "$0" main neutral | grep -q "nothing flagged"' "$LS"
check "kj-po8.4: the factory's skills and workers mark their protected sections" bash -c 'for f in skills/factory-run/SKILL.md skills/factory-retro/SKILL.md agents/factory-reviewer.md agents/factory-validator.md skills/factory/reference/blockers.md; do grep -q "<!-- protected: " "$0/$f" || exit 1; test "$(grep -c "<!-- protected: " "$0/$f")" = "$(grep -c "<!-- /protected -->" "$0/$f")" || exit 1; done' "$TESTS_DIR/.."
echo "  the owner's commands: approve, supply, release, notify (kj-po8.3)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
O="$WORK/owner"; mkdir "$O" && cd "$O" && git init -q -b main && bd init --non-interactive --skip-agents --prefix ow >/dev/null 2>&1
mkdir -p docs/factory/x && printf -- '---\nstatus: draft\n---\n# R\n\nstatus: draft stays in the body\n' > docs/factory/x/requirements.md && printf -- '---\nstatus: draft\n---\n# D\n' > docs/factory/x/design.md
oep=$(bd create "owner epic" -t epic --spec-id docs/factory/x/requirements.md --silent)
bd gate create --blocks "$oep" --reason "Waiting on the user: approve the plan" >/dev/null
bd gate create --blocks "$oep" --reason "not converging: R2 keeps failing" >/dev/null
check "kj-po8.3: approve stamps plan_approved_at and marks the work order approved (frontmatter only)" bash -c '"$0" approve "$1" --note "looks right" >/dev/null && bd show "$1" --json | grep -q plan_approved_at && grep -qx "status: approved" docs/factory/x/requirements.md && grep -qx "status: approved" docs/factory/x/design.md && grep -q "status: draft stays" docs/factory/x/requirements.md' "$K" "$oep"
check "kj-po8.3: approve resolves the approval gate and leaves any other gate" bash -c 'bd gate list --json | python3 -c "import json,sys; g=json.load(sys.stdin); assert len(g)==1 and \"converging\" in g[0][\"description\"], g"'
check "kj-po8.3: approve of a bead that does not exist fails" bash -c '! "$0" approve ow-nope' "$K"
key=$(bd create "P1: maps key in .env.local as MAPS_KEY" -t task -l factory:needs-user --silent); bd gate create --blocks "$key" --reason "Waiting on the user: maps key" >/dev/null
real=$(bd create "real maps call" -t task --silent); bd dep add "$real" "$key" >/dev/null
check "kj-po8.3: supply refuses a note that looks like the secret, and changes nothing" bash -c '! "$0" supply "$1" --note "$(printf sk_%s_%s live 0123456789abcdefABCDEF0123)" && test "$(bd show "$1" --json | python3 -c "import json,sys; print(json.load(sys.stdin)[0][\"status\"])")" = open' "$K" "$key"
check "kj-po8.3: supply resolves the gate, closes the input with the note, and unblocks the work behind it" bash -c '"$0" supply "$1" --note "in .env.local" >/dev/null && bd show "$1" --json | python3 -c "import json,sys; d=json.load(sys.stdin)[0]; assert d[\"status\"]==\"closed\" and \"in .env.local\" in d[\"close_reason\"] and d[\"metadata\"][\"supplied_at\"], d" && bd ready --json | grep -q "\"$2\""' "$K" "$key" "$real"
check "kj-po8.3: supply refuses a bead that is not a factory:needs-user input" bash -c '! "$0" supply "$1"' "$K" "$real"
printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | `true` |\n\n## Git policy\n\n- Base branch: `main`\n- Push: never (no remote)\n- Integration: local merge into base\n- Merge: factory; method: merge.\n' > FACTORY.md
git add FACTORY.md && git -c user.name=t -c user.email=t@example.test commit -qm profile && git branch "factory/$oep"
ow=$(bd create "Drop the legacy column" -t decision --parent "$oep" -l factory:decision,factory:one-way --silent); bd gate create --blocks "$ow" --reason "one-way: drops a column" >/dev/null
check "kj-po8.3: ship holds the epic branch while a one-way decision is open" bash -c '"$0" ship --branch "factory/$1" --no-gate --dry-run | grep -q "held: one-way decision $2" && ! "$0" ship --branch "factory/$1" --no-gate --dry-run | grep -q "would: merge"' "$K" "$oep" "$ow"
check "kj-po8.3: release refuses a bead that is not a one-way hold" bash -c '! "$0" release "$1"' "$K" "$real"
check "kj-po8.3: release lifts the hold: gate resolved, decision closed, the ship would merge" bash -c '"$0" release "$1" >/dev/null && bd show "$1" --json | python3 -c "import json,sys; d=json.load(sys.stdin)[0]; assert d[\"status\"]==\"closed\" and d[\"metadata\"][\"released_at\"], d" && test "$(bd gate list --json | python3 -c "import json,sys; print(len(json.load(sys.stdin)))")" = 1 && "$0" ship --branch "factory/$2" --no-gate --dry-run | grep -q "would: merge"' "$K" "$ow" "$oep"
mkdir -p "$WORK/notifybin"; printf '#!/bin/bash\nprintf "%%s|" "$@" > "%s/osascript.args"\n' "$WORK" > "$WORK/notifybin/osascript"; chmod +x "$WORK/notifybin/osascript"
check "kj-po8.3: notify logs the title and message and shows them with osascript" bash -c 'PATH="$0:$PATH" KOUJOU_NOTIFY= KOUJOU_STATE="$1/nstate" "$2" notify "proj: needs you" "maps key — then: koujou supply ow-1" && grep -q "	proj: needs you	maps key — then: koujou supply ow-1$" "$1/nstate/notifications.log" && grep -q "proj: needs you|maps key" "$1/osascript.args"' "$WORK/notifybin" "$WORK" "$K"
printf '#!/bin/bash\nexit 1\n' > "$WORK/notifybin/osascript"
check "kj-po8.3: notify never fails the caller (osascript failing, state not writable)" bash -c 'PATH="$0:$PATH" KOUJOU_STATE="$1/nstate" "$2" notify "t" "m" && touch "$1/afile" && PATH="$0:$PATH" KOUJOU_STATE="$1/afile/x" "$2" notify "t" "m" && test "$(wc -l < "$1/nstate/notifications.log")" -eq 2' "$WORK/notifybin" "$WORK" "$K"

for c in approve supply release; do
  check "kj-7ez: koujou $c with no argument prints its usage line and fails" bash -c 'o=$("$0" "$1" 2>&1); rc=$?; test $rc != 0 && echo "$o" | grep -q "^usage: koujou $1 <"' "$TESTS_DIR/../bin/koujou" $c
done

echo "  koujou next (kj-po8.1)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR; export KOUJOU_STATE="$WORK/state-next"
N="$WORK/next"; mkdir "$N" && cd "$N" && git init -q -b main && bd init --non-interactive --skip-agents --prefix nx >/dev/null 2>&1
nx() { "$TESTS_DIR/../bin/koujou" next "$@" --json | python3 -c "import json,sys; r=json.load(sys.stdin); print(r['step'], ' '.join(r['ready']), '|', ' '.join(r['blocked_by']), '|', r['detail'])"; }
step() { nx "$@" | cut -d' ' -f1; }
now() { date -u +%FT%TZ; }
ne=$(bd create "next epic" -t epic -p 1 --silent)
na=$(bd create "first" -t task --parent $ne --silent); nb=$(bd create "second" -t task --parent $ne --silent); bd dep add $nb $na >/dev/null
check "kj-po8.1: an epic with no plan_approved_at is awaiting-approval" test "$(step $ne)" = awaiting-approval
bd update $ne --set-metadata plan_approved_at=$(now) >/dev/null
check "kj-po8.1: approved, its unblocked task makes a wave and only that task is ready" bash -c '[ "$(echo "$1" | cut -d"|" -f1)" = "wave $2 " ]' _ "$(nx $ne)" $na
bd update $na --claim >/dev/null
check "kj-po8.1: a task in flight with no live agent is offered again in the wave" bash -c '[ "$(echo "$1" | cut -d"|" -f1)" = "wave $2 " ]' _ "$(nx $ne)" $na
"$K" spawned $na --role builder >/dev/null
check "kj-po8.1: a task whose builder is live is not offered" bash -c 'echo "$1" | grep -q "^wave  |.*1 with a live agent"' _ "$(nx $ne)"
"$K" reported $na --role builder >/dev/null; bd close $na -r done >/dev/null
nbg=$(bd gate create --blocks $nb --reason "Waiting on the user: a key" 2>/dev/null | sed -n 's/.*Created gate \([^ ]*\).*/\1/p')
check "kj-po8.1: every remaining task behind a gate is blocked, naming the gate" bash -c '[ -n "$2" ] && echo "$1" | grep -q "^blocked  | $2 |"' _ "$(nx $ne)" "$nbg"
bd gate resolve $nbg >/dev/null 2>&1 || bd close $nbg >/dev/null
bd update $nb --add-label factory:awaiting-merge >/dev/null
check "kj-po8.1: every task landed (closed or awaiting merge) and never validated is validate, with no review step between" test "$(step $ne)" = validate
"$K" spawned $ne --role validator >/dev/null; "$K" reported $ne --role validator --outcome fail >/dev/null
nbug=$(bd create "validator found it" -t bug -p 1 --parent $ne --silent)
check "kj-po8.1: an open fix-now bug after a validation round is fix, and asks for the triage record" bash -c 'echo "$1" | grep -q "^fix $2 |.*koujou converge .* --record"' _ "$(nx $ne)" $nbug
"$K" converge $ne --record >/dev/null 2>&1
check "kj-po8.1: once converge --record has stored the round, fix no longer asks for it" bash -c 'echo "$1" | grep "^fix $2 " | grep -vq "not recorded"' _ "$(nx $ne)" $nbug
bd update $ne --set-metadata round_open=2,2,2 >/dev/null
check "kj-po8.1: a fix loop whose open bugs have not come down in two rounds is blocked" bash -c 'echo "$1" | grep -q "^blocked .*not converging"' _ "$(nx $ne)"
bd update $ne --set-metadata round_open=1 >/dev/null
bd close $nbug -r fixed >/dev/null; bd update $ne --set-metadata validated_at=2000-01-01T00:00:00Z >/dev/null
check "kj-po8.1: a fix that landed after the last validation is validate again" bash -c 'echo "$1" | grep -q "^validate .*after the last validation"' _ "$(nx $ne)"
bd update $ne --set-metadata validated_at=2999-01-01T00:00:00Z >/dev/null
check "kj-po8.1: validated and not shipped is ship" test "$(step $ne)" = ship
bd update $ne --set-metadata pr_merged_at=$(now) >/dev/null
check "kj-5xx: merged (pr_merged_at) with no shipped_at is still ship: the deploy check is not the retro's" bash -c 'echo "$1" | grep -q "^ship .*no shipped_at"' _ "$(nx $ne)"
bd update $ne --set-metadata shipped_at=$(now) >/dev/null
check "kj-po8.1: shipped (shipped_at) with no retro_at is retro" test "$(step $ne)" = retro
bd update $ne --set-metadata retro_at=$(now) >/dev/null
check "kj-po8.1: shipped and retro_at is done" test "$(step $ne)" = done

pe=$(bd create "parked epic" -t epic -p 2 --silent); pt=$(bd create "its task" -t task --parent $pe --silent)
bd update $pe --set-metadata plan_approved_at=$(now) >/dev/null
ph=$(python3 -c 'import hashlib,os,sys; print(hashlib.sha1(os.path.realpath(sys.argv[1]).encode()).hexdigest()[:12])' "$(git rev-parse --show-toplevel)")
PARK="$TESTS_DIR/lib/park.py"; python3 "$PARK" set $pe STOP "over budget"
check "kj-po8.1: an epic the loop parked (STOP) is parked, with the step underneath" bash -c 'echo "$1" | grep -q "^parked .*STOP over budget.*underneath: wave"' _ "$(nx $pe)"
python3 "$PARK" set $pe AWAITING-APPROVAL $pe
check "kj-po8.1: parked for approval and since approved, it is no longer parked" test "$(step $pe)" = wave
python3 "$PARK" clear $pe
check "a park is a record in beads (label factory:parked, metadata parked), read by koujou next: cleared, the epic is no longer parked" bash -c 'test "$1" = wave && ! python3 "$0" get "$2" >/dev/null' "$PARK" "$(step $pe)" $pe

q0=$(bd create "urgent" -t epic -p 0 --silent); bd create "t" -t task --parent $q0 --silent >/dev/null; bd update $q0 --set-metadata plan_approved_at=$(now) >/dev/null
qu=$(bd create "not approved" -t epic -p 0 --silent); bd create "t" -t task --parent $qu --silent >/dev/null
check "kj-po8.1: --queue lists approved epics not done, in priority order, without the unapproved or the done" bash -c '[ "$("$0" next --queue --json | python3 -c "import json,sys; print(\" \".join(r[\"epic\"]+\":\"+r[\"step\"] for r in json.load(sys.stdin)))")" = "$1:wave $2:wave" ]' "$K" $q0 $pe
check "kj-po8.1: --queue without --json prints one line per epic" bash -c '[ "$("$0" next --queue | grep -c "  wave  ")" = 2 ]' "$K"

pr=$(bd create "Factory pass 7 (run record)" -t task -l factory:pass-7,factory:run --silent)
p1=$(bd create "pass task" -t task -l factory:pass-7 --silent); p2=$(bd create "pass task behind it" -t task -l factory:pass-7 --silent); bd dep add $p2 $p1 >/dev/null
check "kj-po8.1: a pass is awaiting-approval until its run record is approved" test "$(step --label factory:pass-7)" = awaiting-approval
bd update $pr --set-metadata plan_approved_at=$(now) >/dev/null
check "kj-po8.1: an approved pass makes a wave of its ready task, never its run record" bash -c '[ "$(echo "$1" | cut -d"|" -f1)" = "wave $2 " ]' _ "$(nx --label factory:pass-7)" $p1
check "kj-po8.1: --queue lists the approved pass by its label" bash -c '"$0" next --queue --json | grep -q "\"epic\": \"factory:pass-7\""' "$K"
# kj-pcx: an issue a task covers (metadata covered_by) is part of that task, not a task of its own
c8r=$(bd create "Factory pass 8 (run record)" -t task -l factory:pass-8,factory:run --silent); bd update $c8r --set-metadata plan_approved_at=$(now) >/dev/null
c8t=$(bd create "lane task" -t task -l factory:pass-8 --silent); bd update $c8t --set-metadata accept="echo 'ok 1 - $c8t: works'" >/dev/null
c8a=$(bd create "covered bug a" -t bug -l factory:pass-8 --silent); c8b=$(bd create "covered bug b" -t bug -l factory:pass-8 --silent)
bd update $c8a --set-metadata covered_by=$c8t >/dev/null; bd update $c8b --set-metadata covered_by=$c8t >/dev/null
check "kj-pcx: next makes a wave of the covering task only, never of the issues it covers" bash -c '[ "$(echo "$1" | cut -d"|" -f1)" = "wave $2 " ]' _ "$(nx --label factory:pass-8)" $c8t
check "kj-pcx: ready lists the covering task and not the covered issues" bash -c 'o=$("$0" ready --label factory:pass-8 2>/dev/null); echo "$o" | grep -q "^$1 " && ! echo "$o" | grep -q "covered bug"' "$K" $c8t
check "kj-pcx: accept --label passes when only covered issues lack a command, and counts them" bash -c 'o=$("$0" accept --label factory:pass-8) && echo "$o" | grep -q "1 passed, 0 failed, 0 without an acceptance command, 2 covered by a task"' "$K"
check "kj-pcx: converge does not count covered bugs as open fix-now bugs" bash -c '"$0" converge --label factory:pass-8 | grep -q "^continue: 0 open fix-now"' "$K"
bd update $c8t -s in_progress --add-label factory:awaiting-merge >/dev/null
check "kj-pcx: once the covering task has landed the pass moves on (validate), with covered issues still open" test "$(step --label factory:pass-8)" = validate
check "kj-po8.1: --json is one object with exactly epic, step, detail, ready and blocked_by" bash -c '"$0" next "$1" --json | python3 -c "
import json,sys
r=json.load(sys.stdin)
assert sorted(r)==[\"blocked_by\",\"detail\",\"epic\",\"ready\",\"step\"], r
assert r[\"epic\"]==sys.argv[1] and isinstance(r[\"ready\"],list) and isinstance(r[\"blocked_by\"],list) and isinstance(r[\"detail\"],str)
" "$1"' "$K" $ne
check "kj-po8.1: next reads beads once, with bd export" bash -c 'd=$(mktemp -d); printf "#!/bin/bash\necho \"\$1\" >> %s/calls\nexec %s \"\$@\"\n" "$d" "$(command -v bd)" > "$d/bd"; chmod +x "$d/bd"; PATH="$d:$PATH" "$0" next "$1" --json >/dev/null; [ "$(cat "$d/calls")" = export ]' "$K" $ne
check "kj-po8.1: an unknown epic is an error, a bare call a usage error" bash -c '! "$0" next nx-nope 2>/dev/null && "$0" next 2>&1 | grep -q "^usage"' "$K"
export KOUJOU_STATE="$WORK/state"
echo "  koujou loop (kj-po8.2): the driver, with a fake claude"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
LP="$WORK/loop"; FC="$WORK/fakeclaude"; mkdir -p "$LP" "$FC/bin" && cd "$LP" && git init -q -b main && bd init --non-interactive --skip-agents --prefix lp >/dev/null 2>&1
python3 "$TESTS_DIR/../bin/koujou-allowlist.py" write >/dev/null; trust "$LP"  # the driver starts no pass without a valid allow-list (kj-po8.4)
lep=$(bd create "loop epic" -t epic --silent); bd update "$lep" -s in_progress --set-metadata plan_approved_at=2026-11-29T00:00:00Z >/dev/null
bd create "a task of the loop epic" -t task --parent "$lep" --silent >/dev/null   # an approved epic with work, as koujou next needs
# The fake claude plays $FC/<n>.json (its stdout) for its n-th call, after running $FC/<n>.sh and sleeping $FC/<n>.sleep
# seconds (in a child, so a killed process group shows), and exits $FC/<n>.rc; it logs every call's arguments.
cat > "$FC/bin/claude" <<'SH'
#!/bin/bash
F="$(dirname "$0")/.."; n=$(( $(cat "$F/count" 2>/dev/null || echo 0) + 1 )); echo $n > "$F/count"
printf '%s\n' "$*" >> "$F/args"; test -e "$KOUJOU_STATE/awake.pid" && echo "$n" >> "$F/awake"
[ -f "$F/$n.sh" ] && bash "$F/$n.sh"
if [ -f "$F/$n.sleep" ]; then sleep "$(cat "$F/$n.sleep")" & echo $! > "$F/sleeper"; wait; fi
cat "$F/$n.json" 2>/dev/null; exit "$(cat "$F/$n.rc" 2>/dev/null || echo 0)"
SH
printf '#!/bin/bash\necho "$*" >> "%s/gh.args"\n' "$FC" > "$FC/bin/gh"; printf '#!/bin/bash\nexec sleep 300\n' > "$FC/bin/caffeinate"
chmod +x "$FC/bin/"*
export KOUJOU_STATE="$WORK/loopstate" KOUJOU_CLAUDE="$FC/bin/claude" KOUJOU_LOOP_RETRY_SLEEP=0 KOUJOU_LOOP_RATE_SLEEP=0 KOUJOU_LOOP_NO_AWAKE=1
export KOUJOU_LOOP_IDLE_HOURS=0   # a parked epic is waited on (kj-5ch); here the wait ends at once, so each run ends at its park
mark() { printf '{"type":"result","subtype":"success","is_error":false,"result":"pass over","structured_output":{"marker":"%s","arg":"%s"%s}}' "$1" "$2" "${3:+,\"wait\":$3}"; }
textmark() { printf '{"type":"result","is_error":false,"result":"done. {\\"marker\\": \\"%s\\", \\"arg\\": \\"%s\\"}"}' "$1" "$2"; }  # in a function: bash 3.2 brace-expands it inside "$(...)"
script() { # script <marker json or ''>...: one result per call, from a clean slate
  rm -rf "$FC"/[0-9]* "$FC/count" "$FC/args" "$FC/sleeper" "$FC/gh.args" "$FC/awake" "$KOUJOU_STATE/loop"; local n=0 r
  for r in "$@"; do n=$((n+1)); printf '%s' "$r" > "$FC/$n.json"; done; }
loopd() { echo "$KOUJOU_STATE"/loop/*; }
calls() { cat "$FC/count" 2>/dev/null || echo 0; }
runloop() { PATH="$FC/bin:$PATH" timeout 60 "$K" loop start --epic "$lep" --foreground "$@" > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }
logok() { python3 - "$(loopd)/log" "$@" <<'PY'
import json, sys
lines = [json.loads(l) for l in open(sys.argv[1])]
want = sys.argv[2:]
assert [f"{l['marker'] or '-'}:{l['result']}" for l in lines] == want, lines
assert all({"time", "epic", "marker", "arg", "duration_s", "result"} <= set(l) for l in lines), lines
PY
}

script "$(mark CONTINUE "$lep")" "$(mark DONE "$lep")"; runloop
check "kj-po8.2: CONTINUE runs the next pass at once, DONE ends the epic, one log line each" bash -c '[ "$(cat "$0/count")" = 2 ] && [ "$(cat "$1")" = 0 ] && '"$(declare -f logok loopd)"'; logok CONTINUE:continue DONE:done' "$FC" "$WORK/loop.rc"
check "kj-po8.2: a pass is claude -p /factory-run <epic> --headless, JSON out with the marker schema, dontAsk, never skipping permissions unless the owner chose bypass" bash -c 'l=$(head -1 "$0/args"); [[ "$l" == "-p /factory-run $1 --headless --step "*" --output-format json --json-schema "*"--permission-mode dontAsk"* ]] && [[ "$l" == *"\"AWAITING-APPROVAL\""* ]] && ! grep -q dangerously "$0/args" && [ "$(grep -c -- "\"--dangerously-skip-permissions\"" "$2")" = 1 ] && grep -q "if self.bypass:" "$2"' "$FC" "$lep" "$TESTS_DIR/../bin/koujou-loop.py"
check "kj-po8.5: the --json-schema a pass gets has no \$schema line (claude rejects the 2020-12 meta-schema)" bash -c '! head -1 "$0/args" | grep -q "json-schema.org"' "$FC"
check "kj-po8.5: a pass may write in the task worktrees: an absolute Edit rule for <repo>/../.factory-worktrees/<repo-name>" bash -c 'grep -q -- "--allowedTools Edit(/$1/.factory-worktrees/loop/\*\*)" "$0/args"' "$FC" "$(cd "$LP/.." && pwd -P)"
check "a pass may run the final check's scripts under the worktree root with bash, and bash nowhere else" bash -c 'grep -q -- "Bash(bash $1/.factory-worktrees/loop/\*)" "$0/args" && ! grep -q -- "Bash(bash \*)" "$0/args"' "$FC" "$(cd "$LP/.." && pwd -P)"
check "kj-po8.2: DONE notifies" grep -q "$lep done" "$KOUJOU_STATE/notifications.log"
check "kj-po8.2: the marker schema is valid JSON naming every marker" python3 -c 'import json,sys; s=json.load(open(sys.argv[1])); assert s["properties"]["marker"]["enum"]==["CONTINUE","WAIT","AWAITING-APPROVAL","BLOCKED","DONE","STOP"] and s["properties"]["wait"]["properties"]["kind"]["enum"]==["ci","deploy","time"]' "$TESTS_DIR/../skills/factory-run/marker.schema.json"

script "$(mark WAIT "$lep" '{"kind":"ci","id":"4242"}')" "$(mark WAIT "$lep" '{"kind":"time","id":"2020-01-01T00:00:00Z"}')" "$(textmark DONE "$lep")"; runloop
check "kj-po8.2: WAIT ci watches the run with gh, WAIT time sleeps until then, then the next pass" bash -c 'grep -qx "run watch 4242" "$0/gh.args" && [ "$(cat "$0/count")" = 3 ] && '"$(declare -f logok loopd)"'; logok WAIT:wait WAIT:wait DONE:done' "$FC"
check "kj-po8.2: a marker in the result text is read when there is no structured output" bash -c 'tail -1 "$(echo "$0"/loop/*)/log" | grep -q "\"marker\": \"DONE\""' "$KOUJOU_STATE"

for m in AWAITING-APPROVAL BLOCKED STOP; do
  script "$(mark "$m" "why-$m")" "$(mark DONE "$lep")"; runloop
  check "kj-po8.2: $m parks the epic, notifies and runs no more passes on it" bash -c '[ "$(cat "$0/count")" = 1 ] && python3 -c "import json,sys; p=json.loads(sys.argv[1]); assert p[\"marker\"]==sys.argv[3] and p[\"arg\"]==\"why-\"+sys.argv[3] and p[\"at\"] and p[\"why\"]==sys.argv[3]+\" why-\"+sys.argv[3], p" "$(python3 "$4" get "$3")" "$3" "$1" && grep -q "parked.*why-$1" "$2/notifications.log"' "$FC" "$m" "$KOUJOU_STATE" "$lep" "$PARK"
done
"$K" loop status > "$WORK/loop.status" 2>&1
check "kj-po8.2: status says not running, the epic and step, the last markers and what is parked and why" bash -c 'grep -q "^loop: not running" "$0" && grep -q "^epic: $1" "$0" && grep -q "STOP  why-STOP  -> parked" "$0" && grep -A1 "^parked:" "$0" | grep -q "$1: STOP why-STOP"' "$WORK/loop.status" "$lep"
"$K" loop log > "$WORK/loop.log" 2>&1
check "kj-po8.2: log prints the loop log, one JSON line per pass" bash -c '[ "$(wc -l < "$0")" -eq 1 ] && python3 -c "import json,sys; [json.loads(l) for l in open(sys.argv[1])]" "$0"' "$WORK/loop.log"

script "not json" ""; runloop
check "kj-po8.2: a pass with no marker is retried once, then the epic is parked (exit 1), not retried forever" bash -c '[ "$(cat "$0/count")" = 2 ] && [ "$(cat "$1")" = 1 ] && python3 "$3" get "$4" | grep -q "two passes failed" && '"$(declare -f logok loopd)"'; logok -:retry -:parked' "$FC" "$WORK/loop.rc" "$KOUJOU_STATE" "$PARK" "$lep"
script "" "$(mark DONE "$lep")"; runloop
check "kj-po8.2: one failed pass then a good one goes on, nothing parked" bash -c '[ "$(cat "$0/count")" = 2 ] && ! python3 "$2" get "$3" >/dev/null && '"$(declare -f logok loopd)"'; logok -:retry DONE:done' "$FC" "$KOUJOU_STATE" "$PARK" "$lep"

script "" "$(mark DONE "$lep")"; echo 30 > "$FC/1.sleep"; s0=$SECONDS
KOUJOU_LOOP_PASS_SECONDS=1 runloop; took=$((SECONDS - s0))
check "kj-po8.2: a pass over its timer is killed with its process group, counted as a failure, and retried" bash -c '[ "$1" -lt 20 ] && ! kill -0 "$(cat "$0/sleeper")" 2>/dev/null && grep -q "timed out" "$(echo "$2"/loop/*)/log" && '"$(declare -f logok loopd)"'; logok -:retry DONE:done' "$FC" "$took" "$KOUJOU_STATE"

script '{"type":"result","subtype":"success","is_error":true,"result":"API Error: 429 rate limit exceeded"}' '{"type":"result","is_error":true,"result":"Claude AI usage limit reached|1700000000"}' "$(mark DONE "$lep")"
echo 1 > "$FC/1.rc"; runloop --max-passes 1
check "kj-po8.2: a rate limit or usage cap sleeps and retries, not counted as a pass or a failure" bash -c '[ "$(cat "$0/count")" = 3 ] && ! python3 "$2" get "$3" >/dev/null && grep -q "\"counted\": false" "$(echo "$1"/loop/*)/log" && '"$(declare -f logok loopd)"'; logok -:rate-limited -:rate-limited DONE:done' "$FC" "$KOUJOU_STATE" "$PARK" "$lep"

script "" "" "$(mark DONE "$lep")"; echo 5 > "$FC/1.sleep"; echo 5 > "$FC/2.sleep"
KOUJOU_LOOP_PASS_SECONDS=1 KOUJOU_LOOP_FAKE_GAP=900 runloop --max-passes 1
check "kj-po8.2: a timeout the machine slept through (wall clock far ahead of monotonic) is retried, not counted" bash -c '[ "$(cat "$0/count")" = 3 ] && ! python3 "$2" get "$3" >/dev/null && '"$(declare -f logok loopd)"'; logok "-:retry (slept)" "-:retry (slept)" DONE:done' "$FC" "$KOUJOU_STATE" "$PARK" "$lep"

script "$(mark CONTINUE a)" "$(mark CONTINUE b)" "$(mark CONTINUE c)" "$(mark CONTINUE d)"; runloop --max-passes 2
check "kj-po8.2: --max-passes stops the loop after that many passes" bash -c '[ "$(cat "$0/count")" = 2 ] && [ "$(cat "$1")" = 0 ]' "$FC" "$WORK/loop.rc"

# --factory: a test points each pass at another koujou checkout's skills, workers and CLI, not the ones in ~/.claude
OF="$WORK/otherfactory"; mkdir -p "$OF/skills/factory-run" "$OF/bin" && touch "$OF/skills/factory-run/SKILL.md" && printf '#!/bin/bash\n' > "$OF/bin/koujou" && chmod +x "$OF/bin/koujou"
script "$(mark DONE "$lep")"; printf 'command -v koujou > "%s/koujou.path"\n' "$FC" > "$FC/1.sh"; runloop --factory "$OF"
check "kj-po8.5: --factory makes the pass read that checkout's factory-run, workers and CLI (prompt, --add-dir, PATH)" bash -c 'l=$(head -1 "$0/args"); [[ "$l" == "-p Read and follow $1/skills/factory-run/SKILL.md with arguments: $2 --headless --step "*". Use the factory"*"$1/agents"* ]] && [[ "$l" == *"--permission-mode dontAsk "*" --add-dir $1"* ]] && [ "$(cat "$0/koujou.path")" = "$1/bin/koujou" ]' "$FC" "$(cd "$OF" && pwd -P)" "$lep"
script "$(mark DONE "$lep")"; KOUJOU_FACTORY="$WORK/nofactory" runloop
check "kj-po8.5: KOUJOU_FACTORY naming a directory that is not a koujou checkout runs no pass" bash -c '[ "$(cat "$0/count" 2>/dev/null || echo 0)" = 0 ] && [ "$(cat "$1")" != 0 ] && grep -q "not a koujou checkout" "$2"' "$FC" "$WORK/loop.rc" "$WORK/loop.out"

# orphans: an agent a dead pass left live is ended as lost; one started before the pass (a chat's) is left alone
old=$(bd create "chat's builder" -t task --parent "$lep" --silent); gone=$(bd create "dead pass's builder" -t task --parent "$lep" --silent)
own=$(bd create "this pass's builder" -t task --parent "$lep" --silent)
bd update "$old" --set-metadata agent_live=builder@$(date -u -v-2H +%FT%TZ 2>/dev/null || date -u -d '-2 hours' +%FT%TZ) >/dev/null
bd update "$gone" --set-metadata agent_live=builder@$(date -u -v-5M +%FT%TZ 2>/dev/null || date -u -d '-5 minutes' +%FT%TZ) >/dev/null
script "" "$(mark DONE "$lep")"; echo 1 > "$FC/1.rc"; printf '"%s" spawned %s --role builder >/dev/null\n' "$K" "$own" > "$FC/1.sh"
"$K" loop status >/dev/null 2>&1; dead=$(bash -c 'echo $$'); sleep 0.1
printf '{"pid": %s, "epic": "%s", "started": "%s"}' "$dead" "$lep" "$(date -u -v-10M +%FT%TZ 2>/dev/null || date -u -d '-10 minutes' +%FT%TZ)" > "$(loopd)/pass.json"
runloop
outcome() { bd show "$1" --json | python3 -c 'import json,sys; m=json.load(sys.stdin)[0].get("metadata") or {}; print((m.get("agent_live") or "-") + " " + ",".join(e["outcome"] for e in json.loads(m.get("agent_log") or "[]")))'; }
check "kj-po8.2: an agent left live by a pass that is gone (pid recorded) ends with outcome lost" bash -c '[ "$('"$(declare -f outcome)"'; outcome "$0")" = "- lost" ]' "$gone"
check "kj-po8.2: an agent left live by a pass that died mid-run ends with outcome lost, and the loop went on" bash -c '[ "$('"$(declare -f outcome)"'; outcome "$0")" = "- lost" ] && [ "$(cat "$1/count")" = 2 ]' "$own" "$FC"
check "kj-po8.2: an agent started before the pass (a chat's) is left live, while the pass's are ended" bash -c '[[ "$('"$(declare -f outcome)"'; outcome "$0")" == builder@*" " ]] && [ "$('"$(declare -f outcome)"'; outcome "$1")" = "- lost" ]' "$old" "$gone"
check "kj-po8.2: reported --outcome lost is accepted" bash -c '"$0" reported "$1" --role builder --outcome lost >/dev/null && bd show "$1" --json | grep -q "lost"' "$K" "$old"

script "$(mark DONE "$lep")"; "$K" loop status >/dev/null 2>&1; touch "$(loopd)/STOP"; runloop
check "kj-po8.2: a STOP file stops the loop before any pass, and is cleared" bash -c '[ "$(cat "$0/count" 2>/dev/null || echo 0)" = 0 ] && test ! -e "$(echo "$1"/loop/*)/STOP" && grep -q "\"result\": \"stopped\"" "$(echo "$1"/loop/*)/log"' "$FC" "$KOUJOU_STATE"
script "$(mark CONTINUE "$lep")" "$(mark DONE "$lep")"; printf 'for d in "%s"/loop/*; do touch "$d/STOP"; done\n' "$KOUJOU_STATE" > "$FC/1.sh"; runloop
check "kj-po8.2: a STOP file written during a pass stops the loop after that pass" bash -c '[ "$(cat "$0/count")" = 1 ]' "$FC"

# one loop per project: a second start is refused while the first runs; stop --now kills it and its pass
script "$(mark DONE "$lep")"; echo 30 > "$FC/1.sleep"
(PATH="$FC/bin:$PATH" KOUJOU_LOOP_NO_AWAKE= KOUJOU_AWAKE_HOURS=1 timeout 60 "$K" loop start --epic "$lep" --foreground > "$WORK/loop1.out" 2>&1 &)
for _ in $(seq 50); do [ -s "$FC/sleeper" ] && break; sleep 0.2; done
"$K" loop status > "$WORK/loop.status" 2>&1; "$K" loop start --epic "$lep" --foreground > "$WORK/loop2.out" 2>&1; echo $? > "$WORK/loop2.rc"
check "kj-po8.2: the lock refuses a second loop on the same project" bash -c '[ "$(cat "$0")" = 1 ] && grep -q "already running" "$1"' "$WORK/loop2.rc" "$WORK/loop2.out"
check "kj-po8.2: the lock is a file of JSON naming the loop's pid and project (koujou update reads it)" python3 -c 'import json,os,sys; l=json.load(open(sys.argv[1])); os.kill(l["pid"], 0); assert os.path.realpath(l["project"]) == os.path.realpath(sys.argv[2])' "$(loopd)/lock" "$LP"
check "kj-po8.2: status shows a running loop, its epic and its pass" bash -c 'grep -q "^loop: running (pid" "$0" && grep -q "^epic: $1" "$0" && grep -q "^pass: pid" "$0"' "$WORK/loop.status" "$lep"
check "kj-po8.2: the machine is kept awake while the loop runs (koujou awake)" test -s "$FC/awake"
lpid=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["pid"])' "$(loopd)/lock"); "$K" loop stop --now >/dev/null 2>&1
for _ in $(seq 50); do kill -0 "$lpid" 2>/dev/null || break; sleep 0.2; done
check "kj-po8.2: stop --now ends the loop, kills its pass, releases the lock and the keep-awake" bash -c '[ -n "$0" ] && ! kill -0 "$0" 2>/dev/null && ! kill -0 "$(cat "$1/sleeper")" 2>/dev/null && test ! -e "$(echo "$2"/loop/*)/lock" && test ! -e "$(echo "$2"/loop/*)/STOP" && test ! -e "$2/awake.pid"' "$lpid" "$FC" "$KOUJOU_STATE"
script "$(mark DONE "$lep")"; "$K" loop status >/dev/null 2>&1; printf '{"pid": %s}' "$dead" > "$(loopd)/lock"; runloop
check "kj-po8.2: a stale lock (its loop is gone) is recovered" bash -c '[ "$(cat "$0/count")" = 1 ] && grep -q "stale lock" "$1"' "$FC" "$WORK/loop.out"

# the queue, with a fake koujou next: a parked epic is passed over for the next one, and the loop ends when none is left
printf '#!/bin/bash\ncat "%s/next.json"\n' "$FC" > "$FC/bin/next"; chmod +x "$FC/bin/next"
script "$(mark AWAITING-APPROVAL qa)" "$(mark DONE qb)"
printf '[{"epic":"qa","step":"wave"},{"epic":"qb","step":"wave"}]' > "$FC/next.json"
printf 'printf %s > "%s/next.json"\n' "'[{\"epic\":\"qa\",\"step\":\"awaiting-approval\"},{\"epic\":\"qb\",\"step\":\"wave\"}]'" "$FC" > "$FC/1.sh"
printf 'printf %s > "%s/next.json"\n' "'[{\"epic\":\"qa\",\"step\":\"awaiting-approval\"},{\"epic\":\"qb\",\"step\":\"done\"}]'" "$FC" > "$FC/2.sh"
(PATH="$FC/bin:$PATH" KOUJOU_NEXT="$FC/bin/next" timeout 60 "$K" loop start --queue --foreground > "$WORK/loop.out" 2>&1)
check "kj-po8.2: --queue parks an epic awaiting approval, takes the next queued one, and stops when nothing is left" bash -c '[ "$(cat "$0/count")" = 2 ] && sed -n 2p "$0/args" | grep -q "^-p /factory-run qb --headless" && grep -q "nothing approved" "$1"' "$FC" "$WORK/loop.out"
check "a pass is told the step koujou next gave (--step), so it reads that step's file and not every step" bash -c 'sed -n 1p "$0/args" | grep -q "^-p /factory-run qa --headless --step wave --output-format" && sed -n 2p "$0/args" | grep -q "^-p /factory-run qb --headless --step wave --output-format"' "$FC"

# daily cap: pause with a notification instead of running another pass
script "$(mark DONE "$lep")"; runloop; rm -f "$FC/count"
(sleep 2; touch "$(loopd)/STOP") & KOUJOU_LOOP_DAILY_PASSES=1 KOUJOU_LOOP_PAUSE_SECONDS=1 runloop; wait
check "kj-po8.2: the daily cap pauses the loop with a notification, running no pass" bash -c '[ "$(cat "$0/count" 2>/dev/null || echo 0)" = 0 ] && grep -q "daily cap reached" "$1/notifications.log"' "$FC" "$KOUJOU_STATE"
# the daily cap in dollars: what claude said each pass cost today, off unless the owner sets it
costly() { printf '{"type":"result","subtype":"success","is_error":false,"total_cost_usd":%s,"result":"pass over","structured_output":{"marker":"%s","arg":"%s"}}' "$1" "$2" "$3"; }
script "$(costly 1.25 CONTINUE "$lep")" "$(costly 1.25 DONE "$lep")"; runloop
check "with no dollar cap set, cost never pauses the loop; loop status shows what today cost" bash -c '[ "$(cat "$0/count")" = 2 ] && "$1" loop status | grep -q "^today: 2 passes, .* agents, \$2.50$"' "$FC" "$K"
script "$(costly 1.25 CONTINUE "$lep")" "$(costly 1.25 DONE "$lep")"
(sleep 6; touch "$(loopd)/STOP") & KOUJOU_LOOP_DAILY_USD=1 KOUJOU_LOOP_PAUSE_SECONDS=1 runloop; wait
check "KOUJOU_LOOP_DAILY_USD pauses the loop once the day has cost that much: one pass, then a notification, no second pass" bash -c '[ "$(cat "$0/count")" = 1 ] && grep -q "daily cap reached: .*\$1.25 (cap \$1)" "$1/notifications.log"' "$FC" "$KOUJOU_STATE"
mkdir -p "$KOUJOU_STATE"; printf '{"daily_usd": 2}' > "$KOUJOU_STATE/config.json"
check "the cap can live in config.json (daily_usd), shown by loop status" bash -c '"$0" loop status | grep -q "^today: .* of \$2$"' "$K"; rm -f "$KOUJOU_STATE/config.json"
export KOUJOU_STATE="$WORK/state"; unset KOUJOU_CLAUDE KOUJOU_LOOP_RETRY_SLEEP KOUJOU_LOOP_RATE_SLEEP KOUJOU_LOOP_NO_AWAKE KOUJOU_LOOP_IDLE_HOURS

echo "  the loop waits on a park, and the owner answers with a click (kj-5ch, kj-0x4)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR; cd "$LP"
export KOUJOU_STATE="$WORK/askstate" KOUJOU_CLAUDE="$FC/bin/claude" KOUJOU_LOOP_RETRY_SLEEP=0 KOUJOU_LOOP_RATE_SLEEP=0 KOUJOU_LOOP_NO_AWAKE=1 KOUJOU_LOOP_POLL_SECONDS=1
OSA="$WORK/osa"; mkdir -p "$OSA"   # a fake osascript: records each call's arguments, answers the n-th call with line n of replies
cat > "$OSA/osascript" <<'SH'
#!/bin/bash
F="$(dirname "$0")"; n=$(( $(cat "$F/n" 2>/dev/null || echo 0) + 1 )); echo $n > "$F/n"
{ echo "--- call $n"; printf '%s\n' "$@"; } >> "$F/calls"
echo "button returned:$(sed -n "${n}p" "$F/replies" 2>/dev/null), gave up:false"
SH
printf '#!/bin/bash\necho "$*" >> "%s/opened"\n' "$OSA" > "$OSA/open"; chmod +x "$OSA/osascript" "$OSA/open"
osa() { rm -f "$OSA/n" "$OSA/calls" "$OSA/opened"; printf '%s\n' "$@" > "$OSA/replies"; }
bgloop() { rm -f "$WORK/bg.rc"; (PATH="$OSA:$FC/bin:$PATH" timeout 150 "$K" loop start --epic "$1" --foreground > "$WORK/bg.out" 2>&1; echo $? > "$WORK/bg.rc") & }
until_() { local i; for i in $(seq 750); do eval "$1" && return 0; sleep 0.2; done; return 1; }   # up to 150 s: a park is several bd calls
newepic() { local e; e=$(bd create "$1" -t epic --silent); bd update "$e" -s in_progress >/dev/null; bd create "a task of $1" -t task --parent "$e" --silent >/dev/null; echo "$e"; }
parked_has() { python3 "$PARK" get "$1" >/dev/null 2>&1; }

ae=$(newepic "an epic whose plan waits"); script "$(mark AWAITING-APPROVAL "$ae")" "$(mark DONE "$ae")"; bgloop "$ae"
# The park is in beads some seconds before the loop says it waits (it reads the tracker again and notifies in between):
# wait for the loop's own word, not a fixed sleep, then give it two polls to show it starts no pass.
until_ "parked_has $ae"; until_ '"$K" loop status 2>/dev/null | grep -q "^loop: running .*waiting for you"'; sleep 2.5; "$K" loop status > "$WORK/ask.status" 2>&1
check "kj-5ch: a parked loop keeps running, re-checking without a pass" bash -c 'test ! -e "$0" && [ "$(cat "$1/count")" = 1 ] && grep -q "^loop: running .*waiting for you" "$2"' "$WORK/bg.rc" "$FC" "$WORK/ask.status"
"$K" approve "$ae" > "$WORK/approve.out" 2>&1; until_ 'test -e "$WORK/bg.rc"'
check "kj-5ch: koujou approve resumes the waiting loop: the next pass runs on the epic and the loop ends with it" bash -c '[ "$(cat "$0")" = 0 ] && [ "$(cat "$1/count")" = 2 ] && sed -n 2p "$1/args" | grep -q "^-p /factory-run $2 --headless" && grep -q "the loop (pid [0-9]*) picks this up" "$3"' "$WORK/bg.rc" "$FC" "$ae" "$WORK/approve.out"
a2=$(newepic "an epic nobody runs")
check "kj-5ch: approve with no loop running says how to start one" bash -c '"$0" approve "$1" | grep -q "no loop is running for this project: koujou loop start --epic $1"' "$K" "$a2"

a3=$(newepic "a forgotten plan"); script "$(mark AWAITING-APPROVAL "$a3")"; s0=$SECONDS
PATH="$FC/bin:$PATH" KOUJOU_LOOP_IDLE_HOURS=0.0006 timeout 60 "$K" loop start --epic "$a3" --foreground > "$WORK/idle.out" 2>&1; echo $? > "$WORK/idle.rc"
check "kj-5ch: a park nobody answers ends the loop after --idle-hours, with a notification" bash -c '[ "$(cat "$0")" = 0 ] && [ "$2" -ge 2 ] && [ "$(cat "$1/count")" = 1 ] && grep -q "stopped waiting.*koujou loop start --epic $3" "$4/notifications.log"' "$WORK/idle.rc" "$FC" "$((SECONDS - s0))" "$a3" "$KOUJOU_STATE"
python3 "$PARK" clear "$a3"  # the park of the run before is in beads, and outlives the loop state script() wipes
script "$(mark AWAITING-APPROVAL "$a3")"; bgloop "$a3"; until_ "parked_has $a3"; touch "$(loopd)/STOP"; until_ 'test -e "$WORK/bg.rc"'
check "kj-5ch: a STOP file ends a loop that waits on a park" bash -c '[ "$(cat "$0")" = 0 ] && [ "$(cat "$1/count")" = 1 ] && grep -q "\"result\": \"stopped\"" "$2"/loop/*/log' "$WORK/bg.rc" "$FC" "$KOUJOU_STATE"
script "$(mark STOP "over budget")" "$(mark DONE "$lep")"; bgloop "$lep"; until_ "parked_has $lep"; "$K" loop resume "$lep" > "$WORK/resume.out" 2>&1; until_ 'test -e "$WORK/bg.rc"'
check "kj-5ch: koujou loop resume lifts a STOP park and the waiting loop goes on" bash -c '[ "$(cat "$0")" = 0 ] && [ "$(cat "$1/count")" = 2 ] && grep -q "no longer parked" "$2"' "$WORK/bg.rc" "$FC" "$WORK/resume.out"

# the dialog: KOUJOU_NOTIFY cleared, a fake osascript on the PATH
ad=$(newepic "Export posts as CSV"); mkdir -p "docs/factory/ad" && printf -- '---\nstatus: draft\n---\n# R\n' > docs/factory/ad/requirements.md && printf -- '---\nstatus: draft\n---\n# P\n' > docs/factory/ad/plan.md
bd update "$ad" --spec-id docs/factory/ad/requirements.md >/dev/null 2>&1 || bd update "$ad" --set-metadata spec_id=docs/factory/ad/requirements.md >/dev/null
osa "Open plan" "Approve"; script "$(mark AWAITING-APPROVAL "$ad")" "$(mark DONE "$ad")"
KOUJOU_NOTIFY= bgloop "$ad"; until_ 'test -e "$WORK/bg.rc"'
check "kj-0x4: on AWAITING-APPROVAL the loop shows a dialog titled with the project: the epic, its tasks, buttons Later, Open plan, Approve" bash -c 'awk "/^--- call 1/{f=1;next} /^--- call/{f=0} f" "$0/calls" > "$0/c1"; grep -q "display dialog" "$0/c1" && grep -qx "koujou: loop" "$0/c1" && grep -q "$1: Export posts as CSV" "$0/c1" && grep -q "1 task(s)" "$0/c1" && [ "$(tail -3 "$0/c1" | tr "\n" ,)" = "Later,Open plan,Approve," ]' "$OSA" "$ad"
check "kj-0x4: Open plan opens the plan file and asks again, without that button" bash -c 'grep -q "docs/factory/ad/plan.md" "$0/opened" && awk "/^--- call 2/{f=1;next} /^--- call/{f=0} f" "$0/calls" | tail -2 | tr "\n" , | grep -qx "Later,Approve,"' "$OSA"
check "kj-0x4: Approve runs koujou approve, and the waiting loop goes on to the next pass" bash -c 'bd show "$1" --json | grep -q plan_approved_at && [ "$(cat "$0/count")" = 2 ] && [ "$(cat "$2")" = 0 ] && grep -q "^status: approved" docs/factory/ad/requirements.md' "$FC" "$ad" "$WORK/bg.rc"

bn=$(bd create "an epic that needs a key" -t epic --silent); bd update "$bn" -s in_progress --set-metadata plan_approved_at=2026-11-29T00:00:00Z >/dev/null
bt=$(bd create "charge cards" -t task --parent "$bn" --silent); nu=$(bd create "A Stripe test key" -t task --parent "$bn" -l factory:needs-user -d "Put STRIPE_KEY in .env.local" --silent); bd dep add "$bt" "$nu" >/dev/null
osa "Done"; script "$(mark BLOCKED "$nu")" "$(mark DONE "$bn")"; KOUJOU_NOTIFY= bgloop "$bn"; until_ 'test -e "$WORK/bg.rc"'
check "kj-0x4: a needs-user park asks what is needed and where, with Done and Later and no text field; Done runs koujou supply" bash -c 'grep -q "STRIPE_KEY in .env.local" "$0/calls" && grep -q "never in this dialog" "$0/calls" && ! grep -q "default answer" "$0/calls" && awk "/^--- call 1/{f=1;next} /^--- call/{f=0} f" "$0/calls" | tail -2 | tr "\n" , | grep -qx "Later,Done," && bd show "$1" --json | grep -q "\"status\": \"closed\"" && [ "$(cat "$2/count")" = 2 ]' "$OSA" "$nu" "$FC"

oe=$(bd create "an epic with a one-way change" -t epic --silent); bd update "$oe" -s in_progress --set-metadata plan_approved_at=2026-11-29T00:00:00Z >/dev/null
ot=$(bd create "drop the column" -t task --parent "$oe" --silent); ow=$(bd create "Drop the legacy column" -t decision --parent "$oe" -l factory:decision,factory:one-way --silent)
bd gate create --blocks "$ow" --reason "one-way: drops a column" >/dev/null; bd dep add "$ot" "$ow" >/dev/null; bd update "$ot" -s in_progress --set-metadata built_at=2026-11-29T00:00:00Z >/dev/null
script "$(mark BLOCKED "$ow")" "$(mark DONE "$oe")"; PATH="$FC/bin:$PATH" KOUJOU_LOOP_IDLE_HOURS=0 "$K" loop start --epic "$oe" --foreground >/dev/null 2>&1
osa "Release"; rm -f "$FC/count"; printf '%s' "$(mark DONE "$oe")" > "$FC/1.json"
PATH="$OSA:$FC/bin:$PATH" KOUJOU_NOTIFY= "$K" ask "$oe" > "$WORK/ask.out" 2>&1; until_ 'test -e "$FC/count"'; until_ '! "$K" loop running >/dev/null 2>&1'
check "kj-0x4: koujou ask brings back a one-way hold: Release runs koujou release, and starts a loop when none is running" bash -c 'awk "/^--- call 1/{f=1;next} /^--- call/{f=0} f" "$0/calls" | tail -2 | tr "\n" , | grep -qx "Later,Release," && bd show "$1" --json | grep -q "\"status\": \"closed\"" && grep -q "loop started" "$2" && [ "$(cat "$3/count")" = 1 ]' "$OSA" "$ow" "$WORK/ask.out" "$FC"

al=$(newepic "an epic told by log"); osa "Approve"; script "$(mark AWAITING-APPROVAL "$al")"
PATH="$OSA:$FC/bin:$PATH" KOUJOU_NOTIFY=log KOUJOU_LOOP_IDLE_HOURS=0 "$K" loop start --epic "$al" --foreground >/dev/null 2>&1
PATH="$OSA:$PATH" KOUJOU_NOTIFY=log "$K" ask "$al" > "$WORK/asklog.out" 2>&1
check "kj-0x4: with KOUJOU_NOTIFY=log no osascript runs; the log line and koujou ask print the exact command" bash -c 'test ! -e "$0/calls" && grep -q "$1 parked.*Answer: koujou approve $1" "$2/notifications.log" && grep -q "Answer: koujou approve $1" "$3" && ! bd show "$1" --json | grep -q plan_approved_at' "$OSA" "$al" "$KOUJOU_STATE" "$WORK/asklog.out"

# WAIT on a run gh cannot watch from here (Orbitary: the tracker repo is the project, the runs are in the code repo)
GH="$WORK/gh2"; mkdir -p "$GH"   # a fake gh: the runs live in acme/prod; without -R acme/prod it answers Not Found at once
cat > "$GH/gh" <<'SH'
#!/bin/bash
echo "$*" >> "$(dirname "$0")/args"
case "$1 $2" in
  "run watch") [[ " $* " == *" -R acme/prod "* ]] && exit 0; echo "HTTP 404: Not Found (repos/acme/tracker/actions/runs/$3)" >&2; exit 1;;
  "run view") [[ " $* " == *" -R acme/prod "* && "$3" == 77 ]] && { echo '{"status":"in_progress","conclusion":""}'; exit 0; }
              [[ "$3" == 55 ]] && { echo '{"status":"completed","conclusion":"success"}'; exit 0; }; echo "Not Found" >&2; exit 1;;
esac
SH
chmod +x "$GH/gh"; ghloop() { rm -f "$GH/args"; PATH="$GH:$FC/bin:$PATH" KOUJOU_LOOP_IDLE_HOURS=0 KOUJOU_LOOP_WAIT_SLEEP=1 timeout 60 "$K" loop start --epic "$lep" --foreground > "$WORK/gh.out" 2>&1; echo $? > "$WORK/gh.rc"; }
mkdir -p packages/prod && git -C packages/prod init -q && git -C packages/prod remote add origin git@github.com:acme/prod.git
script "$(mark WAIT "$lep" '{"kind":"ci","id":"77"}')" "$(mark DONE "$lep")"; ghloop
check "kj-0x4: WAIT on a run in the code repository under the project finds that repository and watches it there (-R)" bash -c 'grep -qx "run watch 77 -R acme/prod" "$0/args" && [ "$(cat "$1/count")" = 2 ]' "$GH" "$FC"
rm -rf packages
script "$(mark WAIT "$lep" '{"kind":"ci","id":"99","repo":"acme/prod"}')" "$(mark DONE "$lep")"; ghloop
check "kj-0x4: WAIT carries the run's repository (wait.repo), passed to gh as -R" bash -c 'head -1 "$0/args" | grep -qx "run watch 99 -R acme/prod" && [ "$(cat "$1/count")" = 2 ] && python3 -c "import json,sys; assert \"repo\" in json.load(open(sys.argv[1]))[\"properties\"][\"wait\"][\"properties\"]" "$2"' "$GH" "$FC" "$TESTS_DIR/../skills/factory-run/marker.schema.json"
script "$(mark WAIT "$lep" '{"kind":"ci","id":"55"}')" "$(mark DONE "$lep")"; ghloop
check "kj-0x4: a run gh cannot watch but has finished (gh run view) goes on to the next pass without backing off" bash -c 'grep -q "run view 55" "$0/args" && [ "$(cat "$1/count")" = 2 ] && ! grep -q "wait failed" "$2"/loop/*/log' "$GH" "$FC" "$KOUJOU_STATE"
w=$(mark WAIT "$lep" '{"kind":"ci","id":"88"}'); script "$w" "$w" "$w" "$w" "$w" "$w" "$(mark DONE "$lep")"; s0=$SECONDS; ghloop
check "kj-0x4: a WAIT whose run gh cannot watch backs off and parks after 3 in a row, never a pass per failure" bash -c '[ "$(cat "$0/count")" = 3 ] && [ "$3" -ge 3 ] && [ "$(grep -c "wait failed" "$1"/loop/*/log)" = 3 ] && python3 "$4" get "$5" | grep -q "cannot watch ci run 88" && grep -q "koujou loop resume" "$1/notifications.log"' "$FC" "$KOUJOU_STATE" "$WORK/gh.rc" "$((SECONDS - s0))" "$PARK" "$lep"

# a park whose question was answered elsewhere is dropped: the named bead approved or closed, or the epic closed
sp=$(newepic "an epic parked on another's plan"); sq=$(newepic "the plan it waited on"); sb=$(newepic "an epic parked on a blocker"); sx=$(bd create "the blocker" -t task --silent)
bd update "$sq" --set-metadata plan_approved_at=2026-11-29T00:00:00Z >/dev/null; bd close "$sx" -r done >/dev/null
python3 "$PARK" set "$sp" AWAITING-APPROVAL "$sq"; python3 "$PARK" set "$sb" BLOCKED "$sx"; python3 "$PARK" set "$lep" STOP "over budget"
"$K" loop status > "$WORK/stale.status" 2>&1
check "kj-5ch: a park whose named bead was approved or closed is dropped; loop status no longer shows it" bash -c 'grep -A3 "^parked:" "$0" | grep -q "$3: STOP" && ! grep -q "$1:" "$0" && ! grep -q "$2:" "$0" && ! python3 "$4" get "$1" >/dev/null && ! python3 "$4" get "$2" >/dev/null' "$WORK/stale.status" "$sp" "$sb" "$lep" "$PARK"
# parks once lived in the loop's own parked.json: the first loop command moves them onto their beads
python3 "$PARK" clear "$lep"; printf '{"%s": {"marker": "STOP", "arg": "old", "why": "STOP old", "since": "2026-11-28T00:00:00Z"}}' "$lep" > "$(loopd)/parked.json"
"$K" loop status > "$WORK/migrated.status" 2>&1
check "a parked.json left by an older loop is moved into beads once, and the file set aside" bash -c 'python3 "$0" get "$1" | grep -q "\"why\": \"STOP old\"" && test ! -e "$2/parked.json" && test -e "$2/parked.json.migrated" && grep -q "$1: STOP old (since 2026-11-28T00:00:00Z)" "$3"' "$PARK" "$lep" "$(loopd)" "$WORK/migrated.status"
python3 "$PARK" clear "$lep"
export KOUJOU_STATE="$WORK/state"; unset KOUJOU_CLAUDE KOUJOU_LOOP_RETRY_SLEEP KOUJOU_LOOP_RATE_SLEEP KOUJOU_LOOP_NO_AWAKE KOUJOU_LOOP_POLL_SECONDS


echo "  fixes from the second real loop run"
K="$TESTS_DIR/../bin/koujou"; export KOUJOU_STATE="$WORK/loopstate"   # never the real ~/.koujou
check "run2: stamp sets each key to the current UTC time" bash -c 'cd "$1" && i=$(bd create stamped -t task --silent) && "$0" stamp "$i" built_at merged_at >/dev/null && bd show "$i" --json | python3 -c "import json,sys,re; m=json.load(sys.stdin)[0][\"metadata\"]; assert m[\"built_at\"]==m[\"merged_at\"] and re.match(r\"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$\", m[\"built_at\"]), m"' "$K" "$LP"
check "run2: stamp refuses something that is not a metadata key" bash -c 'cd "$1" && ! "$0" stamp x "built_at=1" >/dev/null 2>&1' "$K" "$LP"
cd "$LP"; tt=$(bd create "built during a pass" -t task --parent "$lep" --silent)
"$K" spawned "$tt" --role builder --for "build" >/dev/null
script "$(printf '{"type":"result","is_error":false,"total_cost_usd":1.234,"result":"x","structured_output":{"marker":"DONE","arg":"%s"}}' "$lep")"
printf 'cd "%s" && bd update "%s" --set-metadata built_at=$(date -u -v+2S +%%FT%%TZ 2>/dev/null || date -u -d "+2 seconds" +%%FT%%TZ) >/dev/null' "$LP" "$tt" > "$FC/1.sh"
runloop
check "run2: after each pass the driver logs an agent its stage stamp ended and takes it off agent_live" bash -c 'bd show "$0" --json | python3 -c "import json,sys; m=json.load(sys.stdin)[0][\"metadata\"]; assert not m.get(\"agent_live\") and \"builder\" in m.get(\"agent_log\",\"\"), m"' "$tt"
check "run2: the loop log carries each pass's cost, and every pass's JSON is kept" bash -c 'grep -q "\"cost_usd\": 1.23" "$0/log" && test "$(ls "$0/passes" | wc -l | tr -d " ")" -ge 1' "$(loopd)"
check "run2: the allow-list allows env VAR=… commands" python3 -c 'import sys,importlib.util as u; s=u.spec_from_file_location("al", sys.argv[1]); m=u.module_from_spec(s); s.loader.exec_module(m); assert "Bash(env *)" in m.BASE' "$TESTS_DIR/../bin/koujou-allowlist.py"
echo "  fixes from the first real loop run (kj-po8.5)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
FR="$WORK/firstrun"; mkdir "$FR" && cd "$FR" && git init -q -b main && bd init --non-interactive --skip-agents --prefix fr >/dev/null 2>&1
git -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m base
fe=$(bd create "an epic with decisions" -t epic --silent); ft=$(bd create "a task" -t task --parent "$fe" --silent)
bd update "$ft" --set-metadata accept='true # fr-task' >/dev/null
fd=$(bd create "a recorded decision" -t decision --parent "$fe" -l factory:decision --silent); bd close "$fd" -r recorded >/dev/null
check "kj-po8.5: accept --parent skips recorded decisions (no 'none' line for them)" bash -c 'o=$("$0" accept --parent "$1" 2>&1); ! echo "$o" | grep -q "none  $2"' "$K" "$fe" "$fd"
check "kj-po8.5: budget does not count decisions as planned tasks" bash -c '"$0" budget "$1" | grep -q "(1 planned tasks)"' "$K" "$fe"
check "kj-po8.5: accept --help prints the usage instead of a traceback" bash -c '"$0" accept --help 2>&1 | grep -q "^koujou accept" && ! "$0" accept --help 2>&1 | grep -q Traceback' "$K"
git worktree add -q -b "factory/$fe" "$WORK/firstrun-epic" && mkdir -p "$WORK/firstrun-epic/docs/factory/x" && printf -- '---\nstatus: draft\n---\n# R\n' > "$WORK/firstrun-epic/docs/factory/x/requirements.md" && git -C "$WORK/firstrun-epic" add -A && git -C "$WORK/firstrun-epic" -c user.name=t -c user.email=t@example.test commit -qm plan
bd update "$fe" --spec-id docs/factory/x/requirements.md >/dev/null 2>&1 || bd update "$fe" --set-metadata spec_id=docs/factory/x/requirements.md >/dev/null
check "kj-po8.5: approve finds the plan package on the epic branch's worktree and commits the approval there" bash -c 'git -c user.name=t -c user.email=t@example.test -C "$2" config user.name t; "$0" approve "$1" >/dev/null 2>&1; grep -q "^status: approved" "$2/docs/factory/x/requirements.md" && git -C "$2" log -1 --format=%s | grep -q "Plan approved"' "$K" "$fe" "$WORK/firstrun-epic"
printf '# P\n\n| Purpose | Command |\n|---|---|\n| Gate | `PORT=3000 npm start && npm test` |\n' > FACTORY.md
check "kj-po8.5: the allow-list allows each profile command's program (npm *) and validators' curl, without dead worktree rules" python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import importlib.util as u; s=u.spec_from_file_location("al", sys.argv[1]+"/koujou-allowlist.py"); m=u.module_from_spec(s); s.loader.exec_module(m); r=m.BASE+m.profile_commands(); assert "Bash(npm *)" in r and "Bash(node *)" in r and "Bash(curl *)" in r and not any("../" in x for x in r), r' "$TESTS_DIR/../bin"
echo "  the README tells a new user how to run the factory without a chat (kj-07q.1)"
RD="$TESTS_DIR/../README.md"
check "kj-07q.1: the README has a section on running without a chat, at most 250 words, naming the loop's commands, the notifications log, the board and the design" python3 -c 'import re,sys,pathlib
t = pathlib.Path(sys.argv[1]).read_text()
m = re.search(r"^## [^\n]*without a chat[^\n]*\n.*?(?=^## |\Z)", t, re.S | re.M | re.I)
assert m, "no section"
s = m.group(0)
for need in ["koujou loop start --epic", "--queue", "koujou approve", "koujou supply", "koujou release", "koujou loop status", "koujou loop log", "koujou loop stop", "~/.koujou/notifications.log", "board", "](docs/design/loop.md)"]:
    assert need in s, need
assert len(s.split()) <= 250, len(s.split())' "$RD"
check "kj-07q.1: the README no longer says the factory merges on the owner's approval" bash -c '! grep -q -i -e "merges when you approve" -e "merge with your approval" -e "Approve, and the factory merges it" "$0"' "$RD"
check "kj-07q.1: the pull request bullet, the /factory-ship row and step 5 each say the factory merges once the pull request is mergeable" bash -c 'grep "^\* \*\*Ships by pull request:\*\*" "$0" | grep -q "mergeable" && grep "^| ./factory-ship. |" "$0" | grep -q "mergeable" && grep "^\*\*5\. It ships\.\*\*" "$0" | grep -q "mergeable"' "$RD"


echo "  trivial work stops paying for the whole run (kj-1vg)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR; export KOUJOU_STATE="$WORK/state-direct"
DR="$WORK/direct"; mkdir "$DR" && cd "$DR" && git init -q -b main && bd init --non-interactive --skip-agents --prefix dr >/dev/null 2>&1; trust "$DR"
dstep() { "$K" next "$@" --json | python3 -c "import json,sys; r=json.load(sys.stdin); print(r['step'], ' '.join(r['ready']))"; }
de=$(bd create "Fix a README sentence" -t epic -p 1 --silent); bd update "$de" --set-metadata lane=direct >/dev/null
check "kj-1vg.1: an epic sized Direct (lane=direct) is the direct step, with no plan approval and no tasks, itself ready" test "$(dstep $de)" = "direct $de"
check "kj-1vg.1: next --queue lists the Direct epic though no plan was approved" bash -c '"$0" next --queue --json | python3 -c "import json,sys; assert [(r[\"epic\"], r[\"step\"]) for r in json.load(sys.stdin)]==[(sys.argv[1], \"direct\")]" "$1"' "$K" $de
dg=$(bd gate create --blocks $de --reason "Waiting on the user: access" 2>/dev/null | sed -n 's/.*Created gate \([^ ]*\).*/\1/p')
check "kj-1vg.1: a Direct epic behind a gate is blocked, naming it" bash -c '[ -n "$1" ] && "$0" next "$2" | grep -q "^blocked: .*$1"' "$K" "$dg" $de
bd gate resolve $dg >/dev/null 2>&1 || bd close $dg >/dev/null
bd update $de --set-metadata shipped_at=2026-11-29T00:00:00Z >/dev/null
check "kj-1vg.1: a shipped Direct epic is done, with no retro step" test "$(dstep $de)" = "done "
# the loop driver runs a pass on a Direct epic (it is not parked as awaiting approval) and DONE ends it
dl=$(bd create "Another sentence" -t epic --silent); bd update "$dl" --set-metadata lane=direct >/dev/null
python3 "$TESTS_DIR/../bin/koujou-allowlist.py" write >/dev/null
script "$(mark DONE "$dl")"
(export KOUJOU_CLAUDE="$FC/bin/claude" KOUJOU_LOOP_NO_AWAKE=1; PATH="$FC/bin:$PATH" timeout 60 "$K" loop start --epic "$dl" --foreground > "$WORK/dloop.out" 2>&1; echo $? > "$WORK/dloop.rc")
check "kj-1vg.1: the loop runs a headless pass on a Direct epic (step direct) and ends on its DONE" bash -c '[ "$(cat "$0/count")" = 1 ] && [ "$(cat "$1")" = 0 ] && head -1 "$0/args" | grep -q "^-p /factory-run $2 --headless" && grep -q "(step: direct)" "$3"' "$FC" "$WORK/dloop.rc" "$dl" "$WORK/dloop.out"

# koujou ship runs the profile's Fast gate for a Markdown-only diff, the full gate otherwise
FG="$WORK/fastgate"; mkdir "$FG" && cd "$FG" && git init -q -b main
printf '# P\n\n| Purpose | Command |\n|---|---|\n| Gate | `touch full-ran` |\n| Fast gate | `touch fast-ran` |\n\n## Git policy\n- Base branch: `main`\n- Push: never (no remote)\n- Integration: local merge into base\n' > FACTORY.md
printf 'full-ran\nfast-ran\n' > .gitignore; echo '# R' > README.md; echo 'x' > code.sh
git add -A && git -c user.name=t -c user.email=t@example.test commit -qm base
git worktree add -q -b docs "$WORK/fg-docs" && echo 'more' >> "$WORK/fg-docs/README.md" && git -C "$WORK/fg-docs" -c user.name=t -c user.email=t@example.test commit -qam "docs only"
git worktree add -q -b code "$WORK/fg-code" && echo 'y' >> "$WORK/fg-code/code.sh" && echo 'more' >> "$WORK/fg-code/README.md" && git -C "$WORK/fg-code" -c user.name=t -c user.email=t@example.test commit -qam "code and docs"
check "kj-1vg.2: ship --dry-run on a Markdown-only diff would run the Fast gate" bash -c '"$0" ship --branch docs --dry-run | grep -q "would: run the gate: touch fast-ran"' "$K"
check "kj-1vg.2: ship --dry-run on a diff with code would run the full gate" bash -c '"$0" ship --branch code --dry-run | grep -q "would: run the gate: touch full-ran"' "$K"
check "kj-1vg.2: ship of a Markdown-only branch runs only the Fast gate, where the branch is checked out, then merges" bash -c '"$0" ship --branch docs | grep -q "merged docs into main" && test -e "$1/fast-ran" && test ! -e "$1/full-ran"' "$K" "$WORK/fg-docs"
sed -i.bak '/Fast gate/d' FACTORY.md && rm -f FACTORY.md.bak && git -c user.name=t -c user.email=t@example.test commit -qam "no fast gate"
git worktree add -q -b docs2 "$WORK/fg-docs2" && echo 'again' >> "$WORK/fg-docs2/README.md" && git -C "$WORK/fg-docs2" -c user.name=t -c user.email=t@example.test commit -qam "docs again"
check "kj-1vg.2: with no Fast gate row a Markdown-only diff runs the full gate" bash -c '"$0" ship --branch docs2 --dry-run | grep -q "would: run the gate: touch full-ran"' "$K"
export KOUJOU_STATE="$WORK/state"

echo "  fixes from the loop run on koujou itself (kj-1vg)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR; export KOUJOU_STATE="$WORK/kj1vg-state"
# KOUJOU_CHECK runs only the sections its checks need; a section a kept one leans on runs too, and a failing filtered
# run runs every section before it fails
SX="$WORK/sections"; mkdir -p "$SX" && cd "$SX"
cat > "$SX/t.sh" <<SH
. "$TESTS_DIR/lib/expect.sh"; only_sections "\$0"
M="$SX"
echo "  one"
cd "\$M"
X=1
echo "  two"
cd "\$M"
touch "\$M/two-ran"; check "other" true
echo "  three"
cd "\$M"
check "probe uses one" test "\$X" = 1
echo "  four"
cd "\$M"
check "probe needs two's file" test -e "\$M/two-ran"
echo "  five"
cd "\$M"
check "probe fails" false

finish
SH
check "kj-1vg.3: a filtered run skips sections with no matching check, keeping one whose variable a kept section uses" bash -c 'o=$(KOUJOU_CHECK="uses one" bash "$0/t.sh") && echo "$o" | grep -q "ok    probe uses one" && test ! -e "$0/two-ran" && ! echo "$o" | grep -q "  two"' "$SX"
check "kj-1vg.3: a filtered run that fails runs every section before it counts (a dependency the reading missed)" bash -c 'rm -f "$0/two-ran"; o=$(KOUJOU_CHECK="needs two" bash "$0/t.sh") && echo "$o" | grep -q "running every section" && echo "$o" | grep -q "ok    probe needs two"' "$SX"
check "kj-1vg.3: a check that fails in every section still fails" bash -c '! KOUJOU_CHECK="probe fails" bash "$0/t.sh" >/dev/null' "$SX"
# headless claude drops the allow-list of a workspace it has not trusted; check and init say so
TR="$WORK/trusty"; mkdir "$TR" && cd "$TR" && git init -q -b main && "$K" init >/dev/null 2>&1
check "kj-1vg.6: allowlist check fails a workspace Claude Code has not trusted, saying how to trust it" bash -c 'o=$("$0" allowlist check); test $? = 1 && echo "$o" | grep -q "not trusted" && echo "$o" | grep -q "hasTrustDialogAccepted" && echo "$o" | grep -q "$1/.claude.json"' "$K" "$CLAUDE_CONFIG_DIR"
check "kj-1vg.6: init notes an untrusted workspace" bash -c '"$0" init 2>&1 | grep -q "note .*not trusted"' "$K"
trust "$TR"
check "kj-1vg.6: once trusted (\$CLAUDE_CONFIG_DIR/.claude.json), allowlist check passes and init is quiet about it" bash -c '"$0" allowlist check | grep -q "allow rules" && ! "$0" init 2>&1 | grep -q "not trusted"' "$K"
NB="$WORK/kj1vg-bin"; mkdir -p "$NB"; printf '#!/bin/bash\necho called >> "%s/osascript.calls"\n' "$WORK" > "$NB/osascript"; chmod +x "$NB/osascript"
check "kj-1vg.6: with KOUJOU_NOTIFY=log (set for every test) notify writes the log and shows no desktop notification" bash -c 'PATH="$0:$PATH" "$1" notify "t" "m" && grep -q "	t	m$" "$KOUJOU_STATE/notifications.log" && test ! -e "$2/osascript.calls" && test "$KOUJOU_NOTIFY" = log' "$NB" "$K" "$WORK"
# koujou loop status re-reads the step while a pass runs, instead of the one from the pass's start
"$K" loop status >/dev/null 2>&1; LD=$(echo "$KOUJOU_STATE"/loop/*)
printf '{"status": "pass running", "epic": "tr-1", "step": "awaiting-approval", "started": "2026-11-29T00:00:00Z"}' > "$LD/state.json"
printf '{"pid": %s}' $$ > "$LD/lock"; printf '#!/bin/bash\necho %s\n' "'{\"epic\": \"tr-1\", \"step\": \"wave\", \"detail\": \"2 ready\"}'" > "$NB/next"; chmod +x "$NB/next"
check "kj-1vg.7: loop status shows a running pass's current step, and the one it began at" bash -c 'o=$(KOUJOU_NEXT="$1/next" "$0" loop status); echo "$o" | grep -q "^epic: tr-1  step: wave  (2 ready)  \[pass began at: awaiting-approval\]"' "$K" "$NB"
rm -f "$LD/lock"
# approve commits the plan on the epic worktree even when the pass has not committed (or added) it yet
AP="$WORK/approve"; mkdir "$AP" && cd "$AP" && git init -q -b main && bd init --non-interactive --skip-agents --prefix ap >/dev/null 2>&1
git -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m base
ae=$(bd create "an epic planned headless" -t epic --silent)
git worktree add -q -b "factory/$ae" "$WORK/approve-epic" && mkdir -p "$WORK/approve-epic/docs/factory/y" && printf -- '---\nstatus: draft\n---\n# R\n' > "$WORK/approve-epic/docs/factory/y/requirements.md"
bd update "$ae" --spec-id docs/factory/y/requirements.md >/dev/null 2>&1 || bd update "$ae" --set-metadata spec_id=docs/factory/y/requirements.md >/dev/null
check "kj-fb7: approve commits a plan the epic worktree has not added to git yet" bash -c 'git -C "$2" config user.name t; git -C "$2" config user.email t@example.test; "$0" approve "$1" >/dev/null 2>&1; git -C "$2" log -1 --format=%s | grep -q "Plan approved ($1" && git -C "$2" show HEAD:docs/factory/y/requirements.md | grep -qx "status: approved"' "$K" "$ae" "$WORK/approve-epic"

echo "  the owner's bypass setting: passes skip permission checks only when the owner chose it"
cd "$LP" && unset KOUJOU_PERMISSIONS && rm -f "$KOUJOU_STATE/config.json"
script "$(mark DONE "$lep")"; KOUJOU_PERMISSIONS=bypass runloop
check "bypass: KOUJOU_PERMISSIONS=bypass runs passes with --dangerously-skip-permissions and no dontAsk, and says so" bash -c 'grep -q -- "--dangerously-skip-permissions" "$0/args" && ! grep -q dontAsk "$0/args" && grep -q "permissions: bypass" "$1"' "$FC" "$WORK/loop.out"
printf '{"permissions": "bypass"}' > "$KOUJOU_STATE/config.json"; mv .claude/settings.json "$WORK/settings.aside"
script "$(mark DONE "$lep")"; runloop
check "bypass: {\"permissions\": \"bypass\"} in the koujou config does the same, and the loop starts with no allow-list to check" bash -c '[ "$(cat "$0/count")" = 1 ] && grep -q -- "--dangerously-skip-permissions" "$0/args"' "$FC"
rm -f "$KOUJOU_STATE/config.json"; script "$(mark DONE "$lep")"; runloop
check "bypass: without it the loop still refuses a project with no allow-list, running no pass" bash -c '[ "$(cat "$0/count" 2>/dev/null || echo 0)" = 0 ] && [ "$(cat "$1")" != 0 ]' "$FC" "$WORK/loop.rc"
mv "$WORK/settings.aside" .claude/settings.json
script "$(mark DONE "$lep")"; runloop --bypass
check "bypass: loop start --bypass turns it on for one loop" grep -q -- "--dangerously-skip-permissions" "$FC/args"

# kj-2c4: the loop hands each pass the profile's commands as they read now (the settings were written before the profile)
printf '# Factory profile\n\n## Commands\n\n| Step | Command |\n|---|---|\n| Gate | `make gate` |\n' > FACTORY.md
script "$(mark DONE "$lep")"; runloop
check "kj-2c4: a pass's --allowedTools carries the profile's gate command, after the worktree rule" bash -c 'grep -q -- "--allowedTools Edit(/.*/\*\*) Bash(make gate) " "$0/args" && ! grep -q "make gate" .claude/settings.json' "$FC"
rm -f FACTORY.md

finish
