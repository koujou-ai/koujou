#!/bin/bash
# koujou loop: the daily caps (passes, agents, dollars) pause the loop with a notification instead of another pass (kj-po8.2).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude   # the fake claude, gh and caffeinate in $FC, and script, mark, textmark, calls, loopd, logok
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
runloop() { # cli.sh's runloop with a cap that only stops a hang: on a busy machine a pass's bd calls take far longer
  PATH="$FC/bin:$PATH" timeout 300 "$K" loop start --epic "$lep" --foreground "$@" > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }
stop_when_paused() { # in the background: write the STOP file once the loop has logged its pause (polled; the five-minute limit only stops a hang)
  # A fixed sleep could stop the loop before its first cycle, or before its pass, on a busy machine.
  local _; for _ in $(seq 1500); do grep -qs '"result": "paused"' "$(loopd)/log" && break; sleep 0.2; done; touch "$(loopd)/STOP"; }

echo "  koujou loop (kj-po8.2): the daily caps"
# daily cap: pause with a notification instead of running another pass
script "$(mark DONE "$lep")"; runloop; rm -f "$FC/count"
stop_when_paused & KOUJOU_LOOP_DAILY_PASSES=1 KOUJOU_LOOP_PAUSE_SECONDS=1 runloop; wait
check "kj-po8.2: the daily cap pauses the loop with a notification, running no pass" bash -c '[ "$(cat "$0/count" 2>/dev/null || echo 0)" = 0 ] && grep -q "daily cap reached" "$1/notifications.log"' "$FC" "$KOUJOU_STATE"
# the daily cap in dollars: what claude said each pass cost today, off unless the owner sets it
costly() { printf '{"type":"result","subtype":"success","is_error":false,"total_cost_usd":%s,"result":"pass over","structured_output":{"marker":"%s","arg":"%s"}}' "$1" "$2" "$3"; }
script "$(costly 1.25 CONTINUE "$lep")" "$(costly 1.25 DONE "$lep")"; runloop
check "with no dollar cap set, cost never pauses the loop; loop status shows what today cost" bash -c '[ "$(cat "$0/count")" = 2 ] && "$1" loop status | grep -q "^today: 2 passes, .* agents, \$2.50$"' "$FC" "$K"
script "$(costly 1.25 CONTINUE "$lep")" "$(costly 1.25 DONE "$lep")"
stop_when_paused & KOUJOU_LOOP_DAILY_USD=1 KOUJOU_LOOP_PAUSE_SECONDS=1 runloop; wait
check "KOUJOU_LOOP_DAILY_USD pauses the loop once the day has cost that much: one pass, then a notification, no second pass" bash -c '[ "$(cat "$0/count")" = 1 ] && grep -q "daily cap reached: .*\$1.25 (cap \$1)" "$1/notifications.log"' "$FC" "$KOUJOU_STATE"
mkdir -p "$KOUJOU_STATE"; printf '{"daily_usd": 2}' > "$KOUJOU_STATE/config.json"
check "the cap can live in config.json (daily_usd), shown by loop status" bash -c '"$0" loop status | grep -q "^today: .* of \$2$"' "$K"; rm -f "$KOUJOU_STATE/config.json"

finish
