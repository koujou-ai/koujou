#!/bin/bash
# koujou loop: a park answered elsewhere is dropped, and an old parked.json moves into beads (kj-5ch).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
# the loop project and the fake claude of cli.sh, and the park helpers
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; fake_claude; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
PARK="$TESTS_DIR/lib/park.py"   # park.py reads and sets the parks the loop records in beads
unset KOUJOU_LOOP_IDLE_HOURS   # a parked loop waits the default --idle-hours unless a run sets them
echo "  stale parks are dropped, and parked.json moves into beads (kj-5ch)"
export KOUJOU_STATE="$WORK/askstate" KOUJOU_LOOP_POLL_SECONDS=1
newepic() { local e; e=$(bd create "$1" -t epic --silent); bd update "$e" -s in_progress >/dev/null; bd create "a task of $1" -t task --parent "$e" --silent >/dev/null; echo "$e"; }

# a park whose question was answered elsewhere is dropped: the named bead approved or closed, or the epic closed
sp=$(newepic "an epic parked on another's plan"); sq=$(newepic "the plan it waited on"); sb=$(newepic "an epic parked on a blocker"); sx=$(bd create "the blocker" -t task --silent)
bd update "$sq" --set-metadata plan_approved_at=2026-11-29T00:00:00Z >/dev/null; bd close "$sx" -r done >/dev/null
python3 "$PARK" set "$sp" AWAITING-APPROVAL "$sq"; python3 "$PARK" set "$sb" BLOCKED "$sx"; python3 "$PARK" set "$lep" STOP "over budget"
"$K" loop status > "$WORK/stale.status" 2>&1
check "kj-5ch: a park whose named bead was approved or closed is dropped; loop status no longer shows it" bash -c 'grep -A3 "^parked:" "$0" | grep -q "$3: STOP" && ! grep -q "$1:" "$0" && ! grep -q "$2:" "$0" && ! python3 "$4" get "$1" >/dev/null && ! python3 "$4" get "$2" >/dev/null' "$WORK/stale.status" "$sp" "$sb" "$lep" "$PARK"
# parks once lived in the loop's own parked.json: the first loop command moves them onto their beads
python3 "$PARK" clear "$lep"; printf '{"%s": {"marker": "STOP", "arg": "old", "why": "STOP old", "since": "2026-11-28T00:00:00Z"}}' "$lep" > "$(loopd)/parked.json"
"$K" loop status > "$WORK/migrated.status" 2>&1
check "a parked.json left by an older loop is moved into beads once, and the file set aside" bash -c 'python3 "$0" get "$1" | grep -q "\"why\": \"STOP old\"" && test ! -e "$2/parked.json" && test -e "$2/parked.json.migrated" && grep -q "$1: STOP old (since 2026-11-28T00:00:00Z)" "$3"' "$PARK" "$lep" "$(loopd)" "$WORK/migrated.status"
python3 "$PARK" clear "$lep"

finish
