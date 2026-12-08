#!/bin/bash
# koujou loop: one loop per project (the lock, stop --now, a stale lock), and the queue with a fake koujou next (kj-po8.2).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude   # the fake claude, gh and caffeinate in $FC, and script, mark, textmark, calls, loopd, logok
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
runloop() { # cli.sh's runloop with a cap that only stops a hang: on a busy machine a pass's bd calls take far longer
  PATH="$FC/bin:$PATH" timeout 300 "$K" loop start --epic "$lep" --foreground "$@" > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }
dead=$(bash -c 'echo $$'); sleep 0.1   # a pid that is gone

echo "  koujou loop (kj-po8.2): the lock and the queue"
# one loop per project: a second start is refused while the first runs; stop --now kills it and its pass
# The pass sleeps 240 s and the loop's cap is 300 s, so a busy machine still finds both running for every check below,
# and each wait ends when its condition holds (polled; the five-minute limit only stops a hang).
script "$(mark DONE "$lep")"; echo 240 > "$FC/1.sleep"
(PATH="$FC/bin:$PATH" KOUJOU_LOOP_NO_AWAKE= KOUJOU_AWAKE_HOURS=1 timeout 300 "$K" loop start --epic "$lep" --foreground > "$WORK/loop1.out" 2>&1 &)
for _ in $(seq 1500); do [ -s "$FC/sleeper" ] && break; sleep 0.2; done
"$K" loop status > "$WORK/loop.status" 2>&1; "$K" loop start --epic "$lep" --foreground > "$WORK/loop2.out" 2>&1; echo $? > "$WORK/loop2.rc"
check "kj-po8.2: the lock refuses a second loop on the same project" bash -c '[ "$(cat "$0")" = 1 ] && grep -q "already running" "$1"' "$WORK/loop2.rc" "$WORK/loop2.out"
check "kj-po8.2: the lock is a file of JSON naming the loop's pid and project (koujou update reads it)" python3 -c 'import json,os,sys; l=json.load(open(sys.argv[1])); os.kill(l["pid"], 0); assert os.path.realpath(l["project"]) == os.path.realpath(sys.argv[2])' "$(loopd)/lock" "$LP"
check "kj-po8.2: status shows a running loop, its epic and its pass" bash -c 'grep -q "^loop: running (pid" "$0" && grep -q "^epic: $1" "$0" && grep -q "^pass: pid" "$0"' "$WORK/loop.status" "$lep"
check "kj-po8.2: the machine is kept awake while the loop runs (koujou awake)" test -s "$FC/awake"
lpid=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["pid"])' "$(loopd)/lock"); "$K" loop stop --now >/dev/null 2>&1
for _ in $(seq 1500); do kill -0 "$lpid" 2>/dev/null || break; sleep 0.2; done
check "kj-po8.2: stop --now ends the loop, kills its pass, releases the lock and the keep-awake" bash -c '[ -n "$0" ] && ! kill -0 "$0" 2>/dev/null && ! kill -0 "$(cat "$1/sleeper")" 2>/dev/null && test ! -e "$(echo "$2"/loop/*)/lock" && test ! -e "$(echo "$2"/loop/*)/STOP" && test ! -e "$2/awake.pid"' "$lpid" "$FC" "$KOUJOU_STATE"
script "$(mark DONE "$lep")"; "$K" loop status >/dev/null 2>&1; printf '{"pid": %s}' "$dead" > "$(loopd)/lock"; runloop
check "kj-po8.2: a stale lock (its loop is gone) is recovered" bash -c '[ "$(cat "$0/count")" = 1 ] && grep -q "stale lock" "$1"' "$FC" "$WORK/loop.out"

# the queue, with a fake koujou next: a parked epic is passed over for the next one, and the loop ends when none is left
printf '#!/bin/bash\ncat "%s/next.json"\n' "$FC" > "$FC/bin/next"; chmod +x "$FC/bin/next"
script "$(mark AWAITING-APPROVAL qa)" "$(mark DONE qb)"
printf '[{"epic":"qa","step":"wave"},{"epic":"qb","step":"wave"}]' > "$FC/next.json"
printf 'printf %s > "%s/next.json"\n' "'[{\"epic\":\"qa\",\"step\":\"awaiting-approval\"},{\"epic\":\"qb\",\"step\":\"wave\"}]'" "$FC" > "$FC/1.sh"
printf 'printf %s > "%s/next.json"\n' "'[{\"epic\":\"qa\",\"step\":\"awaiting-approval\"},{\"epic\":\"qb\",\"step\":\"done\"}]'" "$FC" > "$FC/2.sh"
(PATH="$FC/bin:$PATH" KOUJOU_NEXT="$FC/bin/next" timeout 300 "$K" loop start --queue --foreground > "$WORK/loop.out" 2>&1)
check "kj-po8.2: --queue parks an epic awaiting approval, takes the next queued one, and stops when nothing is left" bash -c '[ "$(cat "$0/count")" = 2 ] && sed -n 2p "$0/args" | grep -q "^-p /factory-run qb --headless" && grep -q "nothing approved" "$1"' "$FC" "$WORK/loop.out"
check "a pass is told the step koujou next gave (--step), so it reads that step's file and not every step" bash -c 'sed -n 1p "$0/args" | grep -q "^-p /factory-run qa --headless --step wave " && sed -n 2p "$0/args" | grep -q "^-p /factory-run qb --headless --step wave "' "$FC"

finish
