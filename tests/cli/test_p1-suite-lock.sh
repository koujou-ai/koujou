#!/bin/bash
# p1-suite-lock: koujou gate runs the profile's gate under the suite lock ($KOUJOU_STATE/suite.lock, whose text names
# its holder). A gate that finds it held waits its turn with a waiter file and records the wait; a run that yields
# (--yield, KOUJOU_ROLE=retro, the gate koujou ship runs under it) gives way to a waiter and starts again; a gate past
# gate_timeout_minutes is killed and frees the lock, and a gate told to stop ends its command first; a builder's own
# run takes the Task check row, without the lock.
# No check waits a fixed time: a gate's command holds until the test lets it go, each wait is for a line or a file, and
# its limit only stops a hang.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
unset KOUJOU_ROLE   # a builder's gate, or the retro's, runs this file with its role set; each case here sets its own
export KOUJOU_GATE_POLL_SECONDS=0.2 WORK
LIB="$TESTS_DIR/../bin"; EP="$WORK/epic"; TK="$WORK/task"
G="$WORK/proj"; mkdir -p "$G" && cd "$G" && git init -q -b main && git config user.name t && git config user.email t@t.invalid
bd init --non-interactive --skip-agents --prefix sl >/dev/null 2>&1
# What the Gate row runs, as gate $NAME: it notes its own process, the lock's text, the waiters and the processes above
# it, and whether $PEER's command still runs; says it started; holds until $HOLD exists, so the test decides when a gate
# ends (the 900 s, and the test's directory going, only end a command a broken gate left behind); leaves $DONE; says it
# ended.
cat > gate.sh <<'SH'
echo "$$" > "$WORK/$NAME.pid"
cat "$KOUJOU_STATE/suite.lock" > "$WORK/$NAME.lock" 2>/dev/null
ls "$KOUJOU_STATE/suite.waiters" > "$WORK/$NAME.waiters" 2>/dev/null
{ echo "$PPID"; ps -o ppid= -p "$PPID" | tr -d ' '; } > "$WORK/$NAME.above"
if [ -n "$PEER" ] && [ -s "$WORK/$PEER.pid" ]; then   # a process that has ended and waits to be reaped (Z) runs no more
  case "$(ps -o stat= -p "$(cat "$WORK/$PEER.pid")" 2>/dev/null)" in ""|Z*) echo gone;; *) echo running;; esac > "$WORK/$NAME.peer"
