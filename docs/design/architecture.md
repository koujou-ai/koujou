---
status: draft 3.6, approved by the owner on 2026-12-04 with the plan; the same day he moved the build wave to a workflow and delegated the open decisions (see "The build wave as a workflow"); phases 1 to 3 were then built and audited (round 8). Before that: draft 3.5, after six review rounds (round 1: 32 findings confirmed; round 2: 37 confirmed, and all eight reviewers judged the all-code driver of draft 2 not ready; round 3, on fixed questions: 112 passes and 43 fails, each answered in draft 3.1; round 4 re-checked those 43 and read for contradictions: 12 items left; round 5 asked those 12 again and swept for contradictions with three lenses: 4 items left, answered in draft 3.3 with what writing the plan found; round 6 found those 4 answered and checked the plan, which changed four sentences here; round 7 checked the plan against the code after phase 0 was built, which changed one sentence here)
date: 2026-12-03
derived from: vision.md (requirements R1 to R21), research.md (evidence), loop.md (the loop as built, v2)
---
# koujou: architecture — the loop runs the build, sessions keep the judgment

In this document a **session** is one headless `claude -p` run of `factory-run` at a step, which loop.md calls a pass. A **pass** here is only a backlog pass, the `factory:pass-<n>` label (`skills/factory-run/SKILL.md:45`); wherever this says epic, a backlog pass works the same way through its run record.

## Problem

Since 2026-12-02 one session carries an epic from its wave through the final check, the ship and the retro (`CHANGELOG.md:5-16`). What is left:

1. **The session schedules, lands and waits.** On the demo request it took 9 m 47 s from approval to done, the retro included. Its two builders, side by side, took 2 m 14 s on the same fixture. One agent by hand took 1 m 03 s (`tests/README.md:94`, `:102`, `:110`).
2. **A freed slot is not refilled.** The session starts every builder in the foreground and waits for all of them (`SKILL.md:157`), so a finished branch waits to land and a ready task waits to start.
3. **One epic at a time.** One session per project (`bin/koujou-loop.py:117-125`). While the loop watches a CI or deploy run, every queued epic waits (`:665-667`). A shipped epic's retro runs inside its session, before the next epic starts.
4. **Checks repeat.** Each builder runs the full gate, twice when its rebase moved (`agents/factory-builder.md:22`, `:24`), and builders run them side by side; `koujou land` runs again what the builder ran; the final check runs the gate; `koujou ship` runs it again unless the model passes `--no-gate` (`steps/ship.md:14`); then CI (research.md 1.2).
5. **Ten kinds of stop go to the owner** that a model or code could settle (research.md 1.1).
6. **`bd` runs one call at a time** (research.md 2), so every extra caller slows the others.

## Approaches compared

| | H. The loop runs the build; sessions keep the judgment | A. Code runs everything | B. Keep the session, repair it | C. A Ralph loop per slot |
|---|---|---|---|---|
| What starts builders, lands and closes | code | code | a model session | code, in each loop |
| A freed slot is refilled at once | yes | yes | no (cause 2) | yes |
| Several epics at once; a CI wait holds nothing | yes | yes | no | yes |
| What a model still decides | a builder's report that is not a clean done; the final check; ship; the retro | disputes only | everything | nothing: there is no place for it |
| What must be written again in code | starting, reaping, landing, closing, slots, waits | all of that, and triage, the final check, ship's failure paths, the report, preflight, the bug stack: round 2 found twelve things draft 2 dropped | nothing | the same as H, in several processes that share `bd` |
| Sessions from approval to shipped | the builders; a session for each `validate` and `ship` step; a sort session when a report is not a clean done | the builders | one session and the builders | the builders |
| Steps, markers and roles | as today; a panel seat in phase 4 | 11 kinds of unit, 4 result schemas, 2 new roles | as today | as today, less the session |

### Recommendation

We choose H. It is the part of A that is mechanical and already half in code: `koujou next` says what is ready and `koujou land` lands it. What the orchestrator does by judgment stays with a session reading today's step files, so nothing it does is dropped. B's repairs come first, as phases 0 to 2, because they pay under any of these and they produce the numbers. A is where H can go next, if those numbers show the remaining session holding the time and the owner chooses a final check made by code (vision.md, question 6). We do not design A here.

C is H with the loop split across processes. We fold it into one because `bd` takes one caller at a time, and because one process can order work across epics.

## Design decisions

| # | Decision | Why | Meets |
|---|---|---|---|
| D1 | The loop starts builders, reaps them, lands and closes. A model session is started only for a step that needs judgment. | causes 1 to 3; research.md 3.3, 4 | R4, R5, R15 |
| D2 | The loop runs several children at once: builders up to the pool, one judgment session for each epic, one retro. | cause 3 | R4, R5 |
| D3 | A builder is one fresh `claude -p` session on one bead, with a brief written by code and a report checked against a schema. A returned task gets a new session. | research.md 3.1, 3.2 | R16 |
| D4 | A builder's report is acted on by code only when it is a clean done. Anything else goes to a session, which applies `steps/build.md` as the orchestrator does now and ends by saying what the loop is to do with the task. | round 2: `needs_user`, `discovered` and `blocked_by` had no owner | R12, R13 |
| D5 | Every child has a run directory with a lock held by a wrapper and a result file. What is running is read from the locks, what landed from the epic branch's merge commits, what is ready from beads. | a stamp written after its event is lost in a crash (loop.md:79-80) | R16 |
| D6 | `koujou land` runs its checks itself on the tree it merges and never takes a builder's word for them. A record that `koujou land`, `koujou gate` or `koujou accept --parent` wrote for that tree counts (D7). | R9 | R9 |
| D7 | A check passed by `koujou land`, `koujou gate` or `koujou accept --parent` on a tree is not run again on that tree for 24 hours. A builder's runs write no record. | research.md 1.2, 6.4, 6.6 | R11 |
| D8 | One full suite at a time on the machine: `koujou gate` holds a lock whoever calls it. | `LEARNINGS.md:11`; research.md 3.5 | R7 |
| D9 | A CI or deploy wait is polled by the loop. `done` means shipped; the retro is its own session in its own slot. | research.md 1.3 | R5, R20 |
| D10 | Disputes go to a check, then to the session that holds the judgment at that step, then to three agents answering blind, then the task is set aside. Each rung has a count that ends it. | research.md 5 | R12, R14 |
| D11 | An epic that ends short of what was approved opens its pull request and waits for the owner to release the merge. | `steps/ship.md:16` | R13, R14 |
| D12 | One loop per project. The suite lock is machine-wide; the pool is per project. | the smallest change | R4, R7 |

## The design

### 1. Shape

```mermaid
flowchart TB
  subgraph L["koujou loop: one process, no model"]
    direction LR
    G["read the graph<br/>(one bd export)"] --> RP["reap children<br/>that ended"] --> PW["poll waits:<br/>CI, deploy, owner"] --> ST["start what is ready,<br/>epic by epic"] --> G
  end
  ST -- "one task each" --> B["builders, testers, reviewers"]
  ST -- "code" --> LD["koujou land, then close"]
  ST -- "a step that needs judgment" --> S["sessions: sort, validate, ship,<br/>direct, plan, retro"]
  B -- "report" --> RP
  LD -- "result" --> RP
  S -- "marker" --> RP
  L <--> BD[("beads")]
  LD <--> GT[("git: epic branch,<br/>task worktrees")]
```

### 2. Who does what

Everything the session does today is kept, moved into code, or named as removed.

