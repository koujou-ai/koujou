---
status: draft 3.3, after five review rounds (the fifth changed question 4); written from the owner's statements of 2026-12-03; approved by the owner on 2026-12-04, with the plan; the six questions at its end were answered the same day by delegation
date: 2026-12-03
---
# koujou: vision and requirements

koujou is a software factory for Claude Code. The vision, the requirements, the design and the plan are written one after another, with the owner, who approves the plan once. From that approval koujou delivers the plan without them: every task that can start is started, each is built by a fresh agent that proves its change with tests, agents settle what they disagree on, and a person is asked only for what no agent can produce.

```mermaid
flowchart LR
  subgraph S["Serial, with the owner"]
    direction LR
    V[Vision] --> R[Requirements] --> D[Design] --> P[Plan] --> A{{One approval}}
  end
  subgraph Q["Parallel, without the owner"]
    direction LR
    B["Build: every ready task,<br/>each with its own test loop"] --> C["Check: land, gate, validate"] --> H["Ship: pull request, CI,<br/>merge, deploy check"]
    C -- bugs --> B
    H -.-> X["Retro, in idle time"]
  end
  A --> B
  O([Owner]) -. "a key, access, a document,<br/>a payment, a one-way change" .-> Q
```

## The owner's words, 2026-12-03

| # | Statement |
|---|---|
| S1 | "I created this to actually improve the speed of features being delivered, to parallelize the work." |
| S2 | "I like the simplicity of ralph loop." |
| S3 | "I like the automation, task dependency management and run sub agents or parallel agent, so we can finish work as fast as possible." |
| S4 | "Purpose of koujou is to have requirement, design and plan defined and then koujou takes over and do it as fast as possible and as testable as possible and fully independent." |
| S5 | "Purpose of factory is to multiple different teams working together to reach consensus and keep building instead of stopping for human; only reaching out to human when it actually require something like api key or external dependencies." |
| S6 | "Vision / requirement / design / plan should be serial and after that it should do everything to its max to complete all the tasks, create a test loop to test its task changes." |
| S7 | "And lastly self improvement loop to improve the koujou." |

## What `loop.md` already settled

`docs/design/loop.md` (v2, 2026-11-28) decided three things this vision keeps:

- The driver is a Ralph loop: a fresh session each time, all state in beads and git (loop.md:18-21, 79-80).
- One approval per epic. A decision never stops work; only a blocker waits, and only the work behind it (loop.md:84-98, `skills/factory/reference/blockers.md`).
- A retro after each epic, guarded against loosening the factory and against growth (loop.md:127-139).

## Where the factory falls short of this today

| Vision | Today | Source |
|---|---|---|
| Everything that can run, runs | Only builders run side by side, and in a headless pass a wave lasts as long as its slowest builder | `skills/factory-run/SKILL.md:157` against `steps/build.md:11` |
| | One pass at a time per project. While the driver watches a CI or deploy run, every queued epic waits | `bin/koujou-loop.py:117-125`, `:665-667` |
| | A shipped epic's retro is a step of that epic, and the queue puts an epic in progress ahead of one not started | `bin/koujou-next.py:89`, `:194-196` |
| Tests prove each change, once | For an epic of N tasks the full gate runs N+2 to 2N+4 times, and one task's acceptance command at least 6 times | research.md 1.2 |
| It keeps building | Of 24 places a run can stop, 10 are judgment calls a model or code could make: a stuck task, a fix loop that does not converge, two failed passes, a CI run it cannot watch, a preflight failure, an ambiguous requirement | research.md 1.1 |
| It is fast | The demo request took 9 m 47 s from approval to done through the loop, and 1 m 03 s for one agent by hand. A README edit took 79 minutes, 59 of them in test suites or waiting on them | `tests/README.md:102`, `:110`; `LEARNINGS.md:11` |
| More agents means more speed | `bd` in its default mode runs one call at a time, about 2 a second however many processes ask. With 16 reading, one read takes a median 4.5 s | research.md 2 |

## Requirements

Each names the statement it comes from.

**The hand-off**

