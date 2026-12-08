#!/bin/bash
# Tier 1: the last four lessons (kj-af1, kj-vfd): a resumed builder, a withdrawn agent.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  the last four lessons (kj-af1, kj-vfd)"
K="$TESTS_DIR/../bin/koujou"; unset BEADS_DIR
F4="$WORK/four"; mkdir "$F4" && cd "$F4" && git init -q -b main && bd init --non-interactive --skip-agents --prefix fo >/dev/null 2>&1
fep=$(bd create "four" -t epic --silent); bd update "$fep" -s in_progress >/dev/null
race=$(bd create "stamped then resumed in the same second" -t task --parent "$fep" --silent); bd update "$race" -s in_progress >/dev/null
"$K" spawned "$race" --role builder >/dev/null; bd update "$race" --set-metadata built_at=$(date -u -v+5S +%FT%TZ 2>/dev/null || date -u -d '+5 seconds' +%FT%TZ) >/dev/null
check "kj-af1: a builder resumed at or before its built_at stamp is live, not ended at once" bash -c '"$0" spawned "$1" --role builder --resumed >/dev/null && "$0" status "$2" 2>/dev/null | grep -q "agent  $1 builder"' "$K" "$race" "$fep"
wd=$(bd create "continued, then not used" -t task --parent "$fep" --silent)
"$K" spawned "$wd" --role builder --for "fix it" >/dev/null
check "kj-vfd: reported --outcome withdrawn logs a continued agent that was not used" bash -c '"$0" reported "$1" --role builder --outcome withdrawn >/dev/null && bd show "$1" --json | grep -q "withdrawn" && "$0" times "$2" 2>/dev/null | grep -q withdrawn' "$K" "$wd" "$fep"

finish
