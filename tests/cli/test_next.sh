#!/bin/bash
# koujou next: the step an epic or a pass is at, read from beads (kj-po8.1).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  koujou next (kj-po8.1)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR; export KOUJOU_STATE="$WORK/state-next"
N="$WORK/next"; mkdir "$N" && cd "$N" && git init -q -b main && bd init --non-interactive --skip-agents --prefix nx >/dev/null 2>&1
nx() { "$TESTS_DIR/../bin/koujou" next "$@" --json | python3 -c "import json,sys; r=json.load(sys.stdin); print(r['step'], ' '.join(r['ready']), '|', ' '.join(r['blocked_by']), '|', r['detail'])"; }
step() { nx "$@" | cut -d' ' -f1; }
now() { date -u +%FT%TZ; }
ne=$(bd create "next epic" -t epic -p 1 --silent)
na=$(bd create "first" -t task --parent $ne --silent); nb=$(bd create "second" -t task --parent $ne --silent); bd dep add $nb $na >/dev/null
check "kj-po8.1: an epic with no plan_approved_at is awaiting-approval" test "$(step $ne)" = awaiting-approval
bd update $ne --set-metadata plan_approved_at=$(now) >/dev/null
check "kj-po8.1: approved, its unblocked task makes a wave and only that task is ready" bash -c '[ "$(echo "$1" | cut -d"|" -f1)" = "wave $2 " ]' _ "$(nx $ne)" $na
bd update $na --claim >/dev/null
check "kj-po8.1: a task in flight with no live agent is offered again in the wave" bash -c '[ "$(echo "$1" | cut -d"|" -f1)" = "wave $2 " ]' _ "$(nx $ne)" $na
"$K" spawned $na --role builder >/dev/null
check "kj-po8.1: a task whose builder is live is not offered" bash -c 'echo "$1" | grep -q "^wave  |.*1 with a live agent"' _ "$(nx $ne)"
"$K" reported $na --role builder >/dev/null; bd close $na -r done >/dev/null
nbg=$(bd gate create --blocks $nb --reason "Waiting on the user: a key" 2>/dev/null | sed -n 's/.*Created gate \([^ ]*\).*/\1/p')
check "kj-po8.1: every remaining task behind a gate is blocked, naming the gate" bash -c '[ -n "$2" ] && echo "$1" | grep -q "^blocked  | $2 |"' _ "$(nx $ne)" "$nbg"
bd gate resolve $nbg >/dev/null 2>&1 || bd close $nbg >/dev/null
bd update $nb --add-label factory:awaiting-merge >/dev/null
check "kj-po8.1: every task landed (closed or awaiting merge) and never validated is validate, with no review step between" test "$(step $ne)" = validate
"$K" spawned $ne --role validator >/dev/null; "$K" reported $ne --role validator --outcome fail >/dev/null
nbug=$(bd create "validator found it" -t bug -p 1 --parent $ne --silent)
check "kj-po8.1: an open fix-now bug after a validation round is fix, and asks for the triage record" bash -c 'echo "$1" | grep -q "^fix $2 |.*koujou converge .* --record"' _ "$(nx $ne)" $nbug
"$K" converge $ne --record >/dev/null 2>&1
check "kj-po8.1: once converge --record has stored the round, fix no longer asks for it" bash -c 'echo "$1" | grep "^fix $2 " | grep -vq "not recorded"' _ "$(nx $ne)" $nbug
bd update $ne --set-metadata round_open=2,2,2 >/dev/null
check "kj-po8.1: a fix loop whose open bugs have not come down in two rounds is blocked" bash -c 'echo "$1" | grep -q "^blocked .*not converging"' _ "$(nx $ne)"
bd update $ne --set-metadata round_open=1 >/dev/null
bd close $nbug -r fixed >/dev/null; bd update $ne --set-metadata validated_at=2000-01-01T00:00:00Z >/dev/null
check "kj-po8.1: a fix that landed after the last validation is validate again" bash -c 'echo "$1" | grep -q "^validate .*after the last validation"' _ "$(nx $ne)"
bd update $ne --set-metadata validated_at=2999-01-01T00:00:00Z >/dev/null
check "kj-po8.1: validated and not shipped is ship" test "$(step $ne)" = ship
bd update $ne --set-metadata pr_merged_at=$(now) >/dev/null
check "kj-5xx: merged (pr_merged_at) with no shipped_at is still ship: the deploy check is not the retro's" bash -c 'echo "$1" | grep -q "^ship .*no shipped_at"' _ "$(nx $ne)"
bd update $ne --set-metadata shipped_at=$(now) >/dev/null
check "kj-po8.1: shipped (shipped_at) with no retro_at is retro" test "$(step $ne)" = retro
bd update $ne --set-metadata retro_at=$(now) >/dev/null
check "kj-po8.1: shipped and retro_at is done" test "$(step $ne)" = done

pe=$(bd create "parked epic" -t epic -p 2 --silent); pt=$(bd create "its task" -t task --parent $pe --silent)
bd update $pe --set-metadata plan_approved_at=$(now) >/dev/null
ph=$(python3 -c 'import hashlib,os,sys; print(hashlib.sha1(os.path.realpath(sys.argv[1]).encode()).hexdigest()[:12])' "$(git rev-parse --show-toplevel)")
PARK="$TESTS_DIR/lib/park.py"; python3 "$PARK" set $pe STOP "over budget"
check "kj-po8.1: an epic the loop parked (STOP) is parked, with the step underneath" bash -c 'echo "$1" | grep -q "^parked .*STOP over budget.*underneath: wave"' _ "$(nx $pe)"
python3 "$PARK" set $pe AWAITING-APPROVAL $pe
check "kj-po8.1: parked for approval and since approved, it is no longer parked" test "$(step $pe)" = wave
python3 "$PARK" clear $pe
check "a park is a record in beads (label factory:parked, metadata parked), read by koujou next: cleared, the epic is no longer parked" bash -c 'test "$1" = wave && ! python3 "$0" get "$2" >/dev/null' "$PARK" "$(step $pe)" $pe

