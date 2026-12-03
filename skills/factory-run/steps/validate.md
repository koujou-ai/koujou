# factory-run: validate

A step of `factory-run`: read `~/.claude/skills/factory-run/SKILL.md` first.

## 2. Start the validation target

The default target is **local**: build the product from the epic branch as the profile describes and start it, in production mode where the project has one, with its local services. Local validation needs no cloud account, costs nothing and can be as destructive as the check likes, which is why it is the default even when the project has deployed environments.

If the profile names a deployed test environment as an additional target, it is exercised after the merge, by `factory-ship`. Nothing is pushed, merged or deployed in this skill.

Some work can only be proven where it runs: a scheduled job on the server, a change to the deploy pipeline itself. When the plan marked every success criterion `post-deploy` (see `factory-plan`), nothing is used locally: the local evidence is the gate, the acceptance commands and whatever harness exercises the deploy-side code (a container that runs the server's hook), and the validation is the plan's live check, run by `factory-ship` after the deploy with `koujou ship --verify '<check>'`. Say so in the report. Orbitary pass 2 (a timer refreshing production data) had nothing a local validator could check; its live check confirmed the first refresh 26 minutes after the deploy.

### Each slow run must find everything it can

When validation is slow (a live suite of an hour or more), never fix one failure and rerun: triage every failure of the run first (an agent can read the logs while you do something else), fix all of them in parallel, then run once. Make the slow suite resumable from a phase where you can, and keep the machine awake (`koujou awake`). On shukka v1 the early candidates were fixed one defect at a time.

## 3. Validate

<!-- protected: gate, validator -->
First run the gate on the epic branch, acceptance suite included, against the build you are about to validate (the epic's one full gate), and every task's acceptance command together (`koujou accept --parent <epic>`, or `--label factory:pass-<n>`): each passed alone when its branch landed, and this shows they all still pass on the assembled branch. Put the output in the report. A command that needs the network and may outlast the shell's time limit is started in the background by you, with that access: one moved there on a timeout may lose it and fail for no reason in the code (`getaddrinfo ENOTFOUND`).

Then use the running product yourself, working as `~/.claude/agents/factory/factory-validator.md` says (read it now; its report is your record, in `<work order>/evidence/`): black-box, every success criterion of the epic and every acceptance line of the requirements exercised for real and read back behind the interface, the sweep and each bug's reproduction saved as scripts that can be replayed. You planned this epic and built none of it, so the look is still an independent one. Then read `git diff --stat <base>...factory/<epic>` and the epic's decision beads (`bd list --parent <epic> --label factory:decision --all`) for two things only: a changed area that no criterion you exercised reaches (exercise it, or name it unverified in the report), and a change no revert undoes that was recorded as reversible or not at all (reopen it as one-way with its gate). You do not review the code.

When the epic changes a user interface, spawn one `factory-validator` for this instead (`koujou spawned <epic> --role validator --for "<brief>"`): walking pages in a browser fills a context you still need for the rest of the run. Its brief: the epic id, the environment and how to reach it, sign-in or seed instructions from the profile, the path to the requirements file, the path to `FACTORY.md`, the tester's `manual_checks` list, the Test map rows for the modules this run touched (so it can cross-check behind the interface), the evidence directory (`<work order>/evidence/`), the profile's known gaps in the gate so it concentrates there, the gate result you just ran (so it counts as checked elsewhere), and any open prerequisite whose absence makes a criterion uncheckable for now.

Every user-observable criterion passes → stamp `validated_at` and go to *Close the epic*. Otherwise triage.
<!-- /protected -->

## 4. Triage

The plan the user approved says what done is, and it is the whole test. A model asked to look again always finds something, so what opens a fix round is fixed in advance: a criterion that fails, a regression, lost data. Anything else the check noticed (a case nobody asked for, a message that could be clearer) is deferred or rejected here and never builds in this run.

For each bug the final check found, and each discovered item from builders and reviewers, decide one of:

| Decision | When | Action |
|---|---|---|
| **Fix now** | It breaks a success or acceptance criterion, is a regression, or loses data | `bug` bead as a child of the epic, P0/P1, with the steps to reproduce and an acceptance line. It joins the next wave; brief its builder to reproduce the bug before changing anything. If the check shows that a bug already fixed in this run still reproduces, do not file a second bead: reopen the first (`bd reopen <bug>`) and add one to its `reopened` metadata. |
| **Defer** | Real, but outside this epic's criteria; cosmetic; rare | `bug` or `task` bead with label `factory:deferred`, no parent, `discovered-from` link. Listed in the report for a later phase. |
| **Reject** | Not reproducible, or the product is right and the expectation was wrong | Note why in the report. If the requirement itself was ambiguous, that is a question for the user. |

A fix-now bug gets what a planned task has: the steps to reproduce, acceptance lines that each name a check (the reproduction no longer reproduces, pinned by a test named with the bug's id), an acceptance command, and a lane. Its lane is the lane of the task whose criterion it breaks, the place the symptom shows; you do not go looking for the cause to widen it. If the cause is elsewhere, its builder will say so (`blocked_by`), and that is what the bug stack below is for.

Commands are in the beads reference. Every bug filed here, deferred ones as much as fix-now ones, gets a `## Steps to Reproduce` section with what was observed and what was expected, copied from the reporter while it is fresh: a deferred bug is read weeks later by someone who was not there. Run `bd lint` after triage; it must be clean. (On a demo run the orchestrator filed five deferred bugs as one-line summaries and `bd lint` failed the run at the end.) A `not verified` criterion is not a bug: either find a way to verify it or name it in the report as unverified.

### The fix loop

Fix-now bugs go back to step 1 as ready tasks, all of a round's bugs at once (one builder may take several in the same lane; a few-line fix with a known cause you make yourself, as in *Small fixes go small*). Give a lane's bugs to the builder that built the lane when it can still be continued (SendMessage, in a fresh worktree cut from the epic branch, `koujou spawned <bug> --role builder --resumed`): it knows the code, and it is not a new agent. On Orbitary pass 1 that builder fixed three validation bugs in 3 minutes; then rebuild, restart and check again. When the lane's builder is gone (a resumed run, or a lane you built yourself), spawn one; a deeper bug found by a builder goes to that builder, which has just found its cause. Count a continued builder against the bug (`koujou spawned <bug> --role builder --resumed`) so the bug's agent log (in `koujou times`) shows who built it. A continued builder you end up not using (you made the fix yourself) is closed with `koujou reported <id> --role builder --outcome withdrawn`, so its log says so rather than counting it as work. Commit the check's evidence (its scripts and reproductions) on the epic branch before cutting fix worktrees: a fix builder works from the epic branch and cannot see files left untracked in another checkout. A bug whose fix landed underneath it (a stacked bug) may end with a branch that only adds its test: `accept --red` then has nothing to take back, and `koujou accept` plus the gate is the check.

<!-- protected: validator -->
**Re-checking a fix round.** From the second round on, the check is the fixed bugs' reproductions plus a regression sweep of the epic's success criteria, not everything, and it looks for nothing new: each bug's recorded reproduction is replayed at the surface where it was seen (a page bug in a browser, not through the tool behind it); round 1's recorded criteria sweep (the scripts in `evidence/`) is re-run in full against the build to be deployed; the gate and `koujou accept --parent <epic>` pass. Where round 1 went to a validator (a user interface), you replay it yourself only when, checked from evidence and not judged, every fix's diff also stays inside its bug's lane (compare the file paths), touches no `security` task's code, and the round fixed at most three bugs; any of these unmet, or a script missing → spawn the validator again, telling it which bugs were fixed. Put the replay and sweep output in the report. On Orbitary pass 1 a re-run of the validator's probes confirmed three fixes in minutes, but it replayed a page bug through the tool and skipped the sweep, which is exactly what these conditions now forbid.
<!-- /protected -->

**Bugs stack.** A builder sent to fix a bug sometimes finds that it cannot be fixed where it shows: the cause is a deeper defect, in another lane or larger than the bug. It reports `status: blocked` with `blocked_by`. File that defect as its own `bug` bead, child of the epic, and put it underneath the first: `bd dep add <bug> <deeper bug>`. The first bug leaves `bd ready`; the deeper one is built, reviewed and landed; closing it brings the first back (`koujou ready`, which counts the first bug's in-progress claim as in flight, not `bd ready`), and its builder continues. The same holds one level further down. Nothing here needs a counter: the dependency graph is the stack, and `bd ready` is its top.

**How long the loop may run** is decided by whether it is getting anywhere, not by a number of rounds. An epic with twelve tasks may need five rounds and be healthy throughout; an epic that fixes one bug and gets one back is in trouble at round two. After each triage:

```bash
koujou converge <epic> --record      # or: --label factory:pass-<n>; add --sandbox where the run's writes use it
```

It reads the run from beads and prints what to do:

<!-- protected: budgets -->
| It says | Because | You do |
|---|---|---|
| `continue` | Bugs are closing: fewer are open than a round ago, or this is an early round | Next wave. |
| `stuck <bug>` | That bug's fix has failed validation twice (`reopened`), or fixing it has uncovered a chain of bugs deeper than `max_fix_depth` | Mark that bug stuck (*Stuck*, above) with the chain in its notes. Everything else carries on. |
| `stop: no progress` | Two rounds running have not brought the number of open fix-now bugs down | Stop the loop. |
| `stop: budget` | The run has used more agents than its budget (`koujou budget`: `max_agent_runs`, the epic's `agent_budget`, or three per planned task, at least ten) | Stop the loop and ask the user. |
| `stop: every open bug is stuck` | Nothing is left that can be built | Report as partially delivered. |

On a `stop`, the loop is not converging, which usually means a requirement or design problem that more fixing will not solve. Gate the epic (`bd gate create --blocks <epic> --reason ...`) and bring the user the pattern you see in the failures: which criterion keeps failing, what each fix changed, and what you think is actually wrong. The budget is a backstop against a loop the other signs missed; if the run is plainly converging when it trips, say so and ask for more rather than treating it as a failure.
<!-- /protected -->
