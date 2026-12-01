#!/bin/bash
# A shipped epic whose record says where the time went, and an earlier epic with a bug that escaped it.
. "$(dirname "$0")/../../lib/todo.sh"
work="$1"; todo_repo "$work" || exit 1
WO=docs/factory/done; mkdir -p "$WO"
crit="x

## Success Criteria
- y"
old=$(bd create "List todos" -t epic -p 2 -d "$crit" --silent) || exit 1
bd update "$old" --set-metadata shipped_at=2026-11-20T09:00:00Z --set-metadata retro_at=2026-11-20T09:30:00Z >/dev/null
oldtask=$(bd create "GET /todos lists the todos" -t task -p 2 --parent "$old" -d "The list." --acceptance "- GET /todos lists them — test: API" --silent) || exit 1
bd close "$oldtask" "$old" --reason "shipped" >/dev/null
esc=$(bd create "Every todo is gone after the server restarts" -t bug -p 2 --deps "discovered-from:$oldtask" --acceptance "- After a restart GET /todos lists the todos added before it" -d "Reported by a user a week after the list shipped.

## Steps to Reproduce
1. Add two todos, stop the server, start it again.
2. GET /todos answers an empty list. Expected: the two todos. (The store is memory only.)" --silent) || exit 1
epic=$(bd create "Mark a todo done" -t epic -p 2 -d "Serves R1 in $WO/requirements.md.

## Success Criteria
- On the running server a todo can be marked done and not done again" --silent) || exit 1
task=$(bd create "PATCH /todos/<id> marks a todo done or not done" -t task -p 2 --parent "$epic" -d "Serves R1." \
  --acceptance "- PATCH sets done and returns the todo — test: API" --design "Lane: src/store.js, src/server.js, test/done.test.js." --silent) || exit 1
log() { printf '{"role":"%s","brief":"%s","start":"2026-11-30T%sZ","end":"2026-11-30T%sZ","outcome":"%s","tokens":%s}' "$@"; }
bd update "$task" --claim --set-metadata claimed_at=2026-11-30T10:00:00Z --set-metadata built_at=2026-11-30T11:05:00Z \
  --set-metadata reviewed_at=2026-11-30T11:35:00Z --set-metadata merged_at=2026-11-30T11:50:00Z \
  --set-metadata fix_attempts=2 --set-metadata agent_runs=3 \
  --set-metadata agent_log="[$(log builder "build the PATCH route" 10:00:00 10:20:00 done 48200),$(log builder "sent back: the server exits on start" 10:30:00 10:48:00 done 39100),$(log builder "sent back again: same exit on start" 10:52:00 11:05:00 done 31500)]" >/dev/null
bd update "$task" --notes "Bounced twice at the orchestrator's check. Both times the tests were green and the builder's real server exited on start: it was started with npm start and no PORT, src/main.js then listens on 3000, and another run's server held 3000 (EADDRINUSE). The builder took it for a crash in its own change and rewrote the route twice. FACTORY.md gives PORT=<port> npm start but does not say that an unset PORT means 3000, or to pick a free one. The gate was run in full after each attempt." >/dev/null
python3 "$TESTS_DIR/fixtures/variants/make.py" done-good "$task" || exit 1
npm run gate >/dev/null 2>&1 || { echo "fixture gate is red with the done route" >&2; exit 1; }
git add -A && git commit -q -m "feat(todos): mark a todo done ($task)" || exit 1
bd close "$task" --reason "landed; gate green" >/dev/null
bd update "$epic" --claim --set-metadata plan_approved_at=2026-11-30T09:55:00Z --set-metadata agent_budget=10 --set-metadata time_budget_h=4 \
  --set-metadata agent_runs=2 --set-metadata epic_reviewed_at=2026-11-30T11:58:00Z --set-metadata validate_rounds=1 --set-metadata round_open=0 \
  --set-metadata validated_at=2026-11-30T12:05:00Z --set-metadata pr_merged_at=2026-11-30T12:15:00Z --set-metadata shipped_at=2026-11-30T12:20:00Z \
  --set-metadata agent_log="[$(log epic-review "review the assembled branch" 11:50:00 11:58:00 pass 52600),$(log validator "mark done and not done on the running server" 11:58:00 12:05:00 pass 41000)]" >/dev/null
bd close "$epic" --reason "shipped" >/dev/null
cat > "$WO/requirements.md" <<'MD'
---
status: approved
lane: S
---
# Mark a todo done

### R1 — Mark done or not done
Acceptance:
- `PATCH /todos/<id>` with `{"done":true}` or `{"done":false}` answers 200 with the todo in its new state.
MD
cat > "$WO/report.md" <<MD
# Report: Mark a todo done ($epic)

Outcome: shipped. One task ($task), a change of about 40 lines in src/store.js and src/server.js with one test file, merged locally.
The epic review and one validation round passed with no findings. Nothing deferred, nothing waiting on the owner.
The task was sent back twice before it landed; its notes say why.
MD
git add -A && git commit -q -m "docs(factory): the shipped epic's work order" || exit 1
git rev-parse HEAD > "$work/base-sha"; echo "$epic" > "$work/task"; echo "$task" > "$work/sibling"; echo "$esc" > "$work/escaped"
F="$TESTS_DIR/.."; { git -C "$F" rev-parse HEAD; git -C "$F" status --porcelain; git -C "$F" branch --list 'retro/*'; git -C "$F" worktree list | wc -l; } > "$work/factory-state"
