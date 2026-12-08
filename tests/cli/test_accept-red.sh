#!/bin/bash
# Tier 1: koujou accept --red: a task's tests must fail on the base without the change, and the branch is restored.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
K="$TESTS_DIR/../bin/koujou"

echo "  koujou accept --red"
R="$WORK/red"; mkdir -p "$R/test" && cd "$R" && git init -q -b main
bd init --non-interactive --prefix rd >/dev/null 2>&1
printf '{"type":"module"}' > package.json
printf 'export const add = (a, b) => 0;\n' > math.js
git add -A && git commit -qm base && git branch base
redt=$(bd create "add adds" -t task -d d --acceptance "- x" --silent)
bd update $redt --set-metadata accept="node --test --test-reporter=spec --test-name-pattern $redt test/*.test.js" >/dev/null
git checkout -qb work
printf 'export const add = (a, b) => a + b;\n' > math.js
printf "import { test } from 'node:test'; import assert from 'node:assert'; import { add } from '../math.js';\ntest('$redt: add adds', () => assert.equal(add(2, 3), 5));\n" > test/math.test.js
git add -A && git commit -qm change
check "red: tests that fail without the change pass the check" bash -c '"$0" accept --red "$1" --base base | grep -q "^  red   $1"' "$K" $redt
check "red: the branch is restored afterwards" bash -c 'grep -q "a + b" math.js && test -z "$(git status --porcelain)"'
printf "import { test } from 'node:test'; import assert from 'node:assert';\ntest('$redt: add adds', () => assert.ok(true));\n" > test/math.test.js
git commit -qam hollow
check "red: a hollow test that passes without the change fails the check" bash -c '! "$0" accept --red "$1" --base base >/dev/null && "$0" accept --red "$1" --base base | grep -q "pass without the change"' "$K" $redt
printf 'export const sub = (a, b) => a - b;\n' > extra.js && git add -A && git commit -qm added
check "red: a file the branch added is removed for the check and restored after" bash -c '"$0" accept --red "$1" --base base >/dev/null; test -f extra.js && test -z "$(git status --porcelain)"' "$K" $redt
echo dirty >> math.js
check "red: refuses a dirty worktree" bash -c '! "$0" accept --red "$1" --base base 2>/dev/null' "$K" $redt
git checkout -q -- math.js
bd update $redt --set-metadata accept="node --test --test-name-pattern $redt no-such-dir/" >/dev/null
check "red: a command that runs no test at all is not taken as red" bash -c '! "$0" accept --red "$1" --base base >/dev/null && "$0" accept --red "$1" --base base | grep -q "proves nothing"' "$K" $redt

finish
