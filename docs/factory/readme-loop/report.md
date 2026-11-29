---
status: draft
---
# Report: README, how to run the factory without a chat (kj-07q)

Run headless by `koujou loop`, one pass. Validated at `9e30005` on `factory/kj-07q`.

## What shipped

- **R1** `README.md` has a section, "Running without a chat", after "How a run goes": start the loop on an epic or the queue, the three owner jobs with their commands, where the owner is told, how to stop it, a link to `docs/design/loop.md`.
- **R2** The "Ships by pull request" bullet, the `/factory-ship` row and step 5 of "How a run goes" say the factory merges the pull request once it is mergeable (decision D1: all three, not only the bullet).
- **R3** `CHANGELOG.md` has the entry.

## Evidence

- Acceptance: `env KOUJOU_CHECK=kj-07q.1 bash tests/cli/test_koujou.sh` passes (three checks named `kj-07q.1`), on the task branch and again on the assembled branch; `koujou accept --red` shows them failing with the change taken back.
- Gate: `tests/run.sh` PASS on the baseline and on the task branch at `396f65e`. The epic review's one-sentence fix (`f8e2268`) came after; `tests/run.sh static` and the acceptance command were re-run on it and pass. The full gate on the assembled branch ran through static, every CLI check and 15 scenario setups without a failure, and was then stopped by the session's time limit for background commands (it ran beside the validator and the acceptance run, and took twice as long). The whole gate was run once more on the assembled branch, alone, before the push (see Shipping).
- Epic review (one reviewer): verdict fail, one blocking finding. The section said a parked epic "is picked up again once you have answered"; the driver exits when it has nothing to run, so nothing picks it up unless a loop is still running. The sentence was copied from `docs/design/loop.md`. Fixed by the orchestrator (one sentence), checked against `bin/koujou-loop.py`.
- Validator: pass. It read the README as a new user and ran each command the section names from the epic worktree with a temporary `KOUJOU_STATE`; `supply` and `release` were exercised on a throwaway project. Commands and output: `evidence/sweep.sh`.

## Shipping

`koujou ship --dry-run` on this profile said it would gate on `tests/run.sh setups` only and merge locally into the main checkout: it reads "never" in the Push line as "no remote", and takes the last command of the Gate row (kj-jrh). It was not run. The pass shipped by the same steps by hand, as the profile's Git policy says: the full gate on this branch, push, pull request, CI, a merge commit at the commit the checks passed on. The merge commit is in the epic's close reason.

## Time

```
kj-07q.1  closed  build 2m08s  review 24m32s  queue 6s  total 26m46s  0 bounces  0 rebases  1 agent
start to validated: 1h10m
agents: 3 of 10 (builder 2m06s, epic review 2m05s, validator 2m47s); 1.2h of 4h
```

The three agents took seven minutes between them. The rest was the gate: over ten minutes a run, run four times and the acceptance command four times. By hand this change is about fifteen minutes of writing and one gate run; the factory was slower, and the review caught a false sentence a hand edit copying the design would also have written.

## Waiting on you

Nothing.

## Decisions taken (reversible)

- D1: the two other sentences that said the factory merges on approval were fixed with the one the request named.
- D2: the section sits after "How a run goes".
- The epic review was started on the task branch while its gate ran, not after the landing; the branch landed unchanged apart from the fix the review asked for.

## Deferred

- kj-jrh (factory lesson, P1): `koujou ship` misreads this profile (above).
- kj-5ch (factory lesson): the loop exits when idle, so an epic the owner has answered is not picked up; the design says it is.
- kj-49c: README step 3 still says reviewers pass or bounce each branch.
- kj-7ez: `approve`, `supply` and `release` with no argument print no usage line.

## Not verified

- The section's sentences about a running loop (`loop stop` ending it after the current pass, `--now` killing the pass, a running queue loop picking up an answered epic) were checked against the driver's code and its CLI tests, not by running a real loop.
- That a notification writes its line to `~/.koujou/notifications.log` was not exercised by the validator; the CLI tests cover `koujou notify`.
- The board (a separate package) was not looked at.

## Stuck

Nothing.