- **R1.** The vision, the requirements, the design and the plan shall be produced one after another, each finished before the next begins, and approved together once by the owner. (S6)
- **R2.** Whatever a run will need from the owner that can be known in advance — blockers, one-way decisions, limits — shall be asked for at that approval, once, together. (S5)
- **R3.** When a plan is approved it shall already have passed, by code, every check a run could later fail because of the plan itself: each task has an acceptance command that runs, each approved criterion is owned by a task, each task names the files it owns, and tasks whose files overlap depend on one another or say what they share. (S4, S6)

**After approval: parallel**

- **R4.** When a task's dependencies are finished and a worker slot is free, the system shall start the task. It shall not wait for other running tasks to finish, and the slots shall be shared by every approved epic in the project. (S1, S3, S6)
- **R5.** Work shall wait only for what it depends on. A CI or deploy run, an unanswered blocker, a pending decision or a failed task shall hold the work that needs its result and nothing else. (S6)
- **R6.** Withdrawn in draft 3. Work that waits for nothing it depends on is R5; inside one epic the checks run in order, because each needs the one before it or the machine's one suite at a time (R7).
- **R7.** The system shall limit parallel work to what the machine and the model provider bear — worker slots, one full test suite at a time, fewer workers when the provider limits requests — and shall slow down, not fail. (S3)

**Testable**

- **R8.** Every task shall have an acceptance test that fails without the task's change and passes with it, and its worker shall repeat build and test until it passes. (S4, S6)
- **R9.** A worker's report shall never be what lands a change. Code shall run the task's acceptance test, the fails-without-the-change check and the fast gate on the exact tree that lands. A worker's own runs of those checks are its feedback, not evidence. (S4)
- **R10.** The profile's gate shall pass on the assembled epic before it ships. A commit after that which changes only Markdown needs the Fast gate; any other, such as the base brought in, needs the gate again. The epic branch shall only ever take a task whose landing checks passed, or a small fix that the checking session made and then gated. (S4)
- **R11.** Code shall not run a check twice on the same tree on one machine within 24 hours, unless a person asks for a fresh run. CI, on a clean machine, is not a repeat, and a builder's own runs are its feedback (R9). (S1)

**Independent**

- **R12.** When agents disagree, a task or a fix keeps failing, or a requirement turns out ambiguous, the system shall settle it among agents in a bounded number of steps, record the choice with its reasons, the alternatives and how to reverse it, and go on. (S5)
- **R13.** The system shall ask a person only for: (a) a blocker — a credential, an account or access, a third-party document or data, a paid action; (b) the release of a one-way change, or of an epic delivered short of what was approved, whose merge alone waits; (c) a budget the owner set, in agents, hours or dollars; (d) a change by which the factory would loosen its own checks or widen what agents may do; (e) a merge, a review or a production action that the project's profile reserves for a person. (S5; b to e keep stops the factory has today; b and c are questions 3 and 4 below)
- **R14.** When R12 ends with no way forward for one task, or the factory itself fails three times at one step, the system shall set that task or epic aside with the record of what was tried, tell the owner, and go on with everything that does not depend on it. An epic that ends with an approved criterion unmet shall say so at the top of its pull request, and its merge shall wait for the owner (R13b). (S5)

**Simple**

- **R15.** Code shall decide which task is built next, start its builder and land it. A model session shall be started only for a step that needs judgment. (S2, S3)
- **R16.** Each piece of model work shall be one fresh session on one bead, and beads and git shall hold all the state: stopping the system at any moment and starting it again shall lose no landed work and redo none. Working files outside them (run directories, check records) may be lost at any time without changing that. (S2)
- **R17.** The system shall end smaller than the one it replaces: no more steps of `koujou next`, no more markers, and no more words of instruction (skills, agent files, brief templates and schemas), as `tests/run.sh static` counts them against a baseline recorded before the first change. Lines of code in `bin/` are counted too, and stated with each phase. (S2)

**Fast, and able to show it**

- **R18.** Every wait and every check shall be timed and recorded in beads, so a run can show where its time went. (S1)
- **R19.** On work too large for one session the factory shall be faster than one agent by hand; work one session does faster shall go Direct. (S1)

