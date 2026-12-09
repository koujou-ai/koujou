#!/bin/bash
# koujou loop: what is retried without counting (a rate limit, a timeout the machine slept through), and --max-passes (kj-po8.2).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude   # the fake claude, gh and caffeinate in $FC, and script, mark, textmark, calls, loopd, logok
PARK="$TESTS_DIR/lib/park.py"   # park.py reads and sets the parks the loop records in beads
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
runloop() { # cli.sh's runloop with a cap that only stops a hang: on a busy machine a pass's bd calls take far longer
  PATH="$FC/bin:$PATH" timeout 300 "$K" loop start --epic "$lep" --foreground "$@" > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }

echo "  koujou loop (kj-po8.2): limits, a slept machine and --max-passes"
script '{"type":"result","subtype":"success","is_error":true,"result":"API Error: 429 rate limit exceeded"}' '{"type":"result","is_error":true,"result":"Claude AI usage limit reached|1700000000"}' "$(mark DONE "$lep")"
echo 1 > "$FC/1.rc"; runloop --max-passes 1
check "kj-po8.2: a rate limit or usage cap sleeps and retries, not counted as a pass or a failure" bash -c '[ "$(cat "$0/count")" = 3 ] && ! python3 "$2" get "$3" >/dev/null && grep -q "\"counted\": false" "$(echo "$1"/loop/*)/log" && '"$(declare -f logok loopd)"'; logok -:rate-limited -:rate-limited DONE:done' "$FC" "$KOUJOU_STATE" "$PARK" "$lep"

# The timer is 5 s, not 1, so the third pass (no sleep) ends inside it on a busy machine; the first two sleep past it.
script "" "" "$(mark DONE "$lep")"; echo 60 > "$FC/1.sleep"; echo 60 > "$FC/2.sleep"
KOUJOU_LOOP_PASS_SECONDS=5 KOUJOU_LOOP_FAKE_GAP=900 runloop --max-passes 1
check "kj-po8.2: a timeout the machine slept through (wall clock far ahead of monotonic) is retried, not counted" bash -c '[ "$(cat "$0/count")" = 3 ] && ! python3 "$2" get "$3" >/dev/null && '"$(declare -f logok loopd)"'; logok "-:retry (slept)" "-:retry (slept)" DONE:done' "$FC" "$KOUJOU_STATE" "$PARK" "$lep"

script "$(mark CONTINUE a)" "$(mark CONTINUE b)" "$(mark CONTINUE c)" "$(mark CONTINUE d)"; runloop --max-passes 2
check "kj-po8.2: --max-passes stops the loop after that many passes" bash -c '[ "$(cat "$0/count")" = 2 ] && [ "$(cat "$1")" = 0 ]' "$FC" "$WORK/loop.rc"

finish
