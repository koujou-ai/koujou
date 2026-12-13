#!/bin/bash
# Tier 1: koujou ready offers the tasks of a run whose dependencies are done, and flags a build gone quiet.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
todo_repo "$WORK/a" >/dev/null || fail "fixture repo"

echo "  koujou ready"
repic=$(bd create "a run that closes on merge" -t epic -d "x

## Success Criteria
- y" --silent)
ra=$(bd create "first" -t task --parent $repic -d d --acceptance "- x" --silent)
rb=$(bd create "second, needs first" -t task --parent $repic -d d --acceptance "- x" --silent)
rc=$(bd create "third, needs second" -t task --parent $repic -d d --acceptance "- x" --silent)
rd=$(bd create "for later" -t task --parent $repic -l factory:deferred -d d --acceptance "- x" --silent)
bd dep add $rb $ra >/dev/null; bd dep add $rc $rb >/dev/null
K="$TESTS_DIR/../bin/koujou"
check "at the start only the task with no dependency is ready" bash -c 'test "$("$0" ready "$1" 2>/dev/null | grep -c .)" = 1 && "$0" ready "$1" 2>/dev/null | grep -q "^$2 "' "$K" $repic $ra
bd update $ra --claim >/dev/null
check "a claimed task is in flight, and nothing is ready behind it" bash -c 'test -z "$("$0" ready "$1" 2>/dev/null)" && "$0" ready "$1" 2>&1 | grep -q "0 ready, 1 in flight, 2 waiting"' "$K" $repic
bd update $ra --add-label factory:awaiting-merge >/dev/null
check "landed and awaiting merge counts as done: its dependent is ready" bash -c '"$0" ready "$1" 2>/dev/null | grep -q "^$2 "' "$K" $repic $rb
check "…where bd ready alone still shows nothing" bash -c '! bd ready --parent "$1" --exclude-type epic --json | grep -q "$2"' _ $repic $rb
check "the task two steps behind still waits, and says on what" bash -c '"$0" ready "$1" 2>&1 | grep -q "$2 waits on $3"' "$K" $repic $rc $rb
check "a deferred task is never offered" bash -c '! "$0" ready "$1" 2>/dev/null | grep -q "^$2 "' "$K" $repic $rd
old() { python3 -c "from datetime import datetime, timedelta, timezone; import sys; print((datetime.now(timezone.utc)-timedelta(seconds=int(sys.argv[1]))).strftime('%Y-%m-%dT%H:%M:%SZ'))" "$1"; }
bd update $ra --set-metadata claimed_at=$(old 4000) --set-metadata built_at=$(old 3880) >/dev/null   # a 2 minute build, long ago
bd update $rb --claim --set-metadata claimed_at=$(old 120) >/dev/null
check "a task building for two minutes is in flight and not flagged" bash -c '"$0" ready "$1" 2>&1 | grep "$2 building" | grep -vq QUIET' "$K" $repic $rb
bd update $rb --set-metadata claimed_at=$(old 2700) >/dev/null
check "a task building far longer than any build so far is flagged quiet" bash -c '"$0" ready "$1" 2>&1 | grep "$2 building for 45m" | grep -q "QUIET"' "$K" $repic $rb
bd close $rb --reason done --force >/dev/null 2>&1
check "a closed dependency frees its dependent too" bash -c '"$0" ready "$1" 2>/dev/null | grep -q "^$2 "' "$K" $repic $rc

finish
