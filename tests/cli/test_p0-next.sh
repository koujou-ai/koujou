#!/bin/bash
# p0-next: koujou ship stamps pr, pr_opened_at and pr_waits_for on the run when it stops for a person (Merge: user, a
# required human review, a one-way hold); koujou next answers blocked on such a run until pr_merged_at (or, for a hold,
# its release); koujou defer moves an unbuilt gated task out of a finished run as factory:deferred, gate kept, recorded.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
G() { git -c user.name=t -c user.email=t@example.test "$@"; }
now() { date -u +%FT%TZ; }
mt() { bd show "$1" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print((d.get("metadata") or {}).get(sys.argv[1], ""))' "$2"; }
nx() { "$K" next "$@" --json | python3 -c "import json,sys; r=json.load(sys.stdin); print(r['step'], '|', ' '.join(r['blocked_by']), '|', r['detail'])"; }
step() { nx "$@" | cut -d' ' -f1; }
export K; export -f mt nx step now

P="$WORK/p"; mkdir -p "$P" && cd "$P" && git init -q -b main && bd init --non-interactive --skip-agents --prefix nx >/dev/null 2>&1 || exit 1
profile() { # profile <merge line> [<review line>]: the project's FACTORY.md, committed on main
  printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | `true` |\n\n## Git policy\n- Base branch: `main`\n- %s\n%s' "$1" "${2:+- $2
}" > FACTORY.md; G add FACTORY.md && G commit -qm "profile: $1 $2" >/dev/null; }
profile "Merge: factory, as soon as the pull request is mergeable; method: squash."
git init -q --bare "$WORK/origin.git" && git remote add origin "$WORK/origin.git" && git push -q -u origin main
mkdir -p "$WORK/ghbin"; cat > "$WORK/ghbin/gh" <<GH
#!/bin/bash
echo "\$*" >> "$WORK/gh.log"
case "\$1 \$2" in "pr create") echo "https://example.test/pr/\$(grep -c '^pr create' "$WORK/gh.log")";; "pr checks") exit 1;; esac
GH
chmod +x "$WORK/ghbin/gh"
validated() { # validated <title> [label]: an approved epic (or, with a pass label, a run record) whose one task is closed and which is validated
  local e t; if [[ -n "${2:-}" ]]; then e=$(bd create "$1" -t task -l factory:run,"$2" --silent); t=$(bd create "its task" -t task -l "$2" --silent)
  else e=$(bd create "$1" -t epic --silent); t=$(bd create "its task" -t task --parent "$e" --silent); fi
  bd update "$e" --set-metadata plan_approved_at=2026-12-01T00:00:00Z --set-metadata validated_at=2999-01-01T00:00:00Z >/dev/null
  bd close "$t" -r done >/dev/null; echo "$e"; }
branch() { G branch -q "$1" main && G checkout -q "$1" && echo "$1" > "f-${1//\//-}.txt" && G add -A && G commit -qm "work on $1" && G checkout -q main; }
ship() { PATH="$WORK/ghbin:$PATH" "$K" ship --branch "$1" --no-gate "${@:2}"; }
export -f ship; export WORK

echo "  koujou ship stamps the run when it stops for a person"
eu=$(validated "merged by the user"); branch "factory/$eu"
profile "Merge: user; method: squash."
ship "factory/$eu" > "$WORK/ship-user.out" 2>&1
check "p0-next: Merge: user stamps pr, pr_opened_at and pr_waits_for=merge: user on the epic, and merges nothing" bash -c 'grep -q "the user merges: stopping here" "$1/ship-user.out" && [ "$(mt "$0" pr)" = https://example.test/pr/1 ] && [ "$(mt "$0" pr_waits_for)" = "merge: user" ] && [ -n "$(mt "$0" pr_opened_at)" ] && ! grep -q "^pr merge" "$1/gh.log"' "$eu" "$WORK"
mkdir -p "$WORK/countbd"   # a bd that logs each call, then runs the bd of the PATH as it was (a stand-in included)
printf '#!/bin/bash\necho "$1" >> "%s/bd.calls"\nPATH="%s" exec bd "$@"\n' "$WORK" "$PATH" > "$WORK/countbd/bd"; chmod +x "$WORK/countbd/bd"
check "p0-next: next on that epic still reads beads once (bd export) and writes nothing" bash -c 'rm -f "$1/bd.calls"; PATH="$1/countbd:$PATH" "$K" next "$0" --json | grep -q "\"step\": \"blocked\"" && [ "$(cat "$1/bd.calls")" = export ]' "$eu" "$WORK"
check "p0-next: an epic whose pull request waits for the user is blocked, naming the pull request, the reason and the epic, until pr_merged_at" bash -c 'nx "$0" | grep -q "^blocked | $0 | .*https://example.test/pr/1.*merge: user" &&
  bd update "$0" --set-metadata pr_merged_at="$(now)" >/dev/null && nx "$0" | grep -q "^ship .*no shipped_at"' "$eu"

