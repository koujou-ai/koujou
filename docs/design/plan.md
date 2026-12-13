---
status: draft 2, after one review round (seven teams of fresh agents: 132 answers pass, 10 failed and are answered here); not yet approved by the owner; approved by the owner on 2026-12-04; phase 0 is built, phases 1 to 3 are being built in the workbench, with phase 3 as a workflow wave; round 7 (twelve teams, against the code as built) passed 108 answers and 44 stood: 3 rows of phases 1 and 2, answered here, 3 checks of phase 0 and 38 checks that depend on the machine's speed, listed under phase 0
date: 2026-12-03
derived from: architecture.md (draft 3.6), vision.md (draft 3.3)
---
# koujou: plan — phases 0 to 5

One plan for the six phases of architecture.md, for one approval (R1). Phases 0 to 2 are cut into tasks: each names the files it may change and the checks that prove it. Phases 3 to 5 are cut into work packages with the checks architecture.md already lists under "Testing"; their tasks are cut when the phase before has landed, inside what is approved here.

```mermaid
flowchart LR
  A["p0-harness"] --> B["p0-base"]
  B --> G["p0-gate"] & L["p0-land"] & T["p0-times"] & C["p0-close"] & N["p0-next"] & S["p0-static"] & H["p0-hooks"] & LS["p0-loop-safety"]
  LS --> LR["p0-loop-record"] --> LH["p0-loop-hold"]
  N --> LH
  N & G --> SO["p0-ship-open"]
  L & T & C & S & H & LH & SO --> D["p0-docs"] --> M(["the scenarios, measured"])
  M --> P1["phase 1"] --> P2["phase 2"] --> P3["phase 3"] --> P4["phase 4"] --> P5["phase 5"]
```

## How it is built

The rules are the ones this design asks of the factory.

- **One task, one fresh agent, one worktree.** A task's branch `swarm/<task>` is cut from the phase branch `swarm/phase-<n>`. Its brief is this plan's row, the record's contract below, and the paths of architecture.md and the files in its lane.
- **Checks named with the task.** A task adds its tier-1 checks to a file of its own, `tests/cli/test_<task>.sh`, each named `<task>: …`, so `KOUJOU_CHECK='^<task>:' tests/run.sh cli` runs them alone (`tests/lib/expect.sh:8`). Today `tests/run.sh` runs one file (`tests/run.sh:11`), a script of 1,174 lines that every task would otherwise append to; p0-harness changes that first.
- **Landed by code** (R9). For each finished branch: rebase onto the phase branch; only files of its lane changed; its checks pass; the same checks fail on the phase branch with nothing of the task but its test file; `tests/run.sh static` passes; `git merge --no-ff`. A branch that fails a step goes back to a fresh agent with the failing lines.
- **The whole suite once** (R10, R7): `tests/run.sh` on the phase branch after its last landing, and never two suites at once on the machine. A builder runs its own checks, not the suite: at the snapshot the CLI tier's 370 checks all pass and took 23 m 25 s on the machine this was planned on (2026-12-03, with other agents running beside it).
- **Protected text apart** (R13d). Every change inside a protected section is a commit of its own, listed under "What needs the owner", so each can be taken or refused alone. `scripts/loosening-check.sh` flags them, as it should.
- **Measured before the next phase.** After a phase lands, the scenarios of `tests/README.md` (`demo-todo`, `loop-todo`, the planted bug) and the same request by hand are run again and recorded there (`AGENTS.md`). They run real agents and cost money (`loop-todo` cost $9.35 on 2026-12-02, `tests/README.md:102`), so the owner starts them.

## The record: phase 0's contract

Tasks that run side by side meet at these keys. All are beads metadata; a list is a JSON string, appended under one file lock by one function in `bin/koujou_lib.py`, and holds its newest 500 entries. "The run" is the epic, or a pass's run record (`bin/koujou_lib.py:211`).

