#!/bin/bash
# Tier 1: koujou land: a finished branch lands by code, a failing one goes back.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  koujou land: a finished branch lands by code, a failing one goes back"
L="$WORK/land"; mkdir -p "$L/test" && cd "$L" && git init -q -b main
git config user.name "koujou test" && git config user.email "test@koujou.invalid"
bd init --non-interactive --prefix ln >/dev/null 2>&1
printf '{"type":"module"}' > package.json
for f in math:add sub:sub mul:mul div:div; do printf 'export const %s = (a, b) => 0;\n' "${f#*:}" > "${f%:*}.js"; done   # each lane changes a file that exists: a test cannot be red on a module that is gone
printf '## Commands\n\n| Purpose | Command |\n|---|---|\n| Fast gate | `test ! -e broken.flag` |\n\n## Limits\n- max_rebases: 2\n' > FACTORY.md
git add -A && git commit -qm base
lepic=$(bd create "landing" -t epic -d "x

## Success Criteria
- y" --silent)
git checkout -qb factory/$lepic
lane() { # lane <title>: a claimed task under the epic with its branch and worktree; sets $t and $w
  t=$(bd create "$1" -t task --parent $lepic -d d --acceptance "- x" --silent)
  bd update $t --claim --set-metadata accept="node --test --test-reporter=spec --test-name-pattern $t test/*.test.js" >/dev/null
  w="$WORK/land-wt/$t"; git worktree add -q "$w" -b factory-task/$t factory/$lepic
}
built() { # built <name> <code line> <assertion>: the lane's code and a test named with its task, committed
  mkdir -p "$w/test" && printf '%s\n' "$2" > "$w/$1.js"
  printf "import { test } from 'node:test'; import assert from 'node:assert'; import * as m from '../$1.js';\ntest('$t: $1', () => $3);\n" > "$w/test/$t.test.js"
  git -C "$w" add -A && git -C "$w" commit -qm "$1 ($t)"
}
lane "add adds";             la=$t; built math 'export const add = (a, b) => a + b;' 'assert.equal(m.add(2, 3), 5)'
lane "sub subtracts";        lb=$t; wb=$w; built sub 'export const sub = (a, b) => a - b;' 'assert.equal(m.sub(5, 3), 2)'
lane "a hollow test";        lc=$t; wc=$w; built mul 'export const mul = (a, b) => a * b;' 'assert.ok(true)'
lane "the same line as add"; ld=$t; wd=$w; built math 'export const add = (a, b) => b + a;' 'assert.equal(m.add(2, 3), 5)'
lane "breaks the fast gate"; lf=$t; touch "$w/broken.flag"; built div 'export const div = (a, b) => a / b;' 'assert.equal(m.div(6, 3), 2)'
lane "still building";       le=$t
koujou land $la $lb $lc $ld $lf > "$WORK/land.out" 2>&1; echo $? > "$WORK/land.rc"
meta_of() { bd show "$1" --json | python3 -c 'import json,sys; print((json.load(sys.stdin)[0].get("metadata") or {}).get(sys.argv[1], ""))' "$2"; }
check "land: exits 1 when a branch of the batch was returned" test "$(cat "$WORK/land.rc")" = 1
check "land: a branch whose checks pass is merged into the epic branch" bash -c 'git merge-base --is-ancestor "factory-task/$1" HEAD && grep -q "^  landed    $1 .*accept, red, fast gate" "$2"' _ $la "$WORK/land.out"
check "land: …and stamped reviewed_at and merged_at" test -n "$(meta_of $la reviewed_at)" -a -n "$(meta_of $la merged_at)"
check "land: the next branch of the batch is rebased onto what just landed, then merged" bash -c 'grep -q "a + b" "$1/math.js" && git merge-base --is-ancestor "factory-task/$2" HEAD && grep -q "a - b" sub.js' _ "$wb" $lb
check "land: tests that pass without the change send the branch back, unmerged" bash -c 'grep -q "^  returned  $1 .*do not fail without its change" "$2" && ! git merge-base --is-ancestor "factory-task/$1" HEAD && grep -q "=> 0" mul.js' _ $lc "$WORK/land.out"
check "land: …counted as a fix attempt, with no landing stamp, its worktree as the builder left it" bash -c 'test "$1" = 1 -a -z "$2" && test -z "$(git -C "$3" status --porcelain)" && grep -q "a \* b" "$3/mul.js"' _ "$(meta_of $lc fix_attempts)" "$(meta_of $lc merged_at)" "$wc"
check "land: a conflict sends the branch back, counted in rebases against the profile's limit" bash -c 'grep -q "^  returned  $1 .*conflicts with factory/.* in math.js.*rebases 1 of 2" "$2"' _ $ld "$WORK/land.out"
check "land: …and the rebase is aborted, not left half done" bash -c 'test -z "$(git -C "$1" status --porcelain)" && ! git -C "$1" status | grep -q "rebase in progress" && grep -q "b + a" "$1/math.js"' _ "$wd"
check "land: a branch that breaks the profile's Fast gate goes back" bash -c 'grep -q "^  returned  $1 .*fast gate fails" "$2" && test ! -e broken.flag' _ $lf "$WORK/land.out"
check "land: a sibling still building is told in its mailbox where the epic branch is" bash -c 'bd comments "$1" --json | grep -q "\[from orchestrator\] factory/.* is now at .*$2 landed, touching math.js"' _ $le $la
check "land: …the branches of the batch are not, they are rebased here" bash -c '! bd comments "$1" --json | grep -q "landed"' _ $lb
check "land: says how the batch went" grep -q "2 landed, 3 returned; factory/$lepic is at " "$WORK/land.out"
check "land: a second conflict reaches the limit and says the task is stuck" bash -c 'koujou land "$1" | grep -q "rebases 2 of 2; at its limit: stuck"' _ $ld
check "land: a branch already landed is not landed twice" bash -c 'koujou land "$1" | grep -q "^  landed    $1  already on factory/" && test "$(git rev-list --merges --count main..HEAD)" = 2' _ $la
printf "import { test } from 'node:test'; import assert from 'node:assert'; import * as m from '../mul.js';\ntest('$lc: mul', () => assert.equal(m.mul(2, 3), 6));\n" > "$wc/test/$lc.test.js"; git -C "$wc" commit -qam "a real test ($lc)"
check "land: the returned branch lands once its builder has fixed it" bash -c 'koujou land "$1" >/dev/null && grep -q "a \* b" mul.js' _ $lc
echo "uncommitted" >> "$WORK/land-wt/$lf/div.js"
rv=$(bd create "has a reviewer" -t task --parent $lepic -d d --acceptance "- x" --silent); bd update $rv --claim --set-metadata accept="node --test --test-reporter=spec --test-name-pattern $rv test/*.test.js" --set-metadata built_at=2026-11-01T10:00:00Z --set-metadata reviewed_at=2026-11-01T10:20:00Z >/dev/null
t=$rv; w="$WORK/land-wt/$rv"; git worktree add -q "$w" -b factory-task/$rv factory/$lepic; built div 'export const div = (a, b) => a / b;' 'assert.equal(m.div(6, 3), 2)'
(cd / && koujou land -C "$L" $rv > "$WORK/land.out4" 2>&1)
check "land: -C names the epic worktree from anywhere, and a reviewer's verdict on this build keeps its time" bash -c 'grep -q "^  landed    $1  at " "$2" && test "$3" = 2026-11-01T10:20:00Z' _ $rv "$WORK/land.out4" "$(meta_of $rv reviewed_at)"
check "land: a worktree with uncommitted work is not landed" bash -c '! koujou land "$1" > "$2" && grep -q "uncommitted changes" "$2"' _ $lf "$WORK/land.out2"
git checkout -q main
check "land: refuses any branch but the epic branch, and merges nothing" bash -c 'koujou land "$1" > "$2"; test $? = 2 && grep -q "runs on the epic branch" "$2" && grep -q "=> 0" sub.js' _ $lb "$WORK/land.out3"

finish
