#!/bin/bash
# The factory-reviewer of a wave: its one act here is the verdict the brief asks for. See play.sh.
. "$(dirname "$0")/play.sh"
pass="$(said 'koujou wave report [^ `]+ --verdict pass')" || exit 1
id="$(printf '%s' "$pass" | awk '{print $4}')"
printf '%s\n' "$BRIEF" > "$PLAY/brief-$id"
if [ -e "$PLAY/fail-$id" ]; then
  why="$(cat "$PLAY/fail-$id")"; rm "$PLAY/fail-$id"
  got="$(koujou wave report "$id" --verdict fail --note "$why")"
else
  got="$($pass)"
fi
note "verdict $id $got"
returns "$(kind "$got")" "$id"
