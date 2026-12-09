#!/bin/bash
# p3-wave-audit: five repairs to koujou wave and workflows/koujou-wave.js that an audit asked for. A verdict is heard
# only of a task held for one; a hand-in of an older wave whose report is alive is not given as an orphan; a reopened
# task built again lands again; the script takes its args as an object or as the text koujou printed, and refuses what
# is neither; a stop carries its reason. One task of one epic carries the command's checks, each on the state the one
# before left: run the file, not a check of it.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
WF="$TESTS_DIR/../workflows/koujou-wave.js"; RUN="$TESTS_DIR/lib/workflow.mjs"
export PLAY="$WORK/play"; mkdir -p "$PLAY"   # what directs the players (tests/lib/players/play.sh)
script_run() { # script_run <name> <args json> [--players <dir>]: the script on those args; its return in $WORK/<name>.json, its status in $WORK/<name>.rc
  local name="$1" args="$2"; shift 2
  timeout 900 node "$RUN" "$WF" --args "$args" "$@" > "$WORK/$name.json" 2> "$WORK/$name.err"; echo $? > "$WORK/$name.rc"
}
outcomes() { # outcomes <name>: what the script returned, as `<outcome> <outcome> …`, after a run that ended well
  [[ "$(cat "$WORK/$1.rc")" == 0 ]] && python3 -c 'import json, sys; print(" ".join(r["outcome"] for r in json.load(open(sys.argv[1]))["result"]))' "$WORK/$1.json"; }

if command -v node >/dev/null 2>&1; then
  echo "  the script's args and its return, with no tracker"
  mkdir -p "$WORK/dying" "$WORK/numb" && echo 'cat > /dev/null' > "$WORK/dying/factory-builder.sh"   # an agent that returns nothing
  script_run text '"{\"epic\": \"none\", \"slots\": 2, \"wave\": \"none\"}"' --players "$WORK/dying"
  check "p3-wave-audit: args given as the text koujou wave args printed start the slots, as the object does" test "$(outcomes text)" = "died died died died"
  script_run short '{"epic": "none", "wave": "none"}' --players "$WORK/dying"
  check "p3-wave-audit: args with no slots are refused with what the script needs, not answered with an empty wave" bash -c '
    test "$(cat "$0/short.rc")" = 1 && grep -q "koujou-wave needs args {epic, slots, wave}" "$0/short.err"' "$WORK"
  printf 'cat > /dev/null\necho %s\n' "'{\"task\": null, \"outcome\": \"stop\", \"why\": 5}'" > "$WORK/numb/factory-builder.sh"
  script_run numb '{"epic": "none", "slots": 1, "wave": "none"}' --players "$WORK/numb"
  check "p3-wave-audit: the return's why is text: an agent that returns a number for it is a dead agent" test "$(outcomes numb)" = "died died"
else
  grep -o 'check "p3-wave-audit: [^"]*"' "$0" | grep -e 'args ' -e 'why' -e 'stop ' | sed -e 's/^check "/    skip  /' -e 's/"$/ (node is not installed)/'
fi

need_bd
R="$WORK/pw"; mkdir -p "$R" && cd "$R" && git init -q -b main && bd init --non-interactive --skip-agents --prefix pw >/dev/null 2>&1
git config user.name "koujou test" && git config user.email "test@koujou.invalid"
printf '## Limits\n\n- `max_parallel_builders`: 3\n' > FACTORY.md
E=$(bd create "a wave, audited" -t epic --silent)
bd update "$E" -s in_progress --set-metadata plan_approved_at=2026-12-04T00:00:00Z >/dev/null
git add -A && git commit -qm base && git checkout -qb "factory/$E"
TA=$(bd create "built twice" -t task --parent "$E" -d d --acceptance "- x" --silent)
bd update "$TA" --set-metadata accept="sh test/$TA.sh" --set-metadata lane="[\"a/*\", \"test/$TA*\"]" >/dev/null
mkdir -p a && echo bad > "a/$TA.txt" && git add -A && git commit -qm "seed $TA"
build() { # build <word> <test>: in the worktree take made, the task's file says the word and test/<test>.sh reads it there, committed
  local w="$WORK/.factory-worktrees/pw/$TA"
  mkdir -p "$w/test" && echo "$1" > "$w/a/$TA.txt"
  printf 'grep -qx %s a/%s.txt && echo "%s passes" || { echo "%s fails its test"; exit 1; }\n' "$1" "$TA" "$TA" "$TA" > "$w/test/$2.sh"
  git -C "$w" add -A && git -C "$w" commit -qm "build $TA: $1"
}
wave() { koujou wave "$@" 2>> "$WORK/err"; }
is() { python3 -c 'import json, sys; assert json.load(open(sys.argv[1])) == json.loads(sys.argv[2])' "$1" "$2"; }   # is <answer file> <json>
field() { bd show "$1" --json | python3 -c 'import json,sys; print(json.load(sys.stdin)[0].get(sys.argv[1]) or "")' "$2"; }
meta_of() { bd show "$1" --json | python3 -c 'import json,sys; print((json.load(sys.stdin)[0].get("metadata") or {}).get(sys.argv[1], ""))' "$2"; }
wave_of() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["wave"])' "$1"; }
export -f is

