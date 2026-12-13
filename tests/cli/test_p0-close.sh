#!/bin/bash
# p0-close: koujou close does what steps/build.md g did by hand: closes a task (or labels it factory:awaiting-merge),
# removes its worktree and branch once the branch is on the epic branch, and stamps ready_at on each task it made ready.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
R="$WORK/close"; mkdir -p "$R" && cd "$R" && git init -q -b main && bd init --non-interactive --skip-agents --prefix cl >/dev/null 2>&1
git config user.name t && git config user.email t@t.invalid && git commit -q --allow-empty -m init
E=$(bd create "an epic" -t epic --silent); git branch "factory/$E"
task() { bd create "$1" -t task --parent "$E" --silent; }
A=$(task "lands first"); B=$(task "waits on A"); X=$(task "still building"); C=$(task "waits on A and X")
H=$(task "waits on A, needs the user"); bd update "$H" --add-label factory:needs-user >/dev/null
U=$(task "not on the epic branch yet")
M=$(task "awaits the merge"); N=$(task "waits on M")
W=$(task "behind a one-way hold"); V=$(task "waits on W")
OW=$(bd create "Drop the legacy column" -t decision --parent "$E" -l factory:decision,factory:one-way --silent)
bd gate create --blocks "$OW" --reason "one-way: drops a column" >/dev/null
for p in "$B $A" "$C $A" "$C $X" "$H $A" "$N $M" "$W $OW" "$V $W"; do bd dep add $p >/dev/null; done
for t in "$A" "$X" "$U" "$M" "$W"; do bd update "$t" -s in_progress >/dev/null; done
branch() { # branch <task> [land]: a worktree on factory-task/<task> with one commit; with land, the epic branch takes it
  git worktree add -q "$WORK/wt/$1" -b "factory-task/$1" "factory/$E" && git -C "$WORK/wt/$1" commit -q --allow-empty -m "$1" &&
    { [ -z "$2" ] || git update-ref "refs/heads/factory/$E" "factory-task/$1"; }
}
branch "$A" land; branch "$U"
ready_at() { bd show "$1" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print(len(json.loads((d.get("metadata") or {}).get("ready_at") or "[]")))'; }
status() { bd show "$1" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print(d["status"], " ".join(d.get("labels") or []))'; }
export -f ready_at status

echo "  close"
koujou close "$A" --reason "shipped | evidence: tests | residue: none" > "$WORK/a.out" 2>&1; echo $? > "$WORK/a.rc"
check "p0-close: a landed task is closed with its reason, exit 0" bash -c '[ "$(cat "$1")" = 0 ] && [ "$(status "$0")" = "closed " ] && bd show "$0" --json | grep -q "evidence: tests"' "$A" "$WORK/a.rc"
check "p0-close: the task a close unblocks gets ready_at" bash -c '[ "$(ready_at "$0")" = 1 ]' "$B"
check "p0-close: one still blocked by another open task does not" bash -c '[ "$(ready_at "$0")" = 0 ] && [ "$(ready_at "$1")" = 1 ]' "$C" "$B"
check "p0-close: a held task the close unblocks does not" bash -c '[ "$(ready_at "$0")" = 0 ] && [ "$(ready_at "$1")" = 1 ]' "$H" "$B"
check "p0-close: the worktree and branch go once the branch is on the epic branch" bash -c '! git rev-parse -q --verify "refs/heads/factory-task/$0" >/dev/null && test ! -e "$1" && ! git worktree list | grep -q "$1"' "$A" "$WORK/wt/$A"
koujou close "$X" --reason "built" >/dev/null 2>&1
check "p0-close: …and closing the last blocker stamps the task it waited on" bash -c '[ "$(ready_at "$0")" = 1 ] && [ "$(ready_at "$1")" = 1 ]' "$C" "$B"
koujou close "$U" --reason "not landed" > "$WORK/u.out" 2>&1
check "p0-close: a branch not on the epic branch keeps its worktree and branch, and says so" bash -c '[ "$(status "$0")" = "closed " ] && git rev-parse -q --verify "refs/heads/factory-task/$0" >/dev/null && test -d "$1" && grep -q "not on factory/" "$2"' "$U" "$WORK/wt/$U" "$WORK/u.out"

echo "  --awaiting-merge"
koujou close "$M" --awaiting-merge --reason "built and reviewed; close on merge" >/dev/null 2>&1; echo $? > "$WORK/m.rc"
check "p0-close: --awaiting-merge labels the task and leaves it in progress" bash -c '[ "$(cat "$1")" = 0 ] && [ "$(status "$0")" = "in_progress factory:awaiting-merge" ]' "$M" "$WORK/m.rc"
check "p0-close: …and still stamps the task it made ready" bash -c '[ "$(ready_at "$0")" = 1 ]' "$N"
koujou close "$M" --reason "merged by the user" >/dev/null 2>&1
check "p0-close: closing a task already awaiting merge stamps nothing again" bash -c '[ "$(status "$1")" = "closed factory:awaiting-merge" ] && [ "$(ready_at "$0")" = 1 ]' "$N" "$M"

echo "  a one-way hold"
koujou close "$W" --reason "built" > "$WORK/w.out" 2>&1; echo $? > "$WORK/w.rc"
check "p0-close: a task behind an open one-way hold is not closed, exit 1, and its dependent is not stamped" bash -c '[ "$(cat "$2")" = 1 ] && [ "$(status "$0")" = "in_progress " ] && [ "$(ready_at "$1")" = 0 ] && grep -q "$0" "$3"' "$W" "$V" "$WORK/w.rc" "$WORK/w.out"
koujou close "$W" --awaiting-merge --reason "built" >/dev/null 2>&1; echo $? > "$WORK/w2.rc"
check "p0-close: …nor labelled awaiting merge" bash -c '[ "$(cat "$1")" = 1 ] && [ "$(status "$0")" = "in_progress " ]' "$W" "$WORK/w2.rc"

echo "  several tasks"
S1=$(task "one of two"); S2=$(task "two of two"); S3=$(task "waits on both"); bd dep add "$S3" "$S1" >/dev/null; bd dep add "$S3" "$S2" >/dev/null
koujou close "$S1" "$S2" --reason "built" >/dev/null 2>&1; echo $? > "$WORK/s.rc"
check "p0-close: several tasks close in one call, and the task behind both is stamped once" bash -c '[ "$(cat "$3")" = 0 ] && [ "$(status "$0")" = "closed " ] && [ "$(status "$1")" = "closed " ] && [ "$(ready_at "$2")" = 1 ]' "$S1" "$S2" "$S3" "$WORK/s.rc"
check "p0-close: a close with no reason is refused with the usage, exit 2" bash -c 'koujou close "$0" 2>"$1"; [ $? = 2 ] && grep -q "usage: koujou close" "$1" && [ "$(status "$0")" != "closed " ]' "$V" "$WORK/v.err"
finish
