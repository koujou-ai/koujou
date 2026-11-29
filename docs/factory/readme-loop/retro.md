# Retro: README, how to run the factory without a chat (kj-07q)

## Speed

| Run | Tasks | Agents (budget) | Working hours (budget) | Hand estimate | Faster than by hand? |
|---|---|---|---|---|---|
| kj-07q (2026-11-29, headless loop) | 1 | 3 (10) | 1.6 (4) | 0.25 | No: about six times slower |

The three agents took seven minutes between them. The rest was the gate (over ten minutes a run, run four times, plus the acceptance command four times), waits on it, and a second pass that only merged a green pull request. A README edit should not have been an epic: the Direct lane exists, but the loop has no path to it. kj-1vg (Direct in the loop, a gate scoped to the diff) is the change aimed at this, already planned from this run's breakdown; this retro adds nothing to it and tells the profile to work Direct by hand until it lands.

## The numbers

- Tasks: 1, landed first time (0 bounces, 0 rebases). Build 2m08s, review 24m32s (the orchestrator's check, which is the gate), queue 6s.
- Epic review: fail, one blocking finding, fixed by the orchestrator in one sentence. Validation: one round, pass.
- Start to validated 1h10m; start to shipped 1h37m. 3 of 10 agents.
- Blockers found late: none. The owner was asked nothing after the plan approval.

| Defect | Caught by | Could have been caught by |
|---|---|---|
| The section said a parked epic is picked up once answered; the driver exits when idle | epic review | plan: the task named `docs/design/loop.md` as the source of truth, and the design is wrong there (kj-5ch) |
| `koujou ship` misreads koujou's own profile (kj-jrh) | the orchestrator's dry run before shipping | a CLI check when the profile was written (kj-07q's predecessor) |

No agent caught nothing: the review found the one false sentence, and the validator exercised `supply` and `release` for real.

## What changed

- **Factory (`bin/koujou`)**: `koujou ship` reads the Push value, not any "never" in its line; gates on the first command of the Gate row; takes no command from a cell that says "none". Three checks named `kj-jrh`, with koujou's own profile as the fixture. This removes the hand-run ship (push, pull request, wait, merge, stamps) that cost this run a whole pass. Closes kj-jrh.
- **Project (`FACTORY.md`, Lessons)**: documentation-only changes go Direct until kj-1vg lands; one suite at a time on this machine; a design sentence about the loop is checked against the driver.

Nothing was removed. No skill or worker file changed, so the words count is as it was.

## Lessons left open

- kj-5ch (the loop exits when idle; the design says an answered epic is picked up): not acted on. It needs a choice between restarting a loop from `approve`/`supply`/`release` and correcting the design; the README no longer repeats the claim.
- kj-0g3, kj-372 (the CLI tests' `KOUJOU_STATE` and bare `koujou`): not from this run; kj-1vg.3 reworks the same test file, so they are better done with it.
- kj-fb7 (approve with an untracked plan): seen on this run, already a child of kj-1vg.
- kj-49c, kj-7ez: deferred product bugs from the review and the validator.

## Friction in this retro

- The retro's first check run was stopped by the shell's time limit: another session was running two full suites, and a ten-minute run became more than twenty. Now a line in the profile's lessons.
- The loosening check is not on the headless allow-list, so a retro at the end of a loop cannot ship its own change (kj-pxd, filed).
- Scratch folders under `.factory-worktrees/koujou/_scratch` are still there: `rm` is not on the headless allow-list.

## Proposals waiting for the owner

This retro's own pull request. `scripts/loosening-check.sh` could not be run: the headless allow-list denies it (kj-pxd), and the check, not the author, decides whether a retro's change may merge by itself. The change touches no skill, worker or protected section (`bin/koujou`, a test, `FACTORY.md`, `CHANGELOG.md`, this file), so it is expected to pass: run `scripts/loosening-check.sh origin/main retro/koujou-kj-07q` and merge.
