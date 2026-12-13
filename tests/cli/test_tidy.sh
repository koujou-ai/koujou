#!/bin/bash
# Tier 1: koujou tidy reports stale beads and changes nothing.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  koujou tidy"
# Work ships while nobody updates the tracker (Orbitary: an issue shipped and stayed open, a merged set waited two days).
K="$TESTS_DIR/../bin/koujou"
mkdir -p "$WORK/tidy" && cd "$WORK/tidy" && git init -q -b main && git config user.name t && git config user.email t@example.test
bd init --non-interactive --skip-agents --prefix ty >/dev/null 2>&1
tmk() { bd create "$@" --silent; }
mkdir -p "$WORK/tidybin"; printf '#!/bin/bash\nexit 1\n' > "$WORK/tidybin/gh"; chmod +x "$WORK/tidybin/gh"
# Not stale: an open epic with an open child, a task in progress with a live agent, a closed task a commit names.
lepic=$(tmk "Live epic" -t epic); lkid=$(tmk "Its open child" -t task --parent "$lepic")
busy=$(tmk "Being built" -t task); bd update "$busy" -s in_progress --set-metadata agent_live="builder@$(date -u +%FT%TZ)" >/dev/null
done1=$(tmk "Done and closed" -t task); bd close "$done1" -r done >/dev/null
git commit -q --allow-empty -m "Finish the closed one ($done1)"
check "kj-xfm.23: a clean project reports nothing" bash -c 'PATH="$1:$PATH" "$0" tidy | grep -qx "nothing looks stale"' "$K" "$WORK/tidybin"
# 1. open, but a commit on the base branch names it
shipped=$(tmk "Shipped by hand" -t task)
git commit -q --allow-empty -m "Fix the export" -m "Closes $shipped."
# 2. an epic whose children are all closed
depic=$(tmk "Finished epic" -t epic); d1=$(tmk "a" -t task --parent "$depic"); d2=$(tmk "b" -t task --parent "$depic")
bd close "$d1" "$d2" -r done >/dev/null
# 3. in progress, no lease and no live agent
gone=$(tmk "Abandoned claim" -t task); bd update "$gone" -s in_progress >/dev/null
# 4. an awaiting-merge set whose pull request merged
mepic=$(tmk "Merged epic" -t epic); m1=$(tmk "built" -t task --parent "$mepic"); bd update "$m1" -s in_progress --add-label factory:awaiting-merge >/dev/null
# 5. covered by a task that is closed
cover=$(tmk "Covering task" -t task); bd close "$cover" -r done >/dev/null
covd=$(tmk "Covered issue" -t bug); bd update "$covd" --set-metadata covered_by="$cover" >/dev/null
cat > "$WORK/tidybin/gh" <<GH
#!/bin/bash
[[ "\$*" == *"--head factory/$mepic"* ]] && echo '[{"number":9,"url":"https://example.test/pr/9","mergedAt":"2026-11-26T10:00:00Z"}]' || echo '[]'
GH
before=$(bd export --readonly | python3 -c 'import sys; print("".join(sorted(sys.stdin)))'); head=$(git rev-parse HEAD)
PATH="$WORK/tidybin:$PATH" "$K" tidy > "$WORK/tidy.out" 2>&1
after=$(bd export --readonly | python3 -c 'import sys; print("".join(sorted(sys.stdin)))')
check "kj-xfm.23: an open bead named in a commit on the base branch is reported with the commit and a close command" bash -c 'grep -A3 "^$1 " "$0" | grep -q "commit on main: [0-9a-f]* Fix the export" && grep -A3 "^$1 " "$0" | grep -q "fix  bd close $1 -r"' "$WORK/tidy.out" "$shipped"
check "kj-xfm.23: an epic whose children are all closed is reported" bash -c 'grep -A3 "^$1 " "$0" | grep -q "all 2 children closed" && grep -A3 "^$1 " "$0" | grep -q "fix  bd close $1"' "$WORK/tidy.out" "$depic"
check "kj-xfm.23: an in-progress bead with no lease and no live agent is reported, with how long" bash -c 'grep -A3 "^$1 " "$0" | grep -q "no lease for [0-9]*m, no live agent" && grep -A3 "^$1 " "$0" | grep -q "fix  bd update $1 --status open"' "$WORK/tidy.out" "$gone"
check "kj-xfm.23: an awaiting-merge set whose pull request merged is reported with the pull request" bash -c 'grep -A3 "^$1 " "$0" | grep -q "factory/$2 merged .*example.test/pr/9" && grep -A3 "^$1 " "$0" | grep -q "remove-label factory:awaiting-merge && bd close $1 $2"' "$WORK/tidy.out" "$m1" "$mepic"
check "kj-xfm.23: a bead covered by a closed task is reported" bash -c 'grep -A3 "^$1 " "$0" | grep -q "covered by $2, which is closed"' "$WORK/tidy.out" "$covd" "$cover"
check "kj-xfm.23: nothing else is reported (live agent, open child, closed bead, awaiting-merge set held to its PR only)" bash -c 'test "$(grep -c "^ty-" "$0")" = 5 && grep -q "^5 bead(s) look stale" "$0"' "$WORK/tidy.out"
check "kj-xfm.23: tidy changes nothing (tracker and git identical before and after)" test "$before" = "$after" -a "$head" = "$(git rev-parse HEAD)" -a -z "$(git status --porcelain)"
printf '#!/bin/bash\nexit 1\n' > "$WORK/tidybin/gh"
check "kj-xfm.23: without a working gh the merged-set check is skipped with a note, and the rest still runs" bash -c 'o=$(PATH="$1:$PATH" "$0" tidy) && echo "$o" | grep -q "note: gh pr list failed for factory/" && echo "$o" | grep -q "^4 bead(s) look stale"' "$K" "$WORK/tidybin"
mkdir -p "$WORK/tidycode" && (cd "$WORK/tidycode" && git init -q -b trunk && git -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m "Land $gone in the product repo")
printf -- '- Base branch: `trunk`\n' > FACTORY.md
check "kj-xfm.23: --repo reads the commits of another repository, on the base branch FACTORY.md names" bash -c 'PATH="$1:$PATH" "$0" tidy --repo "$2" | grep -A3 "^$3 " | grep -q "commit on trunk: .* Land $3"' "$K" "$WORK/tidybin" "$WORK/tidycode" "$gone"
rm -f FACTORY.md

finish
