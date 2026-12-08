#!/bin/bash
# p2-land-meta: every lane rule of koujou land reads a task's lane one way: from its `lane` metadata (a JSON list of
# globs: a file is in the lane when a glob is its path or matches it), and from its `design` field only where the task
# has none.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
G="$WORK/lm"; mkdir -p "$G/test" "$G/src/app/[id]" && cd "$G" && git init -q -b main && git config user.name "koujou test" && git config user.email "test@koujou.invalid"
bd init --non-interactive --skip-agents --prefix lm >/dev/null 2>&1
# Three tests that are there before any task, each for one branch to change, and a file that defines the gate.
printf '## Git policy\n- Gate files: `src/app/[id]/page.tsx`\n' > FACTORY.md
for t in old older prior; do echo "test -s FACTORY.md" > "test/$t.sh"; done; echo "export default 1" > "src/app/[id]/page.tsx"
git add FACTORY.md test src && git commit -qm base
E=$(bd create "lanes read one way" -t epic --silent); git checkout -qb "factory/$E"
bead() { # bead <title> <design> [<glob>...]: a task under the epic whose test is `sh test/<id>.sh`; with globs, its `lane` in metadata: its own file, its test and them. Prints the id. Not claimed: a landing would tell it in its mailbox
  local t l g; t=$(bd create "$1" -t task --parent "$E" -d d --design "$2" --acceptance "- x" --silent) || return 1
  shift 2; l="\"$t.txt\", \"test/$t.sh\""; for g in "$@"; do l="$l, \"$g\""; done
  if [ $# -gt 0 ]; then bd update "$t" --set-metadata accept="sh test/$t.sh" --set-metadata lane="[$l]" >/dev/null
  else bd update "$t" --set-metadata accept="sh test/$t.sh" >/dev/null; fi && echo "$t"
}
build() { # build <id> <command>: the task's branch and worktree: its own file, a test named with it, and what <command> does there
  local w="$WORK/wt/$1"; git worktree add -q "$w" -b "factory-task/$1" "factory/$E" && echo good > "$w/$1.txt" &&
  echo "grep -q good $1.txt && echo $1 passes" > "$w/test/$1.sh" && (cd "$w" && eval "$2" && git add -A && git commit -qm "build $1")
}
on_epic() { git merge-base --is-ancestor "factory-task/$1" HEAD; }
returned() { grep -q "^  returned  $1  .*$2" "$WORK/land.out" && ! on_epic "$1"; }   # returned <id> <why>: sent back for that, and not merged
landed() { # landed <id> <text> <file>...: merged, and each file has the text on the epic branch
  local t="$1" x="$2" f; shift 2; grep -q "^  landed    $t  at " "$WORK/land.out" && on_epic "$t" || return 1
  for f in "$@"; do grep -q "$x" "$f" || return 1; done
}

TM=$(bead "its lane names the old tests by glob" "Its own file and its test." "test/old*")
TN=$(bead "its lane names another directory" "Lane: its own file, and test/prior.sh." "docs/*")
TD=$(bead "planned before lanes were lists" "Lane: its own file with its test, test/prior.sh and test/older.sh.")
TP=$(bead "its lane names a path with brackets" "Its own file and its test." "src/app/[id]/page.tsx")
build "$TM" 'echo "test -s FACTORY.md && test -d src" > test/old.sh'
build "$TN" 'echo "exit 0" > test/prior.sh'
build "$TD" 'echo "test -d test" >> test/prior.sh; echo "test -d test" >> test/older.sh'   # test/older.sh is in the first task's lane
build "$TP" 'echo "export default 2" > "src/app/[id]/page.tsx"'
koujou land "$TM" "$TN" "$TD" "$TP" > "$WORK/land.out" 2>&1; echo $? > "$WORK/land.rc"
check "p2-land-meta: a branch that changes an existing test its metadata lane names by glob lands, with a design text that does not name it" \
  landed "$TM" "test -d src" test/old.sh
check "p2-land-meta: the same change by a task whose lane does not match is returned, though its design text names the test" \
  returned "$TN" "it changes test/prior.sh, outside its lane: a test that existed where the branch was cut"
check "p2-land-meta: a task with no \`lane\` metadata is read from its design field as before, by every rule: a test it names, and one in a sibling's lane" \
  landed "$TD" "test -d test" test/prior.sh test/older.sh
check "p2-land-meta: a lane entry \`src/app/[id]/page.tsx\` matches that file" landed "$TP" "default 2" "src/app/[id]/page.tsx"
finish
