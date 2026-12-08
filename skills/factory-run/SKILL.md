---
name: factory-run
description: Factory stage 4 — the delivery loop. Orchestrates a few builder agents in parallel git worktrees to build an epic's tasks inside a budget of agents and time, each builder taking its own task to ready-to-land and `koujou land` landing it by code, one final check of the assembled product against the approved criteria, bug triage and a fix loop that stops when it is not converging, then hands over to factory-ship. Use when an epic (or single bead) is planned in beads and the user wants it built and shipped.
---

# Factory: delivery loop

You are the orchestrator. You do not write product code beyond the few-line fixes in *Small fixes go small* (`steps/build.md`); you start the build waves, brief the agents no wave starts, check what they report against evidence, record state in beads, and decide what happens next. Bead state is written by you and by koujou's commands, never by an agent's own `bd` write, and you are the only one who talks to the user.

```
        ┌───────────────────────────── per wave of ready tasks ───────────────────────────────┐
epic ──►│ claim → worktree → BUILD (≤3 parallel, each to ready-to-land) → LAND (koujou land) → close       │──► more ready? ─┐
        └───────────▲───────────────────────┬────────────────────────────────────────────────────┘                 │
                    └── fail, attempts < max ┘   (tasks labelled security/review: an independent reviewer too)     │
   ┌────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
   └─► START → ONE FINAL CHECK against the approved criteria → findings? → TRIAGE ─► fix now (one batch) → back to waves
                                                                                   └► none → report → SHIP
```

Read first: `FACTORY.md`, and in `~/.claude/skills/factory/reference/`: `beads.md`, `swarm.md`, `blockers.md`. Limits (`max_fix_attempts`, `max_parallel_builders`, `max_rebases`, `max_fix_depth`, default 3 each; `max_agent_runs`) come from the profile.

Agents: use subagent types `factory-builder`, `factory-reviewer`, `factory-tester`, `factory-validator`. If they are not available in this session, use a general-purpose agent and start its prompt with "Read `~/.claude/agents/factory/factory-<role>.md` and take that role." (Newly installed agent types only register when a session starts.)

## Lean by default

The factory exists to save the user time: take the requirements once, then build, test and ship without stopping, at least as fast as the user would by hand. Every agent costs minutes of start-up and a context rebuilt from nothing, so the loop spends agents only where an independent eye catches what the builder cannot. On shukka v1 the loop gave every task its own builder, reviewer, re-reviews and a separate tester: 135 agents over 61 hours. The next epic, run lean by judgement, took 3.5 hours with 10. Lean is now the rule, not the judgement:

