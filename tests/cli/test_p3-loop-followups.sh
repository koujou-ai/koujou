#!/bin/bash
# koujou loop: a refused answer reaches the owner, and a `koujou next` or a `gh run view` that hangs does not end the loop.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
# the loop project and the fake claude of cli.sh; hang: a command that never answers within a test's life
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; fake_claude; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
printf '#!/bin/bash\nexec sleep 3600\n' > "$FC/bin/hang"; chmod +x "$FC/bin/hang"
clean() { ! grep -q "Traceback" "$WORK/loop.out" && [ "$(cat "$WORK/loop.rc")" = 0 ]; }   # the loop ended as a loop does, not on an exception
told() { ! bd show "$1" --json | grep -q plan_approved_at && grep "koujou approve $1 did not go through" "$KOUJOU_STATE/notifications.log" | grep "refused" | grep -q "not approved: $1"; }
next_hung() { clean && [ "$(calls)" = 2 ] && logok CONTINUE:continue DONE:done; }
view_hung() { clean && grep -q "^run view 41" "$FC/gh.args" && [ "$(calls)" = 2 ] && logok WAIT:wait "-:wait failed" DONE:done; }

# an approval the plan check refuses: the dialog's Approve runs koujou approve, whose refusal the detached dialog discards
echo "  a refused approval is told to the owner"
OSA="$WORK/osa"; mkdir -p "$OSA"   # a fake osascript: every dialog is answered Approve; it shows no real notification
printf '#!/bin/bash\necho "button returned:Approve, gave up:false"\n' > "$OSA/osascript"; chmod +x "$OSA/osascript"
bad=$(bd create "a plan with a task no one can check" -t epic --silent); bd update "$bad" -s in_progress >/dev/null
bd create "a task with no acceptance command and no lane" -t task --parent "$bad" --silent >/dev/null
PATH="$OSA:$PATH" KOUJOU_NOTIFY= timeout 300 "$K" loop ask "$bad" > /dev/null 2>&1   # output discarded, as the loop starts it
check "p3-loop-followups: an approval whose command fails reaches the owner as a notice with the refusal's lines" told "$bad"

# koujou next never answers: each ask counts as failed, and the passes go on
echo "  a koujou next or a gh run view that hangs does not end the loop"
script "$(mark CONTINUE "$lep")" "$(mark DONE "$lep")"; KOUJOU_NEXT="$FC/bin/hang" KOUJOU_LOOP_NEXT_SECONDS=1 runloop
check "p3-loop-followups: a koujou next that hangs past its limit does not end the loop: the passes go on" next_hung

# gh cannot watch the run, and gh run view never answers: the wait counts as failed, and the next pass runs
cat > "$FC/bin/gh" <<'SH'
#!/bin/bash
echo "$*" >> "$(dirname "$0")/../gh.args"
case "$1 $2" in
  "run watch") echo "HTTP 404: Not Found" >&2; exit 1;;
  "run view") exec sleep 3600;;
esac
SH
# WATCH_FAST: a watch that fails counts as failed at once however long this machine took over it
script "$(mark WAIT "$lep" '{"kind":"ci","id":"41"}')" "$(mark DONE "$lep")"; KOUJOU_LOOP_VIEW_SECONDS=1 KOUJOU_LOOP_WAIT_SLEEP=0 KOUJOU_LOOP_WATCH_FAST=1000000 runloop
check "p3-loop-followups: a gh run view that hangs past its limit does not end the loop: the wait counts as failed and the next pass runs" view_hung

finish
