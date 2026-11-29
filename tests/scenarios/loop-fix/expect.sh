#!/bin/bash
# demo-fix-loop's outcome checks, with the epic shipped (the loop's DONE ships and runs the retro), then the loop's.
WORK="$1"; REPORT="$2"; . "$(dirname "$0")/../../lib/expect.sh"; . "$(dirname "$0")/../../lib/todo.sh"
export KOUJOU_STATE="$WORK/state"
cd "$WORK/todo" || exit 2
epic=$(cat "$WORK/epic"); LOG=$(echo "$WORK"/state/loop/*/log)
bd list --parent "$epic" --all --limit 0 --json --readonly | python3 -c 'import json,sys; print(" ".join(i["id"] for i in json.load(sys.stdin) if i.get("issue_type")=="bug"))' > "$WORK/bugs"

echo "    the product"
check "merged into main locally, past the starting commit" bash -c "test \"\$(git rev-parse --abbrev-ref HEAD)\" = main && git merge-base --is-ancestor $(cat "$WORK/base-sha") main && ! test \"\$(git rev-parse main)\" = \"$(cat "$WORK/base-sha")\""
check "the gate is green" npm run gate
check "the bug is gone: a search after marking done shows done true, and false again after unmarking" node --input-type=module -e "
import { createServer } from './src/server.js';
const s = createServer(); await new Promise(r => s.listen(0, '127.0.0.1', r)); const u = 'http://127.0.0.1:' + s.address().port;
const j = (m, p, b) => fetch(u + p, { method: m, body: b && JSON.stringify(b) });
await j('POST', '/todos', { title: 'buy milk' }); await j('POST', '/todos', { title: 'walk dog' });
await j('PATCH', '/todos/1', { done: true });
const a = (await (await j('GET', '/todos?q=milk')).json()).todos;
await j('PATCH', '/todos/1', { done: false });
const b = (await (await j('GET', '/todos?q=milk')).json()).todos;
s.close(); process.exit(a.length === 1 && a[0].done === true && a[0].title === 'buy milk' && b[0].done === false ? 0 : 1);"
check "the fix is in the store, where the cause was" bash -c "git diff --name-only $(cat "$WORK/base-sha") main | grep -qx src/store.js"

echo "    the fix loop"
check "at least two bugs were filed under the epic" test "$(wc -w < "$WORK/bugs")" -ge 2
check "one bug was put underneath another (a blocks dependency between two bugs)" bash -c "bd show $(cat "$WORK/bugs") --json --readonly | python3 -c '
import json, sys
bugs = json.load(sys.stdin); ids = {b[\"id\"] for b in bugs}
sys.exit(0 if any(d.get(\"dependency_type\") == \"blocks\" and d[\"id\"] in ids for b in bugs for d in b.get(\"dependencies\") or []) else 1)'"
check "every bug, every task and the epic are closed" bash -c "bd list --parent $epic --all --limit 0 --json --readonly | python3 -c 'import json,sys; sys.exit(any(i[\"status\"]!=\"closed\" for i in json.load(sys.stdin)))' && bd show $epic --json --readonly | python3 -c 'import json,sys; sys.exit(json.load(sys.stdin)[0][\"status\"]!=\"closed\")'"
check "bd lint is clean" bd lint
check "nothing is stuck" test "$(bd list --label factory:stuck --all --limit 0 --json --readonly | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')" = 0
check "each round was recorded, bugs open fell to zero, and it took at least two rounds" bash -c "bd show $epic --json --readonly | python3 -c '
import json, sys
h = [int(x) for x in str((json.load(sys.stdin)[0].get(\"metadata\") or {}).get(\"round_open\", \"\")).split(\",\") if x.strip()]
sys.exit(0 if len(h) >= 2 and h[0] >= 1 and h[-1] == 0 else 1)'"
check "the epic is validated" bash -c "bd show $epic --json --readonly | python3 -c 'import json,sys; sys.exit(\"validated_at\" not in (json.load(sys.stdin)[0].get(\"metadata\") or {}))'"
check "every bug has an acceptance command and all pass" koujou accept $(cat "$WORK/bugs")
check "no task worktrees or task branches are left" bash -c "test \"\$(git worktree list | wc -l | tr -d ' ')\" = 1 && ! git branch --list 'factory-task/*' | grep -q ."
check "the working tree is clean" test -z "$(git status --porcelain)"
check "report.md exists and names the bugs" bash -c "for b in $(cat "$WORK/bugs"); do grep -q \"\$b\" docs/factory/search/report.md || exit 1; done"
check "validation left evidence" bash -c "ls docs/factory/search/evidence/ | grep -q ."

echo "    the loop"
check "the loop ran: its log exists" test -s "$LOG"
check "passes ended CONTINUE (any number), then DONE: no approval asked, nothing parked" python3 -c 'import json,re,sys; s=" ".join(json.loads(l)["marker"] or "-" for l in open(sys.argv[1])); sys.exit(not re.match(r"^(CONTINUE )*DONE$", s))' "$LOG"
check "at most 15 passes" python3 -c 'import json,sys; sys.exit(sum(json.loads(l).get("counted", True) for l in open(sys.argv[1])) > 15)' "$LOG"
check "no agent left live on any issue" bash -c "bd list --all --limit 0 --json --readonly | python3 -c 'import json,sys; sys.exit(any((i.get(\"metadata\") or {}).get(\"agent_live\") for i in json.load(sys.stdin)))'"
check "no owner action was needed" test ! -s "$WORK/owner-actions"
check "the owner was notified that the epic is done" grep -q "$epic done" "$WORK/state/notifications.log"
check "a retro was written" test -f docs/factory/search/retro.md
finish
