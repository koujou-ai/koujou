#!/bin/bash
# The factory-builder of a wave: one slot's turn. It takes a task as the brief says, builds it with the test's build.sh,
# and hands it in until koujou gives an answer that ends the turn. See play.sh for how a test directs it.
. "$(dirname "$0")/play.sh"
take="$(said 'koujou wave take [^`]+')" || exit 1
said 'koujou wave report' >/dev/null || exit 1
got="$($take)" || { echo "player: '$take' failed" >&2; exit 1; }
note "take $got"
k="$(kind "$got")" || exit 1
[ "$k" = task ] || returns "$k" "" "$got"
id="$(field "$got" id)"; wt="$(field "$got" worktree)"
if [ -e "$PLAY/die-$id" ]; then rm "$PLAY/die-$id"; exit 0; fi   # a dead agent returns nothing; its task stays claimed
[ -e "$PLAY/after-$id" ] && until_log "$(cat "$PLAY/after-$id")"
attempt=0
while :; do
  attempt=$((attempt + 1))
  ( cd "$wt" && bash "$PLAY/build.sh" "$id" "$attempt" && git add -A &&
    { git diff --cached --quiet || git commit -qm "build $id, attempt $attempt"; } ) >&2 ||
    { echo "player: could not build $id in $wt" >&2; exit 1; }
  got="$(koujou wave report "$id" --status done)"; note "report $id $got"
  k="$(kind "$got")" || exit 1
  [ "$k" = hold ] && returns hold "$id" "$got"   # as the brief says: what koujou printed goes to the reviewer
  [ "$k" = returned ] || returns "$k" "$id"   # returned: fix and report again; koujou ends it with stuck
done
