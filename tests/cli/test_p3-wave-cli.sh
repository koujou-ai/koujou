#!/bin/bash
# p3-wave-cli: koujou wave args, take and report. A wave's agents only build: take claims a ready task whose lane meets
# none in flight, never more than the slots, and report lands and closes it through koujou land and koujou close.
# One small epic carries the checks, each building on the state the one before left: run the file, not a check of it.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
R="$WORK/pw"; mkdir -p "$R" && cd "$R" && git init -q -b main && bd init --non-interactive --skip-agents --prefix pw >/dev/null 2>&1
git config user.name "koujou test" && git config user.email "test@koujou.invalid"
printf '## Limits\n\n- `max_parallel_builders`: 3\n' > FACTORY.md
E=$(bd create "a wave by code" -t epic --silent)
bd update "$E" -s in_progress --set-metadata plan_approved_at=2026-12-04T00:00:00Z >/dev/null
git add -A && git commit -qm base && git checkout -qb "factory/$E"
task() { # task <title> <dir> [bd create flags]: a task of the epic whose test is `sh test/<id>.sh`, its file seeded wrong on the epic branch; prints the id
  local t title="$1" dir="$2"; shift 2
  t=$(bd create "$title" -t task --parent "$E" -d d --acceptance "- x" --silent "$@") || return 1
  bd update "$t" --set-metadata accept="sh test/$t.sh" >/dev/null
  mkdir -p "$dir" && echo bad > "$dir/$t.txt" && git add -A && git commit -qm "seed $t" && echo "$t"
}
lane() { bd update "$1" --set-metadata lane="$2" ${3:+--set-metadata shares="$3"} >/dev/null; }   # lane <id> <globs as JSON> [shares as JSON]
build() { # build <id> <dir> <good|bad> [probe]: in the worktree take made, the task's file set and its test, committed; with probe, the test notes the bead's wave_state when it runs
  local w="$WORK/.factory-worktrees/pw/$1"
  mkdir -p "$w/test" && echo "$3" > "$w/$2/$1.txt"
  { [[ -z ${4:-} ]] || echo "bash \"$WORK/state.sh\" $1 >> \"$WORK/seen\""
    printf 'grep -q good %s/%s.txt && echo "%s passes" || { echo "%s fails its test"; exit 1; }\n' "$2" "$1" "$1" "$1"; } > "$w/test/$1.sh"
  git -C "$w" add -A && git -C "$w" commit -qm "build $1 $3"
}
wave() { koujou wave "$@" 2>> "$WORK/err"; }
is() { # is <answer file> <json>: the file holds exactly that object
  python3 -c 'import json, sys; assert json.load(open(sys.argv[1])) == json.loads(sys.argv[2])' "$1" "$2"; }
holds() { # holds <answer file>: the answer is a hold for review (what else it carries for the reviewer is p3-wave-fixes')
  python3 -c 'import json, sys; assert json.load(open(sys.argv[1]))["hold"] == "review"' "$1"; }
