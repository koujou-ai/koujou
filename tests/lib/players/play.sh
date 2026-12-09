# Sourced by the players of this directory: what an agent of a wave does, with no model.
# workflow.mjs starts a player for each agent() call, with the brief on its stdin; the player does what the brief says
# with the real koujou, on the PATH, and prints the agent's return as its last line. The test directs it through $PLAY:
#   $PLAY/log               one line a call, in the order they were answered: `take <answer>`, `report <task> <answer>`,
#                           `verdict <task> <answer>`; the answers are koujou's JSON as it printed them
#   $PLAY/build.sh          run as `bash $PLAY/build.sh <task> <attempt>` in the task's worktree: the task's code, which
#                           the player then commits
#   $PLAY/die-<task>        the builder that takes <task> dies after the take, once (the player removes the file)
#   $PLAY/after-<task>      the builder reports <task> only once a line of the log matches this extended regex
#   $PLAY/fail-<task>       the reviewer of <task> fails it once, with this file's text as its note (the player removes the file)
#   $PLAY/brief-<task>      written by the reviewer of <task>: the brief it was given, the last one when it had several
BRIEF="$(cat)"
: "${PLAY:?the test sets PLAY, the directory that directs the players}"

said() { # said <command of the brief, as an extended regex>: the first command line of the brief that matches, or the player dies
  printf '%s\n' "$BRIEF" | grep -Eo "$1" | head -n 1 | grep . || { echo "player: the brief names no command like: $1" >&2; exit 1; }
}
kind() { # kind <answer>: which of koujou's answers this JSON object is, by the key it carries
  python3 -c 'import json, sys
d = json.loads(sys.argv[1])
print(next(k for k in ("task", "wait", "done", "stop", "landed", "returned", "stuck", "hold", "blocked") if d.get(k)))' "$1" ||
    { echo "player: koujou answered what the contract does not name: $1" >&2; exit 1; }
}
field() { python3 -c 'import json, sys; print(json.loads(sys.argv[1])["task"][sys.argv[2]])' "$1" "$2"; }   # field <take answer> <key>
note() { printf '%s\n' "$*" >> "$PLAY/log"; }   # one write of one line: players that run side by side do not mix theirs
until_log() { # until_log <regex>: wait for a line of the log; the limit only ends a hang
  local n=0
  until grep -Eq "$1" "$PLAY/log" 2>/dev/null; do
    sleep 0.1; n=$((n + 1)); [ $n -lt 6000 ] || { echo "player: no line like '$1' in the log after ten minutes" >&2; exit 1; }
  done
}
returns() { # returns <outcome> [<task>] [<answer>]: the agent's return, and the end of the player. With koujou's answer
  # to a take, a stop carries its reason as `why`; with its answer to a report, a hold carries it whole as `held`, for
  # the reviewer's brief: each where the brief asks for one.
  local t=null more=; [ -n "${2:-}" ] && t="\"$2\""
  if [ "$1" = stop ] && [ -n "${3:-}" ] && printf '%s' "$BRIEF" | grep -q '`why`'; then
    more=", \"why\": $(python3 -c 'import json, sys; print(json.dumps(json.loads(sys.argv[1])["stop"]))' "$3")"
  fi
  if [ "$1" = hold ] && [ -n "${3:-}" ] && printf '%s' "$BRIEF" | grep -q '`held`'; then more=", \"held\": $3"; fi
  printf '{"task": %s, "outcome": "%s"%s}\n' "$t" "$1" "$more"; exit 0
}
