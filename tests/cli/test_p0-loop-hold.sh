#!/bin/bash
# p0-loop-hold: while an epic's pull request waits for a person the loop starts no session and asks gh at each poll,
# stamping pr_merged_at once it is merged and clearing pr_waits_for once a required review is given; any other blocked
# answer gets `koujou defer` once, and the epic goes on.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd; fake_claude

rec() { # rec <bead> <key>: the metadata value there ("" when there is none; a list as JSON)
  bd show "$1" --json | python3 -c 'import json,sys; m=json.load(sys.stdin)[0].get("metadata") or {}; v=m.get(sys.argv[1], ""); print(v if isinstance(v, str) else json.dumps(v))' "$2"; }
clauses() { rec "$1" asks | python3 -c 'import json,sys; t=sys.stdin.read().strip(); print(",".join(a["clause"] + ":" + a["marker"] for a in json.loads(t or "[]")))'; }
ghs() { # ghs <answer json>...: a gh that plays one answer per call ($GH/<n>.json) and logs its arguments ($GH/args)
  GH="$WORK/gh"; rm -rf "$GH"; mkdir -p "$GH/bin"; local n=0 a
  printf '#!/bin/bash\nG="$(dirname "$0")/.."; n=$(( $(cat "$G/count" 2>/dev/null || echo 0) + 1 )); echo $n > "$G/count"\nprintf "%%s\\n" "$*" >> "$G/args"; cat "$G/$n.json" 2>/dev/null; exit "$(cat "$G/$n.rc" 2>/dev/null || echo 0)"\n' > "$GH/bin/gh"
  chmod +x "$GH/bin/gh"; for a in "$@"; do n=$((n+1)); printf '%s' "$a" > "$GH/$n.json"; done; }
ghcount() { cat "$GH/count" 2>/dev/null || echo 0; }
pr() { printf '{"state":"%s","mergedAt":%s,"reviewDecision":"%s"}' "$1" "$2" "$3"; }
loop() { # loop <loop start arguments>: the driver in the foreground, polling at once, with the scripted gh first
  # The limit only stops a hang: the longest run here is three polls and a session, some 30 bd calls, and with many test
  # files at once each of them takes seconds.
  PATH="$GH/bin:$FC/bin:$PATH" KOUJOU_LOOP_POLL_SECONDS="${POLL:-0}" KOUJOU_LOOP_IDLE_HOURS="${IDLE:-1}" timeout 300 \
    "$TESTS_DIR/../bin/koujou" loop start "$@" --foreground > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }
validated() { # validated <title> <pr_waits_for>: an approved epic, its one task closed, validated, its pull request open
  local e t; e=$(bd create "$1" -t epic --silent)
  bd update "$e" -s in_progress --set-metadata plan_approved_at=2026-12-01T00:00:00Z --set-metadata validated_at=2026-12-02T00:00:00Z \
    --set-metadata pr=https://github.com/o/r/pull/7 --set-metadata pr_opened_at=2026-12-02T00:00:00Z --set-metadata "pr_waits_for=$2" >/dev/null
  t=$(bd create "a task of $1" -t task --parent "$e" --silent); bd close "$t" >/dev/null; echo "$e"; }

echo "  a pull request the user merges"
loop_project "$WORK/merge" mg || exit 1
bd update "$LOOP_EPIC" --unset-metadata plan_approved_at >/dev/null   # the project's own epic is not this test's
em=$(validated "an epic whose pull request the user merges" "merge: user")
step=$(koujou next "$em" --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["step"])')
script "$(mark DONE "$em")"; ghs "$(pr OPEN null REVIEW_REQUIRED)" "$(pr OPEN null REVIEW_REQUIRED)" "$(pr MERGED '"2026-12-03T10:20:30Z"' APPROVED)"
loop --epic "$em"
check "p0-loop-hold: an epic whose pull request waits starts no ship session over three polls" bash -c '[ "$0" = blocked ] && [ "$1" = 3 ] && [ "$2" = 1 ] && [ "$(grep -c "^pr view https://github.com/o/r/pull/7 --json state,mergedAt,reviewDecision$" "$3")" = 3 ]' "$step" "$(ghcount)" "$(calls)" "$GH/args"
check "p0-loop-hold: when gh says merged, pr_merged_at is gh's time and the next session is ship" bash -c '[ "$0" = 2026-12-03T10:20:30Z ] && grep -q -- "--step ship" "$1" && [ "$(cat "$2")" = 0 ]' "$(rec "$em" pr_merged_at)" "$FC/args" "$WORK/loop.rc"
check "p0-loop-hold: the owner is told once, of the pull request and its reason, that the loop goes on when it is merged" bash -c '[ "$0" = R13e:BLOCKED ] && [ "$(grep -c "notify: koujou loop: .* parked" "$1")" = 1 ] && grep "notify: koujou loop: .* parked" "$1" | grep "https://github.com/o/r/pull/7" | grep "merge: user" | grep -q "goes on when it is merged" && ! grep -q "koujou loop resume" "$1"' "$(clauses "$em")" "$WORK/loop.out"
check "p0-loop-hold: the park is lifted once the pull request is merged, and the owner's wait recorded" bash -c '[ -z "$0" ] && ! bd show "$1" --json | grep -q factory:parked && echo "$2" | grep -q "\"kind\": \"owner\""' "$(rec "$em" parked)" "$em" "$(rec "$em" waits)"

