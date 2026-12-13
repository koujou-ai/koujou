#!/bin/bash
# p4-panel-fix: a panel's retry of a bug whose fix failed validation twice puts its `reopened` back to 1, so that
# koujou converge counts the bug as going and does not stop the loop the panel just sent on.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
mt() { bd show "$1" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print((d.get("metadata") or {}).get(sys.argv[1], ""))' "$2"; }
retried() { # retried <task>: the session labels it stuck and convenes a panel, and two seats give it its retry; the decision
  bd update "$1" --claim --add-label factory:stuck >/dev/null || return 1
  local p; p=$("$K" panel open "$1" --question "retry it once another way, or set it aside?" | python3 -c 'import json,sys; print(json.load(sys.stdin)["panel"])') || return 1
  "$K" panel vote "$p" --seat 1 --choice retry --reason "the fix missed one case" >/dev/null
  "$K" panel vote "$p" --seat 2 --choice retry --reason "another way is open" >/dev/null
  "$K" panel tally "$p" | python3 -c 'import json,sys; print(json.load(sys.stdin)["decision"])'; }
export K; export -f mt

P="$WORK/p"; mkdir -p "$P" && cd "$P" && git init -q -b main && bd init --non-interactive --skip-agents --prefix pf >/dev/null 2>&1 || exit 1
e=$(bd create "an epic in its fix loop" -t epic --silent); bd update "$e" --set-metadata plan_approved_at=2026-12-01T00:00:00Z >/dev/null
g=$(bd create "a bug whose fix failed validation twice" -t bug --parent "$e" -d d --acceptance "- it works" --silent); bd update "$g" --set-metadata reopened=2 >/dev/null
t=$(bd create "a task koujou land returned to its limit" -t task --parent "$e" --acceptance "- it works" --silent)
"$K" converge "$e" > "$WORK/before.out" 2>&1; echo $? > "$WORK/before.rc"
dg=$(retried "$g"); dt=$(retried "$t")
"$K" converge "$e" > "$WORK/after.out" 2>&1; echo $? > "$WORK/after.rc"

check "p4-panel-fix: after a panel's retry on a bug that koujou converge named stuck, koujou converge no longer prints stop: every open bug is stuck for it" bash -c '
  grep -q "^stuck $0: its fix has failed validation twice" "$1/before.out" && grep -q "^stop: every open bug is stuck" "$1/before.out" && [ "$(cat "$1/before.rc")" = 1 ] &&
  [ "$2" = retry ] && ! grep -q "^stop: every open bug is stuck" "$1/after.out"' "$g" "$WORK" "$dg"
check "p4-panel-fix: and counts the bug as going: continue with one open fix-now bug, none named stuck, exit 0" bash -c '
  grep -q "^continue: 1 open fix-now bug" "$0/after.out" && ! grep -q "^stuck " "$0/after.out" && [ "$(cat "$0/after.rc")" = 0 ]' "$WORK"
check "p4-panel-fix: the retry lowers only a count of two or more: the bug is left at reopened 1, and a retried task that never failed validation gets no reopened" bash -c '
  [ "$2" = retry ] && [ "$(mt "$0" reopened)" = 1 ] && [ -z "$(mt "$1" reopened)" ]' "$g" "$t" "$dt"
finish
