---
status: v2, after review by six agents in two rounds (autonomy, headless reliability, self-improvement safety, simplicity, implementation, owner experience)
date: 2026-11-28
---
# The koujou loop: a factory that runs on its own

## What we are doing

koujou's intent, in the owner's words: a self-improving software factory that "runs without worrying, complete everything
end to end unless it's blocked or need something like external help / api keys / integration doc etc (not the decisions)".

The factory already does the work: one plan approval, parallel builders, an independent epic review and a black-box
validator (on Orbitary pass 1, 6 of 8 defects were found by agents other than the builder), merge, deploy and a live check,
budgets, and a retro that changes the factory. What it lacks is a driver. It runs inside one long chat, which is why the
owner kept asking "where are we", "resume", "is it committed", "what is that shell doing", and why a run stopped when the
laptop slept or the context filled.

The Ralph loop (github.com/snarktank/ralph) is that driver: a short script that re-runs an agent with a fresh context
until a completion marker, with all state on disk. Its "done" is the agent's own word and it ships nothing, so koujou
keeps its own checks and adopts the driver, nearly verbatim. **The build is a thin wrapper plus a few policies, not a
re-architecture.**

Goals:
1. **Runs without a chat**, surviving crashes, context limits, sleep and rate limits.
2. **Stops only for external inputs.** Decisions are made and recorded; only a one-way change waits, and only its merge.
3. **The owner has two jobs**, both without a chat: approve plans, supply external inputs (plus release a held one-way
   change).
4. **Improves itself without drifting**: retro after each epic, guarded against loosening and growth, pinned per epic.
5. **Not slower than the chat.** The first real run is timed against the same work from chat and by hand.

Non-goals for v1: board write actions, a cloud runner, a canary project, scripted effect scoring, a separate Ralph lane.

## How it works

### The driver: `koujou loop`

`bin/koujou-loop.py`, about 150 lines, run in tmux or under launchd, with keep-awake on:

```
koujou loop start [--epic <id> | --queue] [--max-passes N] [--pass-hours H] [--idle-hours H]
koujou loop status | stop | log | resume <epic>
koujou ask [<epic>]
```

Each cycle:
1. Take the project lock (one loop per project). Check the STOP file.
2. **Clean up orphans:** any `agent_live` entry left by a pass that is gone is ended with outcome `lost` (so the board and
   `koujou status` never show ghost agents), and its task returns to ready.
3. `koujou next` says what the epic needs (below). If it waits on the owner, wait (below); if nothing is approved, exit.
4. Run one pass: `claude -p "/factory-run <epic> --headless" --output-format json --json-schema <marker schema>
   --permission-mode dontAsk` with the project's validated allow-list, under a wall-clock timer longer than a builder's box
   (default 2 h), killing the process group on overrun.
5. Act on the marker; append one line to the loop log (which `koujou loop status` and, later, the board read).

| Marker | Driver |
|---|---|
| `CONTINUE` (a wave landed, or the context is getting full) | next pass now |
| `WAIT <kind> <id\|time>` (CI, a deploy, a time) | waits without the model (`gh run watch`, a timer), then next pass |
| `AWAITING-APPROVAL <epic>` | parks the epic, asks the owner, takes the next queued epic or waits |
| `BLOCKED <bead>` (only when no ready task is left in the epic) | parks the epic, asks the owner, next epic or waits |
| `DONE <epic>` (shipped, retro done) | notifies, next epic or idle work |
| `STOP <reason>` (over budget, not converging) | parks the epic, notifies, next epic or waits for `koujou loop resume` |

**A failed pass is classified before it is retried:** a usage cap or overload → sleep until the reset, not a failure; a
timeout during which the machine slept (wall-clock far ahead of monotonic time) → retry, not counted; anything else →
retry once, then park that epic (never the whole loop). A daily agent cap pauses the loop with a notification.

### A pass is `factory-run --headless`, cut at waves

No new step skill. `factory-run` already resumes from beads ("Resuming"); headless mode changes three things: it never
asks in chat (it records and notifies instead), it ends the pass at the next cut point with a marker, and it pushes a
notification where the chat would have spoken. Cut points: the end of a build wave (all its tasks landed or parked), a
wait on CI or a deploy, approval, a blocker, done, or the context getting full. **A pass waits for its own subagents**,
so a builder sent back is still continued by message inside the wave (on Orbitary a lane builder fixed three bugs in
three minutes that way); a pass never ends with agents in flight.

### `koujou next`: what the epic needs

`bin/koujou-next.py` computes the next step from beads and git, never from a field the model writes (a dead pass would
leave it stale): plan awaiting approval, build wave (`koujou ready` plus in-flight tasks with no live agent), epic review,
validate, triage and fix, ship, retro, done. It needs three stamps factory-run does not write today:
`epic_reviewed_at`, the triage round (from `koujou converge --record`), and `retro_at`.

### Decisions never stop work; one-way changes never deploy unseen

- A **blocker** is an input the factory cannot produce: a credential or API key, an account or access grant, a
  third-party document or contract, a paid action. It is a `factory:needs-user` bead with a gate; only the work behind it
  waits.