get() { # get <answer file> <key.key>: that value of the answer, "" when it has none
  python3 -c 'import json, sys
d = json.load(open(sys.argv[1]))
for k in sys.argv[2].split("."): d = d[k]
print(json.dumps(d) if isinstance(d, bool) else d)' "$1" "$2" 2>/dev/null; }
field() { bd show "$1" --json | python3 -c 'import json,sys; print(json.load(sys.stdin)[0].get(sys.argv[1]) or "")' "$2"; }
meta_of() { bd show "$1" --json | python3 -c 'import json,sys; print((json.load(sys.stdin)[0].get("metadata") or {}).get(sys.argv[1], ""))' "$2"; }
has_label() { bd show "$1" --json | python3 -c 'import json,sys; sys.exit(sys.argv[1] not in (json.load(sys.stdin)[0].get("labels") or []))' "$2"; }
export -f is holds has_label   # for the checks that run in a bash of their own
cat > "$WORK/state.sh" <<'SH'
bd show "$1" --json | python3 -c 'import json,sys; print((json.load(sys.stdin)[0].get("metadata") or {}).get("wave_state", "none"))'
SH

TA=$(task "owns a directory" a); lane "$TA" "[\"a/*\", \"test/$TA.sh\"]"
# no stored lane: read from its design field, where it meets the first task's
TB=$(task "one file of that directory" b --design 'Owns `a/one.txt` and `b/*`; its test is in `test/`.' -l review)
TC=$(task "shares the directory" a); lane "$TC" "[\"a/*\", \"test/$TC.sh\"]" "[\"$TA\"]"
TF=$(task "waits on the first task" a --deps "$TA"); lane "$TF" "[\"a/$TF.txt\", \"test/$TF.sh\"]"

echo "  args and take"
wave args "$E" > "$WORK/args0"; W0=$(get "$WORK/args0" wave)
wave args "$E" --slots 2 > "$WORK/args2"
wave args "$E" --slots 5 > "$WORK/args1"; W1=$(get "$WORK/args1" wave)
check "p3-wave-cli: args prints the epic, a new wave id stamped on it, and the smaller of the profile's builders and --slots" bash -c '
  is "$0/args0" "{\"epic\": \"$1\", \"slots\": 3, \"wave\": \"$2\"}" && test -n "$2" -a "$2" != "$3" &&
  test "$4" = 2 -a "$5" = 3 -a "$6" = "$3" -a "$7" = 3' "$WORK" "$E" "$W0" "$W1" "$(get "$WORK/args2" slots)" "$(get "$WORK/args1" slots)" "$(meta_of "$E" wave)" "$(meta_of "$E" wave_slots)"
wave take "$E" --wave "$W0" > "$WORK/old"
check "p3-wave-cli: take under a wave id that is not the epic's answers stop and claims nothing" bash -c 'test -n "$1" -a "$2" = open' _ "$(get "$WORK/old" stop)" "$(field "$TA" status)"
wave take "$E" --wave "$W1" > "$WORK/t1" & p1=$!
wave take "$E" --wave "$W1" > "$WORK/t2" & p2=$!
wait $p1 $p2
G1=$(get "$WORK/t1" task.id); G2=$(get "$WORK/t2" task.id)
check "p3-wave-cli: two take calls at once get different tasks" test -n "$G1" -a -n "$G2" -a "$G1" != "$G2"
T1="$WORK/t1"; [[ $G2 == "$TA" ]] && T1="$WORK/t2"   # whichever call got the first task
check "p3-wave-cli: take gives a ready task and claims it for the wave, its worktree on its own branch cut from the epic branch" bash -c '
  test "$1" = "$2" -a "$3" = false -a "$4" = in_progress -a "$5" = "$6" -a "$7" = "factory-task/$2" &&
  test "$(git -C "$8" symbolic-ref --short HEAD)" = "factory-task/$2" -a "$(git -C "$8" rev-parse HEAD)" = "$(git rev-parse "factory/$9")"' _ \
  "$(get "$T1" task.id)" "$TA" "$(get "$T1" task.continue)" "$(field "$TA" status)" "$(meta_of "$TA" wave)" "$W1" "$(get "$T1" task.branch)" "$(get "$T1" task.worktree)" "$E"
check "p3-wave-cli: take never gives a task whose lane meets a lane in flight (here a lane read from the design field), and gives the one that shares with it" \
  test "$(printf '%s\n' "$G1" "$G2" | sort | tr '\n' ' ')" = "$(printf '%s\n' "$TA" "$TC" | sort | tr '\n' ' ')" -a "$(field "$TB" status)" = open
wave take "$E" --wave "$W1" > "$WORK/t3"
check "p3-wave-cli: wait when a slot is free and the only ready task meets a lane in flight" bash -c 'is "$0/t3" "{\"wait\": true}" && test "$1" = open' "$WORK" "$(field "$TB" status)"

echo "  a wave that died is started again"
echo "half built" > "$WORK/.factory-worktrees/pw/$TA/a/wip.txt" && git -C "$WORK/.factory-worktrees/pw/$TA" add -A && git -C "$WORK/.factory-worktrees/pw/$TA" commit -qm "wip $TA"
TD=$(task "a lane of its own" d); lane "$TD" "[\"d/*\", \"test/$TD.sh\"]"
wave args "$E" --slots 2 > "$WORK/args3"; W2=$(get "$WORK/args3" wave)
wave take "$E" --wave "$W2" --slot 1 > "$WORK/o1"; wave take "$E" --wave "$W2" --slot 2 > "$WORK/o2"
O1="$WORK/o1"; [[ $(get "$WORK/o2" task.id) == "$TA" ]] && O1="$WORK/o2"
check "p3-wave-cli: a task claimed under an older wave id comes back with continue: true and its branch as it stood" bash -c '
  test "$(printf "%s\n" "$1" "$2" | sort | tr "\n" " ")" = "$(printf "%s\n" "$3" "$4" | sort | tr "\n" " ")" -a "$5$6" = truetrue &&
  test "$7" = "$8" -a "$9" = "$0" -a "$(git -C "$9" log -1 --format=%s)" = "wip $3"' "$(get "$T1" task.worktree)" \
  "$(get "$WORK/o1" task.id)" "$(get "$WORK/o2" task.id)" "$TA" "$TC" "$(get "$WORK/o1" task.continue)" "$(get "$WORK/o2" task.continue)" "$(meta_of "$TA" wave)" "$W2" "$(get "$O1" task.worktree)"
wave take "$E" --wave "$W2" --slot 1 > "$WORK/o3"
check "p3-wave-cli: a slot that asks again while its task is being built gets that task again, and nothing new is claimed" bash -c '
  test -n "$1" -a "$1" = "$2" -a "$3" = true -a "$4" = open' _ "$(get "$WORK/o1" task.id)" "$(get "$WORK/o3" task.id)" "$(get "$WORK/o3" task.continue)" "$(field "$TD" status)"
wave take "$E" --wave "$W2" --slot 3 > "$WORK/t4"
check "p3-wave-cli: take never has more in flight than slots: wait, while a ready task with a lane of its own stays open" bash -c 'is "$0/t4" "{\"wait\": true}" && test "$1" = open' "$WORK" "$(field "$TD" status)"

echo "  report: done, blocked, returned and stuck"
build "$TA" a good probe
wave report "$TA" --status done --note "the directory" > "$WORK/r1"; H1=$(git rev-parse HEAD)
check "p3-wave-cli: report --status done on a task that passes lands it through koujou land and closes it through koujou close" bash -c '
  is "$0/r1" "{\"landed\": true, \"closed\": true}" && test "$1" = closed -a -n "$2" -a "$(git show "HEAD:a/$3.txt")" = good &&
  ! git rev-parse -q --verify "refs/heads/factory-task/$3" && test ! -e "$0/.factory-worktrees/pw/$3" && python3 -c "import json, sys
log = [e for e in json.loads(sys.argv[1]) if e.get(\"task\") == sys.argv[2]]   # koujou land ran its checks, and logged them
assert sorted((e[\"kind\"], e[\"result\"], e[\"who\"]) for e in log) == [(\"accept\", \"pass\", \"land\"), (\"red\", \"pass\", \"land\")], log" "$4" "$3"' \
  "$WORK" "$(field "$TA" status)" "$(meta_of "$TA" merged_at)" "$TA" "$(meta_of "$E" check_log)"
check "p3-wave-cli: report stores the hand-in on the bead before it lands: koujou land's checks ran on a task marked handed" bash -c 'grep -qx handed "$0/seen" && ! grep -qvx handed "$0/seen"' "$WORK"
wave report "$TA" --status done > "$WORK/r1b"
check "p3-wave-cli: report --status done on a task that already landed answers landed, and lands nothing again" bash -c '
  is "$0/r1b" "{\"landed\": true, \"closed\": true}" && test "$(git rev-parse HEAD)" = "$1"' "$WORK" "$H1"
wave take "$E" --wave "$W2" > "$WORK/t5"
wave report "$TD" --status blocked --note "needs a key nobody gave" > "$WORK/r2"
wave report "$TD" --status blocked --note "needs a key nobody gave" > "$WORK/r2b"   # said twice: one release, one ask
check "p3-wave-cli: --status blocked releases the claim and writes the asks entry" bash -c '
  test "$1" = "$2" && is "$0/r2" "{\"blocked\": true}" && is "$0/r2b" "{\"blocked\": true}" && test "$3" = open -a -z "$4" && python3 -c "import json, sys
asks = json.loads(sys.argv[1])
assert [(a[\"clause\"], a[\"marker\"], a[\"arg\"]) for a in asks] == [(\"none\", \"BLOCKED\", sys.argv[2])] and asks[0][\"at\"], asks" "$5" "$2"' \
  "$WORK" "$(get "$WORK/t5" task.id)" "$TD" "$(field "$TD" status)" "$(field "$TD" assignee)" "$(meta_of "$E" asks)"
wave take "$E" --wave "$W2" > "$WORK/t6"
check "p3-wave-cli: …and the epic goes on without it: the blocked task is not given again in this wave" bash -c 'is "$0/t6" "{\"wait\": true}" && test "$1" = open' "$WORK" "$(field "$TD" status)"
build "$TC" a bad
wave report "$TC" --status done > "$WORK/r3"; wave report "$TC" --status done > "$WORK/r4"
check "p3-wave-cli: a landing that is returned answers returned, with what koujou land said" bash -c '
  grep -q "its acceptance tests fail on the rebased branch" <<<"$1" && grep -q "$3 fails its test" <<<"$1" && test -n "$2" -a "$4" = in_progress -a -z "$5"' _ \
  "$(get "$WORK/r3" returned)" "$(get "$WORK/r4" returned)" "$TC" "$(field "$TC" status)" "$(meta_of "$TC" merged_at)"
wave report "$TC" --status done > "$WORK/r5"
check "p3-wave-cli: the third return answers stuck and labels the task factory:stuck" bash -c 'is "$0/r5" "{\"stuck\": true}" && has_label "$1" factory:stuck' "$WORK" "$TC"

echo "  report: a task that gets a reviewer"
wave take "$E" --wave "$W2" > "$WORK/t7"
build "$TB" b good
wave report "$TB" --status done > "$WORK/h1"
check "p3-wave-cli: a labelled task answers hold, and does not land" bash -c '
  test "$1" = "$2" && holds "$0/h1" && test -n "$3" -a -z "$4" -a "$5" = in_progress' "$WORK" \
  "$(get "$WORK/t7" task.id)" "$TB" "$(meta_of "$TB" built_at)" "$(meta_of "$TB" merged_at)" "$(field "$TB" status)"
wave report "$TB" --verdict fail --note "misses the empty case" > "$WORK/v1"
wave take "$E" --wave "$W2" > "$WORK/t8"
wave report "$TB" --status done > "$WORK/h2"
check "p3-wave-cli: --verdict fail frees the task for the next take, and reaches the builder's next report as returned" bash -c '
  test "$1" = "$2" -a "$3" = true && is "$0/h2" "{\"returned\": \"misses the empty case\"}" && test -z "$4"' "$WORK" \
  "$(get "$WORK/t8" task.id)" "$TB" "$(get "$WORK/t8" task.continue)" "$(meta_of "$TB" merged_at)"
wave report "$TB" --status done > "$WORK/h3"
wave report "$TB" --verdict pass > "$WORK/v2"
check "p3-wave-cli: …and reported again it holds again, and lands and closes on --verdict pass" bash -c '
  holds "$0/h3" && is "$0/v2" "{\"landed\": true, \"closed\": true}" &&
  test "$1" = closed -a -n "$2" -a "$(git show "HEAD:b/$3.txt")" = good' "$WORK" "$(field "$TB" status)" "$(meta_of "$TB" merged_at)" "$TB"

echo "  landed is read from the epic branch"
wave take "$E" --wave "$W2" > "$WORK/t9"
check "p3-wave-cli: a task that waited on one now on the epic branch is given" test "$(get "$WORK/t9" task.id)" = "$TF"
build "$TF" a good
bd update "$TF" --set-metadata wave_state=handed >/dev/null   # as a report leaves the bead when it dies before its landing ends
wave take "$E" --wave "$W2" > "$WORK/t10"
check "p3-wave-cli: a hand-in whose command died is landed and closed by the next take, with no new builder" bash -c '
  test -n "$1" -a "$2" = closed -a -n "$3" -a "$(git show "HEAD:a/$4.txt")" = good' _ "$(get "$WORK/t10" stop)" "$(field "$TF" status)" "$(meta_of "$TF" merged_at)" "$TF"

echo "  stop and done"
E2=$(bd create "an epic behind a gate" -t epic --silent)
bd update "$E2" -s in_progress --set-metadata plan_approved_at=2026-12-04T00:00:00Z >/dev/null
git branch "factory/$E2" main
TG=$(bd create "waits on an input" -t task --parent "$E2" -d d --acceptance "- x" --silent)
GATE=$(bd gate create --blocks "$TG" --reason "Waiting on the user: a key" 2>/dev/null | sed -n 's/.*Created gate \([^ ]*\).*/\1/p')
wave args "$E2" > "$WORK/args4"; W3=$(get "$WORK/args4" wave)
wave take "$E2" --wave "$W3" > "$WORK/s1"
check "p3-wave-cli: stop when nothing can start and nothing is in flight: the only task waits behind a gate" bash -c '
  test -n "$1" && grep -q "$1" <<<"$2" && test "$3" = open' _ "$GATE" "$(get "$WORK/s1" stop)" "$(field "$TG" status)"
bd gate resolve "$GATE" >/dev/null 2>&1 || bd close "$GATE" >/dev/null
bd update "$E2" --set-metadata agent_budget=1 --set-metadata agent_runs=2 >/dev/null
wave take "$E2" --wave "$W3" > "$WORK/s2"
check "p3-wave-cli: stop when a limit is reached: the run is over its budget, and a ready task stays open" bash -c '
  grep -q "OVER BUDGET: 2 agents, budget 1" <<<"$1" && test "$2" = open' _ "$(get "$WORK/s2" stop)" "$(field "$TG" status)"
bd update "$E2" --set-metadata agent_budget=20 >/dev/null
wave take "$E2" --wave "$W3" > "$WORK/s3"
bd close "$TG" --reason "built by hand" >/dev/null
wave take "$E2" --wave "$W3" > "$WORK/s4"
check "p3-wave-cli: done when no task of the epic is left to build" bash -c '
  test "$1" = "$2" && is "$0/s4" "{\"done\": true}"' "$WORK" "$(get "$WORK/s3" task.id)" "$TG"

TH=$(bd create "waits on the task closed by hand" -t task --parent "$E2" -d d --acceptance "- x" --deps "$TG" --silent)
wave take "$E2" --wave "$W3" > "$WORK/s5"
check "p3-wave-cli: a task closed without landing releases nobody: take gives a dependent only when what it waits on is on the epic branch" bash -c '
  grep -q "$1 waits on $2" <<<"$3" && test "$4" = open' _ "$TH" "$TG" "$(get "$WORK/s5" stop)" "$(field "$TH" status)"

echo "  koujou panel"
koujou panel > "$WORK/panel.out" 2>&1
check "p3-wave-cli: koujou panel is a command of its own, sent to bin/koujou-panel.py" bash -c '
  ! grep -q "koujou doctor" "$0/panel.out" && grep -q "^  panel) .*bin/koujou-panel\.py" "$1/bin/koujou" && test -f "$1/bin/koujou-panel.py"' "$WORK" "$TESTS_DIR/.."
finish
