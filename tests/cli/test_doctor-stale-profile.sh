#!/bin/bash
# Tier 1: koujou doctor warns about a stale profile (kj-xfm.2).
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd
K="$TESTS_DIR/../bin/koujou"   # as the kj-xfm.4 section before it set it

echo "  koujou doctor: a stale profile (kj-xfm.2)"
mkdir -p "$WORK/stale" && cd "$WORK/stale" && git init -q -b main
sed -e 's/^- Merge: .*/- Merge: factory, after the user approves each time; method: squash/' \
    -e 's#^| Deploy | .*#| Deploy | `bash apps/x/scripts/deploy.sh` then `infra/scripts/smoke.sh --prod` |#' "$TESTS_DIR/fixtures/todo/FACTORY.md" > FACTORY.md
mline=$(grep -n '^- Merge:' FACTORY.md | cut -d: -f1); dline=$(grep -n '^| Deploy |' FACTORY.md | cut -d: -f1)
check "kj-xfm.2: doctor warns that the merge line contradicts the standing rule, with its line" bash -c '"$0" doctor 2>&1 | grep -q "WARN  FACTORY.md:$1: .*after the user approves"' "$K" "$mline"
check "kj-xfm.2: doctor warns about each script a deploy row names that does not exist, with its line" bash -c 'o=$("$0" doctor 2>&1); echo "$o" | grep -q "WARN  FACTORY.md:$1: .*apps/x/scripts/deploy.sh" && echo "$o" | grep -q "WARN  FACTORY.md:$1: .*infra/scripts/smoke.sh"' "$K" "$dline"
mkdir -p apps/x/scripts infra/scripts && touch apps/x/scripts/deploy.sh infra/scripts/smoke.sh
check "kj-xfm.2: once the scripts exist the deploy row is not flagged" bash -c '! "$0" doctor 2>&1 | grep -q "WARN.*scripts/"' "$K"
sed -i.bak 's/^- Merge: .*/- Merge: user; method: squash/' FACTORY.md && rm -f FACTORY.md.bak
check "kj-xfm.2: a profile where the user merges is flagged too" bash -c '"$0" doctor 2>&1 | grep -q "WARN  FACTORY.md:$1: .*Merge: user"' "$K" "$mline"
cd "$TESTS_DIR/fixtures/todo"
check "kj-xfm.2: a current profile passes with no warning" bash -c 'o=$("$0" doctor 2>&1); echo "$o" | grep -q "ok    FACTORY.md" && ! echo "$o" | grep -q WARN' "$K"
cd "$WORK/stale"
check "kj-xfm.2: warnings are not things to fix: doctor does not fail the profile for them" bash -c 'o=$("$0" doctor 2>&1); echo "$o" | grep -q WARN && ! echo "$o" | grep -q "FIX   FACTORY"' "$K"

finish
