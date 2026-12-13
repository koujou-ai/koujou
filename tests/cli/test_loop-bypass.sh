#!/bin/bash
# koujou loop: passes skip permission checks only when the owner chose it.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
# the loop project, the fake claude and the helpers the driver's section sets up
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
LP="$WORK/loop"; FC="$WORK/fakeclaude"; mkdir -p "$LP" "$FC/bin" && cd "$LP" && git init -q -b main && bd init --non-interactive --skip-agents --prefix lp >/dev/null 2>&1
python3 "$TESTS_DIR/../bin/koujou-allowlist.py" write >/dev/null; trust "$LP"  # the driver starts no pass without a valid allow-list (kj-po8.4)
lep=$(bd create "loop epic" -t epic --silent); bd update "$lep" -s in_progress --set-metadata plan_approved_at=2026-11-29T00:00:00Z >/dev/null
bd create "a task of the loop epic" -t task --parent "$lep" --silent >/dev/null   # an approved epic with work, as koujou next needs
# The fake claude plays $FC/<n>.json (its stdout) for its n-th call, after running $FC/<n>.sh and sleeping $FC/<n>.sleep
# seconds (in a child, so a killed process group shows), and exits $FC/<n>.rc; it logs every call's arguments.
cat > "$FC/bin/claude" <<'SH'
#!/bin/bash
F="$(dirname "$0")/.."; n=$(( $(cat "$F/count" 2>/dev/null || echo 0) + 1 )); echo $n > "$F/count"
printf '%s\n' "$*" >> "$F/args"; test -e "$KOUJOU_STATE/awake.pid" && echo "$n" >> "$F/awake"
[ -f "$F/$n.sh" ] && bash "$F/$n.sh"
if [ -f "$F/$n.sleep" ]; then sleep "$(cat "$F/$n.sleep")" & echo $! > "$F/sleeper"; wait; fi
cat "$F/$n.json" 2>/dev/null; exit "$(cat "$F/$n.rc" 2>/dev/null || echo 0)"
SH
printf '#!/bin/bash\necho "$*" >> "%s/gh.args"\n' "$FC" > "$FC/bin/gh"; printf '#!/bin/bash\nexec sleep 300\n' > "$FC/bin/caffeinate"
chmod +x "$FC/bin/"*
export KOUJOU_STATE="$WORK/loopstate" KOUJOU_CLAUDE="$FC/bin/claude" KOUJOU_LOOP_RETRY_SLEEP=0 KOUJOU_LOOP_RATE_SLEEP=0 KOUJOU_LOOP_NO_AWAKE=1
export KOUJOU_LOOP_IDLE_HOURS=0   # a parked epic is waited on (kj-5ch); here the wait ends at once, so each run ends at its park
mark() { printf '{"type":"result","subtype":"success","is_error":false,"result":"pass over","structured_output":{"marker":"%s","arg":"%s"%s}}' "$1" "$2" "${3:+,\"wait\":$3}"; }
textmark() { printf '{"type":"result","is_error":false,"result":"done. {\\"marker\\": \\"%s\\", \\"arg\\": \\"%s\\"}"}' "$1" "$2"; }  # in a function: bash 3.2 brace-expands it inside "$(...)"
script() { # script <marker json or ''>...: one result per call, from a clean slate
  rm -rf "$FC"/[0-9]* "$FC/count" "$FC/args" "$FC/sleeper" "$FC/gh.args" "$FC/awake" "$KOUJOU_STATE/loop"; local n=0 r
  for r in "$@"; do n=$((n+1)); printf '%s' "$r" > "$FC/$n.json"; done; }
loopd() { echo "$KOUJOU_STATE"/loop/*; }
calls() { cat "$FC/count" 2>/dev/null || echo 0; }
# The limit only stops a hang, as in tests/lib/cli.sh: with many test files at once a run's bd calls take seconds each.
runloop() { PATH="$FC/bin:$PATH" timeout 300 "$K" loop start --epic "$lep" --foreground "$@" > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }
logok() { python3 - "$(loopd)/log" "$@" <<'PY'
import json, sys
lines = [json.loads(l) for l in open(sys.argv[1])]
want = sys.argv[2:]
assert [f"{l['marker'] or '-'}:{l['result']}" for l in lines] == want, lines
assert all({"time", "epic", "marker", "arg", "duration_s", "result"} <= set(l) for l in lines), lines
PY
}
PARK="$TESTS_DIR/lib/park.py"   # park.py reads and sets the parks the loop records in beads
export KOUJOU_STATE="$WORK/state"; unset KOUJOU_CLAUDE KOUJOU_LOOP_RETRY_SLEEP KOUJOU_LOOP_RATE_SLEEP KOUJOU_LOOP_NO_AWAKE KOUJOU_LOOP_IDLE_HOURS

K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR; export KOUJOU_STATE="$WORK/kj1vg-state"

echo "  the owner's bypass setting: passes skip permission checks only when the owner chose it"
cd "$LP" && unset KOUJOU_PERMISSIONS && rm -f "$KOUJOU_STATE/config.json"
script "$(mark DONE "$lep")"; KOUJOU_PERMISSIONS=bypass runloop
check "bypass: KOUJOU_PERMISSIONS=bypass runs passes with --dangerously-skip-permissions and no dontAsk, and says so" bash -c 'grep -q -- "--dangerously-skip-permissions" "$0/args" && ! grep -q dontAsk "$0/args" && grep -q "permissions: bypass" "$1"' "$FC" "$WORK/loop.out"
printf '{"permissions": "bypass"}' > "$KOUJOU_STATE/config.json"; mv .claude/settings.json "$WORK/settings.aside"
script "$(mark DONE "$lep")"; runloop
check "bypass: {\"permissions\": \"bypass\"} in the koujou config does the same, and the loop starts with no allow-list to check" bash -c '[ "$(cat "$0/count")" = 1 ] && grep -q -- "--dangerously-skip-permissions" "$0/args"' "$FC"
rm -f "$KOUJOU_STATE/config.json"; script "$(mark DONE "$lep")"; runloop
check "bypass: without it the loop still refuses a project with no allow-list, running no pass" bash -c '[ "$(cat "$0/count" 2>/dev/null || echo 0)" = 0 ] && [ "$(cat "$1")" != 0 ]' "$FC" "$WORK/loop.rc"
mv "$WORK/settings.aside" .claude/settings.json
script "$(mark DONE "$lep")"; runloop --bypass
check "bypass: loop start --bypass turns it on for one loop" grep -q -- "--dangerously-skip-permissions" "$FC/args"

# kj-2c4: the loop hands each pass the profile's commands as they read now (the settings were written before the profile)
printf '# Factory profile\n\n## Commands\n\n| Step | Command |\n|---|---|\n| Gate | `make gate` |\n' > FACTORY.md
script "$(mark DONE "$lep")"; runloop
check "kj-2c4: a pass's --allowedTools carries the profile's gate command, after the worktree rule" bash -c 'grep -q -- "--allowedTools Edit(/.*/\*\*) Bash(make gate) " "$0/args" && ! grep -q "make gate" .claude/settings.json' "$FC"
rm -f FACTORY.md

finish
