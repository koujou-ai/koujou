#!/bin/bash
# p1-record: a check that passed on a tree is not run again on that tree. koujou gate and koujou accept --parent record
# a pass under $KOUJOU_STATE/<project>/checks/ and look there before they run. A builder's run and a dirty worktree use
# no record, an old one is ignored, --fresh skips it, and only Markdown after a gated tree runs the Fast gate.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
unset KOUJOU_ROLE   # a builder's gate runs this file with its role set, and a builder uses no record; each case sets its own
LIB="$TESTS_DIR/../bin"
export RAN="$WORK/ran" GATE_RC="$WORK/gate.rc"   # a line for each command that really ran; the status the gate exits with
: > "$RAN"
G="$WORK/proj"; mkdir -p "$G" && cd "$G" && git init -q -b main && git config user.name t && git config user.email t@t.invalid
bd init --non-interactive --skip-agents --prefix pr >/dev/null 2>&1
echo ignored.txt >> .git/info/exclude
printf 'echo gate >> "$RAN"\n[ -z "${GATE_EDITS:-}" ] || echo edited >> "$GATE_EDITS"\nexit "$(cat "$GATE_RC" 2>/dev/null || echo 0)"\n' > gate.sh
printf 'echo fast >> "$RAN"\n' > fast.sh
profile() { # profile <Gate cell> <Fast gate cell>: the project's FACTORY.md, written where the caller stands
  printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | %s |\n| Fast gate | %s |\n\n## Git policy\n- Base branch: `main`\n- Integration: hand over the branch\n' "$1" "$2" > FACTORY.md; }
profile '`bash gate.sh`' '`bash fast.sh`'
git add gate.sh fast.sh FACTORY.md && git commit -q -m init
# Two worktrees. The epic's, on its branch, where a run is logged on the epic and ship can run; and one on no branch,
# where a gate has no run to log to and so makes no call to the tracker: most checks need only the record.
E=$(bd create "an epic" -t epic --silent)
EW="$WORK/epic"; git worktree add -q -b "factory/$E" "$EW" main && cd "$EW" && echo code > code.txt && git add -A && git commit -q -m "epic work"
DW="$WORK/free"; N=0
# ran <command...>: run it in $IN (else the worktree on no branch; output in $WORK/out, status in $WORK/rc) and print
# what really ran meanwhile, as "<gates> <fasts>": the lines the gate and the Fast gate added to $RAN
ran() { local g f
  g=$(grep -c -x gate "$RAN"); f=$(grep -c -x fast "$RAN")
  (cd "${IN:-$DW}" && "$@" > "$WORK/out" 2>&1; echo $? > "$WORK/rc")
  echo "$(( $(grep -c -x gate "$RAN") - g )) $(( $(grep -c -x fast "$RAN") - f ))"; }
commit() { # commit <file>...: a commit, where ran runs, that changes each file as no commit before it did (a tree of its own)
  N=$((N + 1)); (cd "${IN:-$DW}" && for f in "$@"; do mkdir -p "$(dirname "$f")" && echo "change $N" >> "$f"; done && git add -A && git commit -q -m "change $N: $*"); }
tree() { git -C "$1" rev-parse "HEAD^{tree}"; }
# log <python condition on e>: how many of the epic's check_log entries meet it
log() { PYTHONPATH="$LIB" python3 -c 'import json, sys, koujou_lib as l
got = json.loads(l.meta(l.bd("show", sys.argv[1])[0]).get("check_log") or "[]")
print(sum(1 for e in got if eval(sys.argv[2])))' "$E" "$1"; }
records() { ls "$KOUJOU_STATE"/*/checks 2>/dev/null | wc -l | tr -d ' '; }
# aged <hours>: every record of the project, as if written check_record_hours + <hours> ago (less, for a negative <hours>)
aged() { python3 - "$KOUJOU_STATE" "$LIB/contract.json" "$1" <<'PY'
import json, os, pathlib, sys
from datetime import datetime, timedelta, timezone
then = datetime.now(timezone.utc) - timedelta(hours=json.load(open(sys.argv[2]))["check_record_hours"] + float(sys.argv[3]))
for f in pathlib.Path(sys.argv[1]).glob("*/checks/*"):
    d = json.loads(f.read_text())
    d["at"] = then.strftime("%Y-%m-%dT%H:%M:%SZ")
    f.write_text(json.dumps(d))
    os.utime(f, (then.timestamp(), then.timestamp()))
PY
}

echo "  koujou gate and koujou ship, on the epic branch"
first=$(IN="$EW" ran koujou gate); again=$(IN="$EW" ran koujou gate)
check "p1-record: a gate that passed is not run again on the same tree, and says so" bash -c '[ "$0" = "1 0|0 0|0" ] && grep -q "bash gate.sh. passed on this tree at .*: not run again" "$1"' "$first|$again|$(cat "$WORK/rc")" "$WORK/out"
check "p1-record: the pass is recorded in the project's checks directory under KOUJOU_STATE, with its command and tree" env PYTHONPATH="$LIB" python3 -c 'import json, os, sys, koujou_lib as l
found = list((l.project_state() / "checks").iterdir())
assert len(found) == 1 and str(found[0]).startswith(os.environ["KOUJOU_STATE"] + "/"), found
d = json.loads(found[0].read_text())
assert (d["kind"], d["command"], d["tree"]) == ("gate", "bash gate.sh", sys.argv[1]) and l.ts(d["at"]), d' "$(tree "$EW")"
check "p1-record: a gate the record spares logs no run" test "$(log 'e["kind"] == "gate"')" = 1
git -C "$G" worktree add -q --detach "$DW" "factory/$E"; other=$(ran koujou gate)
check "p1-record: the record is the project's: another worktree on the same tree is not gated" test "$other" = "0 0"
shipped=$(IN="$EW" ran koujou ship)
check "p1-record: ship does not gate a recorded tree" bash -c '[ "$0" = "0 0|0" ] && grep -q "handed over" "$1"' "$shipped|$(cat "$WORK/rc")" "$WORK/out"
IN="$EW" commit code.txt; moved=$(IN="$EW" ran koujou ship); again=$(IN="$EW" ran koujou ship)
check "p1-record: …and gates a tree that has no record, once" test "$moved|$again" = "1 0|0 0"
IN="$EW" commit notes.md; s=$(IN="$EW" ran koujou ship)
check "p1-record: ship after a Markdown-only commit runs the Fast gate, not the gate, and logs it as fast" test "$s|$(cat "$WORK/rc")|$(log "e[\"kind\"] == \"fast\" and e[\"who\"] == \"ship\" and e[\"tree\"] == \"$(tree "$EW")\"")" = "0 1|0|1"

echo "  what a run reads and writes"
f=$(ran koujou gate --fresh); frc=$(cat "$WORK/rc"); s=$(ran koujou gate)
check "p1-record: --fresh runs the gate whatever the record holds" test "$f|$frc|$s" = "1 0|0|0 0"
: > "$WORK/afile"; u=$(ran env KOUJOU_STATE="$WORK/afile/state" koujou gate); urc=$(cat "$WORK/rc"); s=$(ran koujou gate)
check "p1-record: a state directory that cannot be written does not stop the gate" test "$u|$urc|$s" = "1 0|0|0 0"
b=$(ran env KOUJOU_ROLE=builder koujou gate); s=$(ran koujou gate)
check "p1-record: a builder's run reads none" test "$b|$s" = "1 0|0 0"
echo scratch > "$DW/untracked.txt"; d=$(ran koujou gate); rm "$DW/untracked.txt"; c=$(ran koujou gate)
check "p1-record: a dirty worktree reads none: an untracked file" test "$d|$c" = "1 0|0 0"
git -C "$DW" config status.showUntrackedFiles no; echo scratch > "$DW/untracked.txt"; d=$(ran koujou gate)
rm "$DW/untracked.txt"; git -C "$DW" config --unset status.showUntrackedFiles; c=$(ran koujou gate)
check "p1-record: …also where git is set to show no untracked files" test "$d|$c" = "1 0|0 0"
echo edit >> "$DW/code.txt"; d=$(ran koujou gate); git -C "$DW" checkout -q -- code.txt; c=$(ran koujou gate)
check "p1-record: …or a tracked file changed and not committed" test "$d|$c" = "1 0|0 0"
echo scratch > "$DW/ignored.txt"; i=$(ran koujou gate); rm "$DW/ignored.txt"
check "p1-record: an ignored file does not make a worktree dirty" test "$i" = "0 0"
commit code.txt; echo 3 > "$GATE_RC"; r=$(ran koujou gate); rrc=$(cat "$WORK/rc"); rm "$GATE_RC"; p=$(ran koujou gate); p2=$(ran koujou gate)
check "p1-record: only a pass is recorded: a red gate runs again" test "$r|$rrc|$p|$p2" = "1 0|3|1 0|0 0"
commit code.txt; f=$(ran koujou gate --fast); f2=$(ran koujou gate --fast); g=$(ran koujou gate)
check "p1-record: gate --fast keeps the Fast gate's own record, which spares no gate" test "$f|$f2|$g" = "0 1|0 0|1 0"
commit code.txt; b=$(ran env KOUJOU_ROLE=builder koujou gate); s=$(ran koujou gate); s2=$(ran koujou gate)
check "p1-record: a builder's run writes none" test "$b|$s|$s2" = "1 0|1 0|0 0"
commit code.txt; echo scratch > "$DW/untracked.txt"; d=$(ran koujou gate); rm "$DW/untracked.txt"; c=$(ran koujou gate); c2=$(ran koujou gate)
check "p1-record: a dirty worktree writes none" test "$d|$c|$c2" = "1 0|1 0|0 0"
commit code.txt; d=$(ran env GATE_EDITS=code.txt koujou gate); git -C "$DW" checkout -q -- code.txt; c=$(ran koujou gate); c2=$(ran koujou gate)
check "p1-record: a gate that leaves the worktree changed writes none" test "$d|$c|$c2" = "1 0|1 0|0 0"

echo "  only Markdown since the gate"
commit notes.md; m=$(ran koujou gate); cp "$WORK/out" "$WORK/md.out"; m2=$(ran koujou gate)
check "p1-record: a Markdown-only commit after the gate runs the Fast gate" bash -c '[ "$0" = "0 1" ] && grep -q "only Markdown has changed since the gate passed (.*): the Fast gate runs in its place" "$1"' "$m" "$WORK/md.out"
check "p1-record: …which, once passed on that tree, is not run again" test "$m2" = "0 0"
commit docs/more.MD other.markdown; commit notes.md; m=$(ran koujou gate)
check "p1-record: …and so do several in a row, whatever the case of the extension" test "$m" = "0 1"
commit notes.md code.txt; c=$(ran koujou gate); c2=$(ran koujou gate)
check "p1-record: a commit that changes Markdown and code runs the gate" test "$c|$c2" = "1 0|0 0"
(cd "$DW" && git mv code.txt code.md && git commit -q -m "a file renamed to Markdown"); c=$(ran koujou gate); c2=$(ran koujou gate)
check "p1-record: a file renamed to a Markdown name is not a Markdown-only commit" test "$c|$c2" = "1 0|0 0"
commit code.txt; commit notes.md; c=$(ran koujou gate); c2=$(ran koujou gate)
check "p1-record: Markdown over a commit the gate never passed on runs the gate" test "$c|$c2" = "1 0|0 0"
(cd "$DW" && profile '`bash gate.sh`' none && git commit -q -am "no Fast gate"); n=$(ran koujou gate); n2=$(ran koujou gate)
check "p1-record: with no Fast gate in the profile a Markdown-only commit runs the gate" test "$n|$n2" = "1 0|0 0"
(cd "$DW" && profile '`bash gate.sh again`' '`bash fast.sh`' && git commit -q -am "another gate command"); g=$(ran koujou gate); g2=$(ran koujou gate)
check "p1-record: a record is for the command that passed: a changed Gate row runs the gate" test "$g|$g2" = "1 0|0 0"

echo "  a record's age"
aged -1; young=$(ran koujou gate); before=$(records); aged 1; old=$(ran koujou gate); s=$(ran koujou gate)
check "p1-record: an old record is ignored" test "$old|$s" = "1 0|0 0"
check "p1-record: …and one younger than check_record_hours is not" test "$young" = "0 0"
check "p1-record: records past check_record_hours are removed when one is written" test "$before" -gt 1 -a "$(records)" = 1

echo "  koujou accept"
acc() { grep -cxF "$1" "$RAN"; }   # acc <id or word>: how many times a command wrote it to $RAN
accept() { (cd "$EW" && koujou accept "$@" > "$WORK/acc.out" 2>&1; echo $? > "$WORK/acc.rc"); }
passes() { echo "echo $1: ok; echo $1 >> $RAN"; }   # passes <id>: a command that passes, names a test with the id and notes that it ran
task() { # task <title>: a task under the epic whose acceptance command passes; prints its id
  local t; t=$(bd create "$1" -t task --parent "$E" --silent) || return 1
  bd update "$t" --set-metadata "accept=$(passes "$t")" >/dev/null && echo "$t"; }
A=$(task "landed first"); accept --parent "$E"; rc1=$(cat "$WORK/acc.rc"); B=$(task "landed since"); accept --parent "$E"
check "p1-record: accept --parent runs only what the tip has no record for" test "$rc1$(cat "$WORK/acc.rc")|$(acc "$A") $(acc "$B")" = "00|1 1"
check "p1-record: …lists the rest as passed, on record, and logs only what ran" bash -c 'grep -q "^  pass  $1  on record for this tree since " "$0" &&
  grep -q "^  1 passed, 0 failed, 0 without an acceptance command, 1 on record for this tree and not run again$" "$0" && [ "$2" = 2 ]' "$WORK/acc.out" "$A" "$(log 'e["kind"] == "accept"')"
# The rest needs no run to log to: tasks of passes that have no run record, each made with its id and command in one call.
of_pass() { # of_pass <n> <id> <command>: a task of pass <n> with that id and acceptance command
  bd create "task $2" -t task -l "factory:pass-$1" --id "$2" --metadata "{\"accept\": \"$3\"}" --silent >/dev/null; }
of_pass 7 pr-p1 "$(passes pr-p1)"; of_pass 7 pr-p2 "echo pr-p2: no; echo pr-p2 >> $RAN; exit 1"
accept --label factory:pass-7; rc1=$(cat "$WORK/acc.rc"); accept --label factory:pass-7
check "p1-record: a failed acceptance command is not recorded: it runs again" test "$rc1$(cat "$WORK/acc.rc")|$(acc pr-p1) $(acc pr-p2)" = "11|1 2"
bd update pr-p2 --set-metadata "accept=$(passes pr-p2)" >/dev/null; accept --label factory:pass-7 --fresh
check "p1-record: accept --fresh runs every command" test "$(cat "$WORK/acc.rc")|$(acc pr-p1) $(acc pr-p2)" = "0|2 3"
of_pass 9 pr-p3 "$(passes pr-p3)"; accept pr-p3; accept pr-p1; accept --label factory:pass-9
check "p1-record: accept <task>, the form a builder runs, neither reads nor writes a record" test "$(acc pr-p3) $(acc pr-p1)" = "2 3"
of_pass 9 pr-p4 "$(passes pr-p4)"; echo scratch > "$EW/untracked.txt"; accept --label factory:pass-9; rm "$EW/untracked.txt"; accept --label factory:pass-9
check "p1-record: accept in a dirty worktree reads no record and writes none" test "$(acc pr-p3) $(acc pr-p4)" = "3 2"
of_pass 8 pr-s1 "echo pr-s1: ok; echo shared >> $RAN"; of_pass 8 pr-s2 "echo pr-s1: ok; echo shared >> $RAN"
accept --label factory:pass-8; accept --label factory:pass-8
check "p1-record: a task is not spared by another task's pass of the same command" bash -c '[ "$0" = "1|3" ] && grep -q "^  FAIL  pr-s2 " "$1" && grep -q "^  pass  pr-s1  on record" "$1"' "$(cat "$WORK/acc.rc")|$(acc shared)" "$WORK/acc.out"
of_pass 6 pr-p5 "$(passes pr-p5)"
PYTHONPATH="$LIB" python3 -c 'import os, sys, koujou_lib as l
task, cmd, epic, other = sys.argv[1:]
tree = l.record_tree(epic)
assert tree and tree == l.tree_of(epic) and l.record_tree(other) == l.tree_of(other) != tree, "a clean worktree, by its path"
assert l.passed_at("accept", cmd, tree, task) is None, "on record before it passed"
assert l.record_pass("accept", cmd, tree, task) and l.passed_at("accept", cmd, tree, task), "not recorded"
assert l.passed_at("accept", cmd, tree) is None and l.passed_at("red", cmd, tree, task) is None, "a pass belongs to one kind and one task"
os.environ["KOUJOU_ROLE"] = "builder"
assert l.record_tree(epic) is None, "a builder"' pr-p5 "$(passes pr-p5)" "$EW" "$DW" > "$WORK/lib.out" 2>&1; librc=$?
check "p1-record: koujou_lib records a pass for a task on the tip's tree, as koujou land will, and answers for it" test "$librc" = 0
accept --label factory:pass-6
check "p1-record: …and accept does not run that task again" test "$(cat "$WORK/acc.rc")|$(acc pr-p5)" = "0|0"
finish
