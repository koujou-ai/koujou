#!/bin/bash
# koujou loop: the agents a gone pass left live are ended as lost, and the STOP file stops the loop (kj-po8.2).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude   # the fake claude, gh and caffeinate in $FC, and script, mark, textmark, calls, loopd, logok
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
runloop() { # cli.sh's runloop with a cap that only stops a hang: on a busy machine a pass's bd calls take far longer
  PATH="$FC/bin:$PATH" timeout 300 "$K" loop start --epic "$lep" --foreground "$@" > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }

echo "  koujou loop (kj-po8.2): orphaned agents and the STOP file"
# orphans: an agent a dead pass left live is ended as lost; one started before the pass (a chat's) is left alone
old=$(bd create "chat's builder" -t task --parent "$lep" --silent); gone=$(bd create "dead pass's builder" -t task --parent "$lep" --silent)
own=$(bd create "this pass's builder" -t task --parent "$lep" --silent)
bd update "$old" --set-metadata agent_live=builder@$(date -u -v-2H +%FT%TZ 2>/dev/null || date -u -d '-2 hours' +%FT%TZ) >/dev/null
bd update "$gone" --set-metadata agent_live=builder@$(date -u -v-5M +%FT%TZ 2>/dev/null || date -u -d '-5 minutes' +%FT%TZ) >/dev/null
script "" "$(mark DONE "$lep")"; echo 1 > "$FC/1.rc"; printf '"%s" spawned %s --role builder >/dev/null\n' "$K" "$own" > "$FC/1.sh"
"$K" loop status >/dev/null 2>&1; dead=$(bash -c 'echo $$'); sleep 0.1
printf '{"pid": %s, "epic": "%s", "started": "%s"}' "$dead" "$lep" "$(date -u -v-10M +%FT%TZ 2>/dev/null || date -u -d '-10 minutes' +%FT%TZ)" > "$(loopd)/pass.json"
runloop
outcome() { bd show "$1" --json | python3 -c 'import json,sys; m=json.load(sys.stdin)[0].get("metadata") or {}; print((m.get("agent_live") or "-") + " " + ",".join(e["outcome"] for e in json.loads(m.get("agent_log") or "[]")))'; }
check "kj-po8.2: an agent left live by a pass that is gone (pid recorded) ends with outcome lost" bash -c '[ "$('"$(declare -f outcome)"'; outcome "$0")" = "- lost" ]' "$gone"
check "kj-po8.2: an agent left live by a pass that died mid-run ends with outcome lost, and the loop went on" bash -c '[ "$('"$(declare -f outcome)"'; outcome "$0")" = "- lost" ] && [ "$(cat "$1/count")" = 2 ]' "$own" "$FC"
check "kj-po8.2: an agent started before the pass (a chat's) is left live, while the pass's are ended" bash -c '[[ "$('"$(declare -f outcome)"'; outcome "$0")" == builder@*" " ]] && [ "$('"$(declare -f outcome)"'; outcome "$1")" = "- lost" ]' "$old" "$gone"
check "kj-po8.2: reported --outcome lost is accepted" bash -c '"$0" reported "$1" --role builder --outcome lost >/dev/null && bd show "$1" --json | grep -q "lost"' "$K" "$old"

script "$(mark DONE "$lep")"; "$K" loop status >/dev/null 2>&1; touch "$(loopd)/STOP"; runloop
check "kj-po8.2: a STOP file stops the loop before any pass, and is cleared" bash -c '[ "$(cat "$0/count" 2>/dev/null || echo 0)" = 0 ] && test ! -e "$(echo "$1"/loop/*)/STOP" && grep -q "\"result\": \"stopped\"" "$(echo "$1"/loop/*)/log"' "$FC" "$KOUJOU_STATE"
script "$(mark CONTINUE "$lep")" "$(mark DONE "$lep")"; printf 'for d in "%s"/loop/*; do touch "$d/STOP"; done\n' "$KOUJOU_STATE" > "$FC/1.sh"; runloop
check "kj-po8.2: a STOP file written during a pass stops the loop after that pass" bash -c '[ "$(cat "$0/count")" = 1 ]' "$FC"

finish
