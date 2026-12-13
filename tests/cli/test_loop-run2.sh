#!/bin/bash
# koujou loop: fixes from the second real loop run.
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
runloop() { # the limit only stops a hang: with many test files at once a pass's bd calls take seconds each
  PATH="$FC/bin:$PATH" timeout 300 "$K" loop start --epic "$lep" --foreground "$@" > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }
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

echo "  fixes from the second real loop run"
K="$TESTS_DIR/../bin/koujou"; export KOUJOU_STATE="$WORK/loopstate"   # never the real ~/.koujou
check "run2: stamp sets each key to the current UTC time" bash -c 'cd "$1" && i=$(bd create stamped -t task --silent) && "$0" stamp "$i" built_at merged_at >/dev/null && bd show "$i" --json | python3 -c "import json,sys,re; m=json.load(sys.stdin)[0][\"metadata\"]; assert m[\"built_at\"]==m[\"merged_at\"] and re.match(r\"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$\", m[\"built_at\"]), m"' "$K" "$LP"
check "run2: stamp refuses something that is not a metadata key" bash -c 'cd "$1" && ! "$0" stamp x "built_at=1" >/dev/null 2>&1' "$K" "$LP"
cd "$LP"; tt=$(bd create "built during a pass" -t task --parent "$lep" --silent)
"$K" spawned "$tt" --role builder --for "build" >/dev/null
script "$(printf '{"type":"result","is_error":false,"total_cost_usd":1.234,"result":"x","structured_output":{"marker":"DONE","arg":"%s"}}' "$lep")"
printf 'cd "%s" && bd update "%s" --set-metadata built_at=$(date -u -v+2S +%%FT%%TZ 2>/dev/null || date -u -d "+2 seconds" +%%FT%%TZ) >/dev/null' "$LP" "$tt" > "$FC/1.sh"
runloop
check "run2: after each pass the driver logs an agent its stage stamp ended and takes it off agent_live" bash -c 'bd show "$0" --json | python3 -c "import json,sys; m=json.load(sys.stdin)[0][\"metadata\"]; assert not m.get(\"agent_live\") and \"builder\" in m.get(\"agent_log\",\"\"), m"' "$tt"
check "run2: the loop log carries each pass's cost, and every pass's JSON is kept" bash -c 'grep -q "\"cost_usd\": 1.23" "$0/log" && test "$(ls "$0/passes" | wc -l | tr -d " ")" -ge 1' "$(loopd)"
check "run2: the allow-list allows env VAR=… commands" python3 -c 'import sys,importlib.util as u; s=u.spec_from_file_location("al", sys.argv[1]); m=u.module_from_spec(s); s.loader.exec_module(m); assert "Bash(env *)" in m.BASE' "$TESTS_DIR/../bin/koujou-allowlist.py"

finish
