#!/bin/bash
# The agents of workflows/koujou-plan-review.js, with no model: the reviewer of one question (label check:<question>)
# and the checker of one fail (label verify:<question>:<n>). workflow.mjs starts this file for each agent() call, with
# the brief on its stdin, and takes the last line it prints as what the agent returns. A test runs the stand-in with
# `--players` on this directory and directs the players through $PLAY:
#   $PLAY/log              one line a call, in the order the agents started: the label
#   $PLAY/brief-<name>     the brief that agent got; <name> is its label with `-` for `:`
#   $PLAY/fail-<question>  the reviewer of <question> fails these item ids, one a line, and passes one item besides;
#                          with no such file it passes its one item
#   $PLAY/overturn         the checker overturns a fail whose id is a line of this file; every other fail it confirms.
#                          It knows the id only from its brief, so a checker that is not given the item dies
#   $PLAY/die-<name>       that agent dies: it returns nothing
BRIEF="$(cat)"
: "${PLAY:?the test sets PLAY, the directory that directs the players}"
name="$(printf '%s' "$WORKFLOW_LABEL" | tr ':' '-')"
printf '%s\n' "$BRIEF" > "$PLAY/brief-$name"
printf '%s\n' "$WORKFLOW_LABEL" >> "$PLAY/log"   # one write of one line: players that run side by side do not mix theirs
[ -e "$PLAY/die-$name" ] && exit 0
case "$WORKFLOW_LABEL" in
  check:*)
    q="${WORKFLOW_LABEL#check:}"; items="{\"id\": \"$q is fine\", \"verdict\": \"pass\", \"evidence\": \"read\", \"fix\": \"\"}"
    if [ -e "$PLAY/fail-$q" ]; then
      while read -r id; do
        [ -n "$id" ] && items="$items, {\"id\": \"$id\", \"verdict\": \"fail\", \"evidence\": \"$q: what $id says\", \"fix\": \"change $id\"}"
      done < "$PLAY/fail-$q"
    fi
    printf '{"items": [%s], "summary": "played"}\n' "$items" ;;
  verify:*)
    id="$(printf '%s\n' "$BRIEF" | sed -n 's/^ *"id": "\(.*\)",$/\1/p' | head -n 1)"
    [ -n "$id" ] || { echo "player: the checker's brief holds no item" >&2; exit 1; }
    if grep -qxF -- "$id" "$PLAY/overturn" 2>/dev/null; then
      printf '{"stands": false, "reason": "overturned %s", "evidence": "the plan handles it"}\n' "$id"
    else
      printf '{"stands": true, "reason": "confirmed %s", "evidence": "the plan does not handle it"}\n' "$id"
    fi ;;
  *) echo "player: no agent of the plan review is labelled '$WORKFLOW_LABEL'" >&2; exit 1 ;;
esac
