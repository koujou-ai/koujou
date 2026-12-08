#!/bin/bash
# koujou loop: WAIT on a CI run gh must find or cannot watch (kj-0x4).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
# the loop project and the fake claude of cli.sh, and the park helpers
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; fake_claude; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
PARK="$TESTS_DIR/lib/park.py"   # park.py reads and sets the parks the loop records in beads
unset KOUJOU_LOOP_IDLE_HOURS   # a parked loop waits the default --idle-hours unless a run sets them
echo "  WAIT on a run in another repository, or one gh cannot watch (kj-0x4)"
export KOUJOU_STATE="$WORK/askstate" KOUJOU_LOOP_POLL_SECONDS=1

# WAIT on a run gh cannot watch from here (Orbitary: the tracker repo is the project, the runs are in the code repo)
GH="$WORK/gh2"; mkdir -p "$GH"   # a fake gh: the runs live in acme/prod; without -R acme/prod it answers Not Found at once
cat > "$GH/gh" <<'SH'
#!/bin/bash
echo "$*" >> "$(dirname "$0")/args"
case "$1 $2" in
  "run watch") [[ " $* " == *" -R acme/prod "* ]] && exit 0; echo "HTTP 404: Not Found (repos/acme/tracker/actions/runs/$3)" >&2; exit 1;;
  "run view") [[ " $* " == *" -R acme/prod "* && "$3" == 77 ]] && { echo '{"status":"in_progress","conclusion":""}'; exit 0; }
              [[ "$3" == 55 ]] && { echo '{"status":"completed","conclusion":"success"}'; exit 0; }; echo "Not Found" >&2; exit 1;;
esac
SH
chmod +x "$GH/gh"; ghloop() { rm -f "$GH/args"; PATH="$GH:$FC/bin:$PATH" KOUJOU_LOOP_IDLE_HOURS=0 KOUJOU_LOOP_WAIT_SLEEP=1 KOUJOU_LOOP_WATCH_FAST=60 timeout 600 "$K" loop start --epic "$lep" --foreground > "$WORK/gh.out" 2>&1; echo $? > "$WORK/gh.rc"; }
mkdir -p packages/prod && git -C packages/prod init -q && git -C packages/prod remote add origin git@github.com:acme/prod.git
script "$(mark WAIT "$lep" '{"kind":"ci","id":"77"}')" "$(mark DONE "$lep")"; ghloop
check "kj-0x4: WAIT on a run in the code repository under the project finds that repository and watches it there (-R)" bash -c 'grep -qx "run watch 77 -R acme/prod" "$0/args" && [ "$(cat "$1/count")" = 2 ]' "$GH" "$FC"
rm -rf packages
script "$(mark WAIT "$lep" '{"kind":"ci","id":"99","repo":"acme/prod"}')" "$(mark DONE "$lep")"; ghloop
check "kj-0x4: WAIT carries the run's repository (wait.repo), passed to gh as -R" bash -c 'head -1 "$0/args" | grep -qx "run watch 99 -R acme/prod" && [ "$(cat "$1/count")" = 2 ] && python3 -c "import json,sys; assert \"repo\" in json.load(open(sys.argv[1]))[\"properties\"][\"wait\"][\"properties\"]" "$2"' "$GH" "$FC" "$TESTS_DIR/../skills/factory-run/marker.schema.json"
script "$(mark WAIT "$lep" '{"kind":"ci","id":"55"}')" "$(mark DONE "$lep")"; ghloop
check "kj-0x4: a run gh cannot watch but has finished (gh run view) goes on to the next pass without backing off" bash -c 'grep -q "run view 55" "$0/args" && [ "$(cat "$1/count")" = 2 ] && ! grep -q "wait failed" "$2"/loop/*/log' "$GH" "$FC" "$KOUJOU_STATE"
w=$(mark WAIT "$lep" '{"kind":"ci","id":"88"}'); script "$w" "$w" "$w" "$w" "$w" "$w" "$(mark DONE "$lep")"; s0=$SECONDS; ghloop
check "kj-0x4: a WAIT whose run gh cannot watch backs off and parks after 3 in a row, never a pass per failure" bash -c '[ "$(cat "$0/count")" = 3 ] && [ "$3" -ge 3 ] && [ "$(grep -c "wait failed" "$1"/loop/*/log)" = 3 ] && python3 "$4" get "$5" | grep -q "cannot watch ci run 88" && grep -q "koujou loop resume" "$1/notifications.log"' "$FC" "$KOUJOU_STATE" "$WORK/gh.rc" "$((SECONDS - s0))" "$PARK" "$lep"

finish
