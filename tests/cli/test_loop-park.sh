#!/bin/bash
# koujou loop: a parked loop waits, and koujou approve resumes it (kj-5ch).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
# the loop project and the fake claude of cli.sh, and the park helpers
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; fake_claude; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
PARK="$TESTS_DIR/lib/park.py"   # park.py reads and sets the parks the loop records in beads
unset KOUJOU_LOOP_IDLE_HOURS   # a parked loop waits the default --idle-hours unless a run sets them
echo "  the loop waits on a park, and the owner answers with a click (kj-5ch, kj-0x4)"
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
newepic() { local e; e=$(bd create "$1" -t epic --silent); bd update "$e" -s in_progress >/dev/null; bd create "a task of $1" -t task --parent "$e" --metadata '{"accept": "true", "lane": "[\"src/*\"]"}' --silent >/dev/null; echo "$e"; }   # its task has a command that runs and a lane, so koujou approve's plan check passes it
parked_has() { python3 "$PARK" get "$1" >/dev/null 2>&1; }
updated() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["updated"])' "$(loopd)/state.json" 2>/dev/null; }
polled() { local v; v=$(updated); [ -n "$v" ] && [ "$v" != "$1" ]; }   # the waiting loop wrote its state again: one more poll

ae=$(newepic "an epic whose plan waits"); script "$(mark AWAITING-APPROVAL "$ae")" "$(mark DONE "$ae")"; bgloop "$ae"
# The park is in beads some seconds before the loop says it waits (it reads the tracker again and notifies in between):
# wait for the loop's own word, not a fixed sleep, then for two more of its polls, to show it starts no pass.
until_ "parked_has $ae"; until_ '"$K" loop status 2>/dev/null | grep -q "^loop: running .*waiting for you"'; u=$(updated); until_ 'polled "$u"'; u=$(updated); until_ 'polled "$u"'; "$K" loop status > "$WORK/ask.status" 2>&1
check "kj-5ch: a parked loop keeps running, re-checking without a pass" bash -c 'test ! -e "$0" && [ "$(cat "$1/count")" = 1 ] && grep -q "^loop: running .*waiting for you" "$2"' "$WORK/bg.rc" "$FC" "$WORK/ask.status"
"$K" approve "$ae" > "$WORK/approve.out" 2>&1; until_ 'test -e "$WORK/bg.rc"'
check "kj-5ch: koujou approve resumes the waiting loop: the next pass runs on the epic and the loop ends with it" bash -c '[ "$(cat "$0")" = 0 ] && [ "$(cat "$1/count")" = 2 ] && sed -n 2p "$1/args" | grep -q "^-p /factory-run $2 --headless" && grep -q "the loop (pid [0-9]*) picks this up" "$3"' "$WORK/bg.rc" "$FC" "$ae" "$WORK/approve.out"
a2=$(newepic "an epic nobody runs")
check "kj-5ch: approve with no loop running says how to start one" bash -c '"$0" approve "$1" | grep -q "no loop is running for this project: koujou loop start --epic $1"' "$K" "$a2"

finish
