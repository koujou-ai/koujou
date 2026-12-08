#!/bin/bash
# koujou loop: koujou ask brings a park back; with KOUJOU_NOTIFY=log it prints the answer (kj-0x4).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
# the loop project and the fake claude of cli.sh, and the park helpers
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; fake_claude; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
PARK="$TESTS_DIR/lib/park.py"   # park.py reads and sets the parks the loop records in beads
unset KOUJOU_LOOP_IDLE_HOURS   # a parked loop waits the default --idle-hours unless a run sets them
echo "  koujou ask answers a one-way hold, or prints the command with KOUJOU_NOTIFY=log (kj-0x4)"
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

finish