| Key | On | An entry | Written by |
|---|---|---|---|
| `session_log` | the run | `{step, start, end, outcome, cost_usd, tokens}`; outcome is the marker, or `failed`, `limited`, `slept` | the loop, after each session |
| `check_log` | the run | `{at, kind, tree, result, seconds, who, task}`; kind is `gate`, `fast`, `accept` or `red`; who is `builder`, `session`, `land`, `ship` or `retro` | `koujou gate`, `koujou land`, `koujou accept --parent` |
| `waits` | the run | `{kind, start, end, id}`; kind is `ci`, `deploy`, `time`, `provider`, `landing-lock`, `owner` (phase 1 adds `suite-lock`) | the loop; `koujou land` |
| `asks` | the run | `{at, clause, marker, arg}`; clause is `approval`, `R13a` to `R13e`, `control` or `none` | the loop, when it parks an epic |
| `deferred` | the run | a task id | `koujou defer` |
| `ready_at` | a task | a time | `koujou close`, on each task the close made ready |
| `land_started_at` | a task | a time (the last attempt) | `koujou land` |
| `pr`, `pr_opened_at`, `pr_waits_for` | the run | the URL, a time, `merge: user`, `required review` or `one-way hold` | `koujou ship`, when it stops for a person |

An ask's clause is `approval` for a plan; `R13a` for a `factory:needs-user` bead; `R13b` for a one-way hold; `R13c` for a budget or a daily cap; `R13e` for a pull request that waits for a person; `control` for a stop the loop raised itself; and `none` for anything else, two failed sessions included. `none` is what the measure "asks outside R13" counts.

A session is logged in `session_log`, not in `agent_log`: the daily cap on agents and the board count every `agent_log` entry as an agent (`bin/koujou-loop.py:516-525`).

## Phase 0: measure and repair

**Built, 2026-12-04.** All fourteen tasks are landed on `swarm/phase-0`, each by the landing script, and the CLI tier passes there: 550 checks. Two things were done that no row asks for. `tests/cli/test_koujou.sh` was split into 27 files by area and removed, every check line accounted for by a script, and the loop's driver and park files were split again: the tier's 51 files take 14 m 00 s seven at once on 14 cores, where the 500 checks there were took 34 m 19 s one file after another. And `p0-shim-guard` gives a scenario's `setup.sh` the `bd` stand-in when it is run on its own, and stops a run whose stand-ins did not load; it is written and not yet landed. The scenarios have not been run: the owner starts them.

Round 7 read each row's checks against the test files: 57 of 61 clauses are shown by a check that fails without the behaviour, and three follow-ups stand. `koujou times` counts a repeat for one task on one tree, where the row says one tree: a second task's gate on a tree that had passed is not counted (`bin/koujou-times.py:85`). No check asserts that `pr` is stamped when ship stops for a one-way hold (`tests/cli/test_p0-next.sh:60`). The CHANGELOG check passes with a wrong line count or an empty expected effect (`tests/cli/test_p0-docs.sh:9-15`). And 38 checks in nine files depend on the machine's speed, most through a `timeout 60` on a loop run (`tests/lib/cli.sh:68`), which is the likely cause of the three checks that failed with 14 files at once; `p0-timing-rest` repairs them the way the driver and park files were repaired (a wait for what the check tests; a limit that only stops a hang).

