#!/bin/bash
# p2-land-lanes: koujou land returns a branch that changes a file in another task's lane (metadata `lane`, a JSON list
# of fnmatch globs from the repository's top), unless its own lane names the file too or one of the two tasks lists the
# other under `shares`.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
R="$WORK/ll"; mkdir -p "$R" && cd "$R" && git init -q -b main && bd init --non-interactive --skip-agents --prefix ll >/dev/null 2>&1
git config user.name "koujou test" && git config user.email "test@koujou.invalid"
echo base > README.md; git add -A && git commit -qm base
E=$(bd create "lanes at landing" -t epic --silent); git checkout -qb "factory/$E"
task() { # task <name> [<glob>]: a claimed task under the epic that owns <name>/*, its test test/<name>.sh and <glob>; prints the id
  local t; t=$(bd create "owns $1" -t task --parent "$E" -d d --acceptance "- x" --silent) || return 1
  bd update "$t" --claim --set-metadata accept="sh test/$1.sh" \
    --set-metadata lane="[\"$1/*\", \"test/$1.sh\"${2:+, \"$2\"}]" >/dev/null && echo "$t"
}
build() { # build <id> <name> [<file>...]: the task's branch and worktree: its own file and a test named with it, and each <file> more
  local w="$WORK/wt/$2" id="$1" name="$2" f; shift 2
  git worktree add -q "$w" -b "factory-task/$id" "factory/$E" && mkdir -p "$w/test" "$w/$name" && echo good > "$w/$name/file.txt"
  printf 'echo "%s runs"; grep -q good %s/file.txt\n' "$id" "$name" > "$w/test/$name.sh"
  for f in "$@"; do mkdir -p "$w/$(dirname "$f")" && echo "from $name" > "$w/$f"; done
  git -C "$w" add -A && git -C "$w" commit -qm "build $name"
}
land() { # land <name> <id>...: koujou land on the epic branch; output in $WORK/<name>.out, status in $WORK/<name>.rc
  local n="$1"; shift; koujou land "$@" > "$WORK/$n.out" 2>&1; echo $? > "$WORK/$n.rc"
}
meta_of() { bd show "$1" --json | python3 -c 'import json,sys; print((json.load(sys.stdin)[0].get("metadata") or {}).get(sys.argv[1], ""))' "$2"; }
on_epic() { git merge-base --is-ancestor "factory-task/$1" "factory/$E"; }
TA=$(task a); TB=$(task b); TC=$(task c); TD=$(task d "b/shared.txt")
bd dep add "$TD" "$TB" >/dev/null   # d builds on b: the plan may give both b/shared.txt
bd create "a Direct bead of the epic" -t task --parent "$E" --silent | xargs -I{} bd update {} --set-metadata lane=direct >/dev/null   # not a list: no lane to cross
build "$TA" a b/notes.txt        # steps into b's lane
build "$TB" b                    # stays in its own
build "$TC" c b/other.txt        # steps into b's lane
build "$TD" d b/shared.txt b/extra.txt   # one file both lanes name, one only b's does

echo "  a branch out of its lane"
land ab "$TA" "$TB"
check "p2-land-lanes: a branch that edits a sibling's lane is returned, and the one that stays in its lane lands" bash -c '
  test "$(cat "$0/ab.rc")" = 1 && grep -q "returned  $1 " "$0/ab.out" && grep -q "landed    $2 " "$0/ab.out" &&
  ! git merge-base --is-ancestor "factory-task/$1" HEAD && git merge-base --is-ancestor "factory-task/$2" HEAD &&
  test -z "$3" -a -n "$4"' "$WORK" "$TA" "$TB" "$(meta_of "$TA" merged_at)" "$(meta_of "$TB" merged_at)"
check "p2-land-lanes: …the return names the file and the sibling, and counts as a fix attempt on the task" bash -c '
  grep "returned  $1 " "$0/ab.out" | grep "b/notes.txt" | grep "$2" | grep -q "fix_attempts 1 of" &&
  test "$3" = 1 && bd show "$1" --json | grep -q "land 1: .*b/notes.txt"' "$WORK" "$TA" "$TB" "$(meta_of "$TA" fix_attempts)"
check "p2-land-lanes: …and it is returned before a check runs on it" python3 -c 'import json, sys
assert not [e for e in json.loads(sys.argv[1]) if e.get("task") == sys.argv[2]], sys.argv[1]
assert {e["kind"] for e in json.loads(sys.argv[1]) if e.get("task") == sys.argv[3]} >= {"accept", "red"}, sys.argv[1]
' "$(meta_of "$E" check_log)" "$TA" "$TB"

echo "  shares"
bd update "$TA" --set-metadata shares="[\"$TB\"]" >/dev/null
land a2 "$TA"
check "p2-land-lanes: with \`shares\` it lands" bash -c 'test "$(cat "$0/ab.rc")$(cat "$0/a2.rc")" = 10 &&
  git merge-base --is-ancestor "factory-task/$1" HEAD && test -n "$2" && test "$(cat b/notes.txt)" = "from a"' \
  "$WORK" "$TA" "$(meta_of "$TA" merged_at)"
land c1 "$TC"
bd update "$TB" --set-metadata shares="[\"$TC\"]" >/dev/null
land c2 "$TC"
check "p2-land-lanes: …and when the sibling is the one that lists it" bash -c 'test "$(cat "$0/c1.rc")$(cat "$0/c2.rc")" = 10 &&
  grep "returned  $1 " "$0/c1.out" | grep -q "b/other.txt" && git merge-base --is-ancestor "factory-task/$1" HEAD' "$WORK" "$TC"

echo "  a file two lanes name"
land d1 "$TD"
check "p2-land-lanes: a file the task's own lane names too is its own: only the other file is returned" bash -c '
  test "$(cat "$0/d1.rc")" = 1 && grep "returned  $1 " "$0/d1.out" | grep "b/extra.txt" | grep -q "$2" &&
  ! grep -q "b/shared.txt" "$0/d1.out" && ! git merge-base --is-ancestor "factory-task/$1" HEAD' "$WORK" "$TD" "$TB"
git -C "$WORK/wt/d" rm -q b/extra.txt && git -C "$WORK/wt/d" commit -qm "stay in the lane"
land d2 "$TD"
check "p2-land-lanes: …and with that file taken back the branch lands, the shared file with it" bash -c '
  test "$(cat "$0/d1.rc")$(cat "$0/d2.rc")" = 10 && git merge-base --is-ancestor "factory-task/$1" HEAD &&
  test "$(cat b/shared.txt)" = "from d" && test ! -e b/extra.txt' "$WORK" "$TD"
finish