er=$(validated "reviewed by a person"); branch "factory/$er"
FM="Merge: factory, as soon as the pull request is mergeable; method: squash."; export FM; export -f profile G
check "p0-next: the dry run stops at the pull request for a review line that names someone, not for one that says none" bash -c 'profile "$FM" "Required human review on pull requests: none. The factory never approves its own pull request." && ship "factory/$0" --dry-run | grep -q "would: wait for its checks" &&
  profile "$FM" "Required human review on pull requests: alice (the team lead)." && o=$(ship "factory/$0" --dry-run) && echo "$o" | grep -q "would: stop there (.*human review (alice (the team lead))" && ! echo "$o" | grep -q "would: wait for its checks"' "$er"
: > "$WORK/gh.log"; ship "factory/$er" > "$WORK/ship-review.out" 2>&1; rc=$?
check "p0-next: a required review stops once the pull request is open, says why, stamps required review, and tries no merge" bash -c 'test "$2" = 0 && grep -q "requires a human review (alice" "$1/ship-review.out" && [ "$(mt "$0" pr_waits_for)" = "required review" ] && [ "$(mt "$0" pr)" = https://example.test/pr/1 ] && ! grep -q "^pr merge" "$1/gh.log"' "$er" "$WORK" "$rc"
check "p0-next: an epic waiting on a required review is blocked with that reason" bash -c 'nx "$0" | grep -q "^blocked | $0 | .*(required review)"' "$er"
profile "$FM"

eo=$(validated "held by a one-way change"); branch "factory/$eo"
ho=$(bd create "drop the legacy column" -t task --parent "$eo" -l factory:one-way,factory:awaiting-merge --silent)
bd gate create --blocks "$ho" --reason "one-way: drops a column" >/dev/null
: > "$WORK/gh.log"; ship "factory/$eo" > "$WORK/ship-hold.out" 2>&1
check "p0-next: an open one-way hold stamps pr_waits_for=one-way hold and merges nothing" bash -c 'grep -q "held: one-way decision $1" "$2/ship-hold.out" && [ "$(mt "$0" pr)" = https://example.test/pr/1 ] && [ "$(mt "$0" pr_waits_for)" = "one-way hold" ] && [ -n "$(mt "$0" pr_opened_at)" ] && ! grep -q "^pr merge" "$2/gh.log"' "$eo" "$ho" "$WORK"
check "p0-next: an epic held by an open one-way bead is blocked with that reason, and at ship again after the release" bash -c 'nx "$0" | grep -q "^blocked | $0 | .*(one-way hold)" &&
  "$K" release "$1" >/dev/null 2>&1 && [ "$(step "$0")" = ship ] && [ -z "$(mt "$0" pr_merged_at)" ]' "$eo" "$ho"