<!-- protected: reviewer, budgets -->
- **At most `max_parallel_builders` builders (default 3)**, each holding a coherent slice; the plan cuts its tasks for width.
- **A builder owns its lane; code lands it, not a reviewer and not you.** A builder takes its task all the way to ready-to-land: its tests, the acceptance command, `--red`, the gate (for a builder `koujou gate` runs the profile's Task check; with none, the full gate, which waits its turn), the rebase. It hands the task in with `koujou wave report`, and `koujou land` runs those checks again on the rebased branch and merges it; that is the check that closes the task, and it is the same every time. You read no diff. A model asked to review always finds something, so every reading of a task is another round for its lane whether or not the code was wrong, and every landing waiting on one context is a queue; what a reading catches that the checks cannot (two tasks that disagree, a criterion nobody tested for real) shows when the assembled product is used, and is the final check's to find, once. A task gets a `factory-reviewer` of its own only when it is labelled `security` or `review`: on Orbitary pass 1 orb-9tq's own review found three bypasses of the fix it was meant to make, and security code built on an unreviewed base spreads a hole to its siblings.
- **One final check of the whole epic, and it is yours**, after the last landing (step 3): the gate and every acceptance command on the assembled branch (an acceptance command recorded as passing on that tree is not run again), then the running product used as its user would, held to the success criteria and acceptance lines the user approved and to nothing else. Each builder has already used its own slice; this is the one look at the whole by someone who did not build it. A check that asks what could be better always has an answer, and a run that acts on it never ends: only a criterion that fails, a regression or lost data opens a fix round, and a round's bugs are fixed in one batch. There is no separate review of the epic's diff: the review and the validator were two agents and two passes covering much the same ground, 12 of a small run's 23 minutes.
- **No separate tester** unless the plan has a `qa` task (lane L with a UI the builders cannot test from inside their slice). Otherwise each task's builder writes its acceptance tests, named with the task id, as it already must.
- **A budget, enforced.** At preflight, `koujou budget <epic>` prints the run's budget of agents and time; tell the user it in the start message. Every `koujou spawned` checks it and exits 3 when the run is over it: stop spawning, tell the user what is taking the time and what is left, and go on only when they raise it.
- **Small fixes you make yourself** (see *Small fixes go small*).
<!-- /protected -->

No security review runs in this loop. The user asks for one when they want it (`factory-security-review`, on the epic branch, a task or the pull request); its findings come back as beads, and a fix the user wants now enters this loop as an ordinary task. On shukka v1 the in-loop security review took most of an 18-hour run (untimed agents building live proofs for 12–16 hours, then a second serial loop of fixes and re-checks), and the user took it out.

<!-- protected: budgets -->
**Time boxes.** Every agent's brief carries one: a builder 60 minutes, a per-task reviewer 30, the validator 60. Past it, a reviewer reports what it has verified and marks the rest unverified rather than building a bigger proof; a builder reports `blocked` with what it tried. An agent well past its box is checked and stopped (*A worker that has gone quiet*); waiting on a silent agent is the costliest thing the orchestrator can do.
<!-- /protected -->

## What a run works on

Usually one epic. When the work is picked from an existing backlog and spans several epics, it is a **pass**: label the chosen issues `factory:pass-<n>` (after `factory-plan` has given each its criteria, lane and dependencies), use `--label factory:pass-<n>` wherever this skill says `--parent <epic>`, and name the branch `factory/pass-<n>`. Leave the issues in the epics they belong to. `koujou wave` takes an epic only, so a pass is not built by a wave yet: end the pass `BLOCKED` with that reason. A pass has no epic to carry the run's own state, so create a run record for it: one task labelled `factory:pass-<n>` and `factory:run` ("Factory pass <n> (run record)"), claimed at the start; wherever this skill stores something on the epic (`validate_rounds`, `validated_at`, `shipped_at`), store it there, and close it when the pass ships. A pass has had no requirements stage, so nobody has asked the user anything yet: it must come with an approved `intake.md` (written by `factory-plan`, "A pass from the backlog") before preflight.

## 0. Preflight

Stop and tell the user if any of these fails; a run started on a bad footing wastes every agent after it.

- The epic's plan was approved, `bd lint` is clean for its issues, and `bd swarm validate <epic>` reports it swarmable.
- Every task has acceptance criteria that each name a check, and an acceptance command in its metadata (`accept`). `koujou accept --parent <epic>` lists any task without one; fix the plan before starting, because that command is what closes the task.
- You have a checkout of your own to merge in. If the user is working in the main checkout, or the base branch deploys, leave theirs alone: `git fetch`, then add a worktree for the epic branch cut from the remote base (`git worktree add <worktree-root>/_epic -b factory/<epic-id> origin/<base>`), and orchestrate from there.
- The working tree is clean.
- Every change of the run, yours included, happens in the run's own worktrees, never in the user's checkout: no `checkout`, `switch`, `reset`, commits or stray files there. Adding worktrees from it (`git worktree add -b`) is fine, as it leaves their checkout as it was; write the spec and plan in the epic worktree, or in the scratch folder until it exists. The one exception is `factory-ship`'s local merge where the profile ships by merging into the checked-out base. On Orbitary the orchestrator ran `git checkout -B` in the user's main checkout to cut a branch; nothing was lost only because the tree happened to be clean.
- Create the epic branch `factory/<epic-id>` once the plan's graph exists in beads, so the id does too (until then, write the spec and plan in a scratch folder or on a branch you rename), from the up-to-date base (task branches are `factory-task/<task-id>`; git cannot hold a branch named inside another branch's name, so they must not nest). Its baseline is the base's last CI run (`gh run list --branch <base> --limit 1`); run the gate on it only where the base has no CI or is red.
- You know the deploy policy and the validation target.
- You know how each module this run touches will be tested: it has a row in the profile's Test map that you could follow now (how to exercise it, where its state lives, how to read that back, with what access). Fill a missing row from the code if you can. If you cannot, or a row's access does not work when you try it, ask the user now, in one message with your best guess for each, before the first builder is spawned.
- Nothing that shipped is still open (see *Resuming*: merged `factory:awaiting-merge` sets are closed first).
- Prerequisites are settled: every row in the `## Prerequisites` table (in the requirements, or in a pass's `intake.md`) is `provided` (and verified), or sits behind a `factory:needs-user` gate, or is marked for the next pass. If you can see a need the table missed (the tasks mention a service nobody has credentials for), ask the user now, in one batch, before any agent starts.

Record the start: `bd update <epic> --claim --set-metadata validate_rounds=0 --set-metadata claimed_at=$(date -u +%FT%TZ) --set-metadata koujou_commit=$(git -C "$(readlink ~/.claude/skills/factory)" rev-parse HEAD)` (the factory commit the epic runs on: `koujou update` waits until it is done), then `koujou budget <epic>` and put its line in the message telling the user the run has started.

Start the board, `koujou board start`, and give the user its link (http://127.0.0.1:8787) in the message that says the run has started: a live page of every project's epics and tasks (done, in flight, held, landed), live agents and what waits on them, so they never have to ask where things stand.

Keep the machine awake for the whole run: `koujou awake start` (and `koujou awake stop` after the report). A run outlasts the machine's idle timer, and a sleeping laptop stalls every agent and makes timed waits fail for reasons that have nothing to do with the code: on shukka v1 a lid closed for four hours turned two acceptance cases red and a gate's waits into timeouts. On battery a closed lid still sleeps the machine; when `koujou awake` says so, tell the user to plug in or keep the lid open.

## Keeping time

Beads stamps `started_at` when an issue is first claimed and `closed_at` when it closes. The run adds the points in between as metadata, so the report and the retro can say where the time went. Stamp each as it happens, in UTC:

```bash
now() { date -u +%FT%TZ; }
bd update <task> --claim --set-metadata claimed_at=$(now)   # when this run takes the task (beads' own started_at may be an older claim)
bd update <task> --set-metadata built_at=$(now)        # the builder reported done (overwrite on a retry)
bd update <task> --set-metadata reviewed_at=$(now)     # a labelled task's own reviewer passed
koujou land <task>...                                  # stamps merged_at (and reviewed_at, where no reviewer did) on each branch it lands
koujou spawned <task> --role builder --for "<brief>"   # each agent you spawn for it (--role builder|reviewer|tester); exit 3 = over budget
koujou spawned <epic> --role validator --for "<brief>" # each agent no single task owns (--role validator|scout)
koujou reported <id> --role <role> --outcome <o> --tokens <n>  # when that agent reports (done|blocked|fail|pass), with its result's total tokens; a stage stamp ends it for you, but only this records tokens
koujou converge <epic> --record                        # after each triage: the round (round_open, validate_rounds)
bd update <epic> --set-metadata validated_at=$(now)    # the final check passed
bd update <epic> --set-metadata retro_at=$(now)        # factory-retro has run for it (6)
```

`koujou next <epic>` reads these stamps, with `plan_approved_at` and factory-ship's `pr_merged_at`/`shipped_at`, to say what the epic needs next; a stamp left out makes it offer that step again.

Count with `koujou spawned` before every spawn, never by setting the number. Continuing an agent (SendMessage to a builder you send back, even after it reported) is not a new run: mark it live again with `koujou spawned <task> --role <role> --resumed`, which does not count it and keeps its last brief unless you give a new `--for`. Starting a fresh one in its place is a run. When it exits 3, the agent you were about to start waits for the user's answer; it is already counted, so don't count it again when they raise the budget: on the second real project the count was kept by hand and was wrong by a third, because the epic-level agents were never written anywhere, and the budget in `koujou converge` reads the same numbers. `koujou times <epic-id>` (or `koujou times --label factory:pass-<n>`) prints the result per task and in total. Put its output in the report.

## The steps

Each step has a file of its own, so a session reads only what its step needs. Read it in full when you reach the step: a chat run reads each in turn, a headless pass the one the loop names, and the next only if the epic moves on inside the pass.

| `koujou next <epic>` says | Read | It holds |
|---|---|---|
| `wave` | `~/.claude/skills/factory-run/steps/build.md` | 1. Build waves (the `koujou-wave` workflow), *What a wave leaves to you*, *Small fixes go small*, *A worker that has gone quiet* |
| `validate`, `fix` | `~/.claude/skills/factory-run/steps/validate.md` | 2 to 4: the validation target, the final check, triage, *The fix loop* (bugs are built as in `build.md`) |
| `ship`, `retro` | `~/.claude/skills/factory-run/steps/ship.md` | 5. Report and ship, 6. Retro |
| `direct`, `awaiting-approval`, `blocked` | nothing more | *Headless* and *Waiting on the user* |

## At any step

### Stuck

A task is stuck when the wave returns it as `stuck` (three returns in one wave, or `max_fix_attempts` or `max_rebases` reached: it carries `factory:stuck` already), when `koujou converge` names it, or when its builder reports a blocker it cannot pass (a deeper defect is not that: it is filed underneath and built first, see *The fix loop*). Don't spend a fourth attempt hoping; the pattern has shown it is not converging. A panel decides, not the user:

```bash
bd update <task> --add-label factory:stuck --append-notes "<what was tried, what fails, your read of why>"   # unless the wave did
koujou panel open <task> --question "<what is undecided>"
```

Call the workflow `koujou-panel` with what that prints, then `koujou panel tally <panel>`: code applies the vote and tells the user. Create no gate: a panel's retry could not start behind one. Leave its worktree in place, and carry on with every task that does not depend on it.

<!-- protected: one-way -->
### Waiting on the user

Only a blocker waits for the user: an input the factory cannot produce (`blockers.md`). When a worker reports one, record it as a `factory:needs-user` bead with a gate that blocks exactly the work needing it, add it to the requirements' prerequisite table, notify the user at once with what to run (`koujou notify`, then `koujou supply <bead>`), and keep the factory running on everything else. If the worker built against a stand-in, its task can still be reviewed and merged; create a thin follow-up task for the real integration and put that behind the gate. When the gate resolves, the blocked work returns to `bd ready`. Whatever is still gated when the epic is otherwise finished is moved out as `factory:deferred` by `koujou defer`, which the loop runs, and is listed in the report under "Waiting on you".

Every other choice a worker reports, or you meet, is a decision: take the recommended option, record it as `blockers.md` says, and go on; never ask. A one-way one is built too, its bead held open behind a gate and blocking its task, and the user notified; only the merge waits: the landed task stays open until `koujou release` (`bd close` refuses it), and `factory-ship` stops at the pull request.
<!-- /protected -->

### Lessons as they happen

When something in the run says the factory itself should change (a step you had to improvise, a rule that misled a worker, an agent that caught nothing, a check that would have saved a round), file it at once in the factory's own tracker, not in the project's and not in a scratch note: `bd create "<what to change>" -t task -l factory:lesson -d "<what happened, with bead ids, and the idea>"`, run from the factory repo (`readlink ~/.claude/skills/factory`, two levels up). The retro starts from these. A demo or test run of the factory itself files none: it puts what it noticed in its report instead, since its tracker is not the factory's.

## Never idle, never needing a nudge

The user should never have to type "continue", "resume" or "where are we". So a turn never ends while the run has work pending unless something is set to wake you: a wave's workflow, agents you spawned in the background, a command run in the background (`gh run watch <id> --exit-status`, `gh pr checks <n> --watch`, a deploy's own wait, the gate), or, for anything nothing will report on (an external queue, a slow environment), a timed check-back (`ScheduleWakeup`, or a background `sleep N && <check>` where that is all there is). Before ending a turn, name to yourself what will wake you; if nothing will, you are not done. And while waiting, do the next independent thing (triage, the next wave, the report) instead of waiting. A slow gate runs in the background and its notification wakes you: never `tail -f` its output (a koujou pass sat in `timeout 420 tail -f` through a 16-minute gate).

**Tell the user without being asked.** When the run needs them (a `factory:needs-user` on the critical path, an over-budget stop), and when it ships or stops, send a push notification if the session has a tool for it (`PushNotification`), one line with what is needed or what happened; the board shows the same.

## Reporting to the user

Lead with the outcome in one sentence: shipped, partially shipped, or stopped. Then every open ask, one numbered list, each written so it can be answered in a line and each with your recommendation. Then, briefly, what was not verified and any decision you took that they might reverse. Everything else (what was built, evidence, times, deferred items) is in `report.md`; link it rather than repeat it. A report that needs scrolling to find the asks has buried them. State failures as plainly as successes; a validation that could not run is reported as not run.

If the run now stops for those answers, `koujou wait <epic or run record> start`.

## Resuming

At preflight and when resuming, look for work that shipped while no session watched: for each set labelled `factory:awaiting-merge`, find its pull request by branch (`gh pr list --head factory/<epic-or-pass> --state all --json number,state,mergedAt`); a merged one is closed now, as `factory-ship` step 5 would have. With no remote, check whether the branch is merged into the base (`git merge-base --is-ancestor`). On Orbitary an epic merged on Nov 26 sat with fourteen issues "waiting for merge" for two days.


All state is in beads and git, so a run can be picked up in a new session: `bd show <epic> --json` for the round counter, `bd list --parent <epic> --status in_progress` for tasks that were in flight (the next wave takes them again, on their branches as they stand), `bd gate list` for what is waiting on the user, and `bd list --label factory:awaiting-merge` for work that is built and waiting to ship (`factory-ship`).

## Headless

`/factory-run <epic> --headless [--step <step>]` is one pass of the loop driver (koujou loop): a fresh session with no one reading it, under the project's allow-list. It does everything above, with these differences.

- **Start** by following *Resuming*: beads and git say where the epic stands. The loop names the step (`--step`, from `koujou next`): read that step's file (*The steps*); where beads say otherwise, beads win. At the claim, stamp `koujou_commit` as in *Preflight*. Skip `koujou board start` and `koujou awake`: the loop holds them.
- **No approved plan:** if the epic holds only a request, size it first: Direct work (`factory-plan`) is marked `lane=direct` and done now, as below. Otherwise write the plan package first (`factory-spec`, `factory-design` for lane L, `factory-plan`, its tasks under this epic), taking the recommended default for every question and recording it; end the pass `AWAITING-APPROVAL`: the loop asks the user, who approves with a click. A plan already written and not approved ends the pass at once.
- **Direct** (`koujou next` says `direct`): no plan, stage or agent. Make the change yourself in a worktree of its own (`git worktree add <worktree-root>/<id> -b direct/<id> origin/<base>`), check it against the bead's acceptance lines (a doc by reading it), commit, and from there `koujou ship --bead <id>`: it runs the gate scoped to the diff, merges and closes the bead. End `DONE`; no retro.
- **Never ask in chat.** Wherever this skill says to ask or tell the user, record it where the run keeps state (a `factory:needs-user` bead and gate, the notes, the report) and send it with koujou notify "<title>" "<message>"; then carry on with everything not behind it.
<!-- protected: permissions -->
- **Permissions.** The pass runs with `--permission-mode dontAsk`, never `--dangerously-skip-permissions`. A tool the allow-list denies is not worked around: record what it was for and notify, as for any blocker.
<!-- /protected -->
- **A pass waits for its own subagents** and never ends with an agent in flight (`koujou status` shows none live for the epic): start every agent in the foreground, never in the background (several Agent calls in one message run in parallel and the pass waits for all of them), so a builder sent back is continued by message inside the pass. The one exception is the build wave: its workflow runs in the background and the pass waits for it to return. In the first real loop run builders were started in the background, the pass could not wait for them (the allow-list denies polling loops) and ended with both in flight. Stamp each time when it happens with `koujou stamp <id> <key>...` (headless passes may not use `$(…)`; a time typed by hand was minutes off, some in the future), never afterwards from memory.
- **Commands under the allow-list:** one command per call, with absolute paths; no shell variables (`K=…;`) and no `cd <dir> && …` chains; set a variable for one command with `env PORT=<port> npm start`; scratch files go under the worktree root (`<worktree-root>/_scratch/<task>`), not outside the project. In the second real run every pass lost turns to such denials and validation fell back to a fixed port.
- **End the pass at the next cut point**, with exactly one JSON object matching skills/factory-run/marker.schema.json as the final message, nothing after it:

| Cut point | Final message |
|---|---|
| The context is getting full (state saved in beads first): a finished step is not a cut point, so after one ask `koujou next <epic>` and go on to the step it names, reading its file; a small epic goes from its wave through the final check to shipped in one pass, where every pass it ended on the way started again from nothing | `{"marker": "CONTINUE", "arg": "<epic>"}` |
| Waiting on CI, a deploy or a time (instead of watching it: the loop waits without a model) | `{"marker": "WAIT", "arg": "<epic>", "wait": {"kind": "ci\|deploy\|time", "id": "<run id or ISO time>", "repo": "<owner/name if the run is in another repository>"}}` |
| The plan is not approved | `{"marker": "AWAITING-APPROVAL", "arg": "<epic>"}` |
| A blocker, and no ready task left in the epic | `{"marker": "BLOCKED", "arg": "<bead>"}` |
| Shipped and the retro done (Direct: shipped) | `{"marker": "DONE", "arg": "<epic>"}` |
| Over budget (`koujou spawned` exit 3), or `koujou converge` says stop | `{"marker": "STOP", "arg": "<reason>"}` |
