#!/bin/bash
# koujou loop: a park asks the owner with a dialog, and the click answers it (kj-0x4).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
# the loop project and the fake claude of cli.sh, and the park helpers
K="$TESTS_DIR/../bin/koujou"; LP="$WORK/loop"; fake_claude; loop_project "$LP" || exit 1; lep=$LOOP_EPIC
PARK="$TESTS_DIR/lib/park.py"   # park.py reads and sets the parks the loop records in beads
unset KOUJOU_LOOP_IDLE_HOURS   # a parked loop waits the default --idle-hours unless a run sets them
echo "  a parked loop asks with a dialog: the plan, a needs-user bead (kj-0x4)"
export KOUJOU_STATE="$WORK/askstate" KOUJOU_LOOP_POLL_SECONDS=1
OSA="$WORK/osa"; mkdir -p "$OSA"   # a fake osascript: records each call's arguments, answers the n-th call with line n of replies
cat > "$OSA/osascript" <<'SH'
#!/bin/bash
F="$(dirname "$0")"; n=$(( $(cat "$F/n" 2>/dev/null || echo 0) + 1 )); echo $n > "$F/n"
{ echo "--- call $n"; printf '%s\n' "$@"; } >> "$F/calls"
echo "button returned:$(sed -n "${n}p" "$F/replies" 2>/dev/null), gave up:false"
SH
printf '#!/bin/bash\necho "$*" >> "%s/opened"\n' "$OSA" > "$OSA/open"; chmod +x "$OSA/osascript" "$OSA/open"
osa() { rm -f "$OSA/n" "$OSA/calls" "$OSA/opened"; printf '%s\n' "$@" > "$OSA/replies"; }
BG=; bgloop() { rm -f "$WORK/bg.rc"; (PATH="$OSA:$FC/bin:$PATH" timeout 900 "$K" loop start --epic "$1" --foreground > "$WORK/bg.out" 2>&1; echo $? > "$WORK/bg.rc") & BG=$!; }
trap '[ -n "$BG" ] && pkill -TERM -P "$BG" 2>/dev/null; rm -rf "$WORK"' EXIT   # a wait that gave up leaves no loop running
until_() { local end=$((SECONDS + 600)); while [ $SECONDS -lt $end ]; do eval "$1" && return 0; sleep 0.2; done; return 1; }   # polls the condition; 600 s only stops a hang
newepic() { local e; e=$(bd create "$1" -t epic --silent); bd update "$e" -s in_progress >/dev/null; bd create "a task of $1" -t task --parent "$e" --metadata '{"accept": "true", "lane": "[\"src/*\"]"}' --silent >/dev/null; echo "$e"; }   # its task has a command that runs and a lane, so koujou approve's plan check passes it
parked_has() { python3 "$PARK" get "$1" >/dev/null 2>&1; }

# the dialog: KOUJOU_NOTIFY cleared, a fake osascript on the PATH
ad=$(newepic "Export posts as CSV"); mkdir -p "docs/factory/ad" && printf -- '---\nstatus: draft\n---\n# R\n' > docs/factory/ad/requirements.md && printf -- '---\nstatus: draft\n---\n# P\n' > docs/factory/ad/plan.md
bd update "$ad" --spec-id docs/factory/ad/requirements.md >/dev/null 2>&1 || bd update "$ad" --set-metadata spec_id=docs/factory/ad/requirements.md >/dev/null
osa "Open plan" "Approve"; script "$(mark AWAITING-APPROVAL "$ad")" "$(mark DONE "$ad")"
KOUJOU_NOTIFY= bgloop "$ad"; until_ 'test -e "$WORK/bg.rc"'
check "kj-0x4: on AWAITING-APPROVAL the loop shows a dialog titled with the project: the epic, its tasks, buttons Later, Open plan, Approve" bash -c 'awk "/^--- call 1/{f=1;next} /^--- call/{f=0} f" "$0/calls" > "$0/c1"; grep -q "display dialog" "$0/c1" && grep -qx "koujou: loop" "$0/c1" && grep -q "$1: Export posts as CSV" "$0/c1" && grep -q "1 task(s)" "$0/c1" && [ "$(tail -3 "$0/c1" | tr "\n" ,)" = "Later,Open plan,Approve," ]' "$OSA" "$ad"
check "kj-0x4: Open plan opens the plan file and asks again, without that button" bash -c 'grep -q "docs/factory/ad/plan.md" "$0/opened" && awk "/^--- call 2/{f=1;next} /^--- call/{f=0} f" "$0/calls" | tail -2 | tr "\n" , | grep -qx "Later,Approve,"' "$OSA"
check "kj-0x4: Approve runs koujou approve, and the waiting loop goes on to the next pass" bash -c 'bd show "$1" --json | grep -q plan_approved_at && [ "$(cat "$0/count")" = 2 ] && [ "$(cat "$2")" = 0 ] && grep -q "^status: approved" docs/factory/ad/requirements.md' "$FC" "$ad" "$WORK/bg.rc"

bn=$(bd create "an epic that needs a key" -t epic --silent); bd update "$bn" -s in_progress --set-metadata plan_approved_at=2026-11-29T00:00:00Z >/dev/null
bt=$(bd create "charge cards" -t task --parent "$bn" --silent); nu=$(bd create "A Stripe test key" -t task --parent "$bn" -l factory:needs-user -d "Put STRIPE_KEY in .env.local" --silent); bd dep add "$bt" "$nu" >/dev/null
osa "Done"; script "$(mark BLOCKED "$nu")" "$(mark DONE "$bn")"; KOUJOU_NOTIFY= bgloop "$bn"; until_ 'test -e "$WORK/bg.rc"'
check "kj-0x4: a needs-user park asks what is needed and where, with Done and Later and no text field; Done runs koujou supply" bash -c 'grep -q "STRIPE_KEY in .env.local" "$0/calls" && grep -q "never in this dialog" "$0/calls" && ! grep -q "default answer" "$0/calls" && awk "/^--- call 1/{f=1;next} /^--- call/{f=0} f" "$0/calls" | tail -2 | tr "\n" , | grep -qx "Later,Done," && bd show "$1" --json | grep -q "\"status\": \"closed\"" && [ "$(cat "$2/count")" = 2 ]' "$OSA" "$nu" "$FC"

finish