rp=$(validated "Factory pass 3 (run record)" factory:pass-3); branch factory/pass-3
profile "Merge: user; method: squash."
ship factory/pass-3 > "$WORK/ship-pass.out" 2>&1
branch direct/side; ship direct/side > "$WORK/ship-side.out" 2>&1
check "p0-next: a pass's stop is stamped on its run record and the pass is blocked; a branch that is no run's stamps nothing" bash -c '[ "$(mt "$0" pr_waits_for)" = "merge: user" ] && nx --label factory:pass-3 | grep -q "^blocked | $0 | .*merge: user" &&
  grep -q "the user merges" "$1/ship-side.out" && [ "$(bd list --all --json | python3 -c "import json,sys; print(sum(1 for d in json.load(sys.stdin) if (d.get(\"metadata\") or {}).get(\"pr_waits_for\")))")" = 4 ]' "$rp" "$WORK"

echo "  koujou defer"
labelled() { bd show "$1" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print(" ".join(d.get("labels") or []), "|", d.get("parent") or "")'; }
export -f labelled
gate_of() { bd gate create --blocks "$1" --reason "$2" 2>/dev/null | sed -n 's/.*Created gate \([^ ]*\).*/\1/p'; }
de=$(bd create "a finished epic with gated work" -t epic --silent); bd update "$de" --set-metadata plan_approved_at=2026-12-01T00:00:00Z >/dev/null
d1=$(bd create "built and landed" -t task --parent "$de" --silent)
dg=$(bd create "needs the real maps call" -t task --parent "$de" --silent); dgg=$(gate_of "$dg" "Waiting on the user: a maps key")
dt=$(bd create "behind the gated task" -t task --parent "$de" --silent); bd dep add "$dt" "$dg" >/dev/null
dn=$(bd create "P1: sync key in .env.local" -t task --parent "$de" -l factory:needs-user --silent); gate_of "$dn" "Waiting on the user: sync key" >/dev/null
dk=$(bd create "behind the ask" -t task --parent "$de" --silent); bd dep add "$dk" "$dn" >/dev/null
check "p0-next: defer moves nothing while a task of the epic can still be built" bash -c 'o=$("$K" defer "$0"); rc=$?; [ $rc = 1 ] && echo "$o" | grep -q "nothing to defer" && labelled "$1" | grep -q "| $0$" && [ -z "$(mt "$0" deferred)" ]' "$de" "$dg"
bd close "$d1" -r landed >/dev/null
"$K" defer "$de" > "$WORK/defer.out"; drc=$?
check "p0-next: defer moves each unbuilt task behind a gate or an ask out as factory:deferred, says so, exits 0 and keeps the gate" bash -c 'test "$1" = 0 && bd show "$6" --json | grep -q "\"status\": \"open\"" && for t in "$2" "$3" "$4" "$5"; do labelled "$t" | grep -q "factory:deferred.* | $" && grep -q "^deferred $t " "$0" || exit 1; done' "$WORK/defer.out" "$drc" "$dg" "$dt" "$dn" "$dk" "$dgg"
check "p0-next: defer records the ids on the epic's deferred" bash -c 'mt "$0" deferred | python3 -c "import json,sys; assert sorted(json.load(sys.stdin)) == sorted(sys.argv[1:])" "$1" "$2" "$3" "$4"' "$de" "$dg" "$dt" "$dn" "$dk"
check "p0-next: after the defer the epic is at validate" test "$(step "$de")" = validate
check "p0-next: a second defer has nothing to move and exits 1" bash -c '"$K" defer "$0" >/dev/null; [ $? = 1 ]' "$de"

se=$(bd create "an epic with a stuck task and a one-way hold" -t epic --silent); bd update "$se" --set-metadata plan_approved_at=2026-12-01T00:00:00Z >/dev/null
sb=$(bd create "built, waits for the release" -t task --parent "$se" --silent)
sw=$(bd create "Drop the legacy column" -t decision --parent "$se" -l factory:decision,factory:one-way --silent); gate_of "$sw" "one-way: drops a column" >/dev/null
bd dep add "$sb" "$sw" >/dev/null; bd update "$sb" -s in_progress --set-metadata built_at=2026-12-01T00:00:00Z >/dev/null
ss=$(bd create "stuck after three attempts" -t task --parent "$se" -l factory:stuck --silent); gate_of "$ss" "help needed: the build keeps failing" >/dev/null
sbs=$(bd create "behind the stuck task" -t task --parent "$se" --silent); bd dep add "$sbs" "$ss" >/dev/null
sg=$(bd create "gated beside them" -t task --parent "$se" --silent); gate_of "$sg" "Waiting on the user: a token" >/dev/null
"$K" defer "$se" > "$WORK/defer2.out"; src=$?
check "p0-next: defer moves the gated task but leaves the built task behind a one-way hold, the stuck task and the task behind it; the epic stays blocked" bash -c 'test "$1" = 0 && labelled "$2" | grep -q "factory:deferred" && for t in "$3" "$4" "$5"; do labelled "$t" | grep -q "factory:deferred" && exit 1; labelled "$t" | grep -q "| $0$" || exit 1; done && [ "$(step "$0")" = blocked ]' "$se" "$src" "$sg" "$sb" "$ss" "$sbs"

pr=$(bd create "Factory pass 5 (run record)" -t task -l factory:run,factory:pass-5 --silent); bd update "$pr" --set-metadata plan_approved_at=2026-12-01T00:00:00Z >/dev/null
pd=$(bd create "pass work done" -t task -l factory:pass-5 --silent); bd close "$pd" -r landed >/dev/null
pg=$(bd create "pass work behind a gate" -t task -l factory:pass-5 --silent); gate_of "$pg" "Waiting on the user: a key" >/dev/null
check "p0-next: defer --label factory:pass-<n> moves the pass's gated task and records it on the run record" bash -c '"$K" defer --label factory:pass-5 >/dev/null && labelled "$1" | grep -q "factory:deferred" && [ "$(mt "$0" deferred)" = "[\"$1\"]" ] && [ "$(step --label factory:pass-5)" = validate ]' "$pr" "$pg"
check "p0-next: defer with no argument prints its usage and exits 2" bash -c '"$K" defer 2>&1 | grep -q "^usage: koujou defer" && { "$K" defer >/dev/null 2>&1; [ $? = 2 ]; }'

finish
