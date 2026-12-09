#!/bin/bash
# Tier 1: koujou direct, demo and ship (a branch, against a local remote and a stand-in gh).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  koujou direct / demo / ship"
K="$TESTS_DIR/../bin/koujou"
"$K" demo "$WORK/demo" dm >/dev/null 2>&1; cd "$WORK/demo"
check "demo seeds epics, a live agent, blocked work, an ask and closed work" bash -c 'test -d .beads && bd list --all --json | python3 -c "
import json,sys
d=json.load(sys.stdin)
st=[x[\"status\"] for x in d]
assert sum(x[\"issue_type\"]==\"epic\" for x in d)==2, \"epics\"
assert \"closed\" in st and \"in_progress\" in st, st
assert any(\"agent_live\" in (x.get(\"metadata\") or {}) for x in d), \"no live agent\"
assert any(\"factory:needs-user\" in (x.get(\"labels\") or []) for x in d), \"no ask\"
assert any(x.get(\"dependency_count\",0)>0 for x in d), \"no blocked task\"
"'
check "demo puts the project on no board" bash -c '! grep -qs "$0" "${KOUJOU_STATE:-$HOME/.koujou}/projects"' "$WORK/demo"
check "demo refuses a folder that is not empty" bash -c '! "$0" demo "$1"' "$K" "$WORK/demo"
did=$("$K" direct start "Fix the deploy hook" --no-branch)
check "direct start makes a claimed bead labelled factory:direct" bash -c 'bd show "$0" --json | python3 -c "
import json,sys
d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d
assert d[\"status\"]==\"in_progress\" and \"factory:direct\" in d[\"labels\"] and d[\"metadata\"][\"claimed_at\"]
"' "$did"
"$K" direct done "$did" --pr https://example.test/pr/1 --note "hook fixed" >/dev/null
check "direct done closes it with the pull request and the time" bash -c 'bd show "$0" --json | python3 -c "
import json,sys
d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d
m=d[\"metadata\"]
assert d[\"status\"]==\"closed\" and m[\"pr\"]==\"https://example.test/pr/1\" and m[\"shipped_at\"] and m[\"pr_merged_at\"], m
assert \"hook fixed\" in d[\"close_reason\"] and \"example.test\" in d[\"close_reason\"], d[\"close_reason\"]
"' "$did"
printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | `test -f x.txt && touch gate-ran` |\n| Deploy | merge to `trunk`, then `make release` in the main checkout (serves `dist/`) |\n\n## Git policy\n- Base branch: `trunk`\n- Merge: factory, as soon as the pull request is mergeable; method: rebase.\n' > FACTORY.md
git add -A >/dev/null 2>&1; git -c user.name=t -c user.email=t@example.test commit -qm "profile" >/dev/null 2>&1; git branch -M trunk
check "ship refuses on the base branch" bash -c '! "$0" ship --dry-run >/dev/null 2>&1 && "$0" ship --dry-run 2>&1 | grep -q "not the base (trunk)"' "$K"
git checkout -q -b small-fix; echo x > x.txt; git add x.txt; git -c user.name=t -c user.email=t@example.test commit -qm "Add x" >/dev/null
check "ship --dry-run reads the base, gate, method and deploy command from the profile and runs nothing" bash -c 'o=$("$0" ship --dry-run --bead dm-1) && echo "$o" | grep -q "run the gate: test -f x.txt" && test ! -e gate-ran && echo "$o" | grep -q "into trunk: Add x" && echo "$o" | grep -q -- "--rebase" && echo "$o" | grep -q "make release" && echo "$o" | grep -q "close dm-1" && test "$(git branch --show-current)" = small-fix' "$K"
echo dirty >> FACTORY.md
check "ship refuses a dirty tree" bash -c '! "$0" ship --dry-run >/dev/null 2>&1' "$K"
git checkout -q -- FACTORY.md
sed -i.bak 's/Merge: factory.*/Merge: user; method: squash/' FACTORY.md && rm -f FACTORY.md.bak && git -c user.name=t -c user.email=t@example.test commit -qam "user merges" >/dev/null
check "ship stops at the pull request when the profile says the user merges" bash -c '"$0" ship --dry-run | grep -q "the user merges" && ! "$0" ship --dry-run | grep -q "would: merge"' "$K"
# koujou's own profile: a Push line that names a remote and also says task branches are "never" pushed, a Gate row
# with two commands, a Deploy row that says none and quotes a command in its explanation (kj-jrh).
cp "$TESTS_DIR/../FACTORY.md" FACTORY.md; git -c user.name=t -c user.email=t@example.test commit -qam "koujou's own profile" >/dev/null
git branch -q main trunk 2>/dev/null
check "kj-jrh: a Push line that names a remote is pushed and opened as a pull request, not merged locally" bash -c 'o=$("$0" ship --dry-run) && echo "$o" | grep -q "would: push small-fix" && echo "$o" | grep -q "open a pull request into main" && ! echo "$o" | grep -q "merges locally"' "$K"
check "kj-jrh: a Gate row with two commands gates on the first" bash -c '"$0" ship --dry-run | grep -qx "would: run the gate: tests/run.sh"' "$K"
check "kj-jrh: a Deploy row that says none has no deploy command" bash -c '! "$0" ship --dry-run | grep -q "deploy"' "$K"
git branch -q -D main 2>/dev/null; git reset -q --hard HEAD~1

# The real path, against a local remote and a stand-in for gh that records what it was asked to do.
git checkout -q small-fix 2>/dev/null; git checkout -q -- . ; git reset -q --hard HEAD~1   # back to: factory merges, method rebase
git init -q --bare "$WORK/origin.git" && git remote add origin "$WORK/origin.git" && git push -q -u origin trunk
mkdir -p "$WORK/ghbin"; cat > "$WORK/ghbin/gh" <<GH
#!/bin/bash
echo "\$*" >> "$WORK/gh.log"
case "\$1 \$2" in "pr create") echo "https://example.test/pr/7";; "pr checks") exit 1;; esac
GH
chmod +x "$WORK/ghbin/gh"; echo gate-ran >> .git/info/exclude
git rm -q --cached x.txt && git -c user.name=t -c user.email=t@example.test commit -qm "Drop x" && rm -f x.txt
check "ship stops on a red gate, before anything is pushed" bash -c '! PATH="$1:$PATH" "$0" ship >/dev/null 2>&1 && PATH="$1:$PATH" "$0" ship 2>&1 | grep -q "gate is red" && ! git ls-remote --heads origin | grep -q small-fix && test ! -s "$2/gh.log"' "$K" "$WORK/ghbin" "$WORK"
echo x > x.txt; git add x.txt; git -c user.name=t -c user.email=t@example.test commit -qm "Add x again" >/dev/null
bid=$("$K" direct start "Ship the small fix" --no-branch)
head=$(git rev-parse HEAD)
PATH="$WORK/ghbin:$PATH" "$K" ship --bead "$bid" > "$WORK/ship.out" 2>&1
check "ship ran the gate, opened the pull request into the base and merged it by the profile's method at the pushed commit" bash -c 'test -e gate-ran && grep -q "pr create --base trunk --head small-fix" "$0/gh.log" && grep -q "pr merge https://example.test/pr/7 --rebase --match-head-commit $1" "$0/gh.log"' "$WORK" "$head"
check "ship pushed the branch, then deleted it on the remote" bash -c 'grep -q "merged (--rebase)" "$0/ship.out" && ! git ls-remote --heads origin | grep -q small-fix' "$WORK"
check "ship from the main checkout goes back to the base branch" test "$(git branch --show-current)" = trunk
check "ship closed its bead with the pull request" bash -c 'bd show "$0" --json | python3 -c "
import json,sys
d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d
assert d[\"status\"]==\"closed\" and d[\"metadata\"][\"pr\"]==\"https://example.test/pr/7\", d
"' "$bid"
check "ship names the deploy command and does not run it unasked" grep -q "deploy (in .*): make release" "$WORK/ship.out"
nid=$("$K" direct start "Work that starts on the base" 2>/dev/null)
check "direct start on the base branch makes a branch for the work" test "$(git branch --show-current)" = "direct/$nid"
git checkout -q trunk

finish