**It improves itself**

- **R20.** After each epic, shipped or stopped, a retro shall run without delaying any other work. Each change it makes to the factory shall state an effect that can be measured, and a later retro shall check it and open a revert for what has not held after three epics. (S7)

**Kept**

- **R21.** The board's contract with koujou (`bin/contract.json`) shall keep working.

## Measures

| Measure | What it counts | Target |
|---|---|---|
| Idle share | Time in which a ready task had no worker though a slot was free, or work waited for something it did not depend on, as a share of approval to shipped | under 10% (our proposal) |
| Repeated checks | Runs by the driver of a check on a tree it had already passed on, CI excepted, from the check log on the epic | 0 |
| Asks outside R13 | Asks to the owner recorded on the epic whose clause is not one of R13's | 0 |
| Approval to shipped | Against the same work by hand, and against the run's floor: its longest chain of dependent tasks, one full gate, and CI | recorded for each run; no target before a baseline exists |
| Tokens and dollars per epic | From each run's result, recorded on its bead; against by hand | recorded |
| Escaped defects | Bugs found after shipping (`koujou times`) | does not rise |

## Questions for the owner

1. **"Teams reaching consensus."** We read it as: agents with different roles are brought together when there is something to decide — a disagreement, a task that keeps failing — with a fixed question and evidence. We do not read it as reviewers standing on every task: an early epic run that way took 61 hours and 135 agents, and the same kind of work run lean took 3.5 hours and 10 (`LEARNINGS.md:7`). Is that the reading you want?
2. **Task size.** The plan makes few, larger tasks, because each agent costs tokens (`LEARNINGS.md:35`). Ralph sizes a task to one context window. Smaller tasks give more to run in parallel and cost more tokens. Which do we optimise, time or tokens?
3. **One-way changes** (R13b). Do we keep holding their merge for you? We recommend yes.
4. **Spending** (R13c). The daily caps are 40 passes and 80 agents (`bin/koujou-loop.py:530`). Builders no longer run inside a pass, so the first counts only the judgment sessions. Which limit do you want: agents a day, dollars a day, a dollar budget per epic?
5. **One way to deliver.** Should a chat session remain a second way to run the delivery loop, or should a chat only start the loop and watch it? We recommend one.
6. **Who makes the final check, later.** This design keeps the session that makes it today (`skills/factory-run/steps/validate.md:22`, a protected section you changed on 2026-12-02). After it, that session is the last model work between the builders and the merge. Code could make the check instead, if every approved criterion had a test written at plan time that code can replay. Do you want that designed once phase 3's numbers are in?

### Answered on 2026-12-04

The owner approved the plan and delegated these ("you brainstorm with swarm of agents, use the best models available, bake your intelligence in"). The answers come from four designs made apart and three critics; he can overturn any of them.

1. **Consensus:** as read. A panel is convened only for a task that is stuck: three seats, one fixed question, blind votes that code counts. Two seats on one choice decide; anything else sets the task aside and the epic goes on. The owner is told, not asked.
2. **Task size:** time. The planner cuts for width: a task is one lane that a builder proves alone in twenty to thirty minutes, a first task lays the seams the others share, and a dependency stays only where code calls code that does not exist yet.
3. **One-way changes:** unchanged. Their merge is held for the owner.
4. **Spending:** a dollar budget per epic, set at the approval and held by the loop; the daily caps stay as guards against a runaway. Decided, not built in this cut.
5. **One way to deliver:** one build path, the wave workflow and the `koujou wave` commands, with two hosts: a chat the owner watches, and the loop's pass when nobody is there.
6. **The final check in code:** later, as asked.

## Not in scope

- Running the front half in parallel (S6).
- More than one machine.
- Replacing beads or Claude Code.

## Sources

- The owner's statements, 2026-12-03 (the table above).
- `docs/design/loop.md`, `LEARNINGS.md`, `tests/README.md`.
- `docs/design/research.md`: the audit of the code, the beads measurement, and the external sources with their links.
