#!/bin/bash
# Trivial work stops paying for the whole run: the Direct lane and the Fast gate (kj-1vg).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
# the fake claude and the helpers the driver's section sets up
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
LP="$WORK/loop"; FC="$WORK/fakeclaude"; mkdir -p "$LP" "$FC/bin" && cd "$LP" && git init -q -b main && bd init --non-interactive --skip-agents --prefix lp >/dev/null 2>&1
python3 "$TESTS_DIR/../bin/koujou-allowlist.py" write >/dev/null; trust "$LP"  # the driver starts no pass without a valid allow-list (kj-po8.4)
lep=$(bd create "loop epic" -t epic --silent); bd update "$lep" -s in_progress --set-metadata plan_approved_at=2026-11-29T00:00:00Z >/dev/null
bd create "a task of the loop epic" -t task --parent "$lep" --silent >/dev/null   # an approved epic with work, as koujou next needs
# The fake claude plays $FC/<n>.json (its stdout) for its n-th call, after running $FC/<n>.sh and sleeping $FC/<n>.sleep
# seconds (in a child, so a killed process group shows), and exits $FC/<n>.rc; it logs every call's arguments.
cat > "$FC/bin/claude" <<'SH'
#!/bin/bash
F="$(dirname "$0")/.."; n=$(( $(cat "$F/count" 2>/dev/null || echo 0) + 1 )); echo $n > "$F/count"
printf '%s\n' "$*" >> "$F/args"; test -e "$KOUJOU_STATE/awake.pid" && echo "$n" >> "$F/awake"
[ -f "$F/$n.sh" ] && bash "$F/$n.sh"
if [ -f "$F/$n.sleep" ]; then sleep "$(cat "$F/$n.sleep")" & echo $! > "$F/sleeper"; wait; fi
cat "$F/$n.json" 2>/dev/null; exit "$(cat "$F/$n.rc" 2>/dev/null || echo 0)"
SH
printf '#!/bin/bash\necho "$*" >> "%s/gh.args"\n' "$FC" > "$FC/bin/gh"; printf '#!/bin/bash\nexec sleep 300\n' > "$FC/bin/caffeinate"
chmod +x "$FC/bin/"*
export KOUJOU_STATE="$WORK/loopstate" KOUJOU_CLAUDE="$FC/bin/claude" KOUJOU_LOOP_RETRY_SLEEP=0 KOUJOU_LOOP_RATE_SLEEP=0 KOUJOU_LOOP_NO_AWAKE=1
export KOUJOU_LOOP_IDLE_HOURS=0   # a parked epic is waited on (kj-5ch); here the wait ends at once, so each run ends at its park
mark() { printf '{"type":"result","subtype":"success","is_error":false,"result":"pass over","structured_output":{"marker":"%s","arg":"%s"%s}}' "$1" "$2" "${3:+,\"wait\":$3}"; }
textmark() { printf '{"type":"result","is_error":false,"result":"done. {\\"marker\\": \\"%s\\", \\"arg\\": \\"%s\\"}"}' "$1" "$2"; }  # in a function: bash 3.2 brace-expands it inside "$(...)"
script() { # script <marker json or ''>...: one result per call, from a clean slate
  rm -rf "$FC"/[0-9]* "$FC/count" "$FC/args" "$FC/sleeper" "$FC/gh.args" "$FC/awake" "$KOUJOU_STATE/loop"; local n=0 r
  for r in "$@"; do n=$((n+1)); printf '%s' "$r" > "$FC/$n.json"; done; }
