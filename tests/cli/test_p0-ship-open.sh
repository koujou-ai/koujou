#!/bin/bash
# p0-ship-open: koujou ship run again on a branch whose pull request is already open takes that pull request up and
# opens none; with a required review it merges once gh says the review is approved, and stops and stamps until then;
# a pass (factory/pass-<n>) is held by an open factory:one-way bead labelled factory:pass-<n>.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
G() { git -c user.name=t -c user.email=t@example.test "$@"; }
mt() { bd show "$1" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print((d.get("metadata") or {}).get(sys.argv[1], ""))' "$2"; }
export K; export -f mt

P="$WORK/p"; mkdir -p "$P" && cd "$P" && git init -q -b main && bd init --non-interactive --skip-agents --prefix so >/dev/null 2>&1 || exit 1
profile() { # profile <merge line> [<review line>]: the project's FACTORY.md, committed on main
  printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | `true` |\n\n## Git policy\n- Base branch: `main`\n- %s\n%s' "$1" "${2:+- $2
}" > FACTORY.md; G add FACTORY.md && G commit -qm "profile: $1 $2" >/dev/null; }
FM="Merge: factory, as soon as the pull request is mergeable; method: squash."
REVIEW="Required human review on pull requests: alice (the team lead)."
profile "$FM"
git init -q --bare "$WORK/origin.git" && git remote add origin "$WORK/origin.git" && git push -q -u origin main
# A gh that logs every call and answers from files: $WORK/gh.open is the open pull request list (gh pr create then
# fails, as the real one does for a branch that has one), $WORK/gh.review the review decision; no checks; merges.
mkdir -p "$WORK/ghbin"; cat > "$WORK/ghbin/gh" <<GH
#!/bin/bash
echo "\$*" >> "$WORK/gh.log"
case "\$1 \$2" in
  "pr list") cat "$WORK/gh.open" 2>/dev/null || echo '[]';;
  "pr create") [ -s "$WORK/gh.open" ] && { echo "a pull request for branch already exists" >&2; exit 1; }
    echo "https://example.test/pr/\$(grep -c '^pr create' "$WORK/gh.log")";;
  "pr view") printf '{"reviewDecision":"%s"}\n' "\$(cat "$WORK/gh.review" 2>/dev/null || echo REVIEW_REQUIRED)";;
  "pr checks") exit 1;;
  "pr merge") exit 0;;
esac
GH
chmod +x "$WORK/ghbin/gh"
branch() { G branch -q "$1" main && G checkout -q "$1" && echo "$1" > "f-${1//\//-}.txt" && G add -A && G commit -qm "work on $1" && G checkout -q main; }
ship() { PATH="$WORK/ghbin:$PATH" "$K" ship --branch "$1" --no-gate "${@:2}"; }
opened() { printf '[{"url":"%s"}]\n' "$1" > "$WORK/gh.open"; }
fresh() { : > "$WORK/gh.log"; rm -f "$WORK/gh.open" "$WORK/gh.review"; }
export -f ship; export WORK

echo "  a ship run again on an open pull request"
fresh; branch direct/again
profile "Merge: user; method: squash."
ship direct/again > "$WORK/first.out" 2>&1
opened https://example.test/pr/1; profile "$FM"; : > "$WORK/gh.log"
ship direct/again > "$WORK/again.out" 2>&1; rc=$?
check "p0-ship-open: ship on a branch with an open pull request opens no second one and merges it" bash -c 'test "$1" = 0 && grep -q "pull request: https://example.test/pr/1" "$0/again.out" && ! grep -q "^pr create" "$0/gh.log" && grep -q "^pr merge https://example.test/pr/1 --squash --match-head-commit" "$0/gh.log" && grep -q "merged (--squash)" "$0/again.out"' "$WORK" "$rc"
check "p0-ship-open: the dry run on that branch says it uses the open pull request, and asks gh nothing that changes it" bash -c ': > "$0/gh.log"; o=$(ship direct/again --dry-run) && echo "$o" | grep -q "would: use the pull request already open into main, and open none: https://example.test/pr/1" && ! echo "$o" | grep -q "would: open a pull request" && echo "$o" | grep -q "would: wait for its checks" && ! grep -qvE "^pr (list|view)" "$0/gh.log"' "$WORK"