- Everything else is a **decision**: the factory takes its recommended option and records a `factory:decision` bead
  (chosen, alternatives, how to reverse) and goes on.
- A decision is **one-way** when no revert restores the old state: deleting or overwriting data, a message to real people,
  spending money, auth or permission boundaries, text users rely on (legal pages, promises), a third-party registration.
  The factory still builds its recommended option; only that slice's merge waits, behind a `factory:one-way` gate. The
  epic reviewer gets the epic's decision beads and checks each classification; a one-way change recorded as reversible is
  a P1 finding. Most such choices should already be in the plan package, so holds stay rare.
- factory-plan's rule "a choice that touches security, money, data that cannot be recovered, or what users are promised
  has no default: it is a question" becomes "goes in the plan package with a recommendation; if it comes up mid-run, it is
  one-way: build, hold the merge."

### The owner's two jobs, without a chat

```
koujou approve <epic>          # the plan package (requirements, design, plan) is approved
koujou supply <bead> [--note]  # an external input has been put where the bead says (never the secret itself)
koujou release <bead>          # a held one-way slice may merge
koujou loop status             # what is running: epic, step, agents vs their box, last marker, git state
```

The loop does not exit on a park. It waits, asking `koujou next` (one beads read, no pass) every minute, and picks the
epic up once its gate resolves; with `--queue` other epics run meanwhile. A park unanswered for `--idle-hours` (24) ends
the loop with a notification; the lock, the STOP file and keep-awake hold while it waits (keep-awake is released until
the next pass). An approved plan whose base moved is re-grounded first.

**The owner answers with a click.** On a park the loop starts `koujou ask <epic>` detached: on macOS a dialog titled with
the project, saying what waits (the epic, its tasks and budget; the input needed and where it goes; the held change), with
Approve / Open plan / Later, Done / Later or Release / Later. The answer button runs `koujou approve`, `supply` or
`release` (and starts a loop if none is running); Later leaves the park and its notification; a dialog left alone gives
up after 30 minutes. Never a text field: a secret goes where the bead says. Without osascript, or with
`KOUJOU_NOTIFY=log`, the notification names the command instead. `koujou ask` brings a dialog back. Notifications (macOS notification, plus the board) for: plans ready, a blocker, a one-way hold, STOP,
DONE, and the daily cap. Next slice: a read-only Owner inbox and Now strip on the board; board actions last.

### Idle work (not built)

The design had the loop draft the next plan packages and run `koujou tidy` when nothing approved is left; the driver
exits instead, unless a parked epic waits on the owner.

### Self-improvement without drift

- Lessons are filed as `factory:lesson` beads when seen (shipped). The retro runs after each `DONE`, in a koujou worktree,
  and ships by pull request with `tests/run.sh` and the demo.
- **Pinned:** each epic records the koujou commit it started on, and the linked checkout only fast-forwards (`koujou
  update`) when no epic is in progress, so a factory change never alters a run halfway through.
- **Loosening is detected mechanically,** not by the author's label: a diff that touches a protected section (marked in
  the skills: reviewer, validator, gate, permissions, budgets, blockers and one-way policy) or that lowers the agents an
  epic spawns goes to the owner as a proposal; everything else auto-merges when green.
- **No net growth:** a retro pull request may not grow the skills' word count unless it also removes; `tests/run.sh
  static` reports the count.
- Later, when there is data: revert by default any change whose expected effect is unconfirmed after three epics,
  scored on escaped bugs, and a canary project.

### Checks: gate-only

Instead of a second lane, the plan may set `checks: gate-only` on an epic whose tests really are the check (a test-suite
epic): no epic review and no validator. The retro compares.

### Safety

A validated allow-list (bad settings are silently ignored in headless mode, so the driver checks them first),
`--permission-mode dontAsk` so no pass hangs on a prompt, never `--dangerously-skip-permissions`; a time box per pass; the
per-epic budget plus a daily cap; the STOP file and `koujou loop stop`.

## Steps

**Slice 1 (proved before any real model call, then on a demo):**
1. `koujou next` and the three missing stamps.
2. `koujou-loop.py`: lock, STOP, orphan cleanup (`lost`), structured marker, failure classification, park, log, status;
   tier-1 tests with a fake `claude` for every marker, timeout, retry, sleep and orphan case.
3. `factory-run --headless`: wave cut points, markers, notify instead of ask.
4. Decisions policy: blockers narrowed, `factory:decision`, `factory:one-way` and the hold, the reviewer's audit; owner
   commands `approve`, `supply`, `release`; notifications.
5. Allow-list generation in `koujou init` and validation in the driver; pinning (stamp, no update mid-epic); mechanical
   loosening check and the word count in the retro and the static tests.
6. A `loop-todo` demo scenario (demo-todo through the loop) and one with the fix loop's planted bug.

**Then:** Orbitary Tests E3 through the loop, timed against chat and by hand. **Next slice:** read-only Owner inbox and
Now strip on the board, `checks: gate-only`, launchd unit. **Later:** board actions, scoring and revert-by-default, a
canary project.