| Task | What it does | May change | After | Checks, each named `<task>: …` |
|---|---|---|---|---|
| p0-harness | `tests/run.sh cli` runs every `tests/cli/test_*.sh`; a new file gets the suite's setup (a temp state directory, the checkout's `koujou` on the path, a fake `claude` and `gh`) from `tests/lib/cli.sh`. `tests/cli/test_koujou.sh` is not edited. The suite also runs on a machine with no GNU `timeout` (macOS has none, and the suite calls it) and with binary git hooks (p0-hooks): `tests/run.sh` and `tests/lib/cli.sh` put a stand-in from `tests/lib/shim/` on the path where one is needed (a `timeout`; a `bd` that adds `--skip-hooks` to `bd init`), and set `DO_NOT_TRACK=1` so the suite's `bd` calls send no usage metrics | `tests/run.sh`, `tests/lib/cli.sh`, `tests/lib/shim/`, `tests/cli/test_p0-harness.sh` | | a second test file runs; one failing file fails the run; `KOUJOU_CHECK` picks checks across files; with a binary hook on git's hooks path a fixture repository still commits; with no `timeout` on the path the stand-in ends a command at its limit |
| p0-base | the append function and its lock; `holder_of` (a task branch's run, a pass's run record); a `flock` helper; `tree_of`. The commands `gate`, `close` and `defer` in `bin/koujou`: usage lines, tracker lookup and dispatch, each to a helper file that says "not built yet", and their rows in `README.md`, which the static check asks for as soon as a command is dispatched (`tests/static/check.py:89-92`) | `bin/koujou_lib.py`, `bin/koujou` (header, dispatch), `bin/koujou-gate.py`, `-close.py`, `-defer.py` (stubs), `README.md` | p0-harness | eight processes appending at once lose no entry; a list keeps its newest 500; the holder of a task branch is its epic, of a pass its run record; `koujou gate`, `close` and `defer` reach their helper |
| p0-gate | `koujou gate` runs the profile's gate in this worktree, shows its output, exits with its status and logs the run (kind `gate`, or `fast` for a Markdown-only diff, with the tree and who). Who is `--who <name>`, else `KOUJOU_ROLE`, else `session`. `koujou ship` runs its gate through it with `--who ship`, and leaves `KOUJOU_ROLE` as it found it. `koujou accept --parent` logs each command it runs. The builder's steps 6 and 8 name `env KOUJOU_ROLE=builder koujou gate`; the final check names `koujou gate` | `bin/koujou-gate.py`, `bin/koujou-accept.py`, `bin/koujou` (`cmd_ship`, its two gate runs), `agents/factory-builder.md`, `steps/validate.md` (protected) | p0-base | a builder's run is on the epic with who `builder`; the final check's with who `session`; ship's with who `ship`; `accept --parent` logs one entry a task; with no run to log to, the gate still runs and exits the same; a red gate exits non-zero and is logged as `fail` |
| p0-land | `koujou land` stamps `land_started_at` before its checks; holds a lock for the epic branch from the rebase to the merge and records a wait when it queued; logs accept, red and the Fast gate with the tree they ran on | `bin/koujou-land.py` | p0-base | `land_started_at` is earlier than `merged_at`; two landings started at once on one epic run one after the other and the second records a `landing-lock` wait; each check a landing ran is in the `check_log` with the rebased tree |
| p0-times | `koujou times`: queue is built to land started (today reviewed to merged, which `koujou land` stamps in the same second, `bin/koujou-times.py:82`, `bin/koujou-land.py:129`); land is land started to merged; ready to claimed for each task; sessions by step with minutes, dollars and tokens; checks by kind and who, and how many ran on a tree that kind had already passed on (a gate: on that tree, whoever ran it; an acceptance command or its red run, which are a task's own: on that tree for that task); waits by kind | `bin/koujou-times.py` | p0-base | queue and land from the new stamps; sessions totalled by step; a gate passed twice on one tree is counted as a repeat, whichever task or step ran it, and an acceptance command only when the same task's had passed there; waits totalled by kind; a run with none of the new keys prints what it prints today |
| p0-close | `koujou close <task> --reason <text>` does what `steps/build.md` g tells the session to do: closes the task (or labels it `factory:awaiting-merge` with `--awaiting-merge`), removes its worktree and branch once the branch is on the epic branch, and stamps `ready_at` on each task that has just become ready. Step g names the command | `bin/koujou-close.py`, `steps/build.md` (g) | p0-base | the task a close unblocks gets `ready_at`, one still blocked does not; the worktree and branch go only when the branch is on the epic branch; `--awaiting-merge` labels, does not close, and still stamps; a task behind an open one-way hold is not closed |
| p0-next | `koujou ship` stamps `pr`, `pr_opened_at` and `pr_waits_for` when it stops for a person: `Merge: user` (`bin/koujou:556`); a profile whose "Required human review on pull requests" line names someone, where it now stops once the pull request is open (today it tries the merge and fails, `bin/koujou:573`); or an open one-way hold (`bin/koujou:557`). `koujou next` answers `blocked` with that reason while `pr_waits_for` is set and `pr_merged_at` is not; for a one-way hold, only while an open `factory:one-way` bead is left under the epic. What it answers while a built task waits behind a one-way hold does not change (architecture.md, open item 11). `koujou defer <epic>` moves out, as `factory:deferred`, each task that is not built and waits only behind an open gate or a `factory:needs-user` bead, when nothing else of the epic is left to build; the gate stays, and the ids go on the run's `deferred`. `koujou next` stays a read | `bin/koujou-next.py`, `bin/koujou-defer.py`, `bin/koujou` (`cmd_ship`, where it stops for a person), `SKILL.md:115-121` and `blockers.md` stage 3 (protected: who defers) | p0-base | an epic whose pull request waits for a person is `blocked` with the reason, and `ship` again once `pr_merged_at` is set; ship stamps the three keys for `Merge: user`, for a required review and for a one-way hold; after a release the epic is at `ship` again; `defer` moves an unbuilt gated task out, keeps its gate, records it, and the epic is at `validate`; a built task behind a one-way hold, and a stuck task, stay; `koujou next` still makes one `bd export` and no write |
| p0-ship-open | `koujou ship` on a branch whose pull request is already open uses it, where today a second `gh pr create` fails and ends the command (`bin/koujou:554`); so a ship that stopped for a person can be run again when the wait is over. For a profile that names a required review it goes on to the checks and the merge once `gh pr view` says the review is approved, and stops as before until then. Its one-way lookup also finds the holds of a pass (`--label factory:pass-<n>`; today it asks for the children of `pass-<n>` and finds none, `bin/koujou:497`) | `bin/koujou` (`cmd_ship`) | p0-next, p0-gate | ship on a branch with an open pull request opens no second one and merges it; with the required review approved it merges, and not approved it stops and stamps; a pass with an open one-way bead is held |
| p0-hooks | `koujou init` passes `--skip-hooks` to `bd init` when git's hooks path holds a hook that is not a script, and `koujou doctor` flags a `.beads/hooks` file that is not one. `bd init` copies the hooks it finds and appends its own text to each. Where they are binaries (a company's commit scanner installed as git's global hooks path), the appended file no longer runs: on such a machine the baseline run of the suite failed at its first commit with `.beads/hooks/pre-commit: cannot execute binary file`, and so does every commit in a project `koujou init` sets up there | `bin/koujou` (`cmd_init`, `cmd_doctor`) | p0-base | with a binary hook on the hooks path, `init` leaves it as it was and a commit works; `doctor` flags a hook file that `bd init` broke |
| p0-static | the static check counts, against a baseline taken at the commit before the first change: words in the skills, the agent files, the brief templates (`skills/factory-run/briefs/`, none yet) and the schemas (`*.schema.json` under `skills/` and `agents/`); lines in `bin/`; the steps `koujou next` can answer; the markers. It reports them, and fails on words, steps or markers above the baseline once `enforce` is set, which phase 3's last task does (R17) | `tests/static/check.py`, `tests/static/r17.json` | p0-harness | the four counts print against the baseline; a file added under `skills/factory-run/briefs/` and a `*.schema.json` beside a role file are counted; with `enforce` on, one word over fails; with it off, it reports and passes |
| p0-loop-safety | the loop's lock is a `flock` held for its life (today two starters can both pass a stale lock, `bin/koujou-loop.py:117-135`); the file keeps its pid and project for `koujou update`. A limit is read from an error result's text, or from stderr when there is no result, not from the whole output (`:407`) | `bin/koujou-loop.py` (`lock`, `unlock`, `classify`) | p0-base | two loops started at once on a stale lock leave one; a session that fails and whose text only mentions a rate limit is counted as failed; an error result that names a usage limit sleeps and is not counted |
| p0-loop-record | the loop writes a `session_log` entry after each session; a `waits` entry for each CI, deploy, time and provider wait, and an `owner` wait from a park to its answer; an `asks` entry with its clause when it parks | `bin/koujou-loop.py` (`cycle`, `wait_for`, `park`, `unpark`) | p0-loop-safety | each session is on the run with its step, times, outcome and cost; a CI wait and a provider wait have a start and an end; a park for approval records clause `approval`, one on a `factory:needs-user` bead `R13a`, one on a one-way hold `R13b`, two failed sessions `none`; an answered park records an `owner` wait |
| p0-loop-hold | while an epic is `blocked` on its pull request the loop starts no session; at each poll it asks `gh pr view` for the state and the review decision, stamps `pr_merged_at` when it is merged, and clears `pr_waits_for` when a required review has been given, so that the next `ship` session merges it. When `koujou next` answers `blocked` the loop runs `koujou defer` once and asks again | `bin/koujou-loop.py` (`pick`, `wait_answer`) | p0-loop-record, p0-next | an epic whose pull request waits starts no `ship` session over three polls; when `gh` says merged the next session is `ship`; when `gh` says the required review is approved the next session is `ship` and `pr_waits_for` is gone; a finished epic with one gated unbuilt task goes on to `validate` without an ask |
| p0-docs | the CHANGELOG entry for phase 0 with its expected effect and the lines it adds to `bin/`; the new helpers in `AGENTS.md`'s layout; `koujou gate`, `close` and `defer` on `docs/design/loop-architecture.html`; `tests/README.md` on running one task's checks | `CHANGELOG.md`, `AGENTS.md`, `README.md`, `docs/design/loop-architecture.html`, `tests/README.md` | all of phase 0 | the CHANGELOG has a phase 0 entry that states an expected effect and the lines added to `bin/`; `AGENTS.md` names the gate, close and defer helpers; the architecture page names the three commands; `tests/README.md` says how one task's checks run alone. Then `tests/run.sh` passes on the phase branch |

`bin/koujou` is shared by p0-gate and p0-next (and then p0-ship-open, after both), which change `cmd_ship` at different lines (the gate runs at `:528-531` and `:546-550`; the stop for a person at `:556`), and by p0-hooks, which changes `cmd_init` and `cmd_doctor`. p0-base adds every new command's dispatch first so that no later task touches those lines.

**What phase 0 proves.** `koujou times` on the scenarios splits the demo's 9 m 47 s by step, counts every gate run and who made it, and shows queue, land and wait time. Each later phase has a number to move.

## Phase 1: checks once

| Task | What it does | May change | After | Checks |
|---|---|---|---|---|
| p1-contract | `check_record_hours: 24` and `gate_timeout_minutes: 60` at the top level of the contract, and in the board's copy | `bin/contract.json`, koujou-ui `server/contract.json` | phase 0 | the contract has `check_record_hours` 24 and `gate_timeout_minutes` 60; the board's copy is equal (both repositories' contract tests) |
| p1-suite-lock | `koujou gate` takes `$KOUJOU_STATE/suite.lock` and names its holder; a gate that finds it held writes a waiter file and records a `suite-lock` wait; a run with `--yield` or `KOUJOU_ROLE=retro` yields to a waiter, and `koujou ship` under that variable passes it on; a gate past `gate_timeout_minutes` (the contract's, or the profile's Limits where it sets one) is killed and frees the lock. With `KOUJOU_ROLE=builder` and a "Task check" row in the profile it runs that row instead, without the lock (kind `task`) | `bin/koujou-gate.py` | p1-contract | a second gate waits and names the holder; a gate queued behind a yielding run gets the lock within one poll and the yielding run starts again; `KOUJOU_ROLE=retro` yields without the flag; a hung gate is killed at its timeout; a builder's run with a Task check row runs it and takes no lock, and without the row runs the gate under the lock |
| p1-record | the check record under `$KOUJOU_STATE/<project>/checks/`: written on a pass by `koujou gate`, `koujou land` and `koujou accept --parent`, read before a run; none for a dirty worktree, none for `KOUJOU_ROLE=builder`, ignored after 24 hours, skipped by `--fresh`. A tree reached from a gated tree by Markdown-only commits runs the Fast gate | `bin/koujou_lib.py`, `bin/koujou-gate.py`, `bin/koujou-accept.py` | p1-suite-lock | ship does not gate a recorded tree; `accept --parent` runs only what the tip has no record for; a dirty worktree reads none; an old record is ignored; a builder's run writes none; a Markdown-only commit after the gate runs the Fast gate |
| p1-land-rules | `koujou land` reads and writes the record; reads the Fast gate and the limits from the epic branch's `FACTORY.md` as it stands before the merge (`git show <epic branch>:FACTORY.md`); returns a branch that changes a test that existed where it was cut, or a file that defines the gate (`FACTORY.md`, and every path or glob on the profile's `- Gate files:` line, each in backticks and separated by commas, as `profile_command` reads a row's commands), outside its lane; returns a branch of tests alone unless the task is `qa` or the bug is stacked (a `bug` bead that depends on another `bug`: `bd dep add <bug> <deeper bug>`, `steps/validate.md:53`) | `bin/koujou-land.py` | p1-record | a branch that weakens another task's test is returned; one that edits `FACTORY.md` or a listed gate file is returned; a test-only branch is returned unless `qa` or stacked; a Fast gate the task's branch rewrote is not the one that runs |
| p1-task-check | the profile's "Task check" row and its `- Gate files:` line (paths or globs, each in backticks, separated by commas), in the template and in `koujou doctor`; the builder's steps 6 and 8 say what `koujou gate` runs for a builder; `SKILL.md:30` says the same and `:31` that the final check does not run again an acceptance command its tree has a record for (protected); `steps/ship.md:14` loses the `--no-gate` sentence; the retro runs the factory's tests and its ship with `env KOUJOU_ROLE=retro` (`skills/factory-retro/SKILL.md:16`, outside its protected block) | `skills/factory/reference/profile-template.md`, `agents/factory-builder.md`, `skills/factory-run/SKILL.md` (protected), `steps/ship.md`, `skills/factory-retro/SKILL.md`, `bin/koujou` (`cmd_doctor`) | p1-record (its skill text describes the record, so it must not land first) | `koujou doctor` names a profile with no Task check as a warning; no skill tells a session to pass `--no-gate`; the retro's skill names `KOUJOU_ROLE=retro` for its tests and its ship |
| p1-guard | `scripts/loosening-check.sh` watches `bin/koujou-loop.py`, `-land.py`, `-gate.py`, `-accept.py`, `-next.py`, `bin/koujou_lib.py` and itself, and (when they exist) `-plancheck.py`, `-effects.py`, `bin/koujou-run`; the landing rules and the record's rules sit between protected markers written as comments (protected: the guard itself) | `scripts/loosening-check.sh`, comment markers in `bin/koujou-land.py`, `-gate.py`, `-accept.py` and `bin/koujou_lib.py`, around the rules where p1-record and p1-land-rules put them | p1-land-rules | removing a protected block from `bin/koujou-land.py` is flagged; a change outside one is not |
| p1-docs | as p0-docs, for phase 1 | the files of p0-docs | all of phase 1 | the CHANGELOG has a phase 1 entry with its expected effect; `README.md` names `--yield`, `--fresh`, the Task check row and the Gate files line. Then `tests/run.sh` passes |

**What phase 1 proves.** Full gate runs for an epic of N tasks, counted from the `check_log`, before and after.

## Phase 2: the plan is checked by code

| Task | What it does | May change | After | Checks |
|---|---|---|---|---|
| p2-plan-meta | `factory-plan` writes `lane`, `shares` and `covers` on tasks and `criteria` on the epic, in the shapes below | `skills/factory-plan/`, `tests/scenarios/plan-covers-design/expect.sh` | phase 1 | the skill shows each of the four keys being written with `--set-metadata`, in the shape below; the scenario's expectations ask for them (run in tier 2) |
| p2-plancheck | `koujou plan-check <epic>` refuses a plan for each thing architecture.md section 9 lists, and warns when the profile has no Task check; `koujou approve` runs it and does not stamp a plan it refuses. The static check reads a command with a hyphen (`tests/static/check.py:84` reads `[a-z]+` today) | `bin/koujou-plancheck.py`, `bin/koujou` (`cmd_approve`, dispatch), `README.md` (its row), `tests/static/check.py`, and the test files whose fixtures run `koujou approve` (`tests/cli/test_first-loop-run.sh`, `test_loop-kj1vg.sh`, `test_loop-park.sh`, `test_loop-park-ask.sh`, `test_loop-park-dialog.sh`, `test_owner-commands.sh`): their tasks get a lane and an acceptance command that starts, so `approve` still stamps them | phase 1 | one check for each refusal: an acceptance command that cannot start; a criterion with no task; a task with no lane; two lanes that can match one file with neither dependency nor `shares`; a `qa` task that covers nothing; a lane with no Test map row; a prerequisite neither provided, gated nor marked; and `approve` leaves a refused plan unapproved |
| p2-land-lanes | `koujou land` returns a branch that changes a file in another task's lane unless one lists the other under `shares` | `bin/koujou-land.py` | p2-plancheck | a branch that edits a sibling's lane is returned; with `shares` it lands |
| p2-bd-calls | one read for a set of ids in `koujou accept` and `koujou land`; the number of `bd` calls a landing makes is counted in a check, before and after, hooks in the task worktree included (open item 9); the check installs `bd`'s hooks itself, because the suite's `bd` stand-in leaves them out where git's hooks are binaries | `bin/koujou_lib.py`, `bin/koujou-accept.py`, `bin/koujou-land.py` | p2-land-lanes | a landing makes fewer `bd` calls than the count recorded before the change |
| p2-docs | as p0-docs, for phase 2 | the files of p0-docs | all of phase 2 | the CHANGELOG has a phase 2 entry with its expected effect; the architecture page names `koujou plan-check` at the approval. Then `tests/run.sh` passes |

The plan's keys, each a JSON string in metadata:

| Key | On | Shape |
|---|---|---|
| `lane` | a task | a list of path globs from the repository's top, matched as `fnmatch` does: `["bin/koujou-land.py", "tests/cli/test_land*.sh"]` |
| `shares` | a task | a list of the task ids it may share a file with |
| `covers` | a `qa` task | a list of the task ids its suite covers |
| `criteria` | the epic | a list of `{"text": "<the criterion as approved>", "task": "<id>"}`; phase 4 adds `"accept"`, the command as approved |

**What phase 2 proves.** No preflight failure after approval on the scenarios; `bd` calls per landing.

## Phases 3 to 5: the wave as a workflow

On 2026-12-04 the owner approved this plan, asked for the build to run as a workflow and gave six hours, with the open decisions delegated. architecture.md, "The build wave as a workflow", is what was decided; it replaces the work packages p3-run, p3-builder, p3-cycle, p3-recover and p3-waits that stood here. Every task starts at once and builds against that section's contract; "Lands after" is the only order.

| Task | What it does | May change | Lands after |
|---|---|---|---|
| p3-wave-cli | `koujou wave args`, `take` and `report`; the dispatch of `koujou panel` | `bin/koujou-wave.py` (new), `bin/koujou`, `bin/koujou-panel.py` (a stub), `README.md` | |
| p3-wave-script | `workflows/koujou-wave.js`; a Node stand-in for the Workflow tool, in the tests only; `koujou link` links the workflows | `workflows/`, `tests/lib/workflow.mjs`, `tests/lib/players/`, `bin/koujou` (`cmd_link`) | p3-wave-cli |
| p3-wave-host | the loop's pass at the build step allows the Workflow tool and lifts the ten-minute wait | `bin/koujou-loop.py`, `bin/koujou-allowlist.py` | p3-wave-cli |
| p3-wave-prose | `steps/build.md` calls the workflow; the builder takes and hands in through code; a reviewer in a wave ends with its verdict | `skills/factory-run/steps/build.md`, `skills/factory-run/SKILL.md` (protected), `agents/factory-builder.md`, `agents/factory-reviewer.md` | p3-wave-cli, p1-task-check |
| p3-plan-width | the planner cuts for width; `workflows/koujou-plan-review.js` runs before the approval | `skills/factory-plan/`, `workflows/koujou-plan-review.js` | p2-plan-meta, p3-wave-script |
| p4-panel | `koujou panel open`, `vote` and `tally`; `workflows/koujou-panel.js`; a stuck task goes to the panel | `bin/koujou-panel.py`, `workflows/koujou-panel.js`, a seat's brief, `blockers.md` and `steps/validate.md` (protected) | p3-wave-cli, p3-wave-script |
| p3-docs | the CHANGELOG entries for phases 1, 2 and 3, `README.md`, `AGENTS.md`, the architecture page, and the throwaway script of the owner's first real run | the files of p0-docs | all |

Not built in this cut: p2-bd-calls; several epics at once and polled waits; `koujou run`; the reports as schemas beside each role file; the dollar budget per epic; p4-partial (an epic delivered short); p5-effects; the two scenarios of p3-measure. architecture.md says what each costs. Every run with real agents is the owner's.

## What needs the owner

Phases 0 to 3 were built on `swarm/phase-1` in a workbench (its last commit that is not a design document is `2efa8ea`) and come into the repository as one change, with main's kj-dea merged in. The workbench keeps the history: each commit named below can be read there with `git show`.

| What | When | Why it is the owner's |
|---|---|---|
| The first real run of the Workflow tool in a headless pass: `tests/README.md`, "The owner's first real run" (a throwaway script and the seven things the run must show) | run on 2026-12-05: its table has what each point showed. Three lines of the script could not show their point and still need the repair named under the table | every check of the wave runs under a stand-in |
| The scenarios (`demo-todo`, `loop-todo`, the planted bug, the same request by hand) | `loop-todo` ran on 2026-12-07 (32 of 33 checks, cut in two by the machine's sleep) and again on 2026-12-08 with `main` as its control on the same machine: 33 of 33, at 1.9 times `main`'s cost and half as long again (`tests/README.md`; the CHANGELOG entries of those days say what the runs found and what the difference is made of). The others were not run | they spend money and need the owner's account; one run measures the CHANGELOG's expected effects for phases 0 to 3 |
| The changes to protected text below, each a commit of its own in the workbench | with this change: to refuse one is to revert its lines | R13d: each can be taken or refused alone |
| koujou-ui: `server/contract.json` gets the two keys of p1-contract (commit `4f1ba06` on `swarm/ui`) | a change of its own in koujou-ui, merged with this one | each repository's tests compare the two copies |
| Copying the built factory into the repository, and any push | when the owner chooses | the repository is the owner's |
| The answers to the six questions of vision.md, given by delegation on 2026-12-04 | any time | the owner can overturn each |
| What was not built or was left (architecture.md, "What is given up" and "Defects known and left") | before relying on it | a backlog pass cannot be built by a wave yet |

Protected text changed, oldest first (`git show <commit>` in the workbench):

| Commit | What it changes |
|---|---|
| `ad11a59` | The final check runs its gate with koujou gate |
| `b2c5082` | factory-run says koujou defer moves gated work out |
| `430cea5` | blockers stage 3 names koujou defer |
| `2f4bb82` | factory-run says what a builder's gate runs, and that a recorded acceptance command is not run again |
| `9786463` | The loosening check watches the code the rules move into, and itself |
| `bef73cb` | A reviewer in a wave gives its verdict to code |
| `147eccc` | build.md says who checks a builder's done and who starts a labelled task's reviewer in a wave |
| `7c73f76` | Mark the check record's rules in the library, the gate and accept |
| `0adfb26` | validate.md sends a bug that converge names stuck to the panel |
| `bcff789` | blockers.md says a stuck task waits for no one |
| `3b01bf7` | factory-run says the builder hands its task in to code, and a labelled task gets its reviewer from the wave |
| `f782aff` | Mark the landing rules in koujou land |
| `888501d` | The loosening check watches the wave and panel helpers |
| `6ef3867` | The plan cuts its tasks for width, where the run skill said fewer, larger tasks |
| `e96000a` | koujou land reads a task's lane from its metadata first |
| `11a70fe` | Mark the panel's tally in koujou panel |
| `ca50789` | after a panel's tally, ask koujou converge again |
| `1ec5a31` | a reviewer in a wave diffs against the epic's branch |
| `20790ef` | Mark the lane rule in koujou land |
| `6907abf` | Mark the wave's rules in koujou wave |

## Sources

- `docs/design/architecture.md` (draft 3.6), `docs/design/vision.md` (draft 3.3), `docs/design/research.md`.
- The code cited inline, at the snapshot of 2026-12-03.
