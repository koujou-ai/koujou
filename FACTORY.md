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
| Task check | `bash "tests/cli/test_$(basename "$(git rev-parse --abbrev-ref HEAD)").sh" && tests/run.sh static` (the task's own test file, named with its id as the branch is, then the static tier; a test file makes its own temp project and state, so it runs beside another builder's) |
| Fast gate | `tests/run.sh static` (seconds: references, frontmatter, scripts parse, the words budget); CI runs the rest |
| Run locally | `bin/koujou <command>` from the checkout under test (never the bare installed `koujou`, which is the main checkout) |
| Worktree setup | none |
| Deploy | none. Merging to `main` is the release: every session on this machine runs the main checkout through `koujou link` |
| Post-deploy smoke | `koujou loop status` and `koujou next --queue` answer |

- Gate files: `tests/run.sh`, `tests/lib/`, `tests/static/`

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

## Test map

One row an area of `tests/cli/`. Every row is exercised with `bin/koujou` from the checkout under test, against real beads in a temp directory, with `KOUJOU_STATE` inside it; nothing here has a deployed copy.

| Module | Exercise it through | Its state lives in | Cross-check, read-only | Access |
|---|---|---|---|---|
| setting up and checking a project: init, doctor, link, the allow-list, awake, the board, demo (`bin/koujou`, `bin/koujou-allowlist.py`, `install.sh`) | `tests/cli/test_init-doctor.sh`, `test_doctor-stale-profile.sh`, `test_allowlist-pinning.sh`, `test_p0-hooks.sh`, `test_awake.sh`, `test_board.sh`, `test_demo-findings.sh` | the project's `.beads/`, `FACTORY.md`, `AGENTS.md`, `CLAUDE.md` and `.claude/settings.json` | `bin/koujou doctor`; `bin/koujou allowlist check` | local: yes |
| the owner's commands, the Direct lane and the ship, all in the one bash file (`bin/koujou`) | `test_owner-commands.sh`, `test_direct-lane.sh`, `test_direct-demo-ship.sh`, `test_ship-epic.sh`, `test_p0-ship-open.sh`, against a local remote and a stand-in `gh` | stamps on the epic (`plan_approved_at`, `pr`, `pr_waits_for`, `shipped_at`); the remote branch and its pull request | `bd show <epic> --json`; `gh pr view` | local: yes. GitHub: read with `gh` |
| the library, the tracker lookup and the contract (`bin/koujou_lib.py`, `bin/contract.json`) | `test_p0-base.sh`, `test_p1-contract.sh`, `test_tracker-nested.sh` | the run's lists in beads metadata (`session_log`, `check_log`, `waits`, `asks`); koujou-ui's copy of the contract | `bd show <id> --json`; `tests/run.sh static` with `KOUJOU_UI` set compares the two copies | local: yes |
| checks: the gate, the suite lock, acceptance and the check record (`bin/koujou-gate.py`, `bin/koujou-accept.py`) | `test_p0-gate.sh`, `test_p1-suite-lock.sh`, `test_p1-record.sh`, `test_accept.sh`, `test_accept-red.sh` | `check_log` on the run; `$KOUJOU_STATE/suite.lock`; `$KOUJOU_STATE/<project>/checks/` | `bin/koujou times <epic>`; the lock's text names its holder | local: yes |
| landing and closing (`bin/koujou-land.py`, `bin/koujou-close.py`) | `test_land-batch.sh`, `test_p0-land.sh`, `test_p1-land-rules.sh`, `test_p2-land-lanes.sh`, `test_p0-close.sh` | the epic branch in git; `land_started_at`, `merged_at`, `ready_at` on tasks | `git log --first-parent <epic branch>`; `bd show <task> --json` | local: yes |
| the plan check (`bin/koujou-plancheck.py`) | `test_p2-plancheck.sh`, `test_p2-plan-meta.sh` | none: it reads the plan's metadata (`lane`, `shares`, `covers`, `criteria`) and this profile | the lines it prints; its exit status | local: yes |
| what a run needs next (`bin/koujou-next.py`, `bin/koujou-defer.py`, `bin/koujou-ready.py`, `bin/koujou-converge.py`) | `test_next.sh`, `test_p0-next.sh`, `test_ready.sh` | beads and git only; `deferred` on the run | `bin/koujou next <epic> --json` (a read) | local: yes |
| a run's accounting (`bin/koujou-times.py`, `bin/koujou-budget.py`, `bin/koujou-spawned.py`, `bin/koujou-status.py`, `bin/koujou-tidy.py`, `bin/koujou-wait.py`, `bin/koujou-clean.py`) | `test_p0-times.sh`, `test_run-accounting.sh`, `test_agents.sh`, `test_agent-lessons.sh`, `test_tidy.sh` | `agent_log` and the stamps on the epic and its tasks | `bin/koujou times <epic>`; `bin/koujou status` | local: yes |
| the loop (`bin/koujou-loop.py`) | `tests/cli/test_loop-*.sh`, `test_p0-loop-*.sh`, `test_first-loop-run.sh`, `test_p3-wave-host.sh`, with a stand-in `claude` and `gh` | `$KOUJOU_STATE/loop/<hash>/` (lock, state, log, passes); parks in beads (`factory:parked`) | `bin/koujou loop status`; `bin/koujou loop log` | local: yes |
| the build wave, the panel and the workflows (`bin/koujou-wave.py`, `bin/koujou-panel.py`, `workflows/`) | `test_p3-wave-cli.sh`, `test_p4-panel.sh`; the scripts under Node with `tests/lib/workflow.mjs`: `test_p3-wave-script.sh`, `test_p3-plan-width.sh` | the wave id and claims in beads; votes beside the tracker's lock until the tally; `asks` on the run | `bin/koujou ready <epic>`; `bd show <task> --json` | local: yes. No real Workflow tool run yet (`tests/README.md`) |
| prose agents follow: skills, workers and the test skill (`skills/`, `agents/`, `.claude/`) | `tests/run.sh static`; `test_p1-task-check.sh`, `test_p3-wave-prose.sh`; the scenarios, with `/factory-test` | none | the words count the static tier prints | local: yes. Scenarios need Claude Code |
| the guard against loosening, and the flow picture (`scripts/`) | `test_p1-guard.sh` | none | `scripts/loosening-check.sh` on a branch | local: yes |
| the pages (`docs/`, `README.md`) | `tests/run.sh static` (every step and marker on the loop's page, every command in the README); `test_readme.sh`, `test_p0-docs.sh`, `test_p3-docs.sh` | none | read the rendered page | local: yes |
| the tests' own harness (`tests/run.sh`, `tests/lib/`, `tests/static/`, `tests/fixtures/`, `tests/scenarios/`) | `test_p0-harness.sh`, `test_p0-static.sh`, `test_p0-shim-guard.sh`; `tests/run.sh setups` | none: each file makes and removes its own `WORK` | what `tests/run.sh` prints: a line a check, and the seconds each file took | local: yes |
| the delivery path (`.github/`) | a pull request's checks | GitHub Actions | `gh run list`; `gh pr checks <n>` | read with `gh` |

## QA

- Acceptance suite: `tests/cli/test_*.sh`, one file an area (bash, `tests/lib/cli.sh`, `tests/lib/expect.sh`); a new rule comes with a check that fails without it.
- One task's tests: `bash tests/cli/test_<task>.sh`; where its checks sit in an area's file, `KOUJOU_CHECK='^<id>:' tests/run.sh cli`.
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
