# Sourced by a tier-1 test file, tests/cli/test_<task>.sh, for the setup every such file shares:
#   . "$(dirname "$0")/../lib/cli.sh" || exit 1
# It sources expect.sh (check, finish) and todo.sh (todo_repo, new_task, koujou) and gives the environment tests/run.sh
# gives (tests/lib/shim/env.sh), so a file run alone behaves as in the suite. With KOUJOU_CHECK set, a file none of whose
# checks can match ends here, and the rest runs only the sections a matching check needs (only_sections).
# Then: a temp WORK, removed on exit; KOUJOU_STATE and CLAUDE_CONFIG_DIR inside it, never ~/.koujou or ~/.claude;
# KOUJOU_NOTIFY=log; no KOUJOU_ROLE; this checkout's bin first on the PATH (also inside `bash -c`, where todo.sh's koujou function does
# not reach). The helpers below cost nothing until a file calls them: trust, need_bd, and the fake claude and gh the
# loop runs against (fake_claude, loop_project, script, mark, textmark, calls, loopd, runloop, logok).
. "$(dirname "${BASH_SOURCE[0]}")/expect.sh"; . "$(dirname "${BASH_SOURCE[0]}")/todo.sh"
. "$(dirname "${BASH_SOURCE[0]}")/shim/env.sh" || return 1; koujou_shims   # no setup, no checks: the file ends with an error, not as a skip
koujou_file_matches "$0" || { echo "  skip  ${0##*/}: no check matches KOUJOU_CHECK"; exit 0; }
only_sections "$0"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
export KOUJOU_STATE="$WORK/state"   # init adds every project it sets up to the board
export PATH="$TESTS_DIR/../bin:$PATH"
export CLAUDE_CONFIG_DIR="$WORK/claude-config" KOUJOU_NOTIFY=log   # Claude Code reads $CLAUDE_CONFIG_DIR/.claude.json
# A file run under a builder's gate or the retro's inherits its role, and the role changes what every koujou gate a
# test starts does (the Task check in the gate's place, no check record, a run that yields). A case that needs a role
# sets its own.
unset KOUJOU_ROLE

trust() { # trust <dir>...: accept Claude Code's trust dialog for each directory, in the test's own config
  python3 - "$CLAUDE_CONFIG_DIR/.claude.json" "$@" <<'PY'
import json, os, sys
p = sys.argv[1]; os.makedirs(os.path.dirname(p), exist_ok=True)
try: c = json.load(open(p))
except (OSError, ValueError): c = {}
for d in sys.argv[2:]:
    c.setdefault("projects", {}).setdefault(os.path.realpath(d), {})["hasTrustDialogAccepted"] = True
json.dump(c, open(p, "w"))
PY
}

need_bd() { command -v bd >/dev/null 2>&1 || { echo "  skip  bd (beads) is not installed"; exit 0; }; }

fake_claude() { # fake_claude: in $FC, a claude for the loop to drive with no model, a gh that logs, a caffeinate that idles
  # The fake claude plays $FC/<n>.json (its stdout) for its n-th call, after running $FC/<n>.sh and sleeping $FC/<n>.sleep
  # seconds (in a child, so a killed process group shows), and exits $FC/<n>.rc; it logs every call's arguments.
  FC="$WORK/fakeclaude"; mkdir -p "$FC/bin"
  cat > "$FC/bin/claude" <<'SH'
#!/bin/bash
F="$(dirname "$0")/.."; n=$(( $(cat "$F/count" 2>/dev/null || echo 0) + 1 )); echo $n > "$F/count"
printf '%s\n' "$*" >> "$F/args"; test -e "$KOUJOU_STATE/awake.pid" && echo "$n" >> "$F/awake"
[ -f "$F/$n.sh" ] && bash "$F/$n.sh"
if [ -f "$F/$n.sleep" ]; then sleep "$(cat "$F/$n.sleep")" & echo $! > "$F/sleeper"; wait; fi
cat "$F/$n.json" 2>/dev/null; exit "$(cat "$F/$n.rc" 2>/dev/null || echo 0)"
SH
  printf '#!/bin/bash\necho "$*" >> "%s/gh.args"\n' "$FC" > "$FC/bin/gh"; printf '#!/bin/bash\nexec sleep 300\n' > "$FC/bin/caffeinate"
  chmod +x "$FC/bin/"*
  export KOUJOU_CLAUDE="$FC/bin/claude" KOUJOU_LOOP_RETRY_SLEEP=0 KOUJOU_LOOP_RATE_SLEEP=0 KOUJOU_LOOP_NO_AWAKE=1
  export KOUJOU_LOOP_IDLE_HOURS=0   # a parked epic is waited on; here the wait ends at once, so each run ends at its park
}

loop_project() { # loop_project <dir> [prefix]: cd into a new repository with beads, an allow-list and trust, as the driver needs; LOOP_EPIC is an approved epic with one task
  unset BEADS_DIR
  mkdir -p "$1" && cd "$1" && git init -q -b main && bd init --non-interactive --skip-agents --prefix "${2:-lp}" >/dev/null 2>&1 || return 1
  python3 "$TESTS_DIR/../bin/koujou-allowlist.py" write >/dev/null; trust "$1"   # the driver starts no pass without a valid allow-list
  LOOP_EPIC=$(bd create "loop epic" -t epic --silent) || return 1
  bd update "$LOOP_EPIC" -s in_progress --set-metadata plan_approved_at=2026-11-29T00:00:00Z >/dev/null
  bd create "a task of the loop epic" -t task --parent "$LOOP_EPIC" --silent >/dev/null   # koujou next needs work under it
}

mark() { printf '{"type":"result","subtype":"success","is_error":false,"result":"pass over","structured_output":{"marker":"%s","arg":"%s"%s}}' "$1" "$2" "${3:+,\"wait\":$3}"; }
textmark() { printf '{"type":"result","is_error":false,"result":"done. {\\"marker\\": \\"%s\\", \\"arg\\": \\"%s\\"}"}' "$1" "$2"; }  # in a function: bash 3.2 brace-expands it inside "$(...)"
script() { # script <result json or ''>...: what the fake claude plays, one per call, from a clean slate
  rm -rf "$FC"/[0-9]* "$FC/count" "$FC/args" "$FC/sleeper" "$FC/gh.args" "$FC/awake" "$KOUJOU_STATE/loop"; local n=0 r
  for r in "$@"; do n=$((n+1)); printf '%s' "$r" > "$FC/$n.json"; done; }
calls() { cat "$FC/count" 2>/dev/null || echo 0; }
loopd() { echo "$KOUJOU_STATE"/loop/*; }
runloop() { # runloop [loop start arguments]: the driver in the foreground on LOOP_EPIC; output in $WORK/loop.out, status in $WORK/loop.rc
  # The limit only stops a hang: a run makes 7 to 40 bd calls, and with many test files at once each of them takes seconds.
  PATH="$FC/bin:$PATH" timeout 300 "$TESTS_DIR/../bin/koujou" loop start --epic "$LOOP_EPIC" --foreground "$@" > "$WORK/loop.out" 2>&1; echo $? > "$WORK/loop.rc"; }
logok() { # logok <marker:result>...: the loop's log has exactly these lines, each with every field
  python3 - "$(loopd)/log" "$@" <<'PY'
import json, sys
lines = [json.loads(l) for l in open(sys.argv[1])]
want = sys.argv[2:]
assert [f"{l['marker'] or '-'}:{l['result']}" for l in lines] == want, lines
assert all({"time", "epic", "marker", "arg", "duration_s", "result"} <= set(l) for l in lines), lines
PY
}
