#!/bin/bash
# p3-wave-fixes: what the wave's builders and first readers found. A wave's agents are counted as the session counted
# them (koujou spawned at take and at a hold, koujou reported at the report); a landed task is closed as the profile
# says; a hold carries what the reviewer's brief needs; koujou uninstall removes the workflow links.
# One small epic carries the command checks, each building on the state the one before left: run the file, not a check.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
WF="$TESTS_DIR/../workflows/koujou-wave.js"; RUN="$TESTS_DIR/lib/workflow.mjs"; CLI="$TESTS_DIR/../bin/koujou"

echo "  koujou uninstall, and the usage header"
HOME="$WORK/home" koujou link > "$WORK/link.out" 2>&1
linked=no; [[ -L "$WORK/home/.claude/workflows/koujou-wave.js" ]] && linked=yes
HOME="$WORK/home" koujou uninstall > "$WORK/uninstall.out" 2>&1
check "p3-wave-fixes: koujou uninstall leaves no link under .claude/workflows, where koujou link had made one" bash -c '
  test "$1" = yes && test -z "$(find "$2/.claude/workflows" -type l)" && grep -q "removed .*workflows/koujou-wave.js" "$3"' _ "$linked" "$WORK/home" "$WORK/uninstall.out"
sed -n '2,/^set -euo pipefail/p' "$CLI" > "$WORK/header"
check "p3-wave-fixes: the usage header names koujou land --fresh, the workflows koujou link links, and koujou panel vote and tally as the helper does" bash -c '
  grep -q "koujou land \[-C <epic worktree>\] \[--fresh\] <task-id>" "$1" && grep -q "koujou link .*workflows" "$1" &&
  grep -q "koujou panel open <task> --question <text> \[--choices retry,set-aside\] | vote <panel> --seat <n> --choice <choice> --reason <text> | tally <panel>" "$1"' _ "$WORK/header"

need_bd
R="$WORK/pf"; mkdir -p "$R" && cd "$R" && git init -q -b main && bd init --non-interactive --skip-agents --prefix pf >/dev/null 2>&1
git config user.name "koujou test" && git config user.email "test@koujou.invalid"
printf '## Limits\n\n- `max_parallel_builders`: 3\n' > FACTORY.md
git add -A && git commit -qm base
epic() { # epic <title>: an approved epic in progress, on its branch in this checkout; prints the id
  local e; e=$(bd create "$1" -t epic --silent) || return 1
  bd update "$e" -s in_progress --set-metadata plan_approved_at=2026-12-04T00:00:00Z >/dev/null
  git checkout -qb "factory/$e" && echo "$e"
}
task() { # task <epic> <title> [bd create flags]: a task whose test is `sh test/<id>.sh`, its file seeded wrong on the epic branch; prints the id
  local e="$1" title="$2" t; shift 2
  t=$(bd create "$title" -t task --parent "$e" -d d --acceptance "- x" --silent "$@") || return 1
  bd update "$t" --set-metadata accept="sh test/$t.sh" >/dev/null
  echo bad > "$t.txt" && git add -A && git commit -qm "seed $t" && echo "$t"
}
build() { # build <take answer file>: in the worktree take made, the task's file set right and its test, committed
  local w id; w=$(get "$1" task.worktree); id=$(get "$1" task.id)
  [[ -n $id && -d $w ]] || return 1   # no task was given: nothing is written anywhere else
  mkdir -p "$w/test" && echo good > "$w/$id.txt"
  printf 'grep -q good %s.txt && echo "%s passes" || { echo "%s fails its test"; exit 1; }\n' "$id" "$id" "$id" > "$w/test/$id.sh"
  git -C "$w" add -A && git -C "$w" commit -qm "build $id"
}
wave() { koujou wave "$@" 2>> "$WORK/err"; }
is() { # is <answer file> <json>: the file holds exactly that object
  python3 -c 'import json, sys; assert json.load(open(sys.argv[1])) == json.loads(sys.argv[2])' "$1" "$2"; }