| Duty | Today | After phase 3 |
|---|---|---|
| Size a raw request; draft its plan package (`SKILL.md:151`) | the session | a session, unchanged, when nothing approved is ready |
| Preflight; open the epic: branch, worktree, claim, `koujou_commit`, budget (`SKILL.md:47-62`) | the session | `koujou open`, in code. Of the two checks that need judgment (`:58`, `:60`), the mechanical part (a Test map row exists; each prerequisite is provided, gated or marked for the next pass) moves to the plan check at approval; the judgment stays with the session that writes the plan |
| Pick the ready tasks, compare lanes, prepare worktrees, brief and start builders (`steps/build.md` a to c) | the session | the loop |
| Read a builder's report (`steps/build.md` d, `:30-33`) | the session | the loop for a clean done; a sort session for anything else |
| A reviewer for a `security` or `review` task (`steps/build.md:32`, e) | the session | the loop starts it; a pass with nothing to act on lands; anything else goes to a sort session |
| Land (`steps/build.md` f) | `koujou land`, called by the session | `koujou land`, called by the loop |
| Close the task, remove its worktree, push the epic branch (`steps/build.md` g, `:67`) | the session | the loop |
| A returned branch (`steps/build.md` f) | the session continues its builder | the loop starts a fresh builder with the failing lines or the conflict |
| A `qa` task, built in the first wave and landed last (`steps/build.md:22`) | the session holds its branch | the loop holds a clean done `qa` task and lands it after the tasks it covers |
| A quiet or over-box worker (`steps/build.md:77`) | the session looks and replaces it | the loop applies the same rule (`bin/koujou-ready.py:62`): a builder whose worktree has not changed for three times the slowest build so far, and at least ten minutes, or one past its box, is killed and replaced, with what stalled in the new brief |
| A run that slept with the machine (`bin/koujou-loop.py:399-402`) | the session is retried, not counted | the same for every child: its box is measured on the monotonic clock |
| Stuck (`SKILL.md:105-113`) | the session labels and gates it for the owner | the loop, by the same rule; from phase 4, section 8 |
| Blockers and decisions (`SKILL.md:115-121`, blockers.md) | the session | a sort session, by the same rules |
| The final check, triage, small fixes, the fix loop's rounds (`steps/validate.md`) | the session | a session at `validate`, unchanged; the loop builds the bugs it files |
| Report and ship (`steps/ship.md` 5, `skills/factory-ship`) | the session | a session at `ship`, unchanged; the loop polls the waits it ends on |
| The retro (`steps/ship.md` 6) | the same session, before the next epic | its own session, in its own slot |
| Direct (`SKILL.md:152`) | the session | a session, unchanged |
| The mailbox (swarm.md 3, 4) | builders post; the session reads and relays | builders post; a sort session reads when a report names a need; `koujou land` posts as now |
| Lessons, notifications, asks, the board, keep-awake | the session and the loop | unchanged |

Removed: the rule that a session waits for its builders (`SKILL.md:157`); the retro as a condition of `DONE`; the `--no-gate` sentence (`steps/ship.md:14`).

### 3. The loop's cycle

```
cycle:
  graph = export()                     # one `bd export`. If it fails or takes over a minute: reap and poll, start nothing
  for child in children that ended:    # section 4
      builder or tester, clean done -> a `security` or `review` task: start its reviewer; a `qa` task: hold it until what
                                       it covers has landed; otherwise start land
      builder or tester, otherwise  -> queue a sort session for that report; the bead stays running until it is sorted
      reviewer                      -> a pass with no finding, follow-up, suggestion or `security_sensitive` mark:
                                       start land; otherwise sort
      sort session                  -> do what it says for the task: land, return with these lines, Stuck, or hold
      land, landed                  -> close the task; remove its worktree; push where the profile says
      land, returned                -> a fresh builder with the lines; at max_fix_attempts or max_rebases: Stuck
      session                       -> act on its marker, as the loop does now; WAIT joins the waits
      no valid result               -> lost: count it; the third on one bead is Stuck
      ended on a provider limit, or slept -> start it again in the same worktree; not counted
  for child in children past their box, or quiet: kill it; it is lost
  for x in waits: poll once            # never block
  for epic in approved epics, by priority and age:
      step = koujou next(epic)
      wave, fix                      -> for each ready task: a builder, if the pool has a slot and `koujou spawned` allows
      validate, ship, direct, a plan to draft
                                     -> one session, if none is running for this epic. A report queued for sorting
                                        goes first; it comes from the reap, not from `koujou next`
      retro                          -> its session, if the retro slot is free
      blocked, parked, awaiting-approval -> the ask, as now; only this epic waits
  wait for a child to end or the next poll
```

A **clean done** is a report with status done, every criterion met, its accept, red and gate lines passing, and nothing under `needs_user`, `needs`, `blocked_by` or `discovered`. The loop refuses anything else as done, as `steps/build.md:31` tells the orchestrator to. A clean done may list `decisions`: reversible choices the worker took inside its lane (builder.md:40). The loop files each as a decision bead. A choice the worker marks one-way makes the report not clean.

A bead is given to a builder only if it has an acceptance command and a lane (`steps/validate.md:41` asks the same of a bug). One that has neither goes to a sort session.

### 4. Children: started, watched, recovered

Each start makes a run directory, `<worktree root>/_runs/<bead or epic>/<kind>-<n>/`, with the brief, a lock file, a pid file and the result. The directory and its lock exist before anything is written to beads.

- A wrapper, `koujou run`, takes the lock on a descriptor its child cannot inherit, writes its pid, starts the command in a new session with its output going to the result file, waits for it, kills whatever is left of that process group, and releases the lock.
- **Running** means the lock is held. **Ended** means the lock is free and the result parses against its schema. **Lost** means the lock is free and it does not.
- Only the newest run directory of a bead counts.
- Stamps and counters are written when the child is reaped, each with the run's name, so reaping the same run twice writes them once. The run is marked done after that write succeeds; until then the next cycle tries again.
- **On start** the loop reads the run directories first, then beads. A bead with a running child is running whatever beads says.
- **Landed** means the epic branch has a merge commit whose second parent is the task branch's tip, or the land run's result says merged. A branch with no commits of its own is not landed.
- At its box a child gets a termination signal, a grace period, then a kill, as `kill_pass` does now. The box is measured on the monotonic clock: a run whose wall clock ran ahead of it by more than the sleep gap slept with the machine, and is started again without being counted.
- The run directories are working files. Losing them costs the work of the builders that were running; nothing that landed is lost or landed again, because landed is read from the epic branch.

### 5. The builder

```
KOUJOU_ROLE=builder claude -p "Read <factory>/agents/factory-builder.md and take that role. <brief>"
    --output-format json --json-schema <report schema>
    <the permission arguments a session gets today (bin/koujou-loop.py:327-343), with a copy of the
     project's settings that leaves out the `bd prime` session hook>
    --disallowedTools "Bash(bd close *)" "Bash(bd update *)" "Bash(bd create *)"
    --max-budget-usd <the task's cap less what its runs have spent>
```

- The prompt names the role file, as `SKILL.md:22` does for a session without agent types. `<factory>` is the installed factory, or the checkout given to `koujou loop start --factory`.
- **The brief** is what `steps/build.md:24` lists, written by code, with the role's time box added (`SKILL.md:40`): the bead id; the worktree and branch; the path to `FACTORY.md`; the swarm protocol; the siblings in flight and their lanes; a port offset and a database suffix; a scratch folder; and, on a return, the failing lines and the bead's notes where a retry today carries the reviewer's findings.
- **The builder's steps** are those of `agents/factory-builder.md`. Phase 1 changes which checks it runs (section 6). Its report keeps its fields (builder.md:44-64) and becomes JSON; a choice it took moves from `notes` to a `decisions` list, each with its alternatives and whether it is one-way.
- **A return** is a fresh session in the same worktree. The work is in the worktree and the reason is in the brief.
- **Limits.** The time box is in the brief, and a builder reports `blocked` before it ends (`SKILL.md:40`); the loop's kill is the backstop. A run's cost goes on the bead when it is reaped. A replacement for a lost or killed run is a new run and is counted (`SKILL.md:88`, `steps/build.md:77`). One that replaces a run ended by a provider limit or a machine sleep is not.
- **Beads.** A builder reads its task and its mailbox and posts comments, as now. The deny list refuses the plain form of closing, updating and creating beads. The loop also counts a task as finished only when it has landed (section 4): a bead closed any other way is reopened, and the event recorded.

A tester (`qa` tasks) and a reviewer are started the same way with their own role files and time boxes.

### 6. Landing and checks

`koujou land` keeps what it does: rebase onto the epic branch, acceptance, `--red`, the Fast gate, `git merge --no-ff`, its stamps and its mailbox posts. It changes in five ways:

1. It holds a lock for the epic branch from the rebase to the merge.
2. It reads the gate, the Fast gate and the limits from the epic branch's `FACTORY.md` as it stands before the merge, not from the task's tree.
3. It returns a branch that deletes or changes a test file that existed where the branch was cut, or a file that defines the gate (`FACTORY.md`, and the files the profile lists on its `Gate files` line), unless the task's lane names that file.
4. It returns a branch that changes only tests, unless the task is labelled `qa` or the bug is stacked: a `bug` bead that depends on another `bug` (`steps/validate.md:53`). Today such a branch skips `--red` and lands.
5. From phase 2, when lanes have the form section 9 gives them, it returns a branch that changes a file in another task's lane, unless one of the two tasks lists the other under `shares`.

A file is named by a task's lane when one of the globs in its `lane` metadata matches it; for a task with no such metadata, when its path, or a directory above it, appears in the task's `design` field.

`koujou times` reports queue (built to land started) and land (land started to merged). Today the queue column is always zero.

