#!/bin/bash
# demo-todo's product and request, as an epic that holds only the request: the loop's first pass writes the plan.
. "$(dirname "$0")/../../lib/todo.sh"
work="$1"; todo_repo "$work" || exit 1
python3 "$TESTS_DIR/../bin/koujou-allowlist.py" write >/dev/null || exit 1   # what koujou init writes for headless runs
git add -A && git commit -q -m "chore: factory allow-list for headless runs" || exit 1
epic=$(bd create "Finish and tidy the to-do list" -t epic -p 2 --silent -d "A request for the factory, not planned yet (lane M: spec, plan, run, ship).

> People using the to-do API want to finish and tidy their lists. Let them mark a todo done or not done, delete a todo, and list only the open ones or only the done ones. Deleting must not disturb other todos' ids.") || exit 1
git rev-parse HEAD > "$work/base-sha"; echo "$epic" > "$work/epic"; mkdir -p "$work/state"; : > "$work/owner-actions"
