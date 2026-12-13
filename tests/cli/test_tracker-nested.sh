#!/bin/bash
# Tier 1: the tracker found from a nested code repository and its worktrees (kj-xfm.4, kj-2c4).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  the tracker found from a nested code repository and its worktrees (kj-xfm.4)"
# The second real project's shape: beads in a workspace repository, the product a git repository of its own inside it,
# and that product's worktrees anywhere. bd looks only in the current repository; every koujou command must look further.
K="$TESTS_DIR/../bin/koujou"; NEST="$WORK/ws"; unset BEADS_DIR
mkdir -p "$NEST" && cd "$NEST" && git init -q -b main && bd init --non-interactive --skip-agents --prefix ws >/dev/null 2>&1
git -c user.name=t -c user.email=t@example.test add -A >/dev/null 2>&1; git -c user.name=t -c user.email=t@example.test commit -qm tracker >/dev/null 2>&1
nepic=$(bd create "a run in the workspace" -t epic -d "x

## Success Criteria
- y" --silent)
ntask=$(bd create "a task in the workspace" -t task --parent $nepic -d d --acceptance "- x" --silent)
mkdir -p "$NEST/packages/prod" && cd "$NEST/packages/prod" && git init -q -b main && git -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m init
git worktree add -q "$WORK/elsewhere/prod-wt" -b factory/x 2>/dev/null
git worktree add -q "$NEST/packages/.factory-worktrees/prod-near" -b factory/y 2>/dev/null
for where in "$NEST/packages/prod" "$WORK/elsewhere/prod-wt"; do
  check "kj-xfm.4: from ${where#$WORK/} bd alone finds no tracker (the situation is real)" bash -c 'cd "$0" && ! bd show "$1" >/dev/null 2>&1' "$where" $ntask
done
for where in "$NEST/packages/prod" "$WORK/elsewhere/prod-wt" "$NEST/packages/.factory-worktrees/prod-near"; do
  name="${where#$WORK/}"
  check "kj-xfm.4: ready works from $name" bash -c 'cd "$1" && "$0" ready "$2" 2>/dev/null | grep -q "^$3 "' "$K" "$where" $nepic $ntask
  check "kj-xfm.4: spawned works from $name" bash -c 'cd "$1" && "$0" spawned "$2" | grep -q "^$2: [0-9]* agent run"' "$K" "$where" $ntask
  check "kj-xfm.4: budget works from $name" bash -c 'cd "$1" && "$0" budget "$2" | grep -q "^within budget"' "$K" "$where" $nepic
done
check "kj-xfm.4: the three spawns were counted in the workspace's tracker" bash -c 'cd "$0" && bd show "$1" --json | grep -q "\"agent_runs\": *\"\{0,1\}3"' "$NEST" $ntask
cd "$NEST" && git worktree add -q "$WORK/elsewhere/ws-wt" -b factory/z 2>/dev/null
check "kj-xfm.4: a worktree of the tracker repository itself still uses bd's own redirect" bash -c 'cd "$1" && "$0" ready "$2" 2>/dev/null | grep -q "^$3 "' "$K" "$WORK/elsewhere/ws-wt" $nepic $ntask
check "kj-xfm.4: a BEADS_DIR already set wins" bash -c 'cd "$1" && ! BEADS_DIR="$1/nowhere/.beads" "$0" ready "$2" >/dev/null 2>&1' "$K" "$NEST/packages/prod" $nepic
mkdir -p "$WORK/declared" && cd "$WORK/declared" && git init -q -b main && git -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m init
git worktree add -q "$WORK/elsewhere/declared-wt" -b factory/d 2>/dev/null
check "kj-xfm.4: a code repository apart from the tracker does not find it by walking" bash -c 'cd "$1" && ! "$0" ready "$2" >/dev/null 2>&1' "$K" "$WORK/declared" $nepic
printf '# Factory profile\n\n## Beads\n\n- Prefix: `ws`\n- Tracker: `../ws` (the workspace repository holds beads; this one holds the code)\n' > FACTORY.md
check "kj-xfm.4: FACTORY.md's Tracker line points the code repository at it" bash -c 'cd "$1" && "$0" ready "$2" 2>/dev/null | grep -q "^$3 "' "$K" "$WORK/declared" $nepic $ntask
check "kj-xfm.4: …and its worktrees, the path read from the main checkout" bash -c 'cd "$1" && "$0" budget "$2" | grep -q "^within budget"' "$K" "$WORK/elsewhere/declared-wt" $nepic
check "kj-xfm.4: doctor names the tracker it found" bash -c 'cd "$1" && "$0" doctor 2>&1 | grep -q "ok    tracker: .*ws/.beads"' "$K" "$NEST/packages/prod"
check "kj-2c4: with no profile in the code repository or above it, ship says so (the situation is real)" bash -c 'cd "$1" && "$0" ship --dry-run 2>&1 | grep -q "no FACTORY.md"' "$K" "$WORK/elsewhere/prod-wt"
cp "$TESTS_DIR/fixtures/todo/FACTORY.md" "$NEST/FACTORY.md"
for where in "$WORK/elsewhere/prod-wt" "$NEST/packages/.factory-worktrees/prod-near"; do
  check "kj-2c4: ship from ${where#$WORK/} reads the workspace's profile, above the code repository" bash -c 'cd "$1" && "$0" ship --dry-run 2>&1 | grep -q "would: run the gate: "' "$K" "$where"
done
# kj-2c4 parts 1 and 4: what a headless pass is allowed beyond the project's settings, read from the workspace's profile
printf '| Decision log | `docs/decisions.md` |\n| Plans | `implementation` |\n| Roadmap | `<path or none>` |\n| Outside | `../other/` |\n' > "$WORK/docsrows"
python3 - "$NEST/FACTORY.md" "$WORK/docsrows" <<'PY'
import sys
p, rows = sys.argv[1], open(sys.argv[2]).read()
t = open(p).read(); a = "| Work orders | `docs/factory/<slug>/` |\n"; assert a in t
open(p, "w").write(t.replace(a, a + rows))
PY
hl() { ( cd "$1" && python3 -c 'import sys, os; sys.path.insert(0, sys.argv[1]); import koujou_lib as l; d, r = l.load("allowlist").headless(os.getcwd()); print("DIRS", *d); print("\n".join(r))' "$TESTS_DIR/../bin" ); }
NP="$(cd "$NEST" && pwd -P)"; hl "$NEST/packages/prod" > "$WORK/hl.nested"; hl "$NEST" > "$WORK/hl.ws"
check "kj-2c4: a pass in a nested code repository may edit the workspace's FACTORY.md, AGENTS.md and Docs map places (folder, file, bare folder name)" bash -c 'grep -qx "DIRS $1" "$0" && for r in FACTORY.md AGENTS.md "docs/factory/**" docs/decisions.md "implementation/**"; do grep -qxF "Edit(/$1/$r)" "$0" || exit 1; done' "$WORK/hl.nested" "$NP"
check "kj-2c4: a Docs map placeholder or a path that climbs out of the workspace gives no rule" bash -c '! grep -q "other\|none\|<" "$0" && [ "$(grep -c "^Edit" "$0")" = 5 ]' "$WORK/hl.nested"
check "kj-2c4: the pass is allowed the profile's test commands as they read now, found from the nested repository" bash -c 'grep -qxF "Bash(npm run gate)" "$0" && grep -qxF "Bash(npm *)" "$0"' "$WORK/hl.nested"
check "kj-2c4: where the profile is in the project itself, no directory and no Edit rule is added (the settings' Edit(/**) covers it)" bash -c 'grep -qx "DIRS" "$0" && ! grep -q "^Edit" "$0" && grep -qxF "Bash(npm run gate)" "$0"' "$WORK/hl.ws"
# kj-2c4 part 3: koujou clean removes the run's scratch folders and nothing else
SCR="$NP/packages/.factory-worktrees/prod/_scratch"; mkdir -p "$SCR/$nepic/node_modules" "$SCR/$ntask" "$SCR/other-run" "$WORK/precious"; touch "$WORK/precious/keep"
ntask2=$(cd "$NEST" && bd create "a second task" -t task --parent $nepic --silent); ln -s "$WORK/precious" "$SCR/$ntask2"
check "kj-2c4: clean --dry-run names the run's scratch folders and removes nothing" bash -c 'cd "$1" && o=$("$0" clean "$2" --dry-run) && echo "$o" | grep -q "2 scratch folder(s) to remove" && test -d "$3/$2/node_modules"' "$K" "$NEST/packages/prod" $nepic "$SCR"
check "kj-2c4: clean removes the epic's and its tasks' scratch folders, from the code repository" bash -c 'cd "$1" && "$0" clean "$2" | grep -q "2 scratch folder(s) removed" && test ! -e "$4/$2" -a ! -e "$4/$3"' "$K" "$NEST/packages/prod" $nepic $ntask "$SCR"
check "kj-2c4: clean leaves another run's scratch folder, and never follows a link out of the scratch folder" test -d "$SCR/other-run" -a -L "$SCR/$ntask2" -a -e "$WORK/precious/keep"
check "kj-2c4: clean with no argument prints its usage; an unknown epic is an error" bash -c 'cd "$1" && "$0" clean 2>&1 | grep -q "^usage: koujou clean" && ! "$0" clean ws-nope 2>/dev/null' "$K" "$NEST/packages/prod"
rm -f "$NEST/FACTORY.md"

finish
