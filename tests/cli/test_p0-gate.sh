#!/bin/bash
# p0-gate: koujou gate runs the profile's gate (or its Fast gate), shows its output, exits with its status and logs the
# run on the run's check_log with who ran it; koujou ship runs its gate through it; accept --parent logs each command.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
LIB="$TESTS_DIR/../bin"
export GATE_LOG="$WORK/gate.log" GATE_RC="$WORK/gate.rc"   # what the gate saw (KOUJOU_ROLE), and the status it exits with
G="$WORK/proj"; mkdir -p "$G" && cd "$G" && git init -q -b main && git config user.name t && git config user.email t@t.invalid
bd init --non-interactive --skip-agents --prefix pg >/dev/null 2>&1
printf 'echo "the gate says hello"\necho "gate ${KOUJOU_ROLE-unset}" >> "$GATE_LOG"\nexit "$(cat "$GATE_RC" 2>/dev/null || echo 0)"\n' > gate.sh
printf 'echo "fast ${KOUJOU_ROLE-unset}" >> "$GATE_LOG"\n' > fast.sh
printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | `bash gate.sh` (everything) |\n| Fast gate | `bash fast.sh` |\n\n## Git policy\n- Base branch: `main`\n- Integration: hand over the branch\n' > FACTORY.md
git add gate.sh fast.sh FACTORY.md && git commit -q -m init
E=$(bd create "an epic" -t epic --silent); T=$(bd create "a task" -t task --parent "$E" --silent)
T2=$(bd create "a failing task" -t task --parent "$E" --silent)
bd update "$T" --set-metadata "accept=echo $T: ok" >/dev/null; bd update "$T2" --set-metadata "accept=echo $T2: nope; exit 1" >/dev/null
E2=$(bd create "an epic shipped by pull request" -t epic --silent); E3=$(bd create "a Markdown-only epic" -t epic --silent)
RUN=$(bd create "pass 1 run record" -t task -l factory:run -l factory:pass-1 --silent)
P=$(bd create "a pass task" -t task -l factory:pass-1 --silent); bd update "$P" --set-metadata "accept=echo $P: ok" >/dev/null
wt() { # wt <branch> <dir> <from> <text> <file>: a worktree of a new branch, with one commit that writes <file>
  git worktree add -q -b "$1" "$WORK/$2" "$3" && (cd "$WORK/$2" && echo "$4" > "$5" && git add -A && git commit -q -m "$2 work"); }
wt "factory/$E" epic main code code.txt
wt "factory-task/$T" task "factory/$E" more more.txt
wt "factory/$E3" docs main notes notes.md
git worktree add -q -b "factory/$E2" "$WORK/pr" main && (cd "$WORK/pr" && grep -v Integration FACTORY.md > F && mv F FACTORY.md &&
  echo '- Merge: user' >> FACTORY.md && echo c > code2.txt && git add -A && git commit -q -m "pr work")
