#!/bin/bash
# koujou loop: the driver against a fake claude (kj-po8.2): what each marker does, what a pass is run as, and --factory.
# Retries and timers, rate limits, orphans and STOP, the lock and the queue, and the daily caps are in test_loop-*.sh.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude   # the fake claude, gh and caffeinate in $FC, and script, mark, textmark, calls, loopd, logok
PARK="$TESTS_DIR/lib/park.py"   # park.py reads and sets the parks the loop records in beads
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
runloop() { # cli.sh's runloop with a cap that only stops a hang: on a busy machine a pass's bd calls take far longer
  PATH="$FC/bin:$PATH" timeout 300 "$K" loop start --epic "$lep" --foreground "$@" > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }

echo "  koujou loop (kj-po8.2): the driver, with a fake claude"
script "$(mark CONTINUE "$lep")" "$(mark DONE "$lep")"; runloop
check "kj-po8.2: CONTINUE runs the next pass at once, DONE ends the epic, one log line each" bash -c '[ "$(cat "$0/count")" = 2 ] && [ "$(cat "$1")" = 0 ] && '"$(declare -f logok loopd)"'; logok CONTINUE:continue DONE:done' "$FC" "$WORK/loop.rc"
check "kj-po8.2: a pass is claude -p /factory-run <epic> --headless, JSON out with the marker schema, dontAsk, never skipping permissions unless the owner chose bypass" bash -c 'l=$(head -1 "$0/args"); [[ "$l" == "-p /factory-run $1 --headless --step "*" --output-format json --json-schema "*"--permission-mode dontAsk"* ]] && [[ "$l" == *"\"AWAITING-APPROVAL\""* ]] && ! grep -q dangerously "$0/args" && [ "$(grep -c -- "\"--dangerously-skip-permissions\"" "$2")" = 1 ] && grep -q "if self.bypass:" "$2"' "$FC" "$lep" "$TESTS_DIR/../bin/koujou-loop.py"
check "kj-po8.5: the --json-schema a pass gets has no \$schema line (claude rejects the 2020-12 meta-schema)" bash -c '! head -1 "$0/args" | grep -q "json-schema.org"' "$FC"
check "kj-po8.5: a pass may write in the task worktrees: an absolute Edit rule for <repo>/../.factory-worktrees/<repo-name>" bash -c 'grep -q -- "--allowedTools Edit(/$1/.factory-worktrees/loop/\*\*)" "$0/args"' "$FC" "$(cd "$LP/.." && pwd -P)"
check "a pass may run the final check's scripts under the worktree root with bash, and bash nowhere else" bash -c 'grep -q -- "Bash(bash $1/.factory-worktrees/loop/\*)" "$0/args" && ! grep -q -- "Bash(bash \*)" "$0/args"' "$FC" "$(cd "$LP/.." && pwd -P)"
check "kj-po8.2: DONE notifies" grep -q "$lep done" "$KOUJOU_STATE/notifications.log"
check "kj-po8.2: the marker schema is valid JSON naming every marker" python3 -c 'import json,sys; s=json.load(open(sys.argv[1])); assert s["properties"]["marker"]["enum"]==["CONTINUE","WAIT","AWAITING-APPROVAL","BLOCKED","DONE","STOP"] and s["properties"]["wait"]["properties"]["kind"]["enum"]==["ci","deploy","time"]' "$TESTS_DIR/../skills/factory-run/marker.schema.json"

script "$(mark WAIT "$lep" '{"kind":"ci","id":"4242"}')" "$(mark WAIT "$lep" '{"kind":"time","id":"2020-01-01T00:00:00Z"}')" "$(textmark DONE "$lep")"; runloop
check "kj-po8.2: WAIT ci watches the run with gh, WAIT time sleeps until then, then the next pass" bash -c 'grep -qx "run watch 4242" "$0/gh.args" && [ "$(cat "$0/count")" = 3 ] && '"$(declare -f logok loopd)"'; logok WAIT:wait WAIT:wait DONE:done' "$FC"
check "kj-po8.2: a marker in the result text is read when there is no structured output" bash -c 'tail -1 "$(echo "$0"/loop/*)/log" | grep -q "\"marker\": \"DONE\""' "$KOUJOU_STATE"

for m in AWAITING-APPROVAL BLOCKED STOP; do
  script "$(mark "$m" "why-$m")" "$(mark DONE "$lep")"; runloop
  check "kj-po8.2: $m parks the epic, notifies and runs no more passes on it" bash -c '[ "$(cat "$0/count")" = 1 ] && python3 -c "import json,sys; p=json.loads(sys.argv[1]); assert p[\"marker\"]==sys.argv[3] and p[\"arg\"]==\"why-\"+sys.argv[3] and p[\"at\"] and p[\"why\"]==sys.argv[3]+\" why-\"+sys.argv[3], p" "$(python3 "$4" get "$3")" "$3" "$1" && grep -q "parked.*why-$1" "$2/notifications.log"' "$FC" "$m" "$KOUJOU_STATE" "$lep" "$PARK"
done
"$K" loop status > "$WORK/loop.status" 2>&1
check "kj-po8.2: status says not running, the epic and step, the last markers and what is parked and why" bash -c 'grep -q "^loop: not running" "$0" && grep -q "^epic: $1" "$0" && grep -q "STOP  why-STOP  -> parked" "$0" && grep -A1 "^parked:" "$0" | grep -q "$1: STOP why-STOP"' "$WORK/loop.status" "$lep"
"$K" loop log > "$WORK/loop.log" 2>&1
check "kj-po8.2: log prints the loop log, one JSON line per pass" bash -c '[ "$(wc -l < "$0")" -eq 1 ] && python3 -c "import json,sys; [json.loads(l) for l in open(sys.argv[1])]" "$0"' "$WORK/loop.log"

# --factory: a test points each pass at another koujou checkout's skills, workers and CLI, not the ones in ~/.claude
OF="$WORK/otherfactory"; mkdir -p "$OF/skills/factory-run" "$OF/bin" && touch "$OF/skills/factory-run/SKILL.md" && printf '#!/bin/bash\n' > "$OF/bin/koujou" && chmod +x "$OF/bin/koujou"
script "$(mark DONE "$lep")"; printf 'command -v koujou > "%s/koujou.path"\n' "$FC" > "$FC/1.sh"; runloop --factory "$OF"
check "kj-po8.5: --factory makes the pass read that checkout's factory-run, workers and CLI (prompt, --add-dir, PATH)" bash -c 'l=$(head -1 "$0/args"); [[ "$l" == "-p Read and follow $1/skills/factory-run/SKILL.md with arguments: $2 --headless --step "*". Use the factory"*"$1/agents"* ]] && [[ "$l" == *"--permission-mode dontAsk "*" --add-dir $1"* ]] && [ "$(cat "$0/koujou.path")" = "$1/bin/koujou" ]' "$FC" "$(cd "$OF" && pwd -P)" "$lep"
script "$(mark DONE "$lep")"; KOUJOU_FACTORY="$WORK/nofactory" runloop
check "kj-po8.5: KOUJOU_FACTORY naming a directory that is not a koujou checkout runs no pass" bash -c '[ "$(cat "$0/count" 2>/dev/null || echo 0)" = 0 ] && [ "$(cat "$1")" != 0 ] && grep -q "not a koujou checkout" "$2"' "$FC" "$WORK/loop.rc" "$WORK/loop.out"

finish