q0=$(bd create "urgent" -t epic -p 0 --silent); bd create "t" -t task --parent $q0 --silent >/dev/null; bd update $q0 --set-metadata plan_approved_at=$(now) >/dev/null
qu=$(bd create "not approved" -t epic -p 0 --silent); bd create "t" -t task --parent $qu --silent >/dev/null
check "kj-po8.1: --queue lists approved epics not done, in priority order, without the unapproved or the done" bash -c '[ "$("$0" next --queue --json | python3 -c "import json,sys; print(\" \".join(r[\"epic\"]+\":\"+r[\"step\"] for r in json.load(sys.stdin)))")" = "$1:wave $2:wave" ]' "$K" $q0 $pe
check "kj-po8.1: --queue without --json prints one line per epic" bash -c '[ "$("$0" next --queue | grep -c "  wave  ")" = 2 ]' "$K"

pr=$(bd create "Factory pass 7 (run record)" -t task -l factory:pass-7,factory:run --silent)
p1=$(bd create "pass task" -t task -l factory:pass-7 --silent); p2=$(bd create "pass task behind it" -t task -l factory:pass-7 --silent); bd dep add $p2 $p1 >/dev/null
check "kj-po8.1: a pass is awaiting-approval until its run record is approved" test "$(step --label factory:pass-7)" = awaiting-approval
bd update $pr --set-metadata plan_approved_at=$(now) >/dev/null
check "kj-po8.1: an approved pass makes a wave of its ready task, never its run record" bash -c '[ "$(echo "$1" | cut -d"|" -f1)" = "wave $2 " ]' _ "$(nx --label factory:pass-7)" $p1
check "kj-po8.1: --queue lists the approved pass by its label" bash -c '"$0" next --queue --json | grep -q "\"epic\": \"factory:pass-7\""' "$K"
# kj-pcx: an issue a task covers (metadata covered_by) is part of that task, not a task of its own
c8r=$(bd create "Factory pass 8 (run record)" -t task -l factory:pass-8,factory:run --silent); bd update $c8r --set-metadata plan_approved_at=$(now) >/dev/null
c8t=$(bd create "lane task" -t task -l factory:pass-8 --silent); bd update $c8t --set-metadata accept="echo 'ok 1 - $c8t: works'" >/dev/null
c8a=$(bd create "covered bug a" -t bug -l factory:pass-8 --silent); c8b=$(bd create "covered bug b" -t bug -l factory:pass-8 --silent)
bd update $c8a --set-metadata covered_by=$c8t >/dev/null; bd update $c8b --set-metadata covered_by=$c8t >/dev/null
check "kj-pcx: next makes a wave of the covering task only, never of the issues it covers" bash -c '[ "$(echo "$1" | cut -d"|" -f1)" = "wave $2 " ]' _ "$(nx --label factory:pass-8)" $c8t
check "kj-pcx: ready lists the covering task and not the covered issues" bash -c 'o=$("$0" ready --label factory:pass-8 2>/dev/null); echo "$o" | grep -q "^$1 " && ! echo "$o" | grep -q "covered bug"' "$K" $c8t
check "kj-pcx: accept --label passes when only covered issues lack a command, and counts them" bash -c 'o=$("$0" accept --label factory:pass-8) && echo "$o" | grep -q "1 passed, 0 failed, 0 without an acceptance command, 2 covered by a task"' "$K"
check "kj-pcx: converge does not count covered bugs as open fix-now bugs" bash -c '"$0" converge --label factory:pass-8 | grep -q "^continue: 0 open fix-now"' "$K"
bd update $c8t -s in_progress --add-label factory:awaiting-merge >/dev/null
check "kj-pcx: once the covering task has landed the pass moves on (validate), with covered issues still open" test "$(step --label factory:pass-8)" = validate
check "kj-po8.1: --json is one object with exactly epic, step, detail, ready and blocked_by" bash -c '"$0" next "$1" --json | python3 -c "
import json,sys
r=json.load(sys.stdin)
assert sorted(r)==[\"blocked_by\",\"detail\",\"epic\",\"ready\",\"step\"], r
assert r[\"epic\"]==sys.argv[1] and isinstance(r[\"ready\"],list) and isinstance(r[\"blocked_by\"],list) and isinstance(r[\"detail\"],str)
" "$1"' "$K" $ne
check "kj-po8.1: next reads beads once, with bd export" bash -c 'd=$(mktemp -d); printf "#!/bin/bash\necho \"\$1\" >> %s/calls\nexec %s \"\$@\"\n" "$d" "$(command -v bd)" > "$d/bd"; chmod +x "$d/bd"; PATH="$d:$PATH" "$0" next "$1" --json >/dev/null; [ "$(cat "$d/calls")" = export ]' "$K" $ne
check "kj-po8.1: an unknown epic is an error, a bare call a usage error" bash -c '! "$0" next nx-nope 2>/dev/null && "$0" next 2>&1 | grep -q "^usage"' "$K"
export KOUJOU_STATE="$WORK/state"

finish
