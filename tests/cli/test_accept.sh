#!/bin/bash
# Tier 1: koujou accept runs a task's acceptance command, also from a code repository whose tracker is elsewhere.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  koujou accept"
todo_repo "$WORK/a" >/dev/null || fail "fixture repo"
good=$(new_task "passes" "d" "- x — test: unit" "Lane: test/")
empty=$(new_task "selects nothing" "d" "- x — test: unit" "Lane: test/")
red=$(new_task "fails" "d" "- x — test: unit" "Lane: test/")
none=$(new_task "has no command" "d" "- x — test: unit" "Lane: test/")
cat > test/accept.test.js <<JS
import test from 'node:test';
import assert from 'node:assert/strict';
test('$good: holds', () => assert.equal(1, 1));
test('$red: does not hold', () => assert.equal(1, 2));
JS
for t in $good $empty $red; do bd update $t --set-metadata accept="node --test --test-name-pattern \"$t\"" >/dev/null; done
check "a passing acceptance command passes" koujou accept $good
check "a failing one fails" bash -c '! "$0" accept "$1"' "$TESTS_DIR/../bin/koujou" $red
check "a command that selects no tests fails" bash -c '! "$0" accept "$1"' "$TESTS_DIR/../bin/koujou" $empty
check "…and says why" bash -c '"$0" accept "$1" | grep -q "no test named"' "$TESTS_DIR/../bin/koujou" $empty
quiet=$(new_task "prints only where it ran" "d" "- x — test: unit" "Lane: test/")
bd update $quiet --set-metadata accept="pwd" >/dev/null
mkdir -p "wt/$quiet"
check "the id in the worktree's path is not a test name" bash -c 'cd "wt/$1" && ! "$0" accept "$1"' "$TESTS_DIR/../bin/koujou" $quiet
check "a task without a command fails the run" bash -c '! "$0" accept "$1"' "$TESTS_DIR/../bin/koujou" $none
check "an unknown id is an error" bash -c '! "$0" accept td-nope' "$TESTS_DIR/../bin/koujou"

echo "  koujou accept from a second repository (code and tracker apart)"
# The second real project keeps beads in a workspace repository and the code in another git repository checked out
# inside it: from a code worktree bd finds no database unless BEADS_DIR says where it is.
TRACKER="$PWD"; mkdir -p "$WORK/code/test" && (cd "$WORK/code" && git init -q -b main && cp "$TRACKER/test/accept.test.js" test/ && printf '{"type":"module"}' > package.json)
check "without BEADS_DIR the code repository cannot see the task" bash -c 'cd "$1" && ! "$0" accept "$2" 2>/dev/null' "$TESTS_DIR/../bin/koujou" "$WORK/code" $good
check "with BEADS_DIR the task's tests run where the code is" bash -c 'cd "$1" && BEADS_DIR="$3/.beads" "$0" accept "$2"' "$TESTS_DIR/../bin/koujou" "$WORK/code" $good "$TRACKER"

finish
