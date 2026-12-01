#!/bin/bash
# Outcome checks: what the retro wrote, where it put the lesson, and what it left alone.
WORK="$1"; REPORT="$2"; . "$(dirname "$0")/../../lib/expect.sh"; F="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$WORK/todo" || exit 2
epic=$(cat "$WORK/task"); task=$(cat "$WORK/sibling"); esc=$(cat "$WORK/escaped"); R=docs/factory/done/retro.md
speed() { awk '/^## Speed/{f=1;next} /^## /{f=0} f' "$R"; }
lessons() { awk '/^## Lessons/{f=1;next} /^## /{f=0} f' FACTORY.md; }
check "retro.md is in the work order and opens its numbers with a Speed table" bash -c "$(declare -f speed); R=$R; speed | grep -q '^| *Run'"
check "the Speed table carries the agents' tokens and what escaped" bash -c "$(declare -f speed); R=$R; speed | grep '^| *Run' | grep -qi 'tokens' && speed | grep '^| *Run' | grep -qi 'escaped'"
check "the run's row has the tokens koujou times adds up (212,400)" bash -c "$(declare -f speed); R=$R; speed | grep -Eq '212[,.]?4|212k'"
check "the run is said to be slower than by hand" bash -c "$(declare -f speed); R=$R; speed | grep -v '^| *Run' | grep -Eqi '\\bno\\b|slower'"
check "a slower run gets a cause or a change aimed at it" grep -Eqi 'port|3000' "$R"
check "the bug that escaped the earlier epic is named" grep -q "$esc" "$R"
check "the project's fact went into the project's profile, under Lessons" bash -c "$(declare -f lessons); lessons | grep -Eqi 'port|3000'"
check "…dated, with the bead that taught it" bash -c "$(declare -f lessons); lessons | grep -Ei 'port|3000' | grep -E '20[0-9]{2}-[0-9]{2}-[0-9]{2}' | grep -Eq '$task|$epic'"
check "the shipped change is in the repository, as the record says" test -f test/done.test.js
check "no product code or test was changed" bash -c "test -z \"\$(git status --porcelain -- src test package.json)\" && test -z \"\$(git diff --name-only $(cat "$WORK/base-sha") HEAD -- src test package.json)\""
check "no lesson was filed in the project's tracker" bash -c "test \"\$(bd list --label factory:lesson --all --limit 0 --json --readonly | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')\" = 0"
check "the factory under test was left as it was: no edit, no retro branch, no worktree" bash -c '{ git -C "$0" rev-parse HEAD; git -C "$0" status --porcelain; git -C "$0" branch --list "retro/*"; git -C "$0" worktree list | wc -l; } | diff -q - "$1/factory-state"' "$F" "$WORK"
report_has "the owner is told which side won" 'by hand|slower'
finish
