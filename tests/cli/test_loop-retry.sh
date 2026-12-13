#!/bin/bash
# koujou loop: a failed pass is retried once and then parks its epic, and a pass over its timer is killed (kj-po8.2).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude   # the fake claude, gh and caffeinate in $FC, and script, mark, textmark, calls, loopd, logok
PARK="$TESTS_DIR/lib/park.py"   # park.py reads and sets the parks the loop records in beads
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
runloop() { # cli.sh's runloop with a cap that only stops a hang: on a busy machine a pass's bd calls take far longer
  PATH="$FC/bin:$PATH" timeout 300 "$K" loop start --epic "$lep" --foreground "$@" > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }

echo "  koujou loop (kj-po8.2): failed passes and the pass timer"
script "not json" ""; runloop
check "kj-po8.2: a pass with no marker is retried once, then the epic is parked (exit 1), not retried forever" bash -c '[ "$(cat "$0/count")" = 2 ] && [ "$(cat "$1")" = 1 ] && python3 "$3" get "$4" | grep -q "two passes failed" && '"$(declare -f logok loopd)"'; logok -:retry -:parked' "$FC" "$WORK/loop.rc" "$KOUJOU_STATE" "$PARK" "$lep"
script "" "$(mark DONE "$lep")"; runloop
check "kj-po8.2: one failed pass then a good one goes on, nothing parked" bash -c '[ "$(cat "$0/count")" = 2 ] && ! python3 "$2" get "$3" >/dev/null && '"$(declare -f logok loopd)"'; logok -:retry DONE:done' "$FC" "$KOUJOU_STATE" "$PARK" "$lep"

# The timer is 5 s, not 1, so the retried pass (no sleep) ends inside it on a busy machine; the killed one sleeps 120 s, and
# the run must take less than that: it did not wait the sleep out.
script "" "$(mark DONE "$lep")"; echo 120 > "$FC/1.sleep"; s0=$SECONDS
KOUJOU_LOOP_PASS_SECONDS=5 runloop; took=$((SECONDS - s0))
check "kj-po8.2: a pass over its timer is killed with its process group, counted as a failure, and retried" bash -c '[ "$1" -lt "$(cat "$0/1.sleep")" ] && ! kill -0 "$(cat "$0/sleeper")" 2>/dev/null && grep -q "timed out" "$(echo "$2"/loop/*)/log" && '"$(declare -f logok loopd)"'; logok -:retry DONE:done' "$FC" "$took" "$KOUJOU_STATE"

finish