echo "  a required review, waited on and then given"
fresh; er=$(bd create "reviewed by a person" -t epic --silent); branch "factory/$er"
profile "$FM" "$REVIEW"
ship "factory/$er" > "$WORK/rv1.out" 2>&1
first=$(mt "$er" pr_opened_at); sleep 1; opened https://example.test/pr/1; : > "$WORK/gh.log"
ship "factory/$er" > "$WORK/rv2.out" 2>&1; rc=$?
check "p0-ship-open: run again with the required review not approved, ship opens none, stops, stamps required review, and keeps when it was opened" bash -c 'test "$2" = 0 && grep -q "requires a human review (alice" "$1/rv2.out" && ! grep -qE "^pr (create|merge)" "$1/gh.log" && grep -q "^pr view https://example.test/pr/1 --json reviewDecision" "$1/gh.log" && [ "$(mt "$0" pr_waits_for)" = "required review" ] && [ "$(mt "$0" pr)" = https://example.test/pr/1 ] && [ -n "$3" ] && [ "$(mt "$0" pr_opened_at)" = "$3" ]' "$er" "$WORK" "$rc" "$first"
check "p0-ship-open: the dry run stops there while the review is not approved, and goes on to the checks and the merge once it is" bash -c 'rm -f "$0/gh.review"; o=$(ship "factory/$1" --dry-run) && echo "$o" | grep -q "would: stop there (.*human review (alice" && ! echo "$o" | grep -q "would: wait for its checks" && echo APPROVED > "$0/gh.review" && : > "$0/gh.log" && o=$(ship "factory/$1" --dry-run) && echo "$o" | grep -q "would: go on, the required review (alice (the team lead)) is approved" && echo "$o" | grep -q "would: wait for its checks, merge it" && ! grep -qvE "^pr (list|view)" "$0/gh.log"' "$WORK" "$er"
echo APPROVED > "$WORK/gh.review"; : > "$WORK/gh.log"; ship "factory/$er" > "$WORK/rv3.out" 2>&1; rc=$?
check "p0-ship-open: with the required review approved ship merges the open pull request" bash -c 'test "$1" = 0 && grep -q "is approved: going on" "$0/rv3.out" && ! grep -q "^pr create" "$0/gh.log" && grep -q "^pr merge https://example.test/pr/1 --squash --match-head-commit" "$0/gh.log" && grep -q "merged (--squash)" "$0/rv3.out"' "$WORK" "$rc"

echo "  the one-way hold of a pass"
fresh; profile "$FM"
rp=$(bd create "Factory pass 4 (run record)" -t task -l factory:run,factory:pass-4 --silent)
ho=$(bd create "drop the legacy column" -t task -l factory:pass-4,factory:one-way --silent)
branch factory/pass-4
check "p0-ship-open: the dry run of a pass with an open one-way bead stops before the merge" bash -c 'o=$(ship factory/pass-4 --dry-run) && echo "$o" | grep -q "would: stop there (held: one-way decision $0 is open" && ! echo "$o" | grep -q "would: wait for its checks"' "$ho"
ship factory/pass-4 > "$WORK/pass.out" 2>&1; rc=$?
check "p0-ship-open: a pass with an open one-way bead is held: not merged, and the hold is stamped on its run record" bash -c 'test "$3" = 0 && grep -q "held: one-way decision $1 is open" "$2/pass.out" && ! grep -q "^pr merge" "$2/gh.log" && [ "$(mt "$0" pr_waits_for)" = "one-way hold" ]' "$rp" "$ho" "$WORK" "$rc"
bd close "$ho" -r released >/dev/null; opened https://example.test/pr/1; : > "$WORK/gh.log"
ship factory/pass-4 > "$WORK/pass2.out" 2>&1; rc=$?
check "p0-ship-open: once the hold is closed the pass ships again on its open pull request and merges it" bash -c 'test "$1" = 0 && ! grep -q "held:" "$0/pass2.out" && ! grep -q "^pr create" "$0/gh.log" && grep -q "^pr merge https://example.test/pr/1 " "$0/gh.log"' "$WORK" "$rc"

finish
