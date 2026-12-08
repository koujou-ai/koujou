#!/bin/bash
# p1-land-rules: koujou land returns a branch that changes another task's test or a file that defines the gate outside
# its lane, and a branch of tests alone unless the task is qa or a stacked bug; it reads the Fast gate and the limits
# from the epic branch's FACTORY.md as it stands before each merge; and it reads and writes the check record.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
unset KOUJOU_ROLE   # a builder's gate runs this file with its role set, and a builder's run uses no record
export RAN="$WORK/ran" HOLD="$WORK/hold.flag"   # a line for each run of a task's test; a file that fails the Fast gate from outside the tree
: > "$RAN"
G="$WORK/lr"; mkdir -p "$G/ci" "$G/scripts" "$G/test" && cd "$G" && git init -q -b main && git config user.name "koujou test" && git config user.email "test@koujou.invalid"
bd init --non-interactive --skip-agents --prefix lr >/dev/null 2>&1
printf '## Commands\n\n| Purpose | Command |\n|---|---|\n| Fast gate | `test ! -e broken.flag -a ! -e %s` |\n\n## Git policy\n- Gate files: `ci/*.yml`, `scripts/gate.sh`\n\n## Limits\n- max_fix_attempts: 2\n' "$HOLD" > FACTORY.md
echo "steps: [test]" > ci/build.yml; echo "sh test/old.sh" > scripts/gate.sh; echo "test -s FACTORY.md" > test/old.sh
git add FACTORY.md ci scripts test && git commit -qm base
E=$(bd create "landing by the rules" -t epic --silent)
# The epic's own worktree: the main checkout holds the tracker's files, untracked, and a dirty worktree keeps no record.
EW="$WORK/epic"; git worktree add -q -b "factory/$E" "$EW" main
bead() { # bead <title> [design] [type]: a bead under the epic whose test is `sh test/<id>.sh`; prints the id. Not claimed: a landing would tell each one in its mailbox
  local t; t=$(bd create "$1" -t "${3:-task}" --parent "$E" -d d --design "${2:-Its own file and its test.}" --acceptance "- x" --silent) || return 1
  bd update "$t" --set-metadata accept="sh test/$t.sh" >/dev/null && echo "$t"
}
seed() { # seed <bad|good> <id>...: each task's file on the epic branch; `good` leaves the task's branch nothing but its test to add
  local v="$1" t; shift; for t in "$@"; do echo "$v" > "$EW/$t.txt"; done; git -C "$EW" add -A && git -C "$EW" commit -qm "seed $*"
}
build() { # build <id> [command]: the task's branch and worktree: its file set right, a test named with it that notes each run, and what <command> does there
  local w="$WORK/wt/$1"; git -C "$EW" worktree add -q "$w" -b "factory-task/$1" "factory/$E" && mkdir -p "$w/test" && echo good > "$w/$1.txt" &&
  printf 'echo %s >> "%s"\ngrep -q good %s.txt && echo "%s passes" || { echo "%s fails"; exit 1; }\n' "$1" "$RAN" "$1" "$1" "$1" > "$w/test/$1.sh" &&
  (cd "$w" && eval "${2:-:}" && git add -A && git commit -qm "build $1")
}
land() { (cd "$EW" && koujou land "$@" > "$WORK/land.out" 2>&1; echo $? > "$WORK/land.rc"); }
on_epic() { git -C "$EW" merge-base --is-ancestor "factory-task/$1" HEAD; }
returned() { grep -q "^  returned  $1  .*$2" "$WORK/land.out" && ! on_epic "$1"; }   # returned <id> <why>: sent back for that, and not merged
landed() { grep -q "^  landed    $1  at .*($2)" "$WORK/land.out" && on_epic "$1"; }   # landed <id> <checks>: merged, having passed exactly those
runs() { grep -cx "$1" "$RAN"; }   # runs <id>: how many times the task's test ran
meta_of() { bd show "$1" --json | python3 -c 'import json,sys; print((json.load(sys.stdin)[0].get("metadata") or {}).get(sys.argv[1], ""))' "$2"; }

echo "  branches the rules send back"
TW=$(bead "weakens another task's test"); TD=$(bead "deletes another task's test"); TF=$(bead "edits the profile")
TG=$(bead "edits the gate's files" "It touches ci and scripts, with tests."); TT=$(bead "adds its test and nothing else")
TB=$(bead "a bug that depends on a task" "" bug); bd dep add "$TB" "$TT" >/dev/null
seed bad "$TW" "$TD" "$TF" "$TG"; seed good "$TT" "$TB"
build "$TW" 'echo "exit 0" > test/old.sh'; build "$TD" 'git rm -q test/old.sh'; build "$TF" 'echo "- a note" >> FACTORY.md'
build "$TG" 'echo "more: true" >> ci/build.yml; echo "steps: []" > ci/added.yml; echo true > scripts/gate.sh'; build "$TT"; build "$TB"
before=$(git -C "$EW" rev-parse HEAD); land "$TW" "$TD" "$TF" "$TG" "$TT" "$TB"
check "p1-land-rules: a branch that weakens another task's test is returned" returned "$TW" "it changes test/old.sh, outside its lane: a test that existed where the branch was cut"
check "p1-land-rules: …and so is one that deletes it" returned "$TD" "it changes test/old.sh, outside its lane: a test that existed"
check "p1-land-rules: one that edits FACTORY.md is returned" returned "$TF" "it changes FACTORY.md, outside its lane: it defines the gate"
check "p1-land-rules: one that edits a listed gate file is returned: a path, a glob, a file it adds under one; a bare word in its design names no directory" returned "$TG" "it changes ci/added.yml, ci/build.yml, scripts/gate.sh, outside its lane: they define the gate"
check "p1-land-rules: a test-only branch is returned" returned "$TT" "it changes only tests, and is neither a .qa. task nor a bug stacked on another"
check "p1-land-rules: …a bug that depends on no other bug among them" returned "$TB" "it changes only tests"
check "p1-land-rules: a branch outside its lane is returned before any of its checks runs, and counts a fix attempt against the epic's limit" bash -c 'test "$1" = "0 0|1" && grep -q "^  returned  $2  .*\[fix_attempts 1 of 2\]" "$3"' _ "$(runs "$TW") $(runs "$TF")|$(meta_of "$TW" fix_attempts)" "$TW" "$WORK/land.out"
check "p1-land-rules: nothing of a returned batch reaches the epic branch" test "$(cat "$WORK/land.rc")|$(git -C "$EW" rev-parse HEAD)" = "1|$before"

