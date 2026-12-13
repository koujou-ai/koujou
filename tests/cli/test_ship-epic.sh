#!/bin/bash
# Tier 1: koujou ship of an epic branch: checks, merge, deploy watch and --verify.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
K="$TESTS_DIR/../bin/koujou"   # as the tidy section before it set it

# An epic branch held by its own worktree, a deploy that is a CI run on the base, and a live check after it.
echo "  koujou ship (epic branch)"
E="$WORK/epic"; mkdir "$E" && cd "$E" && git init -q -b main
printf '# Factory profile\n\n| Purpose | Command |\n|---|---|\n| Gate | `test -f epic.txt && touch gate-ran` |\n| Deploy | merge to `main`: `.github/workflows/deploy.yml` deploys it |\n| Watch a deploy | `gh run watch <id> --exit-status` |\n\n## Git policy\n- Base branch: `main`\n- Merge: factory, as soon as the pull request is mergeable; method: merge.\n' > FACTORY.md
git add -A && git -c user.name=t -c user.email=t@example.test commit -qm "profile"; echo gate-ran >> .git/info/exclude
git init -q --bare "$WORK/epic-origin.git" && git remote add origin "$WORK/epic-origin.git" && git push -q -u origin main
git worktree add -q -b factory/ep-1 "$WORK/epic-wt" && cd "$WORK/epic-wt"
mkdir -p .github/workflows && echo "on: push" > .github/workflows/deploy.yml && echo e > epic.txt && git add -A && git -c user.name=t -c user.email=t@example.test commit -qm "Epic work"
ehead=$(git rev-parse HEAD); cd "$E"; printf 'What changed for users.\n' > "$WORK/pr.md"
mkdir -p "$WORK/ghepic"; cat > "$WORK/ghepic/gh" <<GH
#!/bin/bash
L="$WORK/ghe.log"; echo "\$*" >> "\$L"
case "\$1 \$2" in
  "pr create") echo "https://example.test/pr/11";;
  "pr list") if [[ -n "\$GH_PR_OPEN" ]]; then echo '[{"url":"https://example.test/pr/11"}]'; else echo '[]'; fi; exit 0;;
  "pr checks") [[ -n "\$GH_CHECKS_NONE" ]] && exit 1; [[ -n "\$GH_CHECKS_AFTER" && \$(grep -c "^pr checks" "\$L") -lt \$GH_CHECKS_AFTER ]] && exit 1
    if [[ -n "\$GH_CHECKS_MANY" ]]; then echo "ci 1	pass"; sleep 0.3; for i in 2 3 4 5 6 7 8 9 10 11 12 13; do echo "ci \$i	pass"; done; exit 0; fi
    echo "ci	pass"; [[ "\$*" == *--watch* && -n "\$GH_CHECKS_FAIL" ]] && exit 1; exit 0;;
  "pr view") echo "feedc0de";;
  "run list") n=\$(grep -c "^run list" "\$L"); [[ \$n -ge 2 ]] && echo 42; exit 0;;
  "run watch") exit 0;;
esac
GH
chmod +x "$WORK/ghepic/gh"
check "ship --branch refuses a branch checked out nowhere unless its gate already passed (--no-gate)" bash -c 'git branch -q loose && ! "$0" ship --branch loose --dry-run >/dev/null 2>&1 && "$0" ship --branch loose --dry-run --no-gate | grep -q "push loose"' "$K"
vc="$WORK/verify-count"
GH_CHECKS_FAIL=1 PATH="$WORK/ghepic:$PATH" "$K" ship --branch factory/ep-1 --body-file "$WORK/pr.md" > "$WORK/ship-red.out" 2>&1; red=$?
check "kj-xfm.19: ship does not merge when the pull request's checks fail" bash -c 'test "$1" != 0 && grep -q "checks failed: not merged" "$0/ship-red.out" && ! grep -q "^pr merge" "$0/ghe.log"' "$WORK" "$red"
: > "$WORK/ghe.log"
# The verify passes on its third attempt, so its limit (5 min) only stops a hang: it is never waited out.
KOUJOU_SHIP_POLL=0 KOUJOU_VERIFY_EVERY=1 PATH="$WORK/ghepic:$PATH" "$K" ship --branch factory/ep-1 --title "Epic outcome" --body-file "$WORK/pr.md" \
  --verify "echo verify >> $WORK/ghe.log; echo . >> $vc; test \$(wc -l < $vc) -ge 3" --verify-for 5 > "$WORK/ship-epic.out" 2>&1; rc=$?
