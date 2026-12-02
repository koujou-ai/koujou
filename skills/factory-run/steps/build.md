# factory-run: build

A step of `factory-run`: read `~/.claude/skills/factory-run/SKILL.md` first.

## 1. Build waves

Repeat until `bd ready --parent <epic> --exclude-type epic --json` returns nothing.

**a. Pick the wave.** Take the ready tasks, up to `max_parallel_builders`. Compare their lanes (the files each owns, in the `design` field), including against tasks still in flight. If two would change the same function or contract, keep one and leave the other for later; tasks that merely share a file run together and meet at the landing.

Waves roll: you do not wait for a whole wave to finish. Each time a task closes, check `bd ready` again and start whatever has become unblocked while there is a free builder slot.

**b. Prepare each task.**

```bash
bd update <task> --claim
git worktree add <worktree-root>/<task> -b factory-task/<task> factory/<epic>
```

`<worktree-root>` comes from the profile; default `../.factory-worktrees/<repo-name>`, outside the repo so the project's own tooling does not scan it.

The epic's QA task (label `qa`) is part of the first wave: it goes to a `factory-tester`, not a builder, with the requirements file and the profile's QA section in its brief. Its branch is checked and merged like any other. The suite describes the finished epic, so it stays red on the epic branch until the tasks it covers, usually ending with the wiring task, are merged: the full gate runs it once they are all in. A suite test that still fails then is a bug to triage (step 4) before validation even starts. Where the project runs every test with one command, so the suite cannot be kept out of the gate, hold the QA branch in the merge queue after its review passes and land it last, after the tasks it covers: landed earlier, it turns the epic gate red for every branch behind it.

**c. Spawn the builders, all in one message** so they run in parallel. Each brief contains: the task id; the absolute worktree path and branch, with an instruction to work only there whatever directory its environment reports; the path to `FACTORY.md`; the path to the swarm protocol; one line per sibling in this wave (id, title, lane) so the builder knows who is nearby; a distinct port or database suffix if the project runs local services; a scratch folder of its own for throwaway scripts (workers share the machine's temp space, and one worker's `seed.ts` has overwritten another's); and on a retry, the reviewer's findings verbatim. Do not paste the task text; the builder reads it from beads. Count the spawn: `koujou spawned <task> --role builder --for "<what this agent is doing, in one line>"`; the brief shows beside the agent in `koujou status` and on the board, and stays in the issue's agent log once it reports.

**d. As each builder reports**, read the mailboxes of the tasks in flight (`bd comments <id>`) and act on anything addressed to you: relay an urgent message to a running builder, settle a contract question, or add a dependency.

- `blocked` → see *Stuck* below.
- `needs_user` is not empty → see *Waiting on the user* below. This can accompany `done`: the builder finished against a stand-in.
<!-- protected: gate, reviewer -->
- `done` → stamp `built_at`, file the builder's `discovered` items as beads, and land it (*f*). Read the report, not the diff: a `criteria` line that says `not met`, or an `accept`, `red` or `gate` line that is not a pass, is not done, whatever the status says; send it back with that line (a fix attempt, as under *e*).
- `done` on a task labelled `security` or `review` → before it lands, spawn a `factory-reviewer` for that task (`koujou spawned <task> --role reviewer --for "<brief>"`) with: task id, worktree path, branch, the diff command `git diff factory/<epic>...HEAD` (three dots, so it compares from where the branch was cut even after the epic branch has moved on), path to `FACTORY.md` and the requirements file. Give it the code, not the builder's report; it should form its own view. Every reviewer gets a scratch folder of its own in the brief, as builders do, and is told not to use any shared temp directory (two reviewers sharing the session's scratch directory overwrote each other's copy of the app mid-review). Add one line per sibling task in the same epic or pass (id and title): a defect one task is fixing in one place is often being introduced afresh by another (on the lab's pass 1, one task fixed a double-click that created two links while another added a Delete button with the same flaw, which only the validator caught). One exception to giving it only the code: if the builder rebased over landed siblings and resolved conflicts, name the conflicted files and the sibling tasks, so the reviewer also checks that the siblings' behaviour and tests survived there.
<!-- /protected -->

