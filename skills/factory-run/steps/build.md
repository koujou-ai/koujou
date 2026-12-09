# factory-run: build

A step of `factory-run`: read `~/.claude/skills/factory-run/SKILL.md` first.

## 1. Build waves

A wave is a workflow, and code decides everything in it. Start one:

```bash
koujou wave args <epic>
```

Call the saved workflow `koujou-wave` (the Workflow tool) with the object that prints, unchanged, as its `args`. It keeps as many builders at work as the profile allows. Each asks `koujou wave take` for a task, which claims one whose blockers have landed and whose lane meets no lane in flight, and makes its worktree and branch; builds it as its role file says; and hands it in with `koujou wave report`, which lands the branch and closes the task. You pick no task, brief no builder, land nothing and close nothing: what a wave did is read from beads and git, never from what an agent said.

<!-- protected: gate, reviewer -->
- **A builder's `done` lands nothing by its word.** `koujou wave report` runs the task's acceptance command, proves its tests red without the change and runs the Fast gate, all on the rebased branch, before it merges; a branch that fails one goes back to its builder.
- **A task labelled `security` or `review`** is held at its hand-in until a `factory-reviewer` the workflow starts has passed it. The reviewer forms its own view from the code: no builder's report reaches it. A fail returns the task to its builder with the blocking findings.
<!-- /protected -->

When the workflow returns, run `koujou next <epic>`. `wave` means tasks are left: see to what the wave left you, below, then start another. Anything else is the next step. A wave that died with its session is started again the same way.

The full gate runs once per epic, on the assembled branch (step 3), not per landing: a koujou README edit ran its 10-minute suite four times. The suite of the epic's QA task (label `qa`) describes the finished epic, so it stays red on the epic branch until the tasks it covers are merged; a suite test that still fails at the full gate is a bug to triage (step 4).

If the project pushes the epic branch during the run (the profile's push policy says so), push it when a wave returns, so the remote always holds a gated branch; task branches are never pushed.

When the tracker is shared with people and the work only becomes real for them once the user merges the branch (the profile's integration is a pull request the user merges), make your own beads writes with `--sandbox` so nothing reaches the team's tracker until the user pushes it, and use `koujou ready <epic>` (or `--label factory:pass-<n>`) wherever this skill says `bd ready`: it counts a landed task left open until that merge (`factory:awaiting-merge`) as finished, which `bd ready` cannot see.

### What a wave leaves to you

The workflow returns each task's outcome; a builder's word to you is in its task's mailbox (`bd comments <task>`). `landed` with an empty mailbox needs nothing. Otherwise:

- **`blocked`**: the builder could not finish; its claim is released and its reason is in the task's notes. An input only the user has → *Waiting on the user*. A deeper defect (`blocked_by`) → file it underneath (*Bugs stack*, in `steps/validate.md`); the next wave builds it first. Anything else → *Stuck*.
- **`stuck`**: its landing was returned three times in one wave, and it carries `factory:stuck` already. Put it to the panel (*Stuck*), with no gate; a fourth attempt is not yours to give.
- **`stop`**: nothing could start and nothing was in flight; its `why` says which. The budget → start no other wave: stop and tell the user (headless: the pass ends `STOP`). A gate or a blocker outside the epic → follow `koujou next <epic>`.
- **`needs_user` on a task that landed**: it was built against a stand-in → *Waiting on the user*.
- **`discovered` items, and a reviewer's `follow_ups`** → beads of their own (*Triage*). A suggestion that describes wrong behaviour for real users is a bug, however it was filed.
- **A question about a shared contract** → settle it, tell every builder it touches through their mailboxes, and add a dependency where two tasks can no longer run side by side.

### Small fixes go small

A fix of a few lines with an obvious cause (a config value, a missing permission whose name the error gives, a typo in a test script) needs no agent: make it yourself, read the diff, run the gate and the whole unit suite (a test elsewhere may pin what you touched), and say so in the close reason. Anything larger is a task of the wave. So is a bead another task depends on, never fixed by hand: `koujou wave take` gives a dependent only when its blocker is merged on the epic branch.

### A worker that has gone quiet

In a wave you stop and replace no one: the Workflow tool restarts an agent that has gone silent, and a task whose builder died is taken again by the next free slot. What you check is what a restart hides, with `koujou ready <epic>` and `koujou status`, while a wave runs and when it returns:

- **A task still in flight after the wave returned** had its builder die after the last take. The next wave takes it again; if it comes back unlanded a second time, read its mailbox and its worktree before starting a third (an uncommitted file is usually sound work, a long script of its own with nothing running is the stall). On the first epic of the second real project a builder sat for 45 minutes on one script it had written to perturb the code eleven ways, and nobody looked until every other task had landed.
- **A process a dead builder left behind** (`koujou status` lists what runs in a task's worktree): a dev server that keeps its port makes the next builder check old code. Stop it by its process id.
- **An agent you started yourself** (a validator, a scout) is still yours to watch. `koujou status` marks `OVER BOX` every agent spawned with `--role` that is past its time box: builder 60 minutes, reviewer 30, validator 60, scout 20. Run it whenever you would otherwise wait for a notification: on shukka v1 reviewers and re-checks sat for 12 hours each while the orchestrator waited, because only builders were watched. When it flags one, look before waiting longer (is any process of its alive, when did its transcript last change), stop it, and give a fresh one what the first left, telling it what stalled and to run short commands, one at a time. Count the replacement in `agent_runs`; it is not a fix attempt.
