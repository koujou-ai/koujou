# Factory profile

## Project

koujou is the software factory itself: skills (`skills/factory-*`), worker definitions (`agents/`), and the `koujou` CLI (`bin/koujou` in bash, `bin/koujou-*.py` using the Python standard library only). Prose is a product here: the skills and agents are instructions models follow. `AGENTS.md` holds the rules for changing it.

## Commands

Run from the repo root.

| Purpose | Command |
|---|---|
| Install | none (`bd` and `python3` on the PATH) |
| Local services | none |
| Gate | `tests/run.sh` (static checks and CLI tests against real beads in temp directories, a few minutes); CI also runs `tests/run.sh setups` |
| Fast gate | `tests/run.sh static` (seconds: references, frontmatter, scripts parse, the words budget); CI runs the rest |
| Run locally | `bin/koujou <command>` from the checkout under test (never the bare installed `koujou`, which is the main checkout) |
| Worktree setup | none |
| Deploy | none. Merging to `main` is the release: every session on this machine runs the main checkout through `koujou link` |
| Post-deploy smoke | `koujou loop status` and `koujou next --queue` answer |

Known gaps in the gate: agent scenarios (`/factory-test`) are not in it, because they cost a run of agents. A change to what `factory-run`, `factory-plan`, `factory-ship` or the swarm protocol make the factory do also needs the demo (AGENTS.md).

## Git policy

- Base branch: `main`
- Epic branch: `factory/<epic-id>`; task branches: `factory-task/<task-id>`
- Commits: author `rummykhan <12664104+rummykhan@users.noreply.github.com>`; the message says what changed and why, ending with the bead id.
- Push: `origin` (github.com/koujou-ai/koujou, public). Task branches are never pushed.
- Integration: pull request from the epic branch into `main`.
- Merge: factory, standing permission, as soon as CI passes; method: merge commit.
- Required human review: none.

## Deploy policy

- Environments: none; `main` is live on this machine as soon as the checkout pulls it.
- Validation target: local, `bin/koujou` from the epic worktree.
- Deployed validation: none.
- Rollback: revert the merge commit.

## Validation

Run the commands the change affects from the epic worktree with `KOUJOU_STATE` set to a temp directory, so nothing writes the owner's `~/.koujou`. For documentation, read the rendered Markdown on the branch and check every command it names exists in `bin/koujou`.

## QA

- Acceptance suite: `tests/cli/test_koujou.sh` (bash, `tests/lib/expect.sh`); a new rule comes with a check that fails without it.
- Evidence: `docs/factory/<slug>/evidence/` only when a run needs it; most changes prove themselves with the gate.

## Security review

- Lenses: `input`, `exposure`.
- Trust boundaries: the CLI runs as the owner on their own machine; inputs are beads, git and files the owner controls. Nothing private about projects the factory runs on may enter this public repository.

## Prerequisites and secrets

- Where secrets go: nowhere. koujou holds none; `koujou supply` refuses a note that looks like one.

## Docs map

| Artifact | Location |
|---|---|
| Work orders | `docs/factory/<slug>/` |
| Designs | `docs/design/` |
| Change log | `CHANGELOG.md`: every change, the incident that taught it, the expected effect |

## Beads

- Prefix: `kj`; local only.

## Limits

- `max_fix_attempts`: 3
- `max_validate_rounds`: 2
- `max_rebases`: 3
- `max_parallel_builders`: 3
- Worktree root: `../.factory-worktrees/koujou`

## Lessons

- 2026-11-29 (kj-07q): a documentation-only change run as an epic took 1h37m against about 15 minutes by hand, nearly all of it the gate run four times. Until kj-1vg lands, make such a change Direct: the edit, `tests/run.sh static`, one full gate before the push.
- 2026-11-29 (kj-07q): run one suite at a time on this machine. The CLI tests are hundreds of `bd` calls, and two suites side by side each take several times longer: a gate started beside the validator and an acceptance run was stopped by the shell's time limit, and so was a ten-minute check run beside another session's suites. Start the gate in the background with a long limit and do something that runs no tests while it goes.
- 2026-11-29 (kj-5ch): `docs/design/` can say more than the code does. A sentence about what the loop does is checked against `bin/koujou-loop.py` before it is repeated in the README or a skill.

## Project rules

- Every change gets a `CHANGELOG.md` entry.
- The static check holds a words budget (`tests/static/words.baseline`); a change that grows the prose past it records a new baseline with the reason in the CHANGELOG, or cuts words elsewhere.
- Write like the rest of the factory: plain sentences, the situation and the reason, no diary entries.