fi
echo "start $NAME" >> "$EV"
while [ -n "$HOLD" ] && [ ! -e "$HOLD" ] && [ -d "$WORK" ] && [ $SECONDS -lt 900 ]; do sleep 0.1; done
[ -n "$DONE" ] && touch "$DONE"
echo "end $NAME" >> "$EV"
SH
printf 'echo "task $NAME" >> "$EV"\n' > task.sh; printf 'echo "fast $NAME" >> "$EV"\n' > fast.sh
profile() { # profile <dir> <line>...: a FACTORY.md there whose Commands table holds these rows; lines after an empty one follow the table
  local d="$1"; shift
  { printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n'; printf '%s\n' "$@"; printf '\n## Git policy\n- Base branch: `main`\n- Integration: hand over the branch\n'; } > "$d/FACTORY.md"
}
profile . '| Gate | `bash gate.sh` |' '| Fast gate | `bash fast.sh` |'
git add gate.sh task.sh fast.sh FACTORY.md && git commit -q -m init
E=$(bd create "an epic" -t epic --silent); T=$(bd create "a task" -t task --parent "$E" --silent)
git worktree add -q -b "factory/$E" "$EP" main; git worktree add -q -b "factory-task/$T" "$TK" main
# Every gate here must run, whatever passed on its tree before: a worktree with an untracked file reads and writes no
# check record (the record spares a gate on a tree the gate already passed on).
: > "$EP/untracked"; : > "$TK/untracked"

bg() { # bg <name> <dir> <command...>: the command in the background, in <dir>, as gate <name>; its output in $WORK/<name>.out, its status in <name>.rc
  local n="$1" d="$2"; shift 2
  ( cd "$d" && NAME="$n" timeout 900 "$@" > "$WORK/$n.out" 2>&1; echo $? > "$WORK/$n.rc" ) &
}
stop_all() { local p; for p in $(jobs -p); do pkill -TERM -P "$p" 2>/dev/null; kill "$p" 2>/dev/null; done; wait 2>/dev/null; }
trap 'stop_all; rm -rf "$WORK"' EXIT   # a wait that gave up leaves no gate running
until_() { local end=$((SECONDS + 300)); while [ $SECONDS -lt $end ]; do eval "$1" && return 0; sleep 0.1; done; return 1; }   # polls the condition; the 300 s only stop a hang
began() { grep -qx "start $1" "$EV" 2>/dev/null; }                    # the gate's command runs
ended() { [ -e "$WORK/$1.rc" ]; }                                     # the gate is over
queued() { grep -q "holds it" "$WORK/$1.out" 2>/dev/null; }           # the gate says it waits for the lock
order() { grep -E " ($1|$2)\$" "$EV" | tr '\n' ' '; }                 # what two gates' commands did, in the order it happened
gives_way() { # gives_way <y> <n> <the yielding command...>: start it; once its command runs, queue gate <n> behind it; wait for both.
  # The yielding run's command ends only when the queued gate's has run, so the two end only if the run gave way.
  local y="$1" n="$2"; shift 2
  bg "$y" "$EP" env HOLD="$WORK/$n.done" "$@"
  until_ "began $y || ended $y"
  bg "$n" "$EP" env PEER="$y" DONE="$WORK/$n.done" koujou gate --who "$n"
  until_ "ended $y && ended $n" || stop_all
}
snap() { (cd "$G" && bd show "$E" --json --readonly) > "$WORK/epic.json" 2>/dev/null; }   # the epic as it is now: one read for the checks that follow
# logged <key> <python condition on e>: how many entries of the epic's list (check_log, waits) met it at the last snap
logged() { PYTHONPATH="$LIB" python3 -c 'import json, sys, koujou_lib as l
got = json.loads(l.meta(json.load(open(sys.argv[1]))[0]).get(sys.argv[2]) or "[]")
print(sum(1 for e in got if eval(sys.argv[3])))' "$WORK/epic.json" "$1" "$2"; }
lockpid() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["pid"])' "$WORK/$1.lock"; }   # the gate the lock named while <name>'s command ran
export LIB; export -f logged order lockpid

echo "  the suite lock"
cd "$G"; EV="$WORK/ev.lock"; export EV; : > "$EV"; snap; w=$(logged waits True)
bg A "$EP" env HOLD="$WORK/A.go" koujou gate --who A
until_ 'began A || ended A'
bg B "$EP" koujou gate --who B
until_ 'queued B || ended B'   # B says who holds the lock: what is true while it waits is kept, then A is let go
cp "$WORK/B.out" "$WORK/B.queued"; cp "$EV" "$WORK/ev.queued"; ls "$KOUJOU_STATE/suite.waiters" > "$WORK/waiters.queued" 2>/dev/null
touch "$WORK/A.go"; until_ 'ended A && ended B' || stop_all; snap
check "p1-suite-lock: the suite lock names the gate that holds it, and nobody once it is free" python3 -c 'import json, sys
h, above = json.load(open(sys.argv[1] + "/A.lock")), open(sys.argv[1] + "/A.above").read().split()
assert str(h["pid"]) in above and h["who"] == "A" and h["dir"] == sys.argv[2] and h["since"].endswith("Z"), (h, above)
assert open(sys.argv[3]).read() == "", "a free lock still names a holder"' "$WORK" "$(cd "$EP" && pwd -P)" "$KOUJOU_STATE/suite.lock"
check "p1-suite-lock: a second gate waits and names the holder" bash -c '
  grep -q "waiting for the suite lock: pid $(lockpid A) (A, in $1, since .*) holds it" "$0/B.queued" && [ "$(cat "$0/ev.queued")" = "start A" ] &&
  [ "$(order A B)" = "start A end A start B end B " ] && [ "$(cat "$0/A.rc")$(cat "$0/B.rc")" = 00 ]' "$WORK" "$(cd "$EP" && pwd -P)"
check "p1-suite-lock: a gate that finds the lock held writes a waiter file, gone once it has the lock" bash -c '
  [ -s "$0/waiters.queued" ] && [ "$(cat "$0/waiters.queued")" = "$(lockpid B)" ] && [ ! -s "$0/B.waiters" ] && [ -z "$(ls "$1/suite.waiters")" ]' "$WORK" "$KOUJOU_STATE"
check "p1-suite-lock: …and records a suite-lock wait on the run; the gate that did not wait records none" bash -c '
  [ "$(logged waits "e[\"kind\"] == \"suite-lock\" and e[\"start\"] <= e[\"end\"]")" = $(($0 + 1)) ] && [ "$(logged waits True)" = $(($0 + 1)) ]' "$w"

echo "  a run that yields"
cd "$G"; EV="$WORK/ev.yield"; export EV; : > "$EV"; snap; w=$(logged waits True)
gives_way Y1 N1 koujou gate --yield --who Y1; snap
check "p1-suite-lock: a gate queued behind a yielding run gets the lock within one poll and the yielding run starts again" bash -c '
  [ "$(order Y1 N1)" = "start Y1 start N1 end N1 start Y1 end Y1 " ] && [ "$(cat "$0/Y1.rc")$(cat "$0/N1.rc")" = 00 ] && grep -q "this run yields" "$0/Y1.out"' "$WORK"
check "p1-suite-lock: …its command is stopped before the lock is freed" test "$(cat "$WORK/N1.peer" 2>/dev/null)" = gone
check "p1-suite-lock: …and it logs the one run that ended, and its wait for the lock once it gave way" bash -c '
  [ "$(logged check_log "e[\"who\"] == \"Y1\"")" = 1 ] && [ "$(logged check_log "e[\"who\"] == \"Y1\" and e[\"kind\"] == \"gate\" and e[\"result\"] == \"pass\"")" = 1 ] &&
  [ "$(logged waits "e[\"kind\"] == \"suite-lock\"")" = $(($0 + 2)) ]' "$w"
gives_way Y2 N2 env KOUJOU_ROLE=retro koujou gate --who Y2
check "p1-suite-lock: KOUJOU_ROLE=retro yields without the flag" bash -c '
  [ "$(order Y2 N2)" = "start Y2 start N2 end N2 start Y2 end Y2 " ] && [ "$(cat "$0/Y2.rc")$(cat "$0/N2.rc")" = 00 ] && [ "$(cat "$0/N2.peer")" = gone ]' "$WORK"
gives_way S N3 env KOUJOU_ROLE=retro koujou ship; snap
check "p1-suite-lock: koujou ship under KOUJOU_ROLE=retro passes it on: the gate it runs yields" bash -c '
  [ "$(order S N3)" = "start S start N3 end N3 start S end S " ] && [ "$(cat "$0/S.rc")$(cat "$0/N3.rc")" = 00 ] && [ "$(cat "$0/N3.peer")" = gone ] &&
  grep -q "handed over" "$0/S.out" && [ "$(logged check_log "e[\"who\"] == \"ship\" and e[\"result\"] == \"pass\"")" = 1 ]' "$WORK"
# A gate that waits, as the gate keeps its waiter file: named by its pid, with a lock on it for as long as it lives.
python3 - "$KOUJOU_STATE/suite.waiters" "$WORK/W.pid" <<'PY' &
import fcntl, os, pathlib, sys, time
d = pathlib.Path(sys.argv[1]); d.mkdir(parents=True, exist_ok=True)
f = open(d / str(os.getpid()), "w"); fcntl.flock(f, fcntl.LOCK_EX)
pathlib.Path(sys.argv[2]).write_text(str(os.getpid()))
time.sleep(900)
PY
W=$!; until_ '[ -s "$WORK/W.pid" ]'
bg Y4 "$EP" koujou gate --yield --who Y4
until_ 'grep -q "pid $W waits for it" "$WORK/Y4.out" 2>/dev/null || ended Y4'   # the lock is free, and the run says whom it waits behind
cp "$EV" "$WORK/ev.behind"; if ended Y4; then touch "$WORK/Y4.early"; fi
kill -KILL "$W" 2>/dev/null; wait "$W" 2>/dev/null   # the waiter is killed where it waits: its file stays, its lock goes
until_ 'ended Y4' || stop_all
check "p1-suite-lock: a yielding run takes the lock only when no gate waits, and a waiter whose process is gone is ignored" bash -c '
  ! grep -q Y4 "$0/ev.behind" && [ ! -e "$0/Y4.early" ] && [ "$(order Y4 Y4)" = "start Y4 end Y4 " ] && [ "$(cat "$0/Y4.rc")" = 0 ] && [ -z "$(ls "$1/suite.waiters")" ]' "$WORK" "$KOUJOU_STATE"
bg Y5 "$EP" env HOLD="$WORK/Y5.go" koujou gate --yield --who Y5
until_ 'began Y5 || ended Y5'
bg Y6 "$EP" koujou gate --yield --who Y6
until_ 'queued Y6 || ended Y6'   # a second run that yields says who holds the lock; what waits beside it is kept
ls "$KOUJOU_STATE/suite.waiters" > "$WORK/waiters.yields" 2>/dev/null
touch "$WORK/Y5.go"; until_ 'ended Y5 && ended Y6' || stop_all
check "p1-suite-lock: a run that yields waits with no waiter file, so that no run gives way to it" bash -c '
  grep -q "waiting for the suite lock: pid $(lockpid Y5) (Y5, in " "$0/Y6.out" && [ ! -s "$0/waiters.yields" ] &&
  [ "$(order Y5 Y6)" = "start Y5 end Y5 start Y6 end Y6 " ] && [ "$(cat "$0/Y5.rc")$(cat "$0/Y6.rc")" = 00 ]' "$WORK"

echo "  the timeout"
cd "$G"
# What a hung gate runs: a command and a process it started, neither of which ends by itself while the test lasts; with
# $DEAF they do not hear the termination signal either. (Where the gate holds no suite lock there is no hung holder to
# free, and it ends at once: the checks then fail without waiting out their limit.)
cat > "$WORK/hang.sh" <<'SH'
[ -s "$KOUJOU_STATE/suite.lock" ] || exit 3
[ -n "$DEAF" ] && trap "" TERM
if [ "$1" != child ]; then bash "$0" child & fi
while [ -d "$WORK" ] && [ $SECONDS -lt 900 ]; do sleep 0.2; done
SH
# the profile's own timeout, in a task's worktree; and the contract's, in a project that sets none, run by a copy of the
# factory whose contract says three seconds (each with a state of its own, so that the two hang side by side)
profile "$TK" "| Gate | \`bash $WORK/hang.sh\` |" '' '## Limits' '- `gate_timeout_minutes`: 0.05'
mkdir -p "$WORK/bare" "$WORK/factory" && (cd "$WORK/bare" && git init -q -b work) && profile "$WORK/bare" "| Gate | \`bash $WORK/hang.sh\` |"
cp -R "$LIB" "$WORK/factory/bin" && python3 -c 'import json, sys
c = json.load(open(sys.argv[1])); c["gate_timeout_minutes"] = 0.05; json.dump(c, open(sys.argv[1], "w"))' "$WORK/factory/bin/contract.json"
bg H1 "$TK" env DEAF=1 koujou gate --who H1
bg H2 "$WORK/bare" env -u BEADS_DIR "KOUJOU_STATE=$WORK/state2" "$WORK/factory/bin/koujou" gate --who H2
until_ 'ended H1 && ended H2' || stop_all
until_ '! pgrep -f "$WORK/hang.sh" >/dev/null' || touch "$WORK/hang.left"; snap   # whatever the gates started is gone
check "p1-suite-lock: a hung gate is killed at its timeout" bash -c '
  [ "$(cat "$0/H1.rc")" = 124 ] && grep -q "still running after gate_timeout_minutes (0.05): killed" "$0/H1.out" && [ ! -e "$0/hang.left" ]' "$WORK"
check "p1-suite-lock: …and frees the lock, and is logged as a fail" bash -c 'python3 -c "import fcntl, sys
f = open(sys.argv[1], \"r+\"); fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB); assert f.read() == \"\", \"the lock still names a holder\"" "$0/suite.lock" &&
  [ "$(logged check_log "e[\"who\"] == \"H1\" and e[\"kind\"] == \"gate\" and e[\"result\"] == \"fail\" and e.get(\"task\") == \"$1\"")" = 1 ]' "$KOUJOU_STATE" "$T"
check "p1-suite-lock: the timeout is the contract's gate_timeout_minutes where the profile sets none" bash -c '
  [ "$(cat "$0/H2.rc")" = 124 ] && grep -q "still running after gate_timeout_minutes (0.05): killed" "$0/H2.out" && python3 -c "import fcntl, sys
fcntl.flock(open(sys.argv[1], \"r+\"), fcntl.LOCK_EX | fcntl.LOCK_NB)" "$0/state2/suite.lock"' "$WORK"

echo "  a gate told to stop"
cd "$G"; EV="$WORK/ev.stop"; export EV; : > "$EV"
bg K "$EP" env HOLD="$WORK/K.go" koujou gate --who K
until_ 'began K || ended K'
# The signal goes to the gate alone (the lock names it), as when the session that runs it is ended: the command is in a
# session of its own and does not hear it. (Where the lock names nobody the command is let go, and the check fails.)
p="$(lockpid K 2>/dev/null)"; if [ -n "$p" ]; then kill -TERM "$p"; else touch "$WORK/K.go"; fi
until_ 'ended K' || stop_all
until_ 'case "$(ps -o stat= -p "$(cat "$WORK/K.pid" 2>/dev/null)" 2>/dev/null)" in ""|Z*) true;; *) false;; esac' || touch "$WORK/K.left"
check "p1-suite-lock: a gate told to stop ends its command before it goes, and frees the lock" bash -c '
  [ "$(cat "$0/K.rc")" = 143 ] && [ ! -e "$0/K.left" ] && [ "$(order K K)" = "start K " ] && python3 -c "import fcntl, sys
f = open(sys.argv[1], \"r+\"); fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB); assert f.read() == \"\", \"the lock still names a holder\"" "$1/suite.lock"' "$WORK" "$KOUJOU_STATE"

echo "  a builder"
cd "$G"; EV="$WORK/ev.builder"; export EV; : > "$EV"; snap; w=$(logged waits True)
profile "$TK" '| Gate | `bash gate.sh` |' '| Fast gate | `bash fast.sh` |'
bg A2 "$EP" env HOLD="$WORK/A2.go" koujou gate --who A2
until_ 'began A2 || ended A2'
bg B1 "$TK" env KOUJOU_ROLE=builder koujou gate   # no Task check row: the gate, in its turn
until_ 'queued B1 || ended B1'
profile "$TK" '| Gate | `bash gate.sh` |' '| Fast gate | `bash fast.sh` |' '| Task check | `bash task.sh` |'
bg B2 "$TK" env KOUJOU_ROLE=builder koujou gate   # the row: the task check, beside the gate that holds the lock
bg B3 "$TK" env KOUJOU_ROLE=builder koujou gate --who ship   # as koujou ship runs its gate: the gate, whatever the row
bg F "$TK" koujou gate --fast --who F
until_ '(ended B2 || queued B2) && (ended B3 || queued B3) && (ended F || queued F)'
cp "$EV" "$WORK/ev.held"; for g in A2 B1; do if ended $g; then touch "$WORK/$g.early"; fi; done   # what ran while A2 held the lock
touch "$WORK/A2.go"; until_ 'ended A2 && ended B1 && ended B2 && ended B3 && ended F' || stop_all; snap
check "p1-suite-lock: a builder's run with a Task check row runs it and takes no lock" bash -c '
  grep -qx "task B2" "$0/ev.held" && ! grep -q "start B2" "$EV" && [ "$(cat "$0/B2.rc")" = 0 ] && ! grep -q "holds it" "$0/B2.out" &&
  grep -qx "start A2" "$0/ev.held" && ! grep -qx "end A2" "$0/ev.held" && [ ! -e "$0/A2.early" ] && [ "$(lockpid A2)" -gt 0 ] &&
  [ "$(logged check_log "e[\"kind\"] == \"task\" and e[\"who\"] == \"builder\" and e[\"result\"] == \"pass\" and e.get(\"task\") == \"$1\"")" = 1 ]' "$WORK" "$T"
check "p1-suite-lock: …and without the row runs the gate under the lock" bash -c '
  grep -q "waiting for the suite lock: pid $(lockpid A2) (A2, in " "$0/B1.out" && ! grep -q B1 "$0/ev.held" && [ ! -e "$0/B1.early" ] &&
  [ "$(order A2 B1)" = "start A2 end A2 start B1 end B1 " ] && [ "$(cat "$0/B1.rc")" = 0 ] &&
  [ "$(logged check_log "e[\"kind\"] == \"gate\" and e[\"who\"] == \"builder\" and e.get(\"task\") == \"$1\"")" = 1 ]' "$WORK" "$T"
check "p1-suite-lock: the gate koujou ship runs under a builder's role stays the gate" bash -c '
  grep -q "holds it" "$0/B3.out" && ! grep -q B3 "$0/ev.held" && [ "$(order B3 B3)" = "start B3 end B3 " ] && [ "$(cat "$0/B3.rc")" = 0 ] &&
  [ "$(logged check_log "e[\"kind\"] == \"gate\" and e[\"who\"] == \"ship\" and e.get(\"task\") == \"$1\"")" = 1 ] && [ "$(logged waits True)" = $(($2 + 2)) ]' "$WORK" "$T" "$w"
check "p1-suite-lock: the Fast gate takes no lock" bash -c '
  grep -qx "fast F" "$0/ev.held" && [ "$(cat "$0/F.rc")" = 0 ] && ! grep -q "holds it" "$0/F.out" && ! grep -qx "end A2" "$0/ev.held" && [ "$(lockpid A2)" -gt 0 ]' "$WORK"

echo "  no lock to be had"
cd "$G"; EV="$WORK/ev.nolock"; export EV; : > "$EV"; : > "$WORK/notadir"   # a state directory under a file cannot be made
(cd "$EP" && NAME=U KOUJOU_STATE="$WORK/notadir/state" timeout 900 koujou gate --who U > "$WORK/U.out" 2>&1; echo $? > "$WORK/U.rc")
check "p1-suite-lock: where the suite lock cannot be had the gate says so and still runs" bash -c '
  [ "$(cat "$0/U.rc")" = 0 ] && grep -q "no suite lock at .*: the gate runs without it" "$0/U.out" && [ "$(order U U)" = "start U end U " ]' "$WORK"
check "p1-suite-lock: bad use names --yield" bash -c 'o=$(koujou gate --yield --bogus 2>&1); [ $? = 2 ] && echo "$o" | grep -qF "usage: koujou gate [--fast] [--who <name>] [--yield]"'
finish