**e. On a reviewer's verdict** (tasks that had one).

- **A second or later review is bounded, and folded into the epic review when one is still to come**: list the sent-back findings verbatim, with the fix commits, in the epic review's brief, and have its verdict answer each by name. Otherwise its own brief lists what was sent back and asks whether each item is closed and whether the fix broke anything already verified. A new finding that breaks an acceptance criterion or harms users is still blocking; any other new finding goes under `follow_ups` and becomes its own bead. Never brief a builder or a reviewer to "sweep the whole class": that has no end, and on the first real pass it drove one task to its attempt cap over findings that were not in its criteria.
- **fail** → read `fix_attempts` from `bd show <task> --json`, add one, `bd update <task> --set-metadata fix_attempts=<n> --append-notes "review <n>: <one-line summary>"`. If `n` is below the cap, continue the same builder with the blocking findings (its context is still useful) or spawn a fresh one in the same worktree if it has gone in circles. Then review again. At the cap → *Stuck*, unless the only findings left are ones that break no acceptance criterion and harm no user (low-severity, or already present before the task): then file them as their own beads, land the task, and record in its notes and in the report that you set the reviewer's verdict aside and why. That is a judgement to use rarely and always in the open.
- **pass** → read the reviewer's suggestions before merging. A reviewer sometimes files a real defect as a suggestion because it could not reproduce it locally (behaviour that differs in production: consistency, limits, concurrency, scale). If a suggestion describes wrong behaviour for real users, send the task back as if it had failed; otherwise stamp `reviewed_at` and land it (*f*). File the reviewer's `follow_ups` and the builder's `discovered` items as beads (see *Triage*).

**f. Land: `koujou land`, by code.** As builders report done, pass their tasks to `koujou land`, in the order they reported; do not hold a finished branch back to fill a batch.

```bash
koujou land -C <epic worktree> <task>...
```

Parallel branches are cut at different moments, so by the time one is ready the epic branch has usually moved. For each task in turn the command rebases its branch onto the epic branch as it stands, runs there the checks the builder ran (`koujou accept`, `koujou accept --red`: the same tests must fail with the task's code taken back, since a test that passes either way tests nothing; and the profile's Fast gate where it has one), and merges it. A rebased branch's tree is exactly what the merge produces, so what was checked is what lands, and a red branch never reaches the epic branch. It stamps `merged_at` (and `reviewed_at` where no reviewer did), and posts to the mailbox of every task still building `[from orchestrator] factory/<epic> is now at <sha>: <task> landed, touching <files>`; a builder rebases its own branch before it reports (the builder role allows exactly this rebase), so most conflicts are resolved by the agent that understands the change.

- **`landed`** → close it (*g*).
- **`returned`, a check failed** → continue its builder with the lines the command printed; it is counted in `fix_attempts` already. It lands when it reports again.
- **`returned`, a conflict** → continue its builder: "rebase onto `factory/<epic>` (now at `<sha>`), resolve the conflicts keeping both changes' behaviour, run the gate", naming the tasks that landed since, so it can read what the other side intended and ask its author through the mailbox. It is counted in `rebases`, not `fix_attempts`: a conflict is the plan's fault, not the builder's. Its resolution is checked like any other landing, and both tasks' acceptance tests run again on the assembled branch (step 3).
- At a limit the command says the task is stuck → *Stuck*.
- Never resolve a product-code conflict yourself. A mechanical one in a file nobody owns (a lockfile regenerated by the install command, two lines appended to the same list) you may resolve in the task's worktree and commit, saying so in its notes; then land it again.
- A conflict is evidence that two lanes overlapped. Note which files for the retro, and before starting the next wave check the lanes of what is still in flight against what just landed.

The full gate runs once per epic, on the assembled branch (step 3), not per landing: a koujou README edit ran its 10-minute suite four times.

**g. Close** each merged task:

```bash
bd close <task> --reason "<what shipped> | evidence: acceptance tests pass (`<accept command>`), red without the change, N/N criteria met by the builder's report (and its reviewer, where it had one), landed at <sha> by `koujou land` | residue: <follow-up ids or none>"
git worktree remove --force <worktree-root>/<task> && git branch -d factory-task/<task>   # --force: untracked build output is expected; the branch is already merged
```

Closing unblocks dependents, which form the next wave. If the project pushes the epic branch during the run (the profile's push policy says so), push after each landing so the remote always holds a gated branch; task branches are never pushed.

When the tracker is shared with people and the work only becomes real for them once the user merges the branch (the profile's integration is a pull request the user merges), don't close issues that are not on the base branch yet. Leave each in progress with the label `factory:awaiting-merge` and notes saying what was built and reviewed; tell the user to close them on merge. Make beads writes with `--sandbox` so nothing reaches the team's tracker until the user pushes it. Within the run, treat `factory:awaiting-merge` as done when deciding what is ready. `bd ready` cannot see that: a task left in progress still blocks its dependents there, and it shows nothing after the first wave. Use `koujou ready <epic>` (or `--label factory:pass-<n>`) wherever this skill says `bd ready`: it counts a task as finished when it is closed or carries the label. `koujou converge` reads the label the same way. And `git branch -d` refuses a task branch in this set-up, because it is merged into the epic branch, not into the checkout's own branch: check with `git merge-base --is-ancestor factory-task/<task> factory/<epic>`, then `git branch -D`.

<!-- protected: reviewer -->
**h. One review of the assembled branch.** When the waves run dry, spawn one `factory-reviewer` (time box 45 minutes; `koujou spawned <epic> --role epic-review --for "<brief>"`) on the whole epic: `git diff <base>...factory/<epic>`, the requirements, every task's id and criteria, the epic's decision beads (`bd list --parent <epic> --label factory:decision --all`), `FACTORY.md`, a scratch folder of its own. It looks for what per-task checks miss: two tasks that disagree, a criterion nobody tested for real, an obvious defect for users. A decision it finds one-way but recorded as reversible (or not recorded at all) is reopened as one-way with its gate. Fix its blocking findings in one batch (one builder, or yourself if small), land the fix as in *f*, and go on; its other findings become beads. Do not send the branch back for a second full review: a re-check covers only the findings. This review runs once per epic: fix rounds after validation are landed by `koujou land` (*f*) and nothing more, and a resumed epic that has had it does not repeat it.
<!-- /protected -->

### Small fixes go small

A fix of a few lines with an obvious cause (a config value, a missing permission whose name the error gives, a typo in a test script) does not need an agent at all: make it yourself, read the diff, run the gate and the whole unit suite (a test elsewhere may pin what you touched), and say so in the close reason. Anything larger goes to a builder and lands as in *f*. Make the epic review's follow-ups before validation starts, so `factory-ship` reviews one late diff, not two.

### A worker that has gone quiet

A worker normally reports within a few minutes of its siblings. `koujou ready <epic>` lists what is in flight and for how long, marks `QUIET` anything building for more than three times the slowest build so far (and at least ten minutes), and marks `OVER BOX` every agent spawned with `--role` that is past its time box: builder 60 minutes, reviewer 30, epic review 45, validator 60, scout 20. Run it (or `koujou status`) at every landing and whenever you would otherwise wait for a notification. On shukka v1 reviewers and re-checks sat for 12 hours each while the orchestrator waited, because only builders were watched. When it flags one, look before waiting longer: is any process of its alive (`ps`), when did its worktree or its transcript last change? On the first epic of the second real project a builder sat for 45 minutes on one long shell script it had written to perturb the code eleven ways; nothing was running, and the orchestrator only noticed when every other task had landed. Stop it, and give a fresh worker the same worktree with what the first one left (an uncommitted file is usually sound work): tell it what stalled, and to run short commands, one at a time. Count the replacement in `agent_runs`; it is not a fix attempt.
