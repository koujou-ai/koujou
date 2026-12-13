#!/bin/bash
# p0-times: koujou times reads the record of phase 0: queue and land from land_started_at, ready to claimed from
# ready_at, and the run's session_log, check_log and waits, each totalled, with the checks that repeated a tree already
# passed; a run with none of them prints what it did.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
K="$TESTS_DIR/../bin/koujou"
mkdir -p "$WORK/p" && cd "$WORK/p" && git init -q -b main && bd init --non-interactive --skip-agents --prefix tm >/dev/null 2>&1 || exit 1
T0=2026-12-01T10:00:00Z
at() { python3 -c "from datetime import datetime, timedelta; import sys; print((datetime.fromisoformat('2026-12-01T10:00:00+00:00')+timedelta(seconds=int(sys.argv[1]))).strftime('%Y-%m-%dT%H:%M:%SZ'))" "$1"; }
new_epic() { bd create "$1" -t epic -d "x

## Success Criteria
- y" --silent; }
# a task claimed at T0, built at 90s, reviewed and merged in the same second at 300s, as koujou land stamps them
timed() { local t; t=$(bd create "$2" -t task --parent "$1" -d d --acceptance "- x" --silent)
  bd update $t --claim --set-metadata claimed_at=$T0 --set-metadata built_at=$(at 90) --set-metadata reviewed_at=$(at 300) --set-metadata merged_at=$(at 300) >/dev/null
  echo $t; }

echo "  a run with none of the new keys"
old=$(new_epic "an epic of before"); ot=$(timed $old "an old task")
bd update $ot --set-metadata agent_runs=2 >/dev/null
check "p0-times: a run with none of the new keys prints today's columns and lines" bash -c 'o=$("$0" times "$1") &&
  echo "$o" | grep -Eq "^  issue +status +build +review +queue +total +bounces" && echo "$o" | grep -Eq "^  $2 +[a-z_]+ +1m30s +3m30s +0s +5m00s +0 +0 +2 " &&
  ! echo "$o" | grep -Eq " land |sessions by step|checks:|waits:|ready to claimed" && echo "$o" | grep -q "queue = to landing on the epic branch"' "$K" $old $ot

echo "  queue and land"
ep=$(new_epic "an epic of phase 0"); t1=$(timed $ep "landed with the stamp"); t2=$(timed $ep "landed before the stamp")
bd update $t1 --set-metadata land_started_at=$(at 240) >/dev/null
o=$("$K" times $ep)
check "p0-times: queue is built to land started and land is land started to merged" bash -c 'echo "$0" | grep -Eq "^  issue +status +build +review +queue +land +total" && echo "$0" | grep -Eq "^  $1 +[a-z_]+ +1m30s +3m30s +2m30s +1m00s +5m00s "' "$o" $t1
check "p0-times: a task with no land_started_at keeps reviewed to merged as its queue and no land" bash -c 'echo "$0" | grep -Eq "^  $1 +[a-z_]+ +1m30s +3m30s +0s +- +5m00s "' "$o" $t2

echo "  ready to claimed"
bd update $t1 --set-metadata "ready_at=[\"$(at -600)\", \"$(at -120)\", \"$(at 60)\"]" >/dev/null
bd update $t2 --set-metadata ready_at=$(at 30) >/dev/null   # made ready after its claim: nothing to show
check "p0-times: ready to claimed is from the last ready_at before the claim, for each task that has one" bash -c 'o=$("$0" times "$1") && echo "$o" | grep -qx "  ready to claimed:" && echo "$o" | grep -qx "    $2  2m00s" && ! echo "$o" | grep -q "^    $3 "' "$K" $ep $t1 $t2

echo "  sessions, checks and waits on the run"
bd update $ep --set-metadata 'session_log=[{"step":"build","start":"2026-12-01T10:00:00Z","end":"2026-12-01T10:05:00Z","outcome":"BUILT","cost_usd":1.25,"tokens":40000},{"step":"validate","start":"2026-12-01T10:06:00Z","end":"2026-12-01T10:08:00Z","outcome":"VALIDATED","cost_usd":0.5,"tokens":10000},{"step":"build","start":"2026-12-01T10:10:00Z","end":"2026-12-01T10:13:30Z","outcome":"failed","cost_usd":0.75,"tokens":2500}]' >/dev/null
check "p0-times: sessions are totalled by step with count, time, dollars and tokens" bash -c 'o=$("$0" times "$1") && echo "$o" | grep -qx "  sessions by step: 3" &&
  echo "$o" | grep -Eqx "    build +2 session\(s\) +8m30s  \\\$2.00  42,500 tok" && echo "$o" | grep -Eqx "    validate +1 session\(s\) +2m00s  \\\$0.50  10,000 tok"' "$K" $ep
# The run's check_log, each entry as koujou gate, koujou land and koujou accept --parent write one:
#   ran <seconds after T0> <kind> <tree> <result> <seconds> <who> [task]   (a gate run on the epic branch names no task)
log=; ran() { log="$log${log:+,}{\"at\":\"$(at $1)\",\"kind\":\"$2\",\"tree\":\"$3\",\"result\":\"$4\",\"seconds\":$5,\"who\":\"$6\"${7:+,\"task\":\"$7\"}}"; }
ran 100 gate   aaa pass 60 builder $t1
ran 250 gate   aaa pass 50 land    $t1   # a repeat
ran 260 accept aaa pass 5  land    $t1
ran 270 gate   aaa pass 40 builder $t2   # a repeat: the gate is one command, and it had passed on this tree for the other task
ran 280 gate   bbb fail 30 builder $t1
ran 290 gate   bbb pass 30 builder $t1   # not one: only a failed run came before it on this tree
ran 300 accept aaa pass 4  session $t2   # not one: an acceptance command is its task's own, and this task's had not passed here
ran 310 accept aaa pass 6  session $t1   # a repeat: this task's had
ran 320 red    aaa pass 7  land    $t1
ran 330 red    aaa pass 8  land    $t2   # not one, as for the acceptance command
ran 340 fast   aaa pass 10 land    $t1   # not one: the gate had passed on this tree, the Fast gate had not
ran 350 fast   aaa pass 9  ship          # a repeat, and no task ran it
ran 360 gate   bbb pass 45 ship          # a repeat, and no task ran it
bd update $ep --set-metadata "check_log=[$log]" >/dev/null
o=$("$K" times $ep)
check "p0-times: checks are totalled by kind and who, runs and seconds" bash -c 'for row in "gate +builder +4 run\(s\) +2m40s" "gate +land +1 run\(s\) +50s" "accept +land +1 run\(s\) +5s" "accept +session +2 run\(s\) +10s" \
  "red +land +2 run\(s\) +15s" "fast +land +1 run\(s\) +10s" "fast +ship +1 run\(s\) +9s" "gate +ship +1 run\(s\) +45s"; do echo "$0" | grep -Eqx "    $row(  [0-9]+ repeat\(s\))?" || exit 1; done' "$o"
check "p0-times: a gate passed twice on one tree is counted as a repeat, whichever task or step ran it" bash -c 'echo "$0" | grep -Eqx "    gate +builder +4 run\(s\) +2m40s  1 repeat\(s\)" &&
  echo "$0" | grep -Eqx "    gate +land +1 run\(s\) +50s  1 repeat\(s\)" && echo "$0" | grep -Eqx "    gate +ship +1 run\(s\) +45s  1 repeat\(s\)"' "$o"
check "p0-times: the Fast gate is counted as the gate is, and only on a tree the Fast gate had passed on" bash -c 'echo "$0" | grep -Eqx "    fast +land +1 run\(s\) +10s" && echo "$0" | grep -Eqx "    fast +ship +1 run\(s\) +9s  1 repeat\(s\)"' "$o"
check "p0-times: an acceptance pass for another task on a passed tree is not a repeat, and the same task's is" bash -c 'echo "$0" | grep -Eqx "    accept +land +1 run\(s\) +5s" && echo "$0" | grep -Eqx "    accept +session +2 run\(s\) +10s  1 repeat\(s\)"' "$o"
check "p0-times: a red run is its task's own, as its acceptance command is" bash -c 'echo "$0" | grep -Eqx "    red +land +2 run\(s\) +15s"' "$o"
check "p0-times: the checks line totals the repeats" bash -c 'echo "$0" | grep -qx "  checks: 13 run(s), 5 repeat(s) on a tree that had already passed"' "$o"
bd update $ep --set-metadata "waits=[{\"kind\":\"ci\",\"start\":\"$(at 0)\",\"end\":\"$(at 120)\",\"id\":\"$ep\"},{\"kind\":\"landing-lock\",\"start\":\"$(at 200)\",\"end\":\"$(at 230)\",\"id\":\"$t1\"},{\"kind\":\"ci\",\"start\":\"$(at 400)\",\"end\":\"$(at 460)\",\"id\":\"$ep\"}]" >/dev/null
check "p0-times: waits are totalled by kind" bash -c 'o=$("$0" times "$1") && echo "$o" | grep -qx "  waits: 3" && echo "$o" | grep -Eqx "    ci +2 wait\(s\) +3m00s" && echo "$o" | grep -Eqx "    landing-lock +1 wait\(s\) +30s"' "$K" $ep

echo "  a pass's run record"
pr=$(bd create "run record" -t task -l factory:run,factory:pass-1 -d d --silent); pt=$(bd create "a pass's task" -t task -l factory:pass-1 -d d --silent)
bd update $pr --set-metadata 'waits=[{"kind":"provider","start":"2026-12-01T10:00:00Z","end":"2026-12-01T10:10:00Z","id":"x"}]' >/dev/null
check "p0-times: for a pass, the lists are read from its run record" bash -c '"$0" times --label factory:pass-1 | grep -Eqx "    provider +1 wait\(s\) +10m00s"' "$K"

finish