loopd() { echo "$KOUJOU_STATE"/loop/*; }
calls() { cat "$FC/count" 2>/dev/null || echo 0; }
runloop() { PATH="$FC/bin:$PATH" timeout 300 "$K" loop start --epic "$lep" --foreground "$@" > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }   # the limit only stops a hang
logok() { python3 - "$(loopd)/log" "$@" <<'PY'
import json, sys
lines = [json.loads(l) for l in open(sys.argv[1])]
want = sys.argv[2:]
assert [f"{l['marker'] or '-'}:{l['result']}" for l in lines] == want, lines
assert all({"time", "epic", "marker", "arg", "duration_s", "result"} <= set(l) for l in lines), lines
PY
}
PARK="$TESTS_DIR/lib/park.py"   # park.py reads and sets the parks the loop records in beads
export KOUJOU_STATE="$WORK/state"; unset KOUJOU_CLAUDE KOUJOU_LOOP_RETRY_SLEEP KOUJOU_LOOP_RATE_SLEEP KOUJOU_LOOP_NO_AWAKE KOUJOU_LOOP_IDLE_HOURS

echo "  trivial work stops paying for the whole run (kj-1vg)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR; export KOUJOU_STATE="$WORK/state-direct"
DR="$WORK/direct"; mkdir "$DR" && cd "$DR" && git init -q -b main && bd init --non-interactive --skip-agents --prefix dr >/dev/null 2>&1; trust "$DR"
dstep() { "$K" next "$@" --json | python3 -c "import json,sys; r=json.load(sys.stdin); print(r['step'], ' '.join(r['ready']))"; }
de=$(bd create "Fix a README sentence" -t epic -p 1 --silent); bd update "$de" --set-metadata lane=direct >/dev/null
check "kj-1vg.1: an epic sized Direct (lane=direct) is the direct step, with no plan approval and no tasks, itself ready" test "$(dstep $de)" = "direct $de"
check "kj-1vg.1: next --queue lists the Direct epic though no plan was approved" bash -c '"$0" next --queue --json | python3 -c "import json,sys; assert [(r[\"epic\"], r[\"step\"]) for r in json.load(sys.stdin)]==[(sys.argv[1], \"direct\")]" "$1"' "$K" $de
dg=$(bd gate create --blocks $de --reason "Waiting on the user: access" 2>/dev/null | sed -n 's/.*Created gate \([^ ]*\).*/\1/p')
check "kj-1vg.1: a Direct epic behind a gate is blocked, naming it" bash -c '[ -n "$1" ] && "$0" next "$2" | grep -q "^blocked: .*$1"' "$K" "$dg" $de
bd gate resolve $dg >/dev/null 2>&1 || bd close $dg >/dev/null
bd update $de --set-metadata shipped_at=2026-11-29T00:00:00Z >/dev/null
check "kj-1vg.1: a shipped Direct epic is done, with no retro step" test "$(dstep $de)" = "done "
# the loop driver runs a pass on a Direct epic (it is not parked as awaiting approval) and DONE ends it; the limit only
# stops a hang: with many test files at once the run's bd calls take seconds each
dl=$(bd create "Another sentence" -t epic --silent); bd update "$dl" --set-metadata lane=direct >/dev/null
python3 "$TESTS_DIR/../bin/koujou-allowlist.py" write >/dev/null
script "$(mark DONE "$dl")"
(export KOUJOU_CLAUDE="$FC/bin/claude" KOUJOU_LOOP_NO_AWAKE=1; PATH="$FC/bin:$PATH" timeout 300 "$K" loop start --epic "$dl" --foreground > "$WORK/dloop.out" 2>&1; echo $? > "$WORK/dloop.rc")
check "kj-1vg.1: the loop runs a headless pass on a Direct epic (step direct) and ends on its DONE" bash -c '[ "$(cat "$0/count")" = 1 ] && [ "$(cat "$1")" = 0 ] && head -1 "$0/args" | grep -q "^-p /factory-run $2 --headless" && grep -q "(step: direct)" "$3"' "$FC" "$WORK/dloop.rc" "$dl" "$WORK/dloop.out"

# koujou ship runs the profile's Fast gate for a Markdown-only diff, the full gate otherwise
FG="$WORK/fastgate"; mkdir "$FG" && cd "$FG" && git init -q -b main
printf '# P\n\n| Purpose | Command |\n|---|---|\n| Gate | `touch full-ran` |\n| Fast gate | `touch fast-ran` |\n\n## Git policy\n- Base branch: `main`\n- Push: never (no remote)\n- Integration: local merge into base\n' > FACTORY.md
printf 'full-ran\nfast-ran\n' > .gitignore; echo '# R' > README.md; echo 'x' > code.sh
git add -A && git -c user.name=t -c user.email=t@example.test commit -qm base
git worktree add -q -b docs "$WORK/fg-docs" && echo 'more' >> "$WORK/fg-docs/README.md" && git -C "$WORK/fg-docs" -c user.name=t -c user.email=t@example.test commit -qam "docs only"
git worktree add -q -b code "$WORK/fg-code" && echo 'y' >> "$WORK/fg-code/code.sh" && echo 'more' >> "$WORK/fg-code/README.md" && git -C "$WORK/fg-code" -c user.name=t -c user.email=t@example.test commit -qam "code and docs"
check "kj-1vg.2: ship --dry-run on a Markdown-only diff would run the Fast gate" bash -c '"$0" ship --branch docs --dry-run | grep -q "would: run the gate: touch fast-ran"' "$K"
check "kj-1vg.2: ship --dry-run on a diff with code would run the full gate" bash -c '"$0" ship --branch code --dry-run | grep -q "would: run the gate: touch full-ran"' "$K"
check "kj-1vg.2: ship of a Markdown-only branch runs only the Fast gate, where the branch is checked out, then merges" bash -c '"$0" ship --branch docs | grep -q "merged docs into main" && test -e "$1/fast-ran" && test ! -e "$1/full-ran"' "$K" "$WORK/fg-docs"
sed -i.bak '/Fast gate/d' FACTORY.md && rm -f FACTORY.md.bak && git -c user.name=t -c user.email=t@example.test commit -qam "no fast gate"
git worktree add -q -b docs2 "$WORK/fg-docs2" && echo 'again' >> "$WORK/fg-docs2/README.md" && git -C "$WORK/fg-docs2" -c user.name=t -c user.email=t@example.test commit -qam "docs again"
check "kj-1vg.2: with no Fast gate row a Markdown-only diff runs the full gate" bash -c '"$0" ship --branch docs2 --dry-run | grep -q "would: run the gate: touch full-ran"' "$K"
export KOUJOU_STATE="$WORK/state"

finish
