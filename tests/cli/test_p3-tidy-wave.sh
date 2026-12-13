#!/bin/bash
# p3-tidy-wave: koujou tidy and a wave in flight. A wave holds a task by the wave id on the bead, with no agent_live
# and no lease, so tidy read every task being built as an abandoned claim and printed the command that unclaims it.
. "$(dirname "$0")/../lib/cli.sh" || exit 1
need_bd

echo "  koujou tidy: a wave in flight"
mkdir -p "$WORK/tw" && cd "$WORK/tw" && git init -q -b main && git config user.name t && git config user.email t@example.test
bd init --non-interactive --skip-agents --prefix tw >/dev/null 2>&1
git commit -q --allow-empty -m base
# The beads as koujou wave leaves them: the epic stamped with its second wave, one task claimed by it, one still
# claimed by the first; and a claim no wave made. None has a lease: the one a claim gives ends after five minutes,
# and a task of a wave is built, reviewed and landed for longer than that.
E=$(bd create "an epic in its second wave" -t epic --silent)
bd update "$E" -s in_progress --set-metadata wave=w2 --set-metadata wave_slots=2 >/dev/null
held=$(bd create "being built in this wave" -t task --parent "$E" --silent)
bd update "$held" -s in_progress --set-metadata wave=w2 --set-metadata wave_slot=1 >/dev/null
orphan=$(bd create "claimed by the wave before" -t task --parent "$E" --silent)
bd update "$orphan" -s in_progress --set-metadata wave=w1 --set-metadata wave_slot=1 >/dev/null
gone=$(bd create "an abandoned claim" -t task --parent "$E" --silent); bd update "$gone" -s in_progress >/dev/null
koujou tidy > "$WORK/tidy.out" 2>&1

check "p3-tidy-wave: a task claimed by the epic's current wave is not listed as something to tidy" \
  bash -c '! grep -q "^$1 " "$0" && grep -q "^2 bead(s) look stale" "$0"' "$WORK/tidy.out" "$held"
check "p3-tidy-wave: a task claimed under an older wave id is listed, and its fix names koujou wave args <epic>, not an unclaim" \
  bash -c 'grep -A2 "^$1 " "$0" | grep -q "claimed by w1, which is not the wave of $2" && grep -A2 "^$1 " "$0" | grep -q "fix  koujou wave args $2" && ! grep -A2 "^$1 " "$0" | grep -q "status open" && grep -A2 "^$3 " "$0" | grep -q "fix  bd update $3 --status open"' \
  "$WORK/tidy.out" "$orphan" "$E" "$gone"

finish
