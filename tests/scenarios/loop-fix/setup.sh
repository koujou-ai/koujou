#!/bin/bash
# demo-fix-loop's built epic with its planted bug (a search after marking done shows the todo as not done; the cause is
# in the store), approved and epic-reviewed, so koujou next says validate: the fix loop runs across headless passes.
here="$(cd "$(dirname "$0")" && pwd)"; mkdir -p "$1" && work="$(cd "$1" && pwd)"
bash "$here/../demo-fix-loop/setup.sh" "$work" || exit 1
. "$here/../../lib/todo.sh"; cd "$work/todo" || exit 1; epic=$(cat "$work/epic")
python3 "$TESTS_DIR/../bin/koujou-allowlist.py" write >/dev/null || exit 1
git add -A && git commit -q -m "chore: factory allow-list for headless runs" || exit 1
git rev-parse HEAD > "$work/base-sha"
bd update "$epic" --set-metadata plan_approved_at="$(date -u +%FT%TZ)" --set-metadata epic_reviewed_at="$(date -u +%FT%TZ)" >/dev/null || exit 1
mkdir -p "$work/state"; : > "$work/owner-actions"