check "kj-xfm.19: ship --branch factory/<id> runs the gate in the epic worktree and opens the pull request with the body file" bash -c 'test "$1" = 0 && test -e "$0/epic-wt/gate-ran" && grep -q "^pr create --base main --head factory/ep-1 --title Epic outcome --body-file $0/pr.md" "$0/ghe.log"' "$WORK" "$rc"
check "kj-xfm.19: ship waits for the checks, then merges at the head commit they passed on and deletes the remote branch" bash -c 'grep -q "^pr checks https://example.test/pr/11 --watch" "$0/ghe.log" && grep -q "^pr merge https://example.test/pr/11 --merge --match-head-commit $1" "$0/ghe.log" && test "$(grep -n "^pr checks.*--watch" "$0/ghe.log" | cut -d: -f1)" -lt "$(grep -n "^pr merge" "$0/ghe.log" | cut -d: -f1)" && ! git ls-remote --heads origin | grep -q factory/ep-1' "$WORK" "$ehead"
check "kj-xfm.19: ship watches the deploy run for the merge commit on the base, waiting for it to start" bash -c 'grep -q "^run list --branch main --commit feedc0de --workflow deploy.yml" "$0/ghe.log" && test "$(grep -c "^run list" "$0/ghe.log")" = 2 && grep -q "^run watch 42 --exit-status" "$0/ghe.log" && grep -q "deployed: run 42 passed" "$0/ship-epic.out"' "$WORK"
check "kj-xfm.19: --verify runs after the deploy and passes on the third try" bash -c 'test "$(grep -n "^run watch" "$0/ghe.log" | cut -d: -f1)" -lt "$(grep -n "^verify" "$0/ghe.log" | head -1 | cut -d: -f1)" && test "$(grep -c "^verify" "$0/ghe.log")" = 3 && grep -q "attempt 2 failed" "$0/ship-epic.out" && grep -q "passed on attempt 3" "$0/ship-epic.out"' "$WORK"
check "kj-xfm.19: ship from the main checkout with --branch leaves it on its own branch and closes no bead" bash -c 'test "$(git branch --show-current)" = main && ! grep -q "closed" "$0/ship-epic.out"' "$WORK"
# The limit is shown by the attempts it allowed, not by the seconds the whole ship took, which a busy machine stretches:
# 3 s with a second between attempts is four attempts at most. Ship reads the time between attempts with `date +%s`; the
# stand-in says one second later at each reading, so a machine of any speed gets the same attempts out of the limit (the
# real clock gives a slow one no second attempt). The 300 s only stop a hang.
mkdir -p "$WORK/clock"; printf '#!/bin/bash\n[ "$*" = +%%s ] || exec "%s" "$@"\nn=$(($(cat "$0.n" 2>/dev/null || echo 0) + 1)); echo $n > "$0.n"; echo $n\n' "$(command -v date)" > "$WORK/clock/date"; chmod +x "$WORK/clock/date"
KOUJOU_SHIP_POLL=0 KOUJOU_VERIFY_EVERY=1 PATH="$WORK/clock:$WORK/ghepic:$PATH" timeout 300 "$K" ship --branch factory/ep-1 --body-file "$WORK/pr.md" --verify false --verify-for 0.05 > "$WORK/ship-never.out" 2>&1; rc=$?
check "kj-xfm.19: a --verify that never passes fails the ship within its limit, saying so" bash -c 'test "$1" != 0 && ! grep -q "attempt 5 failed" "$0/ship-never.out" && grep -q "never passed within 0.05 min" "$0/ship-never.out" && grep -q "attempt 2 failed: false" "$0/ship-never.out"' "$WORK" "$rc"
(cd "$WORK/epic-wt" && echo "on: pull_request" > .github/workflows/ci.yml && git add -A && git -c user.name=t -c user.email=t@example.test commit -qm "CI on pull requests")
: > "$WORK/ghe.log"
GH_CHECKS_NONE=1 KOUJOU_SHIP_POLL=1 KOUJOU_SHIP_CHECKS_WAIT=2 PATH="$WORK/ghepic:$PATH" "$K" ship --branch factory/ep-1 --body-file "$WORK/pr.md" > "$WORK/ship-nocheck.out" 2>&1; rc=$?
check "kj-750: a branch whose workflows run on pull requests is not merged while no check has appeared" bash -c 'test "$1" != 0 && grep -q "no check appeared in 2s.*not merged" "$0/ship-nocheck.out" && ! grep -q "^pr merge" "$0/ghe.log"' "$WORK" "$rc"
: > "$WORK/ghe.log"
GH_CHECKS_AFTER=3 KOUJOU_SHIP_POLL=1 KOUJOU_VERIFY_EVERY=1 PATH="$WORK/ghepic:$PATH" "$K" ship --branch factory/ep-1 --body-file "$WORK/pr.md" > "$WORK/ship-late.out" 2>&1; rc=$?
check "kj-750: a check that registers late is waited for, watched, and only then is the pull request merged" bash -c 'test "$1" = 0 && grep -q "checks passed" "$0/ship-late.out" && test "$(grep -n "^pr checks.*--watch" "$0/ghe.log" | cut -d: -f1)" -lt "$(grep -n "^pr merge" "$0/ghe.log" | cut -d: -f1)"' "$WORK" "$rc"
(cd "$WORK/epic-wt" && echo more >> epic.txt && git add -A && git -c user.name=t -c user.email=t@example.test commit -qm "More epic work")
: > "$WORK/ghe.log"
GH_CHECKS_MANY=1 GH_PR_OPEN=1 KOUJOU_SHIP_POLL=1 KOUJOU_SHIP_CHECKS_WAIT=2 KOUJOU_VERIFY_EVERY=1 PATH="$WORK/ghepic:$PATH" "$K" ship --branch factory/ep-1 --body-file "$WORK/pr.md" > "$WORK/ship-many.out" 2>&1; rc=$?
check "kj-dea: a pull request with many checks is seen to have them (gh killed by a closed pipe is not 'no check'), watched and merged" bash -c 'test "$1" = 0 && grep -q "checks passed" "$0/ship-many.out" && grep -q "^pr merge" "$0/ghe.log"' "$WORK" "$rc"
check "kj-dea: run again on a branch whose pull request is open, ship takes that one up and creates none" bash -c 'grep -q "example.test/pr/11 (already open" "$0/ship-many.out" && ! grep -q "^pr create" "$0/ghe.log" && grep -q "^pr merge https://example.test/pr/11" "$0/ghe.log"' "$WORK"

finish
