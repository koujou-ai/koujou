#!/usr/bin/env bash
# Validation sweep for kj-07q (README: running without a chat), run 2026-11-29 on factory/kj-07q at 9e30005.
# Replays every command the README section names, from the checkout under test, with a temp KOUJOU_STATE.
# Usage: evidence/sweep.sh <checkout under test> <empty scratch dir>
# It never runs `loop start --epic/--queue` for real and never touches a real bead: approve/supply/release
# act only on a throwaway project seeded by `koujou demo`. The output observed on 9e30005 follows each command.
set -u
K="$1/bin/koujou"; S="$2"; mkdir -p "$S/state"
export KOUJOU_STATE="$S/state"

"$K" loop status
#   loop: not running
#   last passes: none
#   parked: none
"$K" loop log
#   no passes yet
"$K" loop log -n 5
#   no passes yet
"$K" loop stop
#   no loop is running for this project            (exit 0)
"$K" loop stop --now
#   no loop is running for this project            (exit 0)
"$K" loop start
#   usage: koujou loop start --epic <id> | --queue [--max-passes N] [--pass-hours H] [--factory <dir>] [--foreground]   (exit 1)
"$K" loop --help
#   usage: koujou loop start [--epic <id> | --queue] [--max-passes N] [--pass-hours H] [--factory <dir>] [--foreground] | status | stop [--now] | log [-n N]   (exit 1)
"$K" approve
"$K" supply
"$K" release
#   each: no such bead: (none given)               (exit 1; an error, not a usage line)

# The three owner commands against a throwaway project (prefix vq).
"$K" demo "$S/demo" vq
#   demo project: ... 2 epics (1 in progress), 1 live agent, 2 blocked tasks, 1 ask, 1 closed; prefix vq
export BEADS_DIR="$S/demo/.beads"
ASK=$(bd -C "$S/demo" list --label factory:needs-user --status open --json | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["id"])')
"$K" supply "$ASK" --note "sk-live-ABCDEF0123456789abcdef0123456789"
#   the note looks like it holds a secret: put the value where the bead says, and say only where it is   (exit 1)
"$K" release "$ASK"
#   <ask> is not a factory:one-way hold: nothing to release   (exit 1)
"$K" supply "$ASK" --note "in .env.local"
#   resolved gate <gate id>
#   supplied: closed <ask>
bd -C "$S/demo" show "$ASK" --json
#   status closed, close_reason "supplied by the user: in .env.local", metadata.supplied_at set;
#   its gate (issue_type gate, await_type human) status closed. The same id is not found in the real tracker.
unset BEADS_DIR

# Read as a reader (README.md on the branch):
#   section "Running without a chat" at lines 179-205, after "How a run goes", before "The workers";
#   names loop start --epic / --queue, approve, supply, release, loop status, loop log, loop stop (--now),
#   ~/.koujou/notifications.log, the board, and links docs/design/loop.md (exists; has the driver, markers,
#   decisions policy, owner commands, notifications). About 240 words counted by hand, code blocks included.
#   grep -n -i -E "approv|merge" README.md: no line says the factory waits for approval to merge a pull request;
#   lines 74, 85, 140, 167 all say it merges once mergeable.
#   CHANGELOG.md line 5: "## 2026-11-29 — the README says how to run the factory without a chat (kj-07q)"
#   with Changed / Why / Expected effect.
# Not exercised: a loop actually running (parked epic picked up again, stop after the current pass, --now),
# `approve` acting on an epic, a notification being written.