# log <bead> <python condition on e>: how many of the bead's check_log entries meet it
log() { PYTHONPATH="$LIB" python3 -c 'import json, sys, koujou_lib as l
got = json.loads(l.meta(l.bd("show", sys.argv[1])[0]).get("check_log") or "[]")
print(sum(1 for e in got if eval(sys.argv[2])))' "$1" "$2"; }
tree() { git -C "$1" rev-parse "HEAD^{tree}"; }
export LIB; export -f log tree

echo "  koujou gate"
(cd "$WORK/task" && env KOUJOU_ROLE=builder koujou gate > "$WORK/b.out" 2>&1; echo $? > "$WORK/b.rc")
check "p0-gate: the gate's output is shown and its status is the gate's" bash -c 'grep -qx "the gate says hello" "$0/b.out" && [ "$(cat "$0/b.rc")" = 0 ]' "$WORK"
check "p0-gate: a builder's run is on the epic with who builder, the task and the tree" bash -c '[ "$(log "$0" "e[\"who\"] == \"builder\" and e[\"kind\"] == \"gate\" and e[\"result\"] == \"pass\" and e[\"task\"] == \"$1\" and e[\"tree\"] == \"$(tree "$2/task")\" and isinstance(e[\"seconds\"], (int, float))")" = 1 ]' "$E" "$T" "$WORK"
(cd "$WORK/epic" && env -u KOUJOU_ROLE koujou gate >/dev/null 2>&1)
check "p0-gate: the final check's run is on the epic with who session and no task" bash -c '[ "$(log "$0" "e[\"who\"] == \"session\" and e[\"kind\"] == \"gate\" and \"task\" not in e and e[\"tree\"] == \"$(tree "$1/epic")\"")" = 1 ]' "$E" "$WORK"
(cd "$WORK/epic" && KOUJOU_ROLE=builder koujou gate --who retro >/dev/null 2>&1)
check "p0-gate: --who comes before KOUJOU_ROLE" bash -c '[ "$(log "$0" "e[\"who\"] == \"retro\"")" = 1 ]' "$E"
echo 3 > "$GATE_RC"; (cd "$WORK/task" && env KOUJOU_ROLE=builder koujou gate >/dev/null 2>&1; echo $? > "$WORK/red.rc"); rm -f "$GATE_RC"
check "p0-gate: a red gate exits with its status and is logged as fail" bash -c '[ "$(cat "$0/red.rc")" = 3 ] && [ "$(log "$1" "e[\"result\"] == \"fail\" and e[\"who\"] == \"builder\"")" = 1 ]' "$WORK" "$E"
(cd "$WORK/epic" && koujou gate --fast >/dev/null 2>&1)
check "p0-gate: --fast runs the Fast gate row and logs kind fast" bash -c 'tail -1 "$0" | grep -qx "fast unset" && [ "$(log "$1" "e[\"kind\"] == \"fast\"")" = 1 ]' "$GATE_LOG" "$E"
before=$(log "$E" True)
echo 3 > "$GATE_RC"
check "p0-gate: with no run to log to, the gate still runs and exits the same" bash -c '(koujou gate; [ $? = 3 ]) && rm "$0" && koujou gate && [ "$(log "$1" True)" = "$2" ]' "$GATE_RC" "$E" "$before"
rm -f "$GATE_RC"; N="$WORK/notracked"; mkdir -p "$N" && cp FACTORY.md gate.sh "$N/" && (cd "$N" && git init -q -b work)
check "p0-gate: …and with no tracker at all" bash -c 'cd "$0" && echo 4 > "$1" && (env -u BEADS_DIR koujou gate; [ $? = 4 ]) && rm "$1" && env -u BEADS_DIR koujou gate' "$N" "$GATE_RC"
check "p0-gate: bad use, or a profile with no such row, exits 2 and says why" bash -c 'o=$(koujou gate --bogus 2>&1); [ $? = 2 ] && echo "$o" | grep -q "usage: koujou gate" &&
  o=$(cd "$0" && grep -v "Fast gate" FACTORY.md > F && mv F FACTORY.md && koujou gate --fast 2>&1); [ $? = 2 ] && echo "$o" | grep -q "no Fast gate command"' "$N"

echo "  koujou ship"
# The gate has passed on the epic's tree by now, and ship does not gate a tree the check record holds (p1-record): a
# ship that is to run the gate gets a tree of its own first.
moved() { (cd "$WORK/epic" && echo "$1" >> code.txt && git commit -q -am "$1"); }
moved "more work"; : > "$GATE_LOG"
(cd "$WORK/epic" && env -u KOUJOU_ROLE koujou ship > "$WORK/ship.out" 2>&1; echo $? > "$WORK/ship.rc")
check "p0-gate: ship's run is on the epic with who ship, and the gate saw no KOUJOU_ROLE" bash -c '[ "$(cat "$0/ship.rc")" = 0 ] && grep -q "handed over" "$0/ship.out" &&
  [ "$(log "$1" "e[\"who\"] == \"ship\" and e[\"kind\"] == \"gate\" and e[\"tree\"] == \"$(tree "$0/epic")\"")" = 1 ] && [ "$(cat "$2")" = "gate unset" ]' "$WORK" "$E" "$GATE_LOG"
: > "$GATE_LOG"; (cd "$WORK/epic" && KOUJOU_ROLE=builder koujou ship >/dev/null 2>&1)
check "p0-gate: ship leaves KOUJOU_ROLE as it found it, and still logs who ship" bash -c '[ "$(cat "$0")" = "gate builder" ] && [ "$(log "$1" "e[\"who\"] == \"ship\"")" = 2 ]' "$GATE_LOG" "$E"
: > "$GATE_LOG"; (cd "$WORK/docs" && koujou ship > "$WORK/fast.out" 2>&1)
check "p0-gate: ship's Fast gate for a Markdown-only diff is logged as fast" bash -c 'grep -q "the fast gate" "$0/fast.out" && [ "$(cat "$1")" = "fast unset" ] && [ "$(log "$2" "e[\"who\"] == \"ship\" and e[\"kind\"] == \"fast\"")" = 1 ]' "$WORK" "$GATE_LOG" "$E3"
moved "and more"; echo 3 > "$GATE_RC"; (cd "$WORK/epic" && koujou ship > "$WORK/shipred.out" 2>&1; echo $? > "$WORK/shipred.rc"); rm -f "$GATE_RC"
check "p0-gate: a red gate stops ship as before and is logged as fail" bash -c '[ "$(cat "$0/shipred.rc")" = 1 ] && grep -q "the gate is red: not merged" "$0/shipred.out" && [ "$(log "$1" "e[\"who\"] == \"ship\" and e[\"result\"] == \"fail\"")" = 1 ]' "$WORK" "$E"
git init -q --bare "$WORK/origin.git" && git remote add origin "$WORK/origin.git" && git push -q origin main
mkdir -p "$WORK/ghbin"; printf '#!/bin/bash\necho "$*" >> "%s/gh.log"\n[ "$1 $2" = "pr create" ] && echo https://example.test/pr/9\nexit 0\n' "$WORK" > "$WORK/ghbin/gh"; chmod +x "$WORK/ghbin/gh"
(cd "$WORK/pr" && PATH="$WORK/ghbin:$PATH" koujou ship > "$WORK/pr.out" 2>&1; echo $? > "$WORK/pr.rc")
check "p0-gate: ship's gate before a pull request is on the epic with who ship" bash -c '[ "$(cat "$0/pr.rc")" = 0 ] && grep -q "pull request: https://example.test/pr/9" "$0/pr.out" &&
  [ "$(log "$1" "e[\"who\"] == \"ship\" and e[\"kind\"] == \"gate\" and e[\"result\"] == \"pass\"")" = 1 ]' "$WORK" "$E2"

echo "  koujou accept"
koujou accept "$T" >/dev/null 2>&1; koujou accept --parent "$E" >/dev/null 2>&1
check "p0-gate: accept --parent logs one entry a task, pass or fail, on the epic (accept <task> logs none)" bash -c '[ "$(log "$0" "e[\"kind\"] == \"accept\"")" = 2 ] &&
  [ "$(log "$0" "e[\"kind\"] == \"accept\" and e[\"task\"] == \"$1\" and e[\"result\"] == \"pass\" and e[\"who\"] == \"session\" and e[\"tree\"] == \"$(tree .)\"")" = 1 ] &&
  [ "$(log "$0" "e[\"kind\"] == \"accept\" and e[\"task\"] == \"$2\" and e[\"result\"] == \"fail\"")" = 1 ]' "$E" "$T" "$T2"
KOUJOU_ROLE=retro koujou accept --label factory:pass-1 >/dev/null 2>&1
check "p0-gate: accept --label logs on the pass's run record, with who from KOUJOU_ROLE" bash -c '[ "$(log "$0" "e[\"kind\"] == \"accept\" and e[\"task\"] == \"$1\" and e[\"who\"] == \"retro\"")" = 1 ]' "$RUN" "$P"

echo "  the builder"
check "p0-gate: the builder's steps 6 and 8 run the gate as a builder" bash -c '[ "$(grep -c "env KOUJOU_ROLE=builder koujou gate" "$0")" = 2 ]' "$TESTS_DIR/../agents/factory-builder.md"
finish