get() { # get <answer file> <key.key>: that value of the answer, "" when it has none
  python3 -c 'import json, sys
d = json.load(open(sys.argv[1]))
for k in sys.argv[2].split("."): d = d[k]
print(d)' "$1" "$2" 2>/dev/null; }
field() { bd show "$1" --json | python3 -c 'import json,sys; print(json.load(sys.stdin)[0].get(sys.argv[1]) or "")' "$2"; }
has_label() { bd show "$1" --json | python3 -c 'import json,sys; sys.exit(sys.argv[1] not in (json.load(sys.stdin)[0].get("labels") or []))' "$2"; }
ended() { # ended <task> <role>: the outcomes of that role's finished agents on the task, in order, as its agent_log has them
  bd show "$1" --json | python3 -c 'import json, sys
log = json.loads((json.load(sys.stdin)[0].get("metadata") or {}).get("agent_log") or "[]")
print(" ".join(e["outcome"] for e in log if e["role"] == sys.argv[1]))' "$2"; }
status() { koujou status "$E" > "$WORK/$1" 2>&1; }   # status <name>: the run's screen, where its budget line and its live agents are
runs() { sed -n 's/.*within budget: \([0-9]*\) of .*/\1/p' "$WORK/$1"; }   # runs <name>: the agents the budget counted then
live() { grep -q "^  agent  $2 $3 " "$WORK/$1"; }   # live <name> <task> <role>: koujou status showed that agent live
export -f is has_label

E=$(epic "a wave whose agents are counted")
TA=$(task "$E" "a plain task"); TM=$(task "$E" "landed under a profile that keeps it open"); TH=$(task "$E" "gets a reviewer" -l review)
wave args "$E" > "$WORK/args"; W=$(get "$WORK/args" wave)

echo "  a wave's agents are counted"
status s0
wave take "$E" --wave "$W" > "$WORK/t1"
status s1
check "p3-wave-fixes: take counts the builder it gives a task to: one more agent in the run's budget, live in koujou status" bash -c '
  test "$1" = "$2" -a "$3" = 0 -a "$4" = 1' _ "$(get "$WORK/t1" task.id)" "$TA" "$(runs s0)" "$(runs s1)"
check "p3-wave-fixes: …and koujou status shows that builder live on the task" live s1 "$TA" builder
build "$WORK/t1"
wave report "$TA" --status done > "$WORK/r1"
status s2
check "p3-wave-fixes: after a take and a landed report the run's agent count has gone up by one and koujou status shows no live agent for the task" bash -c '
  is "$0/r1" "{\"landed\": true, \"closed\": true}" && test "$1" = 1 -a "$2" = done && ! grep -q "^  agent  $3 " "$0/s2"' "$WORK" "$(runs s2)" "$(ended "$TA" builder)" "$TA"

echo "  a hold carries what the reviewer's brief needs"
wave take "$E" --wave "$W" > "$WORK/t2"   # the second task: built further down, under another profile
wave take "$E" --wave "$W" > "$WORK/t3"
build "$WORK/t3"
wave report "$TH" --status done > "$WORK/h1"
status s3
check "p3-wave-fixes: a hold names the task's worktree, its branch and the base to diff against" bash -c '
  test "$1" = "$2" -a -d "$3" && is "$0/h1" "{\"hold\": \"review\", \"worktree\": \"$3\", \"branch\": \"factory-task/$2\", \"base\": \"factory/$4\"}"' "$WORK" \
  "$(get "$WORK/t3" task.id)" "$TH" "$(get "$WORK/t3" task.worktree)" "$E"
check "p3-wave-fixes: …and counts the reviewer it is held for, live in place of the builder that handed in" bash -c '
  test "$1" = 4 -a "$2" = done' _ "$(runs s3)" "$(ended "$TH" builder)"
check "p3-wave-fixes: …the reviewer live, the builder not" bash -c 'grep -q "^  agent  $1 reviewer " "$0/s3" && ! grep -q "^  agent  $1 builder " "$0/s3"' "$WORK" "$TH"
wave report "$TH" --verdict fail --note "misses the empty case" > "$WORK/v1"
wave take "$E" --wave "$W" > "$WORK/t4"
wave report "$TH" --status done > "$WORK/h2"
wave report "$TH" --status done > "$WORK/h3"
check "p3-wave-fixes: a hold after a failed verdict carries what that verdict said" bash -c '
  test "$1" = "$2" -a "$3" = "misses the empty case" -a "$4" = "misses the empty case" -a "$5" = "factory-task/$2"' _ \
  "$(get "$WORK/t4" task.id)" "$TH" "$(get "$WORK/h2" returned)" "$(get "$WORK/h3" failed)" "$(get "$WORK/h3" branch)"
wave report "$TH" --verdict pass > "$WORK/v2"
status s4
check "p3-wave-fixes: a verdict ends its reviewer: after a fail and a pass none is live on the task, and its log holds both" bash -c '
  is "$0/v2" "{\"landed\": true, \"closed\": true}" && test "$1" = "fail pass" && ! grep -q "^  agent  $2 " "$0/s4"' "$WORK" "$(ended "$TH" reviewer)" "$TH"

echo "  close as the profile says"
printf '\n## Git policy\n\n- Integration: pull request to base, opened by the factory\n- Merge: user\n' >> FACTORY.md
git add -A && git commit -qm "the user merges"
build "$WORK/t2"
wave report "$TM" --status done > "$WORK/m1"
check "p3-wave-fixes: under a profile that keeps issues open until the user merges, a landed task is labelled factory:awaiting-merge, not closed" bash -c '
  test "$1" = "$2" && is "$0/m1" "{\"landed\": true, \"closed\": false, \"awaiting_merge\": true}" && has_label "$2" factory:awaiting-merge &&
  test "$3" = in_progress -a "$(git show "HEAD:$2.txt")" = good' "$WORK" "$(get "$WORK/t2" task.id)" "$TM" "$(field "$TM" status)"
wave report "$TM" --status done > "$WORK/m2"
check "p3-wave-fixes: …and reported again it answers the same, and nothing lands twice" bash -c '
  cmp -s "$0/m1" "$0/m2" && test "$(git log --first-parent --merges --format=%s | grep -c "factory-task/$1")" = 1' "$WORK" "$TM"

echo "  the reviewer's brief, under the Node stand-in"
if ! command -v node >/dev/null 2>&1; then
  echo "    skip  p3-wave-fixes: under the Node stand-in the reviewer's brief holds the worktree, the branch, the base and what an earlier verdict said (node is not installed)"
  finish; exit
fi
export PLAY="$WORK/play"; mkdir -p "$PLAY"   # what directs the players (tests/lib/players/play.sh)
cat > "$PLAY/build.sh" <<'SH'
mkdir -p test && echo good > "$1.txt"
printf 'grep -q good %s.txt && echo "%s passes" || { echo "%s fails"; exit 1; }\n' "$1" "$1" "$1" > "test/$1.sh"
SH
git checkout -q main   # a profile that closes what lands
F=$(epic "a wave with a review"); H=$(task "$F" "failed once, then passed" -l review)
echo "misses the empty case" > "$PLAY/fail-$H"
timeout 900 node "$RUN" "$WF" --args "$(koujou wave args "$F" --slots 1)" > "$WORK/held.json" 2> "$WORK/held.err"; echo $? > "$WORK/held.rc"
check "p3-wave-fixes: under the Node stand-in the reviewer's brief holds the worktree, the branch, the base and what an earlier verdict said" python3 -c '
import json, re, sys
W, task, epic = sys.argv[1:]
assert open(f"{W}/held.rc").read().strip() == "0", open(f"{W}/held.err").read()
took = next(json.loads(l[5:]) for l in open(f"{W}/play/log") if l.startswith("take ") and "\"task\"" in l)
brief = open(f"{W}/play/brief-{task}").read()
for part in (took["task"]["worktree"], f"factory-task/{task}", f"git diff factory/{epic}...HEAD", "misses the empty case"):
    assert part in brief, (part, brief)
verdicts = [l for l in open(f"{W}/play/log") if l.startswith(f"verdict {task} ")]
assert len(verdicts) == 2 and "returned" in verdicts[0] and "\"landed\": true" in verdicts[1], verdicts' "$WORK" "$H" "$F"
finish