**What a builder runs.** A profile may name a **task check**: the tests one task's change can break, safe to run beside another builder's. A builder runs its acceptance command and `env KOUJOU_ROLE=builder koujou gate`. With a task check in the profile that command runs the task check, without the suite lock, and the full gate runs once, on the assembled tree. With none it runs the gate as now, and its turn waits for the suite lock. `agents/factory-builder.md` names the command from phase 0, when it only logs the run. The Fast gate stays what it is: the checks a Markdown-only change can break (`skills/factory/reference/profile-template.md:19`).

**`koujou gate`** runs the profile's gate under the suite lock, a `flock` on `$KOUJOU_STATE/suite.lock` that names its holder. The final check, `koujou ship` and the retro's own tests all go through it. The retro's run yields to any other (`koujou gate --yield`). A gate that finds the lock held writes a waiter file beside it (`suite.waiters/<pid>`, removed when it gets the lock; one whose process is gone is ignored). A yielding run takes the lock only when there is no waiter, and when one appears while it runs it stops its command, frees the lock and starts again once the waiters are gone. A gate run with `KOUJOU_ROLE=retro` yields without the flag, and so does the gate that `koujou ship` runs under that variable. From phase 1 `skills/factory-retro` runs the factory's tests as `env KOUJOU_ROLE=retro koujou gate` and ships with `env KOUJOU_ROLE=retro koujou ship`; from phase 3 the loop starts the retro's session with the variable set. The demo a retro runs after a factory change (`AGENTS.md`) is a run like any other, and its gates take their turn at the lock. Phase 0 ships `koujou gate` with neither the lock nor the record, only the `check_log` entry. In the same phase `agents/factory-builder.md` (steps 6 and 8) runs the gate as `env KOUJOU_ROLE=builder koujou gate` and `steps/validate.md` runs it as `koujou gate`, so that every gate run is counted before anything changes.

**The record.** When `koujou land`, `koujou gate` or `koujou accept --parent` passes a check it writes `$KOUJOU_STATE/<project>/checks/<hash of kind, command, tree>`, and it looks for that file before running one.

- A run with `KOUJOU_ROLE=builder` writes none and reads none. This keeps an honest builder's runs out of the record; it is not a barrier against one that sets out to cheat.
- Only a pass is recorded. The tree is `git rev-parse HEAD^{tree}`; a worktree with uncommitted or untracked unignored files neither reads nor writes one.
- A record older than 24 hours is ignored, and `--fresh` runs the check regardless.
- When HEAD's first-parent history reaches a tree whose gate passed through commits that change only Markdown files, the Fast gate runs and the gate does not. This replaces the `--no-gate` sentence, which today skips both.
- The record's age (`check_record_hours`, 24) and the gate's timeout (`gate_timeout_minutes`, 60) are numbers in `bin/contract.json`; a profile's Limits may set its own timeout.

The key leaves out the environment: tool versions, running services, ignored files. We accept that for 24 hours on one machine because CI runs the same commit on a clean one before the merge.

| Check | Today (research.md 1.2) | After phase 1 |
|---|---|---|
| Full gate | each builder once or twice, side by side; the final check; `koujou ship`; CI | with a task check: once per assembled tree, and CI. Without: each builder's turn, one at a time, then the same |
| Acceptance, `--red` | the builder; `koujou land`; `accept --parent` | the same. `accept --parent` runs only what the tip's tree has no record for |
| Fast gate | `koujou land` | `koujou land`; `koujou ship` after a Markdown-only commit |

### 7. Sessions that keep the judgment

| Step | The session does | What changes |
|---|---|---|
| a report to sort (queued by the loop) | `steps/build.md` d and e: file the `discovered` items, record a blocker and its gate, put a deeper bug under the first, settle a question between lanes or add a dependency, act on a reviewer's findings. It ends by saying what the loop is to do with the task: land it, return it with these lines, Stuck, or hold it behind a gate | new. The loop queues it when it reaps the report; it is not a step `koujou next` returns. The rules are today's |
| `validate` | `steps/validate.md` 2 to 4: the final check, triage, `koujou converge --record` | it ends `CONTINUE` when it has filed fix-now bugs; the loop builds them, and the next round is a new session |
| `ship` | `steps/ship.md` 5 and `skills/factory-ship` | it ends `WAIT` as now; the loop polls and starts the next `ship` session when the wait is over |
| `retro` | `skills/factory-retro` | its own session and slot. It starts when the epic is shipped, when its pull request is open and held, or when it is stopped with nothing left to run (`steps/ship.md:20`) |
| `direct`, a plan to draft | `SKILL.md:151-152` | unchanged |

The markers stay (loop.md:55-62). `DONE` means shipped. A small fix a session makes itself (`steps/build.md:73`) is committed before the gate that session runs, so the gated tree includes it (R10).

A session that fails is tried again once, as now. If the second fails, a third gets both failures in its brief. If that fails too the epic is set aside and the owner told (R14); nothing is asked, and the other epics go on.

### 8. Settling things without the owner (phase 4)

| Rung | Used for | Who | Ends when | Record |
|---|---|---|---|---|
| 0. A check | any dispute a test or a reproduction can settle; every bug | the worker writes the smallest test that tells the options apart; code runs it | it runs | the test |
| 1. The worker | a reversible choice inside its own lane | the worker (builder.md:40) | | a decision bead, filed by the loop from the report's `decisions` |
| 2. The session at that step | a question between lanes or about a shared contract (swarm.md 4); an ambiguous requirement; CI red on the base | the session that holds the judgment there, with the epic's design, the approved text and both sides' evidence: a sort session for a worker's question, the session at `validate` for a requirement that is ambiguous at triage, the session at `ship` for CI red on the base | one answer; a task may ask twice, and its third question goes to rung 3 | a decision bead; an edit to the graph or the design field |
| 3. A panel | a task at `max_fix_attempts` or `max_rebases`; a bug `koujou converge` names stuck; a third lost run; a third question | three sessions, blind to each other, with the same record and different briefs: make it pass, prove it, keep the plan's intent | one vote; once for a task and for anything split from it | a decision bead; an edit to the graph |
| 4. Set aside | no two seats agree; the panel's choice failed; `koujou converge` says no progress, or that every open bug is stuck | code | at once | the task and everything that depends on it are labelled `factory:stuck` with the record; their criteria are listed as unmet |

A seat chooses one of three: **retry**, naming a different approach; **split**, writing out the new tasks; **set aside**. Two seats choosing the same option decides. A retry gets one attempt, with the agreeing seats' approaches in its brief. Tasks made by a split inherit the original's panel: one that reaches a limit is set aside.

Four rules keep this from changing what was approved:

- At approval `koujou approve` records, beside each criterion on the epic (section 9), its acceptance command as approved. An edit by a sort session or a panel that changes one of them, or leaves one with no task, makes the epic partially delivered.
- Every task a split or a sort session creates passes the plan check before a builder gets it.
- The final check is due when every planned task is landed, set aside, deferred, or built and held behind a one-way gate. `koujou accept --parent` leaves out the set-aside and deferred tasks.
- `koujou converge` keeps its table (`steps/validate.md:63-73`): `stuck <bug>` goes to rung 3; `stop: no progress` and `stop: every open bug is stuck` go to rung 4; `stop: budget` goes to the owner (R13c).

**Partial delivery.** An epic is partially delivered when it ends with an approved criterion unmet or changed. The session at `ship` opens the pull request with those criteria at the top, the owner is told at once, and the merge waits for `koujou release`, as it does for a one-way change (D11). Today such an epic stays open (`steps/ship.md:16`).

The evidence is research.md 5: a check settles more than an argument (5.7, 5.8); agents that see each other's reasoning move toward it, right or wrong (5.4); agents of one model share mistakes (5.5), so a profile that names a second model gives it to one seat; discussion adds little to a vote (5.2). research.md's own ladder has an adversarial round before a judge when a vote splits (5.3); we set the task aside instead, because a judge is one more session with the biases of 5.6. Three seats and one vote are our choice: no study fixes them, and none tested this on software design.

A panel is three sessions, counted against the epic's budget. Nothing convenes one except rung 3: reviewers standing on every task cost 61 hours and 135 agents (`LEARNINGS.md:7`).

### 9. The plan check, and what reaches the owner

**The plan check** (phase 2). `factory-plan` writes, as metadata, a `lane` on each task (a list of path globs), a `shares` list (the tasks it shares a file with), a `covers` list on a `qa` task, and on the epic the `criteria` (each approved criterion and the task that owns it). Each is a JSON string: `lane` a list of path globs from the repository's top, `shares` and `covers` lists of task ids, `criteria` a list of `{text, task}`. `koujou approve` runs `koujou plan-check <epic>`, which refuses the plan unless:

- every task has an acceptance command that runs: it starts, and its runner gets as far as collecting tests, failing because no test carries the task's id and not because a file or a tool is missing;
- every criterion names a task of the epic, and every task has a lane;
- no two tasks have lanes that can match the same file, tested against the files of the base and by the globs' literal prefixes, unless one depends on the other or lists it under `shares`;
- a `qa` task says what it covers;
- every module a lane touches has a row in the profile's Test map, and every row of the prerequisites table is provided, gated or marked for the next pass (`SKILL.md:58`, `:60`).

It warns when the profile has no task check. Whether a Test map row works, and whether the table missed a need, are judged where they are now, by the session that writes the plan.

Every row of research.md 1.1:

| Today's stop | After | Asks the owner under |
|---|---|---|
| Plan not approved | unchanged | the approval (R1) |
| A `factory:needs-user` input | unchanged: only the work behind it waits | R13a |
| A one-way decision | unchanged: the merge waits | R13b |
| Gated tasks holding back a finished epic | phase 0: when `koujou next` answers `blocked` the loop runs `koujou defer`, which moves a gated task that is not built out as `factory:deferred` (blockers.md:75) and lists it on the epic; a built task behind a one-way hold stays, and the epic waits for its release as it does today (open item 11) | R13a, R13b |
| A stuck task | phase 4: rung 3 | none, unless set aside (R13b) |
| A fix loop that does not converge | phase 4: rung 3 or 4 | R13b when the epic is partial |
| Over the agent or time budget | that epic waits; the others go on | R13c |
| Two failed sessions at one step | a third session gets both failures in its brief; if it fails too the epic is set aside and the owner told (R14); the others go on | none |
| A CI run that cannot be watched | polled with a growing interval; the owner is told after 3 hours; nothing else is held | none |
| The daily caps | unchanged: each session counts against the cap on what loop.md calls passes (`bin/koujou-loop.py:530`), each builder against the cap on agents | R13c |
| A park unanswered for 24 hours | the loop exits when nothing but unanswered asks is left for 24 hours | the loop's own control |
| Allow-list invalid, workspace not trusted | the loop does not start | the loop's own control |
| STOP file, `--max-passes` | unchanged | the loop's own control |
| A queue with only unapproved epics | a session drafts the next plan package, then the loop waits | the approval (R1) |
| A preflight failure | phase 2: the plan check, before approval. `koujou open` failing afterwards is tried again each cycle; after an hour the epic is set aside and the owner told (R14) | R13a when it is a missing input |
| The allow-list denies a tool | unchanged (`SKILL.md:155`) | R13d |
| A builder stuck after two attempts | its report goes to a sort session; then Stuck | none before phase 4 changes Stuck |
| An ambiguous requirement at triage | phase 4: the session takes the reading the approved text supports and records the decision | none |
| `Merge: user`, or a required human review | phase 0: `koujou ship` stamps `pr` and `pr_opened_at` with the reason when it stops for a person, and `koujou next` then answers `blocked` on the epic with that reason, not `ship`. The reason is `merge: user`; `required review` when the profile's line "Required human review on pull requests" names someone (`skills/factory/reference/profile-template.md:41`), where `koujou ship` now stops once the pull request is open; or `one-way hold` when it stops for an open one-way decision (`bin/koujou:557`), which ends when the hold is released. At each poll the loop asks `gh pr view` for the pull request's state and stamps `pr_merged_at` when it is merged; `koujou next` then answers `ship`, whose session finishes the deploy check and the close. When a required review has been given the loop clears `pr_waits_for`, and `koujou ship`, which uses the pull request that is already open, merges it | R13e |
| A production change reserved to the user; a diff larger than expected | unchanged | R13e |
| CI red on the base; a failed deploy | red on the base: rung 2 may wait or retry, never merge, and the owner is told after 3 hours. A failed deploy: the profile's rollback rule, and the owner is told at once | R13e |
| A retro change the loosening check flags | unchanged | R13d |
| `koujou update` while an epic is in progress | unchanged | the loop's own control |
| A `supply` note that looks like a secret | unchanged | the loop's own control |

Each ask is recorded on the epic with its R13 clause, so asks outside R13 can be counted. The approval (R1) is recorded as `approval` and the loop's own controls as `control`; neither is an ask under R13.

### 10. Slots, budgets and provider limits

- **Builders**: `max_parallel_builders` from the profile, three by default (`SKILL.md:29`), across all the project's approved epics. Testers and reviewers take a builder's slot.
- **Judgment sessions**: one at a time for each epic, taking no builder slot. Within an epic a report to sort comes first, then `validate` and `ship`. `direct` and a plan to draft run one at a time for the project.
- **The retro**: one slot of its own.
- With one epic in progress the most that runs at once is what runs today, and the retro. Each further epic in progress can add one session. This design removes the waits around the slots; the numbers are the owner's.
- **Budget.** The loop runs `koujou spawned` before each builder, tester and reviewer (`SKILL.md:33`, `:88`). When it exits 3 the loop starts nothing more for that epic and asks the owner, as a `STOP` does now; other epics go on.
- **Provider limits.** When a child ends on a rate limit or an overload the loop starts nothing new, waits 900 s (the wait today, `bin/koujou-loop.py:640-642`), then starts one child. Each further limit doubles the wait, up to an hour; a child that finishes restores the slots. A usage limit with a reset time waits for the reset. A run that ends on a limit, or is killed at its box while the loop is backing off, is not counted in `lost_runs` or `fix_attempts` and is not sent to be sorted: it is started again in the same worktree when the wait is over. The limit is read from the result's error, not from the whole output: today a session whose output contains "rate limit" anywhere is retried without end (`:640-643`). After three hours in which no child finished, the owner is told and the loop goes on waiting.

### 11. What is recorded

- **Beads, from phase 0.** A `session_log` entry on the epic for each session, with its step, start, end, outcome, cost and tokens, written by the loop; `koujou times` totals them by step. It is kept apart from the `agent_log`, whose entries the daily cap and the board count as agents (`bin/koujou-loop.py:516-525`). Tokens for each builder, as `koujou reported` records them now; a builder's cost comes with phase 3. `ready_at`, a list of times on a task: `koujou close <task>`, which closes a task as `steps/build.md` g says, appends one to each task the close has just made ready. `land_started_at`, by `koujou land`. On the epic, a `check_log` (kind, tree, result, seconds, who ran it), written by `koujou land`, `koujou gate`, `koujou accept --parent` and `koujou ship`; a `waits` list (CI, deploy, provider, suite lock, landing lock, owner; start and end), written by whatever waits; and the `asks` with their clause, by the loop; and `deferred`, the ids `koujou defer` moved out.
- **Beads, later.** From phase 2, the `lane`, `shares` and `covers` of a task and the `criteria` on the epic (section 9). From phase 3, `lost_runs` on a task. From phase 4, `questions` and `panel` on a task, and each criterion's acceptance command as it stood at approval.
- **The worktree root**: the run directories.
- **`$KOUJOU_STATE`**: the loop's lock, taken with `flock` (the hard-link scheme lets two starters both pass a stale lock, `bin/koujou-loop.py:117-135`); the STOP file; the suite lock; the check records; the log.
- **`bin/contract.json`** and the board's copy change together when a role gets a time box (the panel seat) or a count changes how the budget is read (R21).

The run directories and the check records are working files, not state: a result is written to beads before its run is marked done, and losing either redoes no landed work. A run killed at its box leaves no cost in its result: open item 3.

### 12. The retro, and updating the factory

`koujou times` gives the retro queue, land, check, wait and idle time. A CHANGELOG entry's expected effect names a measure from vision.md and a direction; `koujou effects` lists the entries whose measure has not moved after three epics, and the retro opens a revert for each (loop.md:138-139 left this for "when there is data"). The guard against loosening does not change (R13d), and it has to watch the code these rules move into (the last table below).

The loop exits when nothing is running and nothing is ready, as now, so `koujou update` can pull between runs. When a retro's change to the factory has merged, the loop starts no new epic; once the epics in progress have finished it runs `koujou update` and goes on, and if they have not finished in 24 hours the owner is told. `koujou effects` counts epics from the update that installed a change.

### 13. Where the time goes

