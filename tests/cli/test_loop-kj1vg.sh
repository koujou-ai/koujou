#!/bin/bash
# Fixes from the loop run on koujou itself (kj-1vg): filtered runs, trust, notify, loop status, approve.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  fixes from the loop run on koujou itself (kj-1vg)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR; export KOUJOU_STATE="$WORK/kj1vg-state"
# KOUJOU_CHECK runs only the sections its checks need; a section a kept one leans on runs too, and a failing filtered
# run runs every section before it fails
SX="$WORK/sections"; mkdir -p "$SX" && cd "$SX"
cat > "$SX/t.sh" <<SH
. "$TESTS_DIR/lib/expect.sh"; only_sections "\$0"
M="$SX"
echo "  one"
cd "\$M"
X=1
echo "  two"
cd "\$M"
touch "\$M/two-ran"; check "other" true
echo "  three"
cd "\$M"
check "probe uses one" test "\$X" = 1
echo "  four"
cd "\$M"
check "probe needs two's file" test -e "\$M/two-ran"
echo "  five"
cd "\$M"
check "probe fails" false

finish
SH
check "kj-1vg.3: a filtered run skips sections with no matching check, keeping one whose variable a kept section uses" bash -c 'o=$(KOUJOU_CHECK="uses one" bash "$0/t.sh") && echo "$o" | grep -q "ok    probe uses one" && test ! -e "$0/two-ran" && ! echo "$o" | grep -q "  two"' "$SX"
check "kj-1vg.3: a filtered run that fails runs every section before it counts (a dependency the reading missed)" bash -c 'rm -f "$0/two-ran"; o=$(KOUJOU_CHECK="needs two" bash "$0/t.sh") && echo "$o" | grep -q "running every section" && echo "$o" | grep -q "ok    probe needs two"' "$SX"
check "kj-1vg.3: a check that fails in every section still fails" bash -c '! KOUJOU_CHECK="probe fails" bash "$0/t.sh" >/dev/null' "$SX"
# headless claude drops the allow-list of a workspace it has not trusted; check and init say so
TR="$WORK/trusty"; mkdir "$TR" && cd "$TR" && git init -q -b main && "$K" init >/dev/null 2>&1
check "kj-1vg.6: allowlist check fails a workspace Claude Code has not trusted, saying how to trust it" bash -c 'o=$("$0" allowlist check); test $? = 1 && echo "$o" | grep -q "not trusted" && echo "$o" | grep -q "hasTrustDialogAccepted" && echo "$o" | grep -q "$1/.claude.json"' "$K" "$CLAUDE_CONFIG_DIR"
check "kj-1vg.6: init notes an untrusted workspace" bash -c '"$0" init 2>&1 | grep -q "note .*not trusted"' "$K"
trust "$TR"
check "kj-1vg.6: once trusted (\$CLAUDE_CONFIG_DIR/.claude.json), allowlist check passes and init is quiet about it" bash -c '"$0" allowlist check | grep -q "allow rules" && ! "$0" init 2>&1 | grep -q "not trusted"' "$K"
NB="$WORK/kj1vg-bin"; mkdir -p "$NB"; printf '#!/bin/bash\necho called >> "%s/osascript.calls"\n' "$WORK" > "$NB/osascript"; chmod +x "$NB/osascript"
check "kj-1vg.6: with KOUJOU_NOTIFY=log (set for every test) notify writes the log and shows no desktop notification" bash -c 'PATH="$0:$PATH" "$1" notify "t" "m" && grep -q "	t	m$" "$KOUJOU_STATE/notifications.log" && test ! -e "$2/osascript.calls" && test "$KOUJOU_NOTIFY" = log' "$NB" "$K" "$WORK"
# koujou loop status re-reads the step while a pass runs, instead of the one from the pass's start
"$K" loop status >/dev/null 2>&1; LD=$(echo "$KOUJOU_STATE"/loop/*)
printf '{"status": "pass running", "epic": "tr-1", "step": "awaiting-approval", "started": "2026-11-29T00:00:00Z"}' > "$LD/state.json"
printf '{"pid": %s}' $$ > "$LD/lock"; printf '#!/bin/bash\necho %s\n' "'{\"epic\": \"tr-1\", \"step\": \"wave\", \"detail\": \"2 ready\"}'" > "$NB/next"; chmod +x "$NB/next"
check "kj-1vg.7: loop status shows a running pass's current step, and the one it began at" bash -c 'o=$(KOUJOU_NEXT="$1/next" "$0" loop status); echo "$o" | grep -q "^epic: tr-1  step: wave  (2 ready)  \[pass began at: awaiting-approval\]"' "$K" "$NB"
rm -f "$LD/lock"
# approve commits the plan on the epic worktree even when the pass has not committed (or added) it yet
AP="$WORK/approve"; mkdir "$AP" && cd "$AP" && git init -q -b main && bd init --non-interactive --skip-agents --prefix ap >/dev/null 2>&1
git -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m base
ae=$(bd create "an epic planned headless" -t epic --silent)
git worktree add -q -b "factory/$ae" "$WORK/approve-epic" && mkdir -p "$WORK/approve-epic/docs/factory/y" && printf -- '---\nstatus: draft\n---\n# R\n' > "$WORK/approve-epic/docs/factory/y/requirements.md"
bd update "$ae" --spec-id docs/factory/y/requirements.md >/dev/null 2>&1 || bd update "$ae" --set-metadata spec_id=docs/factory/y/requirements.md >/dev/null
check "kj-fb7: approve commits a plan the epic worktree has not added to git yet" bash -c 'git -C "$2" config user.name t; git -C "$2" config user.email t@example.test; "$0" approve "$1" >/dev/null 2>&1; git -C "$2" log -1 --format=%s | grep -q "Plan approved ($1" && git -C "$2" show HEAD:docs/factory/y/requirements.md | grep -qx "status: approved"' "$K" "$ae" "$WORK/approve-epic"

finish
