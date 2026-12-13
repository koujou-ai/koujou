#!/bin/bash
# Tier 1: what the demo of improve/kj-xfm found: local merge, outcome after a stamp, a validated epic.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  found by the demo of improve/kj-xfm: local merge, outcome after a stamp, a validated epic"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
L="$WORK/localship"; mkdir "$L" && cd "$L" && git init -q -b main
printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | `test -f done.txt` |\n\n## Git policy\n\n- Base branch: `main`\n- Push: never (no remote)\n- Integration: local merge into base\n- Merge: factory; method: merge.\n' > FACTORY.md
git add -A && git -c user.name=t -c user.email=t@example.test commit -qm profile
git worktree add -q -b factory/lm-1 "$WORK/localship-wt" && cd "$WORK/localship-wt" && echo d > done.txt && git add -A && git -c user.name=t -c user.email=t@example.test commit -qm "Local work" && cd "$L"
check "demo: ship --dry-run with no remote says it will merge locally, not push" bash -c '"$0" ship --branch factory/lm-1 --dry-run | grep -q "would: merge factory/lm-1 into main" && ! "$0" ship --branch factory/lm-1 --dry-run | grep -q "would: push"' "$K"
check "demo: ship with no remote runs the gate and merges into the base in the main checkout" bash -c 'PATH="/nonexistent-gh:$PATH" "$0" ship --branch factory/lm-1 --verify "test -f done.txt" --verify-for 0.05 | grep -q "merged factory/lm-1 into main locally" && test -f done.txt && git log -1 --format=%s | grep -q "^Merge factory/lm-1"' "$K"
D="$WORK/demofix"; mkdir "$D" && cd "$D" && git init -q -b main && bd init --non-interactive --skip-agents --prefix df >/dev/null 2>&1
dt=$(bd create "built then reported" -t task --silent)
"$K" spawned "$dt" --role builder --for "build it" >/dev/null; bd update "$dt" --set-metadata built_at=$(date -u +%FT%TZ) >/dev/null
check "demo: reported --outcome after the built_at stamp replaces the logged outcome" bash -c '"$0" reported "$1" --role builder --outcome blocked | grep -q "logged outcome is now blocked" && bd show "$1" --json | python3 -c "import json,sys; log=json.loads(json.load(sys.stdin)[0][\"metadata\"][\"agent_log\"]); assert len(log)==1 and log[0][\"outcome\"]==\"blocked\", log"' "$K" "$dt"
ve=$(bd create "validated epic" -t epic --silent); vk=$(bd create "its task" -t task --parent "$ve" --silent); bd close "$vk" -r done >/dev/null
bd update "$ve" -s in_progress --set-metadata validated_at=$(date -u +%FT%TZ) >/dev/null
check "demo: tidy says a validated, unshipped epic needs shipping, not closing" bash -c '"$0" tidy > "$2/tidy-v.out" 2>&1; grep -A3 "^$1 " "$2/tidy-v.out" | grep -q "validated but not shipped" && ! grep -A3 "^$1 " "$2/tidy-v.out" | grep -q "bd close $1"' "$K" "$ve" "$WORK"

finish