echo "  a required review (--queue)"
loop_project "$WORK/review" rv || exit 1
bd update "$LOOP_EPIC" --unset-metadata plan_approved_at >/dev/null
er=$(validated "an epic whose pull request needs a review" "required review")
script "$(mark DONE "$er")"; printf 'bd update %s --set-metadata shipped_at=2026-12-04T00:00:00Z --set-metadata retro_at=2026-12-04T00:00:00Z >/dev/null\n' "$er" > "$FC/1.sh"
ghs "$(pr OPEN null REVIEW_REQUIRED)" "$(pr OPEN null APPROVED)"
loop --queue
check "p0-loop-hold: when gh says the required review is approved, the next session is ship and pr_waits_for is gone" bash -c '[ "$0" = 2 ] && [ "$1" = 1 ] && grep -q -- "--step ship" "$2" && [ -z "$3" ] && [ -z "$4" ] && [ "$(cat "$5")" = 0 ]' "$(ghcount)" "$(calls)" "$FC/args" "$(rec "$er" pr_waits_for)" "$(rec "$er" pr_merged_at)" "$WORK/loop.rc"

echo "  gh cannot answer"
loop_project "$WORK/nogh" ng || exit 1
bd update "$LOOP_EPIC" --unset-metadata plan_approved_at >/dev/null
en=$(validated "an epic whose pull request gh cannot see" "merge: user")
script "$(mark DONE "$en")"; ghs; for n in 1 2 3 4 5 6 7 8 9 10 11 12; do echo 1 > "$GH/$n.rc"; done
POLL=0.3 IDLE=0.0005 loop --epic "$en"
check "p0-loop-hold: when gh fails the loop goes on waiting, starts no session, and says so once" bash -c '[ "$(cat "$0")" -ge 2 ] && [ "$1" = 0 ] && [ "$(grep -c "cannot tell whether the pull request is merged" "$2")" = 1 ] && [ -z "$3" ]' "$GH/count" "$(calls)" "$WORK/loop.out" "$(rec "$en" pr_merged_at)"

echo "  a gated task that is not built"
loop_project "$WORK/defer" df || exit 1
bd update "$LOOP_EPIC" --unset-metadata plan_approved_at >/dev/null
ed=$(bd create "a finished epic with one gated task" -t epic --silent); bd update "$ed" -s in_progress --set-metadata plan_approved_at=2026-12-01T00:00:00Z >/dev/null
dt=$(bd create "built and landed" -t task --parent "$ed" --silent); bd close "$dt" >/dev/null
dg=$(bd create "needs the real maps call" -t task --parent "$ed" --silent); bd gate create --blocks "$dg" --reason "Waiting on the user: a maps key" >/dev/null 2>&1
dstep=$(koujou next "$ed" --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["step"])')
script "$(mark DONE "$ed")"; ghs
loop --epic "$ed"
check "p0-loop-hold: a finished epic with one gated unbuilt task goes on to validate without an ask" bash -c '[ "$0" = blocked ] && [ "$1" = 1 ] && grep -q -- "--step validate" "$2" && [ -z "$3" ] && [ "$4" = "[\"$5\"]" ] && [ "$(cat "$6")" = 0 ]' "$dstep" "$(calls)" "$FC/args" "$(clauses "$ed")" "$(rec "$ed" deferred)" "$dg" "$WORK/loop.rc"
finish
