## What changed

- `README.md`: a new section, "Running without a chat": how to start `koujou loop` on an epic or the queue, the owner's three jobs (`koujou approve`, `supply`, `release`), where they are told (notifications and their log, the board, `koujou loop status` and `log`), how to stop it, and a link to `docs/design/loop.md`.
- `README.md`: the "Ships by pull request" bullet, the `/factory-ship` row and step 5 of "How a run goes" said the factory merges on your approval; they now say it merges the pull request once it is mergeable, as the "One human gate, then shipped" bullet already did.
- `CHANGELOG.md`: the entry. `tests/cli/test_koujou.sh`: three checks (`kj-07q.1`) that hold the section and the wording.
- `docs/factory/readme-loop/`: the work order (requirements, plan, report, evidence).

## How it was verified

- `tests/run.sh` green; the task's acceptance checks pass and fail without the change.
- One independent review: it found one false sentence (a parked epic is only picked up by a loop that is still running), fixed before landing.
- A validator read the README as a new user and ran every command the section names against a temporary state directory: pass.

## Not included

- kj-5ch: the loop exits when idle, though its design says an answered epic is picked up again.
- kj-49c: step 3 of "How a run goes" still describes per-branch reviewers.
- kj-7ez: `approve`, `supply` and `release` print no usage line when called with no argument.

## Merging

Documentation and tests only; nothing the factory does changes. `main` is live on the owner's machine once the checkout pulls it. Roll back by reverting the merge commit.