| What | Measured | What this design changes | Size of the gain |
|---|---|---|---|
| Full suites | builders run the gate side by side, where two at once each take several times longer (`FACTORY.md`, Lessons; `LEARNINGS.md:11`); `koujou ship` gates again | phase 1: one suite at a time; with a task check, one per assembled tree | per epic, the builders' gate runs and one more. Not measured since the 2026-12-02 change |
| A second epic | it waits for the first, its CI and its retro | phase 3: it builds meanwhile | the first epic's whole duration |
| A freed slot | it stays empty until the slowest builder of the wave reports | phase 3: refilled in the same cycle | nothing for an epic with no more tasks than slots; otherwise the gap between its fastest and slowest builder, each wave |
| The retro | inside the session, before `DONE` | phase 3: off the path | its own duration, not measured separately |
| One small epic | 9 m 47 s from approval to done, the retro included; 2 m 14 s of building; 1 m 03 s by hand (`tests/README.md`) | phase 3 takes the wave's hand-offs and the retro off the path; the sessions for the check and the ship stay | not known until phase 0 times each step. A request this small belongs in the Direct lane |

This design does not make one builder faster, and on one small epic it saves little. Its gains are in suites, in several epics at once, and in epics with more tasks than slots. Phase 0 exists so that each of these is a number before the phase that changes it.

### 14. What goes, and what arrives

| | Today | After phase 3 |
|---|---|---|
| Steps of `koujou next` | 10 | 10 |
| Markers | 6 | 6 |
| Roles | orchestrator, builder, reviewer, tester, validator, retro | the same; a panel seat in phase 4 |
| Run state outside beads and git | `state.json`, `pass.json`, `pass.out`, `pass.err`, parks and counters in memory (research.md 1.4) | run directories and check records |

Goes: the wave run by a session (`steps/build.md` a to c, f and g as instructions to an orchestrator; `SKILL.md:157`); the blocking wait; the retro inside `DONE`; `pass.json` and the orphan sweep; `--no-gate`.

Arrives: children run side by side; run directories and `koujou run`; the builder's report as a schema; sort sessions; `koujou gate`, the record and the suite lock; `koujou open` and `koujou plan-check`; in phase 4, the panel seat's brief.

R17 counts words in the skills, the agent files, and the brief templates and schemas, which are kept as files so the static check can count them: a brief template in `skills/factory-run/briefs/`, a schema as `*.schema.json` beside the file it belongs to. Phase 0 records the baseline with no margin; phase 3 is not finished while the count is above it. Lines in `bin/` are recorded with it, and each phase's CHANGELOG entry says how many it adds.

**Considered and left out.** Code making the final check and the ship (approach A): section "Later" below. Resuming a returned builder's session: a continued builder once fixed three bugs in three minutes (`steps/validate.md:47`), and it would cost session ids and flags repeated on every resume; we add it if `koujou times` shows returns holding the time. Batched landing. Running the gate on the epic tip while tasks are still being built. A worktree per slot. A judge for a split panel.

## The build wave as a workflow (decided 2026-12-04)

The owner approved this design and its plan, then asked for the build to run as a Claude Code workflow ("each dev loop or task is one workflow"), gave six hours to complete the factory, and delegated the open decisions. Phase 3 as designed above (sections 3 and 4: the loop starts each builder as a `claude -p` child, reaps, lands and closes) is four tasks in a row on `bin/koujou-loop.py`, and its first step is a real builder run that only the owner can start; it does not fit. Four designs for a workflow wave were made apart and three critics attacked them. What follows is what was decided: it replaces sections 3 and 4 for the build, and keeps the rule they rest on, that code decides and writes and a model only builds and judges.

### Principles

1. **The script holds no plan.** Each of its slots is a loop: an agent asks code for a task (`koujou wave take`), builds it, hands it in to code (`koujou wave report`), and the slot asks again. Dependencies, lanes, slots and limits are read by code from beads and git at each call.
2. **Code lands and closes.** `koujou wave report` runs `koujou land` and `koujou close`. No model relays an exit status, and the script believes no report: what is true is in beads and git.
3. **A wave that died is started again with the same command.** Nothing is resumed. `take` hands a task whose builder is gone to the next slot, with its branch as it stands.

### What the Workflow tool gives (from its documentation)

