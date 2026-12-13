#!/bin/bash
# A panel seat, played with no model for tests/lib/workflow.mjs: copy it into a players directory as agent.sh (a seat
# names no agent type). It reads its brief on stdin, votes with the real `koujou panel vote` the brief names, and
# returns its choice. The test says what each seat votes and where the seat leaves what it saw:
#   SEAT_CHOICES  the choice of seat 1, 2 and 3, in that order; `-` for a seat that dies without a vote
#   SEAT_LOG      a directory: seat-<n>.prompt is the brief as given; seat-<n>.task is what `bd show` gave of the task
#                 once every seat that votes had voted, which is what a seat could have read of the others
prompt="$(cat)"
panel="$(sed -n 's/.*koujou panel vote \([^ ]*\) --seat [0-9].*/\1/p' <<<"$prompt" | head -1)"
seat="$(sed -n 's/.*koujou panel vote [^ ]* --seat \([0-9]\).*/\1/p' <<<"$prompt" | head -1)"
[ -n "$panel" ] && [ -n "$seat" ] || { echo "panel-seat.sh: the brief names no vote command" >&2; exit 1; }
printf '%s\n' "$prompt" > "$SEAT_LOG/seat-$seat.prompt"
voters=0; n=0; choice=-
for c in $SEAT_CHOICES; do n=$((n + 1)); [ "$c" = - ] || voters=$((voters + 1)); [ "$n" = "$seat" ] && choice="$c"; done
[ "$choice" = - ] && exit 0
koujou panel vote "$panel" --seat "$seat" --choice "$choice" --reason "the reason of seat $seat" >/dev/null || exit 1
: > "$SEAT_LOG/seat-$seat.voted"
# Wait for the other seats' votes, not for a time: the limit only stops a hang (a workflow that ran the seats one
# after the other would never get there).
i=0; until [ "$(ls "$SEAT_LOG" | grep -c '\.voted$')" -ge "$voters" ] || [ "$i" -ge 3000 ]; do sleep 0.1; i=$((i + 1)); done
bd show "${panel%:*}" --json > "$SEAT_LOG/seat-$seat.task"
printf '{"choice": "%s"}\n' "$choice"
