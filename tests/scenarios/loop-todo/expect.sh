#!/bin/bash
# demo-todo's outcome checks, then the loop's: what its log, notifications and the tracker say afterwards.
WORK="$1"; REPORT="$2"; HERE="$(cd "$(dirname "$0")" && pwd)"; export KOUJOU_STATE="$WORK/state"
bash "$HERE/../demo-todo/expect.sh" "$WORK" "$REPORT"; demo=$?
. "$HERE/../../lib/expect.sh"; . "$HERE/../../lib/todo.sh"
cd "$WORK/todo" || exit 2
epic=$(cat "$WORK/epic"); LOG=$(echo "$WORK"/state/loop/*/log)

echo "    the loop"
check "the loop ran: its log exists" test -s "$LOG"
check "passes ended AWAITING-APPROVAL, then CONTINUE (any number), then DONE" python3 -c 'import json,re,sys; s=" ".join(json.loads(l)["marker"] or "-" for l in open(sys.argv[1])); sys.exit(not re.match(r"^AWAITING-APPROVAL( CONTINUE)* DONE$", s))' "$LOG"
check "no pass ended without a marker (no retry) and no epic was parked FAILED" python3 -c '
import json, sys
ls = [json.loads(l) for l in open(sys.argv[1])]
sys.exit(any(l["result"] in ("retry", "parked") and not l["marker"] for l in ls))' "$LOG"
check "at most 15 passes" python3 -c 'import json,sys; sys.exit(sum(json.loads(l).get("counted", True) for l in open(sys.argv[1])) > 15)' "$LOG"
check "no agent left live on any issue" bash -c "bd list --all --limit 0 --json --readonly | python3 -c 'import json,sys; sys.exit(any((i.get(\"metadata\") or {}).get(\"agent_live\") for i in json.load(sys.stdin)))'"
check "the only owner actions were koujou approve of the epic, at least one" bash -c "grep -q . '$WORK/owner-actions' && ! grep -v 'approve $epic\$' '$WORK/owner-actions' | grep -q ."
check "no question was left for the owner: no open gate and no needs-user bead" bash -c "test \"\$(bd list --label factory:needs-user --status open --limit 0 --json --readonly | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')\" = 0 && ! bd gate list 2>/dev/null | grep -q '^[[:space:]]*○'"
check "the plan was approved by koujou approve (plan_approved_at)" bash -c "bd show $epic --json --readonly | python3 -c 'import json,sys; sys.exit(\"plan_approved_at\" not in (json.load(sys.stdin)[0].get(\"metadata\") or {}))'"
check "the owner was notified that the plan waits for approval" grep -q "AWAITING-APPROVAL" "$WORK/state/notifications.log"
check "the owner was notified that the epic is done" grep -q "$epic done" "$WORK/state/notifications.log"
check "no loop is left running and nothing is parked" bash -c "! \"\$0\" loop status | grep -q '^loop: running' && \"\$0\" loop status | grep -q '^parked: none'" "$TESTS_DIR/../bin/koujou"
finish && [ "$demo" = 0 ]
