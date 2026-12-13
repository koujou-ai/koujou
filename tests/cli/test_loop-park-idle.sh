#!/bin/bash
# koujou loop: a park nobody answers, a STOP file and loop resume end or lift the wait (kj-5ch).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
# the loop project and the fake claude of cli.sh, and the park helpers
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; fake_claude; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
PARK="$TESTS_DIR/lib/park.py"   # park.py reads and sets the parks the loop records in beads
unset KOUJOU_LOOP_IDLE_HOURS   # a parked loop waits the default --idle-hours unless a run sets them
echo "  a waiting loop ends after --idle-hours or on STOP, and goes on after koujou loop resume (kj-5ch)"
export KOUJOU_STATE="$WORK/askstate" KOUJOU_LOOP_POLL_SECONDS=1
OSA="$WORK/osa"; mkdir -p "$OSA"   # a fake osascript: records each call's arguments, answers the n-th call with line n of replies
cat > "$OSA/osascript" <<'SH'
#!/bin/bash
F="$(dirname "$0")"; n=$(( $(cat "$F/n" 2>/dev/null || echo 0) + 1 )); echo $n > "$F/n"
{ echo "--- call $n"; printf '%s\n' "$@"; } >> "$F/calls"
echo "button returned:$(sed -n "${n}p" "$F/replies" 2>/dev/null), gave up:false"
SH
printf '#!/bin/bash\necho "$*" >> "%s/opened"\n' "$OSA" > "$OSA/open"; chmod +x "$OSA/osascript" "$OSA/open"
osa() { rm -f "$OSA/n" "$OSA/calls" "$OSA/opened"; printf '%s\n' "$@" > "$OSA/replies"; }
BG=; bgloop() { rm -f "$WORK/bg.rc"; (PATH="$OSA:$FC/bin:$PATH" timeout 900 "$K" loop start --epic "$1" --foreground > "$WORK/bg.out" 2>&1; echo $? > "$WORK/bg.rc") & BG=$!; }
trap '[ -n "$BG" ] && pkill -TERM -P "$BG" 2>/dev/null; rm -rf "$WORK"' EXIT   # a wait that gave up leaves no loop running
until_() { local end=$((SECONDS + 600)); while [ $SECONDS -lt $end ]; do eval "$1" && return 0; sleep 0.2; done; return 1; }   # polls the condition; 600 s only stops a hang
newepic() { local e; e=$(bd create "$1" -t epic --silent); bd update "$e" -s in_progress >/dev/null; bd create "a task of $1" -t task --parent "$e" --silent >/dev/null; echo "$e"; }
parked_has() { python3 "$PARK" get "$1" >/dev/null 2>&1; }

a3=$(newepic "a forgotten plan"); script "$(mark AWAITING-APPROVAL "$a3")"; s0=$SECONDS
PATH="$FC/bin:$PATH" KOUJOU_LOOP_IDLE_HOURS=0.0006 timeout 600 "$K" loop start --epic "$a3" --foreground > "$WORK/idle.out" 2>&1; echo $? > "$WORK/idle.rc"
check "kj-5ch: a park nobody answers ends the loop after --idle-hours, with a notification" bash -c '[ "$(cat "$0")" = 0 ] && [ "$2" -ge 2 ] && [ "$(cat "$1/count")" = 1 ] && grep -q "stopped waiting.*koujou loop start --epic $3" "$4/notifications.log"' "$WORK/idle.rc" "$FC" "$((SECONDS - s0))" "$a3" "$KOUJOU_STATE"
python3 "$PARK" clear "$a3"  # the park of the run before is in beads, and outlives the loop state script() wipes
script "$(mark AWAITING-APPROVAL "$a3")"; bgloop "$a3"; until_ "parked_has $a3"; touch "$(loopd)/STOP"; until_ 'test -e "$WORK/bg.rc"'
check "kj-5ch: a STOP file ends a loop that waits on a park" bash -c '[ "$(cat "$0")" = 0 ] && [ "$(cat "$1/count")" = 1 ] && grep -q "\"result\": \"stopped\"" "$2"/loop/*/log' "$WORK/bg.rc" "$FC" "$KOUJOU_STATE"
script "$(mark STOP "over budget")" "$(mark DONE "$lep")"; bgloop "$lep"; until_ "parked_has $lep"; "$K" loop resume "$lep" > "$WORK/resume.out" 2>&1; until_ 'test -e "$WORK/bg.rc"'
check "kj-5ch: koujou loop resume lifts a STOP park and the waiting loop goes on" bash -c '[ "$(cat "$0")" = 0 ] && [ "$(cat "$1/count")" = 2 ] && grep -q "no longer parked" "$2"' "$WORK/bg.rc" "$FC" "$WORK/resume.out"

finish