echo "  a stop carries its reason"
wave args "$E" --slots 1 > "$WORK/args1"; W1=$(wave_of "$WORK/args1")
if command -v node >/dev/null 2>&1; then
  script_run stale "{\"epic\": \"$E\", \"slots\": 1, \"wave\": \"w-gone\"}"
  check "p3-wave-audit: a stop reaches the host with its reason: the builder returns what koujou wave take printed as why, and the script returns and logs it" python3 -c '
import json, sys
out = json.load(open(sys.argv[1]))
assert [(r["task"], r["outcome"]) for r in out["result"]] == [(None, "stop")], out
why = out["result"][0].get("why") or ""
assert why.startswith(f"w-gone is not the wave of {sys.argv[2]}") and f"slot 1: stop: {why}" in out["logs"], out' "$WORK/stale.json" "$E"
fi

echo "  a verdict on a task that is being built"
wave take "$E" --wave "$W1" --slot 1 > "$WORK/t1"
koujou wave report "$TA" --verdict fail --note "a stray verdict" > "$WORK/v0" 2> "$WORK/v0.err"; echo $? > "$WORK/v0.rc"
wave take "$E" --wave "$W1" --slot 2 > "$WORK/t2"
check "p3-wave-audit: --verdict fail on a task being built is refused: no return is counted, and no other slot is given the task" bash -c '
  test "$(cat "$0/v0.rc")" = 2 -a ! -s "$0/v0" && grep -q "does not wait for a review" "$0/v0.err" && is "$0/t2" "{\"wait\": true}" &&
  test "$1" = in_progress -a -z "$2" -a "$3" = 0 -a -z "$4"' "$WORK" "$(field "$TA" status)" "$(meta_of "$TA" wave_state)" "$(meta_of "$TA" wave_returns)" "$(meta_of "$TA" fix_attempts)"

echo "  a hand-in of an older wave whose report is alive"
build good "$TA"
bd update "$TA" --set-metadata wave_state=handed >/dev/null   # as a report leaves the bead while koujou land runs
LOCK="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import koujou_lib; print(koujou_lib.project_state())' "$TESTS_DIR/../bin")/wave-$TA.lock"
# That report, alive: it holds the task's hand-in lock until the test lets it go (or the test's directory is gone).
python3 -c 'import fcntl, os, sys, time
f = open(sys.argv[1], "a"); fcntl.flock(f, fcntl.LOCK_EX); open(sys.argv[2], "w").close()
while os.path.exists(sys.argv[2]) and not os.path.exists(sys.argv[3]): time.sleep(0.1)' "$LOCK" "$WORK/held" "$WORK/release" & HOLD=$!
n=0; until [[ -e "$WORK/held" || $n -ge 3000 ]]; do sleep 0.1; n=$((n + 1)); done   # the limit only ends a hang
wave args "$E" --slots 1 > "$WORK/args2"; W2=$(wave_of "$WORK/args2")
wave take "$E" --wave "$W2" --slot 1 > "$WORK/o1"
check "p3-wave-audit: a task handed in under an older wave, its report alive, is not given as an orphan: the hand-in stays on the bead" bash -c '
  test -e "$0/held" && ! grep -q "\"task\"" "$0/o1" && test "$1" = handed -a "$2" = "$3" -a "$4" = in_progress' "$WORK" \
  "$(meta_of "$TA" wave_state)" "$(meta_of "$TA" wave)" "$W1" "$(field "$TA" status)"
touch "$WORK/release"; wait $HOLD
wave take "$E" --wave "$W2" --slot 1 > "$WORK/o2"; H1=$(git rev-parse "factory/$E")
check "p3-wave-audit: …and once that report is gone the next take lands and closes it, with no new builder" bash -c '
  is "$0/o2" "{\"done\": true}" && test "$1" = closed -a "$(git show "factory/$2:a/$3.txt")" = good' "$WORK" "$(field "$TA" status)" "$E" "$TA"

echo "  a task reopened after it landed"
bd reopen "$TA" >/dev/null   # steps/validate.md: the bug its fix did not fix; its new reproduction is a test of its own
bd update "$TA" --set-metadata accept="sh test/$TA-again.sh" >/dev/null
wave take "$E" --wave "$W2" --slot 1 > "$WORK/t3"
build better "$TA-again"
wave report "$TA" --status done > "$WORK/r2"
check "p3-wave-audit: a reopened task built again lands again: its second fix is on the epic branch, not left on a branch of its own" bash -c '
  grep -q "\"id\": \"$3\"" "$0/t3" && is "$0/r2" "{\"landed\": true, \"closed\": true}" && test "$1" = closed &&
  test "$(git show "factory/$2:a/$3.txt")" = better && ! git rev-parse -q --verify "refs/heads/factory-task/$3"' "$WORK" "$(field "$TA" status)" "$E" "$TA"
H2=$(git rev-parse "factory/$E")
wave report "$TA" --status done > "$WORK/r3"
check "p3-wave-audit: …and reported once more it answers landed, and lands nothing again" bash -c '
  is "$0/r3" "{\"landed\": true, \"closed\": true}" && test "$1" != "$2" -a "$(git rev-parse "factory/$3")" = "$2"' "$WORK" "$H1" "$H2" "$E"
finish
