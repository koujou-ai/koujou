#!/bin/bash
# p0-land: koujou land stamps land_started_at before its checks, holds the epic branch's landing lock from the first
# rebase to the last merge (a landing that queued records a landing-lock wait), and logs each check it ran with the tree.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
R="$WORK/pl"; mkdir -p "$R" && cd "$R" && git init -q -b main && bd init --non-interactive --skip-agents --prefix pl >/dev/null 2>&1
git config user.name "koujou test" && git config user.email "test@koujou.invalid"
printf '## Commands\n\n| Purpose | Command |\n|---|---|\n| Fast gate | `test ! -e broken.flag` |\n' > FACTORY.md
EV="$WORK/events"; : > "$EV"
E=$(bd create "landing side by side" -t epic --silent)
task() { # task <title>: a claimed task under the epic whose test is `sh test/<id>.sh`; prints the id
  local t; t=$(bd create "$1" -t task --parent "$E" -d d --acceptance "- x" --silent) || return 1
  bd update "$t" --claim --set-metadata accept="sh test/$t.sh" >/dev/null && echo "$t"
}
seed() { # seed <id>...: each task's file on the epic branch, wrong, so its test is red without the change
  for t in "$@"; do echo bad > "$t.txt"; done; git add -A && git commit -qm "seed $*"
}
build() { # build <id> <good|bad> [seconds]: the task's branch and worktree, its file set and a slow test named with it, committed
  local w="$WORK/wt/$1"; git worktree add -q "$w" -b "factory-task/$1" "factory/$E" && mkdir -p "$w/test" && echo "$2" > "$w/$1.txt"
  # The test sleeps (2 s unless told) so that two landings would overlap, and notes when it ran, so the order can be read afterwards.
  printf 'echo "start %s" >> "%s"; sleep %s; echo "end %s" >> "%s"\ngrep -q good %s.txt && echo "%s passes" || { echo "%s fails"; exit 1; }\n' \
    "$1" "$EV" "${3:-2}" "$1" "$EV" "$1" "$1" "$1" > "$w/test/$1.sh"
  git -C "$w" add -A && git -C "$w" commit -qm "build $1"
}
git add -A && git commit -qm base && git checkout -qb "factory/$E"
# The first's test sleeps longer: the second landing starts once that test runs, and with no lock to hold it, it would
# reach its own test while the first's two runs last, on a busy machine too.
TA=$(task "lands first"); TB=$(task "lands second"); seed "$TA" "$TB"; build "$TA" good 5; build "$TB" good
meta_of() { bd show "$1" --json | python3 -c 'import json,sys; print((json.load(sys.stdin)[0].get("metadata") or {}).get(sys.argv[1], ""))' "$2"; }
log_of() { meta_of "$E" "$1"; }

echo "  two landings at once"
koujou land "$TA" > "$WORK/a.out" 2>&1 & pa=$!
# The second starts once the first's test runs, which is under the lock: each reads the tracker before it takes the
# lock, and after a fixed head start a slow read let the second take it first. Polled; the 300 s only stop a hang, as
# does a first landing that ended without running its test.
end=$((SECONDS + 300)); until grep -qx "start $TA" "$EV" || ! kill -0 $pa 2>/dev/null || [ $SECONDS -ge $end ]; do sleep 0.1; done
koujou land "$TB" > "$WORK/b.out" 2>&1 & pb=$!
wait $pa; echo $? > "$WORK/a.rc"; wait $pb; echo $? > "$WORK/b.rc"
check "p0-land: land_started_at is earlier than merged_at" python3 -c 'import sys
from datetime import datetime
f = lambda v: datetime.fromisoformat(v.replace("Z", "+00:00"))
for s, m in zip(sys.argv[1::2], sys.argv[2::2]):
    assert s and m and f(s) < f(m), (s, m)' "$(meta_of "$TA" land_started_at)" "$(meta_of "$TA" merged_at)" "$(meta_of "$TB" land_started_at)" "$(meta_of "$TB" merged_at)"
check "p0-land: two landings started at once on one epic run one after the other" bash -c 'test "$(cat "$0/a.rc")$(cat "$0/b.rc")" = 00 &&
  git merge-base --is-ancestor "factory-task/$2" HEAD && git merge-base --is-ancestor "factory-task/$3" HEAD && python3 -c "import sys
order = [l.split()[1] for l in open(sys.argv[1]) if l.strip()]   # each test ran twice (accept, red): A, A, A, A, then B
assert order == [sys.argv[2]] * 4 + [sys.argv[3]] * 4, order" "$1" "$2" "$3"' "$WORK" "$EV" "$TA" "$TB"
check "p0-land: …and the second records a landing-lock wait, the first none" python3 -c 'import json, sys
from datetime import datetime
w = json.loads(sys.argv[1]); f = lambda v: datetime.fromisoformat(v.replace("Z", "+00:00"))
assert [x["kind"] for x in w] == ["landing-lock"] and f(w[0]["start"]) <= f(w[0]["end"]), w
assert f(w[0]["end"]) >= f(sys.argv[2]), (w, sys.argv[2])' "$(log_of waits)" "$(meta_of "$TA" merged_at)"
check "p0-land: the second's land_started_at comes after the first's merge" python3 -c 'import sys
from datetime import datetime
f = lambda v: datetime.fromisoformat(v.replace("Z", "+00:00"))
assert f(sys.argv[1]) >= f(sys.argv[2]), sys.argv[1:]' "$(meta_of "$TB" land_started_at)" "$(meta_of "$TA" merged_at)"
check "p0-land: each check a landing ran is in the check_log with the rebased tree" python3 -c 'import json, sys
log = json.loads(sys.argv[1])
for t, tree in zip(sys.argv[2::2], sys.argv[3::2]):
    got = sorted((e["kind"], e["result"], e["tree"], e["who"]) for e in log if e.get("task") == t)
    assert got == sorted((k, "pass", tree, "land") for k in ("accept", "red", "fast")), (t, got)
    assert all(isinstance(e["seconds"], (int, float)) and e["seconds"] >= 2 for e in log if e.get("task") == t and e["kind"] != "fast"), log
' "$(log_of check_log)" "$TA" "$(git rev-parse "factory-task/$TA^{tree}")" "$TB" "$(git rev-parse "factory-task/$TB^{tree}")"

echo "  a check that fails"
TC=$(task "fails its test"); seed "$TC"; build "$TC" bad
koujou land "$TC" > "$WORK/c.out" 2>&1; echo $? > "$WORK/c.rc"
check "p0-land: a check that fails is logged as fail, on the rebased tree, and the branch goes back" python3 -c 'import json, sys
log = [e for e in json.loads(sys.argv[1]) if e.get("task") == sys.argv[2]]
assert [(e["kind"], e["result"], e["tree"], e["who"]) for e in log] == [("accept", "fail", sys.argv[3], "land")], log
assert open(sys.argv[4]).read().strip() == "1"' "$(log_of check_log)" "$TC" "$(git rev-parse "factory-task/$TC^{tree}")" "$WORK/c.rc"
check "p0-land: …and a returned task still has its land_started_at, and no merged_at" bash -c 'test -n "$1" -a -z "$2"' _ "$(meta_of "$TC" land_started_at)" "$(meta_of "$TC" merged_at)"
check "p0-land: a landing that did not wait records no wait" python3 -c 'import json, sys
assert len(json.loads(sys.argv[1])) == 1' "$(log_of waits)"
finish