A workflow is a JavaScript file that begins with `export const meta = { name, description, phases }` (a pure literal) and then uses, as globals, `agent(prompt, {label, phase, schema, agentType})` (returns the agent's final text, or with a JSON schema a validated object, or null when the agent failed), `parallel(thunks)`, `pipeline(items, ...stages)`, `log(text)`, `phase(title)` and `args` (the input). Top-level `await` works. The script cannot read files, run commands, read a clock or sleep; only agents act. `agentType` names a subagent definition, so `factory-builder` and `factory-reviewer` can be used as they are. It runs in the background of one session. A headless `claude -p` run can host one when the `Workflow` tool is in its allow rules; the run waits for it up to ten minutes unless `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS` is set (0 removes the limit). Personal workflows live in `~/.claude/workflows/`, a project's in `.claude/workflows/`, and a session calls a saved one by its `meta.name` with `args`.

### Commands (`bin/koujou-wave.py`, `koujou wave <sub>`; one JSON object on stdout; exit 0 unless the call itself is wrong)

- `koujou wave args <epic> [--slots N]` prints `{"epic": "<id>", "slots": n, "wave": "<id>"}`, what the host passes to the workflow. `slots` is the smaller of the profile's builder limit (what `steps/build.md` a uses today) and N. `wave` is a new id for this wave, stamped on the epic. A task claimed under an older wave id and not landed is an orphan from then on.
- `koujou wave take <epic> --wave <id>` answers one of:
  - `{"task": {"id", "title", "worktree", "branch", "continue": true|false}}`: the caller builds it. Code has claimed it for this wave and made its worktree and branch as `steps/build.md` b does today; an orphan keeps its own and has `continue: true`.
  - `{"wait": true}`: nothing can start now, and tasks of this wave are in flight.
  - `{"done": true}`: no task of the epic is left to build.
  - `{"stop": "<why>"}`: nothing can start and nothing is in flight (a gate, a blocker outside the epic), or a limit is reached.
  It gives a ready task whose lane meets no lane in flight (lanes as phase 2 stores them, `lane` and `shares`; where a task has none, the `design` field as `steps/build.md` a reads it), and never more in flight than `slots`. Two calls at once never get the same task (the tracker lock of `bin/koujou_lib.py`).
- `koujou wave report <task> --status done|blocked [--note <text>]` answers one of:
  - `{"landed": true, "closed": true}`: it ran `koujou land <task>` and `koujou close <task>`, phase 0's commands as they are. Under a profile whose `- Merge:` line names the user it answers `"closed": false, "awaiting_merge": true` and labels the task instead. `take` and `report` also run `koujou spawned` and `koujou reported`, so a wave's agents are counted like any others.
  - `{"returned": "<what koujou land said>"}`: the builder fixes and reports again. The third return of one task in one wave answers `{"stuck": true}` and labels the task `factory:stuck`.
  - `{"hold": "review", "worktree", "branch", "base"}` (and `failed`, what an earlier verdict said): a task that `steps/build.md` e sends to a reviewer. It lands on `koujou wave report <task> --verdict pass` from the reviewer's seat; `--verdict fail --note <text>` answers `{"returned": …}` to the builder's next report.
  - `{"blocked": true}`: the claim is released, an entry goes to the run's `asks` list as the record's contract in `docs/design/plan.md` describes, and the epic goes on.

### The script (`workflows/koujou-wave.js`; `koujou link` links `workflows/*.js` into `~/.claude/workflows/` as it links skills)

`args` is what `koujou wave args` printed. `slots` loops run side by side. One turn of a loop is one agent (`agentType: 'factory-builder'`) with the brief: the epic and the wave id; run `koujou wave take`; build what it gives, as your role file says; hand it in with `koujou wave report`; on `returned`, fix and report again; return `{task, outcome}`, the outcome one of `landed`, `blocked`, `stuck`, `hold`, `wait`, `done`, `stop`. On `wait` the loop waits until an agent of another loop has returned, then asks again; on `done` or `stop` it ends; on `hold` it starts the reviewer (`agentType: 'factory-reviewer'`) for that task, whose last act is `koujou wave report <task> --verdict …`. The script returns the outcomes it saw. The host then runs `koujou next`, as it does after a wave today.

### The host

A session at the build step runs `koujou wave args <epic>` and calls the Workflow tool with the name `koujou-wave` and those args. Every pass of the loop allows the `Workflow` tool and runs with `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0`, since any step may call a saved workflow (the wave at build and fix, the panel at validate, the plan review); the pass timer stays its limit. Only a build step's prompt names the wave, and under `--factory` it names the script by its path in that checkout.

### Consensus

`koujou panel open <task> --question <text> [--choices retry,set-aside]` prints `{"panel": "<id>"}`. Three seats, blind to each other, each run `koujou panel vote <id> --seat <n> --choice <c> --reason <text>`. `koujou panel tally <id>` prints `{"decision": "<c>"}`: the choice two seats share, else `set-aside`. It applies the decision by code (retry: the `factory:stuck` label goes and the claim is released for one more attempt; set-aside: the task leaves the epic the way `koujou defer` moves a gated task out, and the epic goes on) and records it in the run's `asks` list with the clause `panel`. `workflows/koujou-panel.js` starts the three seats for a task and returns their choices. It is convened for a `factory:stuck` task; the owner is told, not asked.

### Tests

`tests/lib/workflow.mjs` runs a workflow script under Node with stand-ins for `agent`, `parallel`, `pipeline`, `log`, `phase` and `args`: each agent call is played by a bash player (`tests/lib/players/`) that runs the real `koujou` commands against real beads in the test's `WORK`. Where `node` is not installed, the checks that need it are skipped by name (as `need_bd` skips). Node is a need of the tests only: nothing in `bin/` runs it.

### What is given up, and what it costs

- **Several epics at once, and polled CI and deploy waits** (sections 3, 4 and 10). One pass hosts one epic's wave, and the loop still blocks in `gh run watch`: a second approved epic waits for the first.
- **`koujou run` and its process groups.** Nothing ends what a dead builder left running, so a dev server can keep a port, and nothing but the pass timer stops a builder past its time box (a silent agent is restarted by the tool's own watchdog, up to five times).
- **A builder's own command line.** A workflow's agents run under the pass's allow rules, which allow every `bd` and `git` command; the deny list section 3 gave each builder is gone. Code still refuses what matters: only `koujou land` merges, and `koujou wave take` gives a dependent only when its blockers are landed on the epic branch.
- **A wave for a backlog pass.** `koujou wave` takes an epic, and the build step is now the wave alone, so a pass (`--label factory:pass-<n>`) cannot be built until `koujou wave` reads a run record as `koujou next` does; the skill says so and the pass ends blocked. This is a step back from before the wave.
- **A dollar budget per epic** (the owner's question 4) is decided and not built: the loop would hold it from the `session_log` and pass what is left as `--max-budget-usd`.

### Defects known and left

An audit by fresh readers after the build (round 8: 83 answers pass, 30 stood, many twice) was answered by twelve small tasks. Three things it named are left:

- A landing killed during the red check leaves the task's code taken back in its worktree (`koujou accept --red` restores it only in a `finally`); the next landing then returns the branch for uncommitted changes. It needs a marker written before the take-back and a restore by the next landing.
- `koujou land` and `koujou gate` read the profile's Fast gate row differently (the first backticked command with a space, against the first backticked command), so their records do not spare each other where a row gives two strings.
- `koujou wave report` carries no caller, so any agent can hand in or block any claimed task; a `qa` task has no landing order of its own in a wave.

### What no run has shown yet

Every check of the wave runs under a stand-in for the Workflow tool. Before the first unattended run, one real run of a throwaway script has to show: the Workflow tool allowed in a `claude -p` pass under `dontAsk`; the pass outliving ten minutes with the wait limit at 0; the workflow's agents getting the pass's allow rules, added directories and environment; `agentType: 'factory-builder'` with a schema; the session getting a turn after the workflow ends, and the marker it then ends with; whether the pass's cost includes its agents'; and what the watchdog does to a builder inside one long silent command. In a chat the tool is documented and was used to build this cut: three waves of builders, each landing through a script, ran as workflows.

Shown since, by real runs. The seven on 2026-12-05 (`tests/README.md`, "The owner's first real run"), with one repair: a pass pointed at a checkout that is not the install found no `factory-builder` type, and the loop now gives such a pass its types with `--agents`. On 2026-12-07 a wave hosted by an unattended pass, in `loop-todo`: two builders took, built and handed in through `koujou wave`, code landed and closed both, and a pass killed after its merge was followed by one that finished the ship. Not shown yet: a panel under the real tool; a wave that dies and is started again; more than two tasks at once; and what a wave costs against the budget, since the agents that take a slot and find no task are not counted (CHANGELOG, 2026-12-07).

## Later: the final check and the ship in code

Approach A removes the last session from the path. Round 2 showed what it would have to solve first: every approved criterion proven by a test written at plan time, so that code can replay it (a line taken from a builder's report would be the builder's word, against R9); the orchestrator's reading of the diff for a one-way change nobody recorded (`steps/validate.md:22`); triage; ship's failure paths and the profile's ways of merging. We decide whether to design it after phase 3, from its numbers and the owner's answer to question 6.

## Security controls

| Control | Implementation |
|---|---|
| A builder cannot widen what it may do | the permission arguments a session gets today, the owner's bypass choice included, unchanged |
| A tool the allow-list denies is not worked around | `SKILL.md:155`, unchanged |
| A builder does not close, update or create beads | the deny list on its command, a copy of the settings without the `bd prime` hook, and landed read from the epic branch (section 5). The deny list stops the plain form of a command, not one started through `env` or `git -C` |
| Spend is bounded | a dollar cap per builder run; the epic's budget; the daily caps |
| A worker cannot hold a slot | the role's time box, in the brief and enforced by the loop |
| The factory cannot loosen itself | protected sections and `scripts/loosening-check.sh`, extended to the code the rules move into |
| Secrets | blockers.md, "Secrets", unchanged |
| One-way changes and partial epics | the merge waits for `koujou release` |
| Findings for the owner, not part of this design | (1) The base allow-list (`bin/koujou-allowlist.py:30-33`) allows `Bash(git *)`, `Bash(gh *)`, `Bash(bd *)`, and `Bash(env *)`, `Bash(timeout *)` and `Bash(find *)`, which can start any command ⚠️ [VERIFY against how Claude Code matches rules]. "A builder never pushes, merges or writes beads" is therefore prose (builder.md:36-37). (2) `koujou init` installs a session hook that runs `bd prime` in every session (`bin/koujou:152-168`), which tells it to create, claim and close beads. This design keeps it from builders only. |

## Failure modes

| Failure | Behavior | Mitigation |
|---|---|---|
| A builder dies | its lock frees with no valid result: lost | it is replaced and counted; the third lost run on one bead is Stuck (from phase 4, rung 3) |
| A builder leaves a process behind | the wrapper kills the rest of its group when the command ends | the report decides, not the leftover |
| The loop dies | wrappers keep their locks and finish | on start it reads locks, results and merge commits (section 4) |
| The loop dies after starting a child and before stamping the bead | the run directory and its lock exist | the bead counts as running |
| The loop dies between a merge and its stamp | the epic branch has the merge commit | landed is read from it; the close is written then |
| A `bd` write fails | the run is not marked done | the next cycle writes it, once |
| `bd export` fails or is slow | nothing new starts that cycle | the owner is told after five in a row |
| A session fails twice at one step | a third gets both failures in its brief | if it fails too the epic is set aside and the owner told |
| The provider limits requests | starts stop, then one at a time | section 10 |
| A builder slowed by the provider reaches its box | it is killed; while the loop is backing off it is not counted (section 10) | telling a slow provider from a slow builder at other times: open item 4 |
| The machine sleeps | a child's wall clock runs ahead of its monotonic clock | it is started again, not counted |
| The run directories are deleted | the results of builders then running are lost | those tasks are built again; nothing landed is touched |
| A builder closes its own bead | the bead is closed with no merge commit on the epic branch | the loop reopens it and records it |
| A gate hangs | it holds the suite lock | at `gate_timeout_minutes` it is killed and the lock freed; the lock names its holder |
| A landing conflicts | the task returns to a fresh builder with the conflict | counted in `rebases` |
| A fix breaks a task that already landed | its acceptance command fails in the next final check (`steps/validate.md:20`) | triage files the bug |
| The base moved before ship | `skills/factory-ship` brings it in and gates again, as now | the record misses on the new tree |
| A stale pass in the record | a check is skipped that would fail in today's environment | 24 hours, one machine, CI before the merge, `--fresh` |
| A builder edits a test or a gate file it does not own | the landing is returned | section 6 |
| A flaky test fails a landing | the task returns for a failure it did not cause | open item 6 |
| Two loops start | the second exits | `flock` |

## Key metrics

| Component | Metric | Alarm |
|---|---|---|
| Loop | idle share of approval to shipped, from `ready_at`, the `session_log` and the `waits` | over 10% in a retro |
| Loop | time from a slot freeing to its next start | over one cycle |
| Checks | runs in the `check_log` on a tree with a valid record | any |
| Landing | queue time, built to land started | over the task's own check time |
| Suite lock | wait time, from the `waits` | reported for each run |
| Sessions | minutes and dollars per step, per epic | the session's share of approval to shipped, reported |
| Consensus | asks outside R13; panels per epic; tasks set aside | any ask outside R13; more than one panel an epic |
| Run | approval to shipped against by hand; tokens; dollars; escaped defects | slower than by hand on work that was not Direct |

## Testing

**Tier 1, no model.** The CLI tests drive the loop with a fake `claude` that plays a file per call (`tests/cli/test_koujou.sh:783-801`). It plays the files in the run directory the loop names in `KOUJOU_RUN_DIR` instead, so children running at once are deterministic. A fake `gh` plays one file per call. Every interval and count has an environment variable.

| Phase | The tests must show |
|---|---|
| 0 | `koujou times` reports queue and land from the new stamps; a builder's gate run and the final check's are in the `check_log`, each with who ran it; a session's step, time and cost are on the epic; a limit is read from the error and not from ordinary output; two loops started on a stale lock leave one; an epic whose pull request waits for a person does not start `ship` sessions, and is at `ship` again when `gh` says it is merged; a gated unbuilt task is deferred and the epic goes on |
| 1 | a second gate waits for the suite lock and names its holder; a gate that queues behind a `--yield` run gets the lock within one poll, and the yielding run starts again afterwards; the gate runs once for an epic with a task check, and ship does not gate a recorded tree; a dirty worktree reads no record; an old record is ignored; a builder's run writes none; a Markdown-only commit after the gate runs the Fast gate; a branch that weakens another task's test, or edits the gate, is returned; a test-only branch is returned unless `qa` or stacked; the gate is read from the epic branch, not from the task's tree |
| 2 | the plan check refuses each thing R3 names; `bd` calls per landing are counted, before and after; a branch that edits a sibling's lane is returned |
| 3 | a final check that queues while the retro session's gate runs starts within one poll, and the retro's run starts again afterwards; one epic's `validate` session starts while another's report is being sorted; a sorted report lands or returns its task as the session said; a `security` task's clean done starts its reviewer before it lands; a `qa` task lands after what it covers; a quiet builder is replaced before its box; a run that slept is not counted; deleting the run directories mid-epic lands nothing twice; a bead a builder closed is reopened; a diamond of five tasks starts in dependency order, never more than the pool, and a task starts after its blocker is closed; a freed slot is refilled in the same cycle; two epics build at once and one's CI wait does not hold the other; the retro runs while tasks run; a report that is not a clean done starts a sort session and does not land; the loop is killed after a start, mid-land and after a merge, and on restart nothing runs twice or lands twice; a branch with no commits is not landed; a leftover process does not keep a run alive; a lost run is replaced without a second count; six hours of limits end with no ask and a bounded number of starts; an over-budget epic waits while another goes on |
| 4 | a session that fails three times sets its epic aside with no ask; two seats agreeing on retry gives one attempt; three seats differing sets the task aside; a split's child at its limit is set aside; a third question reaches a panel; an epic with a set-aside task reaches the final check and ship, lists the unmet criteria and holds the merge; an edit that changes an approved criterion's command makes the epic partial; `stop: budget` asks the owner |

**Tiers 2 and 3, with agents.** The demo, loop-todo and the planted-bug scenario run again after each phase, through `--factory`, with their numbers and a by-hand run of the same request recorded in `tests/README.md` (`AGENTS.md`). Two new scenarios: seven tasks with a pool of three and builders of unequal length, for R4; two epics with a slow CI, for R5.

## What changes where

| File | Phase | Change |
|---|---|---|
| `bin/koujou-times.py`, `-land.py`, `-loop.py`, `-next.py`, `-accept.py`, `bin/koujou_lib.py`, `bin/koujou` (`ship`), `bin/koujou-gate.py` (new, logging only), `-close.py` and `-defer.py` (new), `agents/factory-builder.md` and `steps/validate.md` (the gate run through it), `steps/build.md` (g) | 0 | the new stamps and columns; the landing lock; limits read from the error; `flock`; a pull request waiting for a person; deferring gated tasks |
| `bin/koujou-gate.py`, `-accept.py`, `-land.py`, `bin/koujou` (`ship`) | 1 | the suite lock, the record, the landing rules of section 6 |
| `agents/factory-builder.md`, `skills/factory-run/SKILL.md` (lines 30 and 31), `skills/factory/reference/profile-template.md`, `steps/ship.md`, `skills/factory-retro/SKILL.md` | 1 | the task check and the `Gate files` line; `--no-gate` goes; the retro's tests and its ship run with `KOUJOU_ROLE=retro` |
| `scripts/loosening-check.sh`, `bin/contract.json` | 1 | the guard watches `bin/koujou-loop.py`, `-land.py`, `-gate.py`, `-accept.py`, `-next.py`, `-plancheck.py`, `-effects.py`, `bin/koujou-run` and itself. Each rule that moves into code sits between protected markers written as comments, which the guard's pattern already matches, and each role's start keeps a `koujou spawned` line it can count. `check_record_hours` and `gate_timeout_minutes` are in the contract |
| `bin/koujou-plancheck.py` (new), `bin/koujou` (`approve`), `skills/factory-plan/` | 2 | the plan check; lanes and criterion owners written so code can read them |
| `bin/koujou_lib.py`, `-accept.py`, `-land.py` | 2 | fewer `bd` calls: one read for a set of ids |
| `bin/koujou-loop.py`, `bin/koujou-run` (new), `bin/koujou` (`open`) | 3 | sections 3, 4 and 10 |
| `agents/factory-builder.md`, `-tester.md`, `-reviewer.md` | 3 | the report as JSON; a schema file beside each |
| `skills/factory-run/SKILL.md`, `steps/build.md` | 3 | the headless section and the build step say what the loop does and what a sort session does |
| `tests/static/check.py` | 0 | counts brief templates and schemas; the baseline with no margin |
| `bin/koujou-converge.py`, `-next.py`, `steps/validate.md`, `SKILL.md` (Stuck), a panel-seat brief | 4 | section 8 |
| `bin/koujou-effects.py` (new), `skills/factory-retro` | 5 | section 12 |
| `docs/design/loop-architecture.html`, `CHANGELOG.md`, `LEARNINGS.md`, `tests/`, koujou-ui's `server/contract.json` | each | with the phase that changes them |

## Phased delivery

Each phase lands by itself and is measured on the scenarios.

| Phase | What ships | What it proves |
|---|---|---|
| 0. Measure and repair | time, cost and tokens per step and per run; `ready_at` and `koujou close`; `land_started_at`; the `check_log`, with `koujou gate` as its logger; the `waits`; the landing lock; `flock` for the loop; limits read from the error; a pull request waiting for a person; gated tasks deferred; the R17 baseline | every later phase has a number to move, and the demo's 9 m 47 s is split by step |
| 1. Checks once | `koujou gate` and the suite lock; the record; the task check; the landing rules; the guard extended | full gate runs for N tasks, counted from the `check_log` before and after |
| 2. The plan is checked by code | `koujou plan-check`; lanes code can read; fewer `bd` calls | preflight failures after approval: none on the scenarios; `bd` calls per landing |
| 3. The loop runs the build | sections 3 to 5 and 10: children side by side, waves in code, sort sessions, polled waits, the retro's slot, `koujou open` | idle share under 10% on the seven-task scenario; the second epic moves during the first one's CI |
| 4. Settling without the owner | section 8 | asks outside R13: none on the scenarios |
| 5. The retro's evidence | `koujou effects` | each CHANGELOG entry since phase 0 is confirmed or has a revert open |

The six phases are one plan, approved once (R1) and delivered in this order. Phase 0's numbers are the baseline each later phase has to beat, and they may tune phase 3's numbers (the pool, the intervals); they do not reopen its design.

## Mapping to today's steps and markers

| Today (`koujou next`, loop.md:55-62) | After |
|---|---|
| `awaiting-approval` | unchanged |
| `direct` | a session, unchanged |
| `wave`, `fix` | the loop starts builders |
| `validate`, `ship` | a session, as now |
| `retro` | a session in its own slot; not part of `DONE` |
| `blocked`, `parked` | as now; only that epic waits |
| `CONTINUE`, `AWAITING-APPROVAL`, `BLOCKED`, `STOP` | unchanged |
| `WAIT` | the loop polls instead of watching |
| `DONE` | shipped |

## Changes that touch protected text

Each is a proposal for the owner.

| Where | Protected as | Phase | What changes |
|---|---|---|---|
| `SKILL.md:28-35` | reviewer, budgets | 1, 3, 4 | phase 1: a builder runs its task check where the profile names one, not the gate (line 30); the final check's acceptance commands are not run again on a tree with a valid record (line 31). Phase 3: "you hand the task to `koujou land`" names the loop; the loop applies the `max_parallel_builders` cap (line 29), with one pool for the project's approved epics; it starts the reviewer for a `security` or `review` task (line 30); it starts a `factory-tester` only for a `qa` task, in a builder's slot (line 32); `koujou open` prints the budget and the loop sends it with `koujou notify` when it opens the epic (line 33); the budget rule is applied by the loop before each start. Phase 4: set-aside and deferred tasks are left out of the final check |
| `SKILL.md:39-41` | budgets | 3 | the time box stays in the brief; the loop's kill is added |
| `steps/build.md:30-33` | gate, reviewer | 3 | the loop applies "an accept, red or gate line that is not a pass is not done"; it starts the reviewer for a labelled task with the brief line 32 lists, and lands a pass that has no finding, follow-up, suggestion or `security_sensitive` mark; a sort session does the rest |
| `agents/factory-reviewer.md:7-62` | reviewer | 3 | its report becomes JSON with a schema; what it checks does not change. The loop lands a clean pass; a pass marked `security_sensitive` goes to a sort session, which lists it for the user (line 38) |
| `koujou spawned` lines in `steps/build.md` | counted by the guard | 3 | the loop calls it in code, so the lines go; the count per epic does not change |
| `scripts/loosening-check.sh` | the guard itself | 1 | it watches the code the rules move into, and those rules sit between protected markers there ("What changes where") |
| `steps/validate.md:19-27` | gate, validator | 0, 1, 4 | phase 0: the gate is run through `koujou gate`, which only logs it. Phase 1: `koujou gate` takes the suite lock and reads the record, and `koujou accept --parent` runs only what the tip's tree has no record for. Phase 4: the check is due once every task is landed, set aside, deferred or held; it leaves out the set-aside and deferred ones, and their criteria make the epic partially delivered |
| `steps/validate.md:63-73` | budgets | 4 | who acts on `stuck` and `stop` (section 8); `stop: budget` still goes to the owner |
| `SKILL.md:115-121` | one-way | 0, 3, 4 | phase 0: the loop runs `koujou defer`, which moves a gated task that is not built out as `factory:deferred`; a built one behind a one-way hold stays. Phase 3: a sort session records blockers and decisions. Phase 4: a partially delivered epic is held the same way |
| `skills/factory/reference/blockers.md` | blockers | 0, 3 | phase 0: the deferral at line 75 is done by `koujou defer`, run by the loop, for gated tasks that are not built. Phase 3: stage 3 names the sort session. The list of blockers does not change |
| `agents/factory-builder.md` steps 6 and 8 | not protected | 0, 1 | phase 0: the gate is run as `env KOUJOU_ROLE=builder koujou gate`, which only logs it. Phase 1: the task check where the profile names one |

`agents/factory-validator.md`, `max_parallel_builders`, the caps and the allow-list are not changed.

## Open items

- [ ] 1. One real builder started as section 5 says: that the role-file prompt, the schema and the permission arguments work together in `-p`.
- [ ] 2. How a rate limit and a usage limit appear in the final JSON of a `-p` run. Not documented (research.md 7.7). Section 10 depends on it.
- [ ] 3. The cost of a run killed at its box: its result is never written.
- [ ] 4. A builder slowed by the provider's retries and killed at its box is counted lost unless the loop is already backing off. Telling the two apart at other times needs open item 2.
- [ ] 5. `--red` proves that the command fails without the change, not that each test does: one real test can carry several that assert nothing (`bin/koujou-accept.py:59-71`). Reading each runner's per-test output is not designed.
- [ ] 6. A flaky test: retrying once before returning a task hides it; returning the task charges the builder for it.
- [ ] 7. Two lanes are compared against the files of the base and by their globs' literal prefixes. A lane of new paths written as a broad glob can hide an overlap, or invent one.
- [ ] 8. A builder pool for the whole machine instead of one per project (D12).
- [ ] 9. `bd init` points git's hooks at `.beads/hooks`, so commits and merges in task worktrees call `bd`. Phase 2 counts those calls before deciding whether to turn the hooks off there.
- [ ] 10. The questions for the owner in vision.md.
- [ ] 11. While a built task waits behind a one-way hold, `koujou next` answers `blocked` (`bin/koujou-next.py:117-120`), so the final check waits for the release too, where `SKILL.md:121` says only the merge waits. Phases 0 to 3 leave this as it is; phase 4 has the final check run with the task held (section 8).
- [ ] 12. A profile that says "Merge: factory, after the user approves each time" is merged by `koujou ship` without the ask (`bin/koujou:495` reads only `Merge: user`). No command gives that approval today.

## Changes since draft 2

Round 2: eight fresh reviewers, 52 serious findings each checked twice (37 confirmed, 13 disputed, 2 refuted), and an audit of round 1's 51 findings against draft 2 (23 resolved, 27 partly). What it changed:

- **The shape.** Draft 2 replaced the orchestrator with code everywhere. It dropped what the orchestrator does with a report that is not a clean done, preflight and opening the epic, backlog passes, ship's failure paths and the retro of a stopped epic, and it put new sessions on the path it said held only builders. Draft 3 moves only the build into code (approach H) and leaves the judgment where it is. Approach A is a later decision.
- **Checks.** Builders keep a regression check: a task check where the profile names one, the gate under the suite lock where it does not. The Fast gate is not a code check. A `qa` branch is exempt from the test-only rule. The gate is read from the base. The record's limits are in R11.
- **Runs.** The wrapper holds the lock, so a leftover process does not keep a run alive. Landed is read from merge commits, not from ancestry. The run directory exists before the bead is stamped.
- **The ladder.** A set-aside task no longer blocks the final check. Approved criteria are recorded at approval, and an edit that changes one holds the merge. New tasks pass the plan check. Rung 2 is a session the design already has.
- **The guard** watches the code the rules move into.
- **The time model** claims only what is measured. R6 is withdrawn.

Round 3 asked eight teams fixed questions: 112 answers were pass, 43 were fail and stood when checked. Draft 3.1 answers each. A sort session now says what the loop is to do with the task, and a labelled task's reviewer and a `qa` task's place in the order are in the cycle. Judgment sessions run one for each epic. A session that fails three times sets its epic aside without an ask. Lanes, criteria and what a `qa` task covers have a form code reads, so the plan check and the landing rules can be written. Each new stamp names who writes it. Quiet workers, machine sleep and the counting of replacements are kept as they are today. Builders are kept from closing beads. The guard's markers go into the code. A merged factory update is installed between epics. The six phases are one plan.

Round 4 asked those 43 again and read both documents for contradictions: 5 still failed and 7 contradictions stood. Draft 3.2 answers the twelve. The retro's suite run yields to any other gate. Gate runs are logged from phase 0, builders' included. A required review is read from the profile. Sorting is queued by the loop and is not a step of `koujou next`. A count, a phase or a rule that was stated two ways is stated once.

Round 5 asked those twelve again and swept for contradictions with three lenses: 4 items stood. The retro's own commands now run with `KOUJOU_ROLE=retro`, so its gates yield. The tester rule of `SKILL.md:32` is in the protected-text table. Writing the plan changed four things: a session is logged in a `session_log`, not in the `agent_log`, whose entries are counted as agents; gated tasks are moved out by `koujou defer`, so `koujou next` stays a read; the loop polls a pull request that waits for a person; and a worker's reversible choices are filed by the loop from its report.

Round 6 found round 5's four items answered, and checked the plan with seven teams: 132 answers were pass and 10 stood, all in the plan. Four of them changed a sentence here: the gate is read from the epic branch; the files that define the gate are the profile's `Gate files`; the gate's timeout has a number; the plan's keys have a shape.

Round 7 ran after phase 0 was built, with twelve teams against the code as it then stood: 108 answers were pass and 44 stood. Three were rows of phases 1 and 2 in the plan (an order, a test file outside a lane, a mark no code could read), and one of them changed a sentence here: a stacked bug is a `bug` bead that depends on another. Three were checks of phase 0 weaker than their rows, and 38 were checks in the test tier that depend on the machine's speed; both lists are in plan.md under phase 0.

## Sources

- `docs/design/vision.md`, `docs/design/research.md` (the audit, the measurement, and 58 external sources with links), `docs/design/loop.md`.
- The code and prose cited inline, at the snapshot of 2026-12-03.
- Review rounds 1 and 2, 2026-12-03: sixteen reviewers, 216 checks and six auditors. Rounds 3 to 6: thirty-four teams answering fixed questions, and 102 checks of their fails. None was given this design's reasoning.