echo "  branches the rules let through, and the profile a landing goes by"
TQ=$(bead "the qa suite"); bd update "$TQ" --add-label qa >/dev/null
DEEP=$(bd create "the deeper bug" -t bug --parent "$E" --silent); TS=$(bead "a stacked bug's reproduction" "" bug); bd dep add "$TS" "$DEEP" >/dev/null
TL=$(bead "its lane names the old test" "Lane: its own file, and test/old.sh.")
TR=$(bead "rewrites the Fast gate to pass itself" 'Lane: the Fast gate, in `FACTORY.md`.')
TC=$(bead "tightens the gate" "Lane: ./FACTORY.md, ci/ (the workflow).")
TX=$(bead "breaks the gate the task before it brought")
seed good "$TQ" "$TS"; seed bad "$TL" "$TR" "$TC" "$TX"
build "$TQ"; build "$TS"; build "$TL" 'echo "test -s FACTORY.md && test -d ci" > test/old.sh'
build "$TR" 'sed -e "s/| Fast gate | .* |/| Fast gate | \`true\` |/" -e "s/max_fix_attempts: 2/max_fix_attempts: 9/" FACTORY.md > f && mv f FACTORY.md && touch broken.flag'
build "$TC" 'sed "s/| Fast gate | \`test /&! -e slow.flag -a /" FACTORY.md > f && mv f FACTORY.md && echo "more: true" >> ci/build.yml'
build "$TX" 'touch slow.flag'
land "$TQ" "$TS" "$TL" "$TR" "$TC" "$TX"
check "p1-land-rules: …unless the task is qa" landed "$TQ" "accept, fast gate"
check "p1-land-rules: …or the bug is stacked on another bug" landed "$TS" "accept, fast gate"
check "p1-land-rules: a test its lane names may change" bash -c 'grep -q "test -d ci" "$1/test/old.sh"' _ "$EW"
check "p1-land-rules: a Fast gate the task's branch rewrote is not the one that runs, nor a limit it rewrote the one it is counted against" returned "$TR" "the fast gate fails on the rebased branch (test ! -e broken.flag .*\[fix_attempts 1 of 2\]"
check "p1-land-rules: a gate file its lane names, by path or by a directory above it, may change" bash -c 'grep -q "slow.flag" "$1/FACTORY.md" && grep -q "more: true" "$1/ci/build.yml"' _ "$EW"
check "p1-land-rules: the Fast gate is read from the epic branch as it stands before each merge: the next landing of the batch runs the one just landed" returned "$TX" "the fast gate fails on the rebased branch (test ! -e slow.flag"

echo "  the check record"
TH=$(bead "held at the Fast gate"); bd update "$TH" --add-label lr-final >/dev/null; seed bad "$TH"; build "$TH"
touch "$HOLD"; land "$TH"; first="$(cat "$WORK/land.rc")|$(runs "$TH")"; rm "$HOLD"; land "$TH"   # the same branch on the same epic branch: the same tree
check "p1-land-rules: a check the record holds a pass for on the rebased tree is not run again" bash -c 'test "$1" = "1|2|2" && grep -q "^  landed    $2  at .*(accept on record, red on record, fast gate)" "$3"' _ "$first|$(runs "$TH")" "$TH" "$WORK/land.out"
check "p1-land-rules: …and logs no run: the check_log has what ran, once" python3 -c 'import json, sys
log = sorted((e["kind"], e["result"]) for e in json.loads(sys.argv[1]) if e.get("task") == sys.argv[2])
assert log == [("accept", "pass"), ("fast", "fail"), ("fast", "pass"), ("red", "pass")], log' "$(meta_of "$E" check_log)" "$TH"
(cd "$EW" && koujou accept --label lr-final > "$WORK/acc.out" 2>&1; echo $? > "$WORK/acc.rc")
check "p1-land-rules: a landing writes the record: the final check does not run again the acceptance command of the task that landed last" test "$(cat "$WORK/acc.rc")|$(runs "$TH")" = "0|2"
TY=$(bead "landed with --fresh"); seed bad "$TY"; build "$TY"; touch "$HOLD"; land "$TY"; rm "$HOLD"; land --fresh "$TY"
check "p1-land-rules: --fresh runs every check whatever the record holds" bash -c 'test "$1" = 4 && grep -q "^  landed    $2  at .*(accept, red, fast gate)" "$3"' _ "$(runs "$TY")" "$TY" "$WORK/land.out"
finish
