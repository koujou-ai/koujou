#!/bin/bash
# Tier 1: the agents of a run: koujou spawned --role and --for, reported, the live list in status and ready, and the
# agent log, tokens and escaped bugs koujou times reads. On an epic of its own, made as the koujou times section makes it.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
todo_repo "$WORK/a" >/dev/null || fail "fixture repo"
K="$TESTS_DIR/../bin/koujou"
epic=$(bd create "an epic" -t epic -d "x

## Success Criteria
- y" --silent)
t1=$(bd create "timed task" -t task --parent $epic -d d --acceptance "- x" --silent)
bd update $epic --claim >/dev/null; bd update $t1 --claim >/dev/null

echo "  koujou spawned --role / reported / status"
bd update $epic --set-metadata agent_budget=100 --set-metadata time_budget_h=100 >/dev/null
r1=$(bd create "role task" -t task --parent $epic -d d --acceptance "- x" --silent)
check "spawned --role marks the agent live" bash -c '"$0" spawned "$1" --role reviewer >/dev/null; bd show "$1" --json | grep -q "agent_live.*reviewer@"' "$K" $r1
check "an unknown role is an error" bash -c '! "$0" spawned "$1" --role wizard 2>/dev/null' "$K" $r1
check "status lists the live agent" bash -c '"$0" status "$1" | grep -q "agent  $2 reviewer for"' "$K" $epic $r1
old=$(python3 -c "from datetime import datetime, timedelta, timezone; print((datetime.now(timezone.utc)-timedelta(minutes=45)).strftime('%Y-%m-%dT%H:%M:%SZ'))")
bd update $r1 --set-metadata agent_live=reviewer@$old >/dev/null
check "a reviewer past its 30-minute box is flagged in status" bash -c '"$0" status "$1" | grep -q "$2 reviewer for 45m  OVER BOX (30m)"' "$K" $epic $r1
check "…and in ready" bash -c '"$0" ready "$1" 2>&1 | grep -q "$2 reviewer live for 45m  OVER BOX"' "$K" $epic $r1
check "reported takes it off the live list" bash -c '"$0" reported "$1" --role reviewer >/dev/null; ! "$0" status "$2" | grep -q "agent  $1"' "$K" $r1 $epic
bd update $r1 --set-metadata agent_live=builder@$old --set-metadata built_at=$(date -u +%FT%TZ) >/dev/null
check "reported with neither --role nor --all is a usage error" bash -c '! "$0" reported "$1" 2>/dev/null && ! "$0" reported 2>/dev/null' "$K" $r1
check "spawned --resumed marks the agent live without counting a run" bash -c 'n=$(bd show "$1" --json | python3 -c "import json,sys; print(json.load(sys.stdin)[0][\"metadata\"][\"agent_runs\"])"); "$0" spawned "$1" --role builder --resumed >/dev/null; m=$(bd show "$1" --json | python3 -c "import json,sys; print(json.load(sys.stdin)[0][\"metadata\"][\"agent_runs\"])"); [ "$n" = "$m" ] && "$0" status "$2" | grep -q "agent  $1 builder"' "$K" $r1 $epic
"$K" reported $r1 --all >/dev/null
check "status --label with no label is a usage error" bash -c '"$0" status --label 2>&1 | grep -q "^usage"' "$K"
check "a builder whose built_at is stamped is not live, without reported" bash -c '! "$0" status "$2" | grep -q "agent  $1"' "$K" $r1 $epic
r2=$(bd create "brief task" -t task --parent $epic -d d --acceptance "- x" --silent)
logof() { bd show "$1" --json | python3 -c "import json,sys; m=json.load(sys.stdin)[0]['metadata']; print(json.dumps(json.loads(m.get('agent_log') or '[]')))"; }
check "kj-xfm.18: spawned --for stores the brief and status shows it under the live agent" bash -c '"$0" spawned "$1" --role builder --for "build the agent log, then test it" >/dev/null; "$0" status "$2" | grep -A1 "agent  $1 builder for" | grep -q "for: build the agent log, then test it"' "$K" $r2 $epic
check "kj-xfm.18: agent_live keeps its role@time format beside the brief" bash -c 'bd show "$0" --json | python3 -c "import json,sys,re; m=json.load(sys.stdin)[0][\"metadata\"]; assert re.fullmatch(r\"builder@[0-9T:Z-]+\", m[\"agent_live\"]), m"' $r2
check "kj-xfm.18: --for without --role is an error, and counts nothing" bash -c 'out=$("$0" spawned "$1" --for "x" 2>&1); [ $? != 0 ] && echo "$out" | grep -q "needs --role" && bd show "$1" --json | grep -q "\"agent_runs\": *1"' "$K" $r2
check "kj-xfm.18: reported --outcome logs the agent with its role, brief, start, end and outcome" bash -c '"$0" reported "$1" --role builder --outcome blocked >/dev/null; '"$(declare -f logof)"'; logof "$1" | python3 -c "import json,sys; l=json.load(sys.stdin); assert len(l)==1 and l[0][\"role\"]==\"builder\" and l[0][\"outcome\"]==\"blocked\" and l[0][\"brief\"].startswith(\"build the agent log\") and l[0][\"start\"] and l[0][\"end\"], l"' "$K" $r2
check "kj-xfm.18: an unknown --outcome is an error" bash -c '"$0" spawned "$1" --role reviewer >/dev/null; out=$("$0" reported "$1" --role reviewer --outcome maybe 2>&1); rc=$?; "$0" reported "$1" --role reviewer >/dev/null; [ $rc != 0 ] && echo "$out" | grep -q "outcome is one of"' "$K" $r2
check "kj-xfm.18: reported without --outcome logs it as reported" bash -c "$(declare -f logof)"'; logof "$0" | python3 -c "import json,sys; l=json.load(sys.stdin); assert [e[\"outcome\"] for e in l]==[\"blocked\",\"reported\"], l"' $r2
check "kj-xfm.18: a resumed agent keeps its brief, is logged once more as resumed, and is not counted as a run" bash -c 'n=$(bd show "$1" --json | python3 -c "import json,sys; print(json.load(sys.stdin)[0][\"metadata\"][\"agent_runs\"])"); "$0" spawned "$1" --role builder --resumed >/dev/null; "$0" status "$2" | grep -q "for: build the agent log"; "$0" reported "$1" --role builder --outcome done >/dev/null; m=$(bd show "$1" --json | python3 -c "import json,sys; print(json.load(sys.stdin)[0][\"metadata\"][\"agent_runs\"])"); [ "$n" = "$m" ] && '"$(declare -f logof)"'; logof "$1" | python3 -c "import json,sys; l=json.load(sys.stdin); assert len(l)==3 and l[2][\"resumed\"] and l[2][\"outcome\"]==\"done\" and not l[0].get(\"resumed\"), l"' "$K" $r2 $epic
bd update $r2 --set-metadata agent_live=builder@$old --set-metadata built_at=$(date -u +%FT%TZ) >/dev/null
check "kj-xfm.18: an agent ended by its stage stamp is logged once, however often it is rewritten" bash -c '"$0" spawned "$1" --role reviewer >/dev/null; "$0" reported "$1" --role reviewer >/dev/null; '"$(declare -f logof)"'; logof "$1" | python3 -c "import json,sys; l=json.load(sys.stdin); b=[e for e in l if e[\"outcome\"]==\"built\"]; assert len(b)==1 and len(l)==5, l"' "$K" $r2
check "kj-xfm.18: times lists each finished agent with its outcome and brief" bash -c '"$0" times "$2" | grep -q "agents finished:" && "$0" times "$2" | grep "$1" | grep -q "builder .*blocked .*build the agent log"' "$K" $r2 $epic
r3=$(bd create "old task" -t task --parent $epic -d d --acceptance "- x" --silent)
bd update $r3 --set-metadata agent_live=reviewer@$(date -u +%FT%TZ),bogus >/dev/null
check "kj-xfm.18: an old agent_live with no brief or log still reads, and reports into a new log" bash -c '"$0" status "$2" | grep -q "agent  $1 reviewer for" && "$0" reported "$1" --role reviewer >/dev/null && bd show "$1" --json | grep -q "agent_log.*reviewer"' "$K" $r3 $epic
tk=$(bd create "token task" -t task --parent $epic -d d --acceptance "- x" --silent)
"$K" spawned $tk --role builder >/dev/null; "$K" reported $tk --role builder --outcome done --tokens 41250 >/dev/null
"$K" spawned $tk --role reviewer >/dev/null; bd update $tk --set-metadata reviewed_at=2999-01-01T00:00:00Z >/dev/null; "$K" reported $tk --role reviewer --tokens 8750 >/dev/null
check "kj-tok: reported --tokens is kept on the agent's log entry, also for an agent its stage stamp had ended" bash -c "$(declare -f logof)"'; logof "$0" | python3 -c "import json,sys; l=json.load(sys.stdin); assert [e.get(\"tokens\") for e in l]==[41250,8750] and l[0][\"outcome\"]==\"done\", l"' $tk
check "kj-tok: koujou times adds up the tokens the agents reported and says how many gave none" bash -c 'o=$("$0" times "$1"); echo "$o" | grep -q "^  agent tokens: 50,000 ([0-9]* agent(s) not recorded)" && echo "$o" | grep -q "builder .* 41,250 tok"' "$K" $epic
check "kj-tok: --tokens that is not a whole number, or without --role, is an error" bash -c '! "$0" reported "$1" --role builder --tokens lots 2>/dev/null && ! "$0" reported "$1" --all --tokens 5 2>/dev/null' "$K" $tk
check "kj-esc: an epic that has not shipped has no escaped line" bash -c '! "$0" times "$1" | grep -q "escaped since shipping"' "$K" $epic
before=$(bd create "found during the run" -t bug -p 3 --deps discovered-from:$tk -d d --silent)
sleep 1; bd update $epic --set-metadata shipped_at=$(date -u +%FT%TZ) >/dev/null; sleep 2
late=$(bd create "found in use after it shipped" -t bug -p 2 --deps discovered-from:$tk -d d --silent)
other=$(bd create "a bug from somewhere else" -t bug -p 2 -d d --silent)
check "kj-esc: koujou times counts the bugs discovered from the epic's work after it shipped, and no others" bash -c '"$0" times "$1" | grep -qx "  escaped since shipping: 1 bug(s): $2"' "$K" $epic $late
bd update $epic --unset-metadata shipped_at >/dev/null 2>&1 || bd update $epic --set-metadata shipped_at= >/dev/null
bd close $before $late $other -r "test fixture" >/dev/null
check "status shows what waits on the user and the machine" bash -c 'o=$("$0" status); echo "$o" | grep -q "^waiting on you:" && echo "$o" | grep -q "^machine:"' "$K"

finish
