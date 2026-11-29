---
status: approved
---
# Plan: README, how to run the factory without a chat (kj-07q)

Requirements: `requirements.md` (R1-R3, decisions D1-D2). No design document: lane S, documentation only.

## Tasks

| Wave | Task | Lane | Serves |
|---|---|---|---|
| 1 | kj-07q.1 README section on running without a chat, and the stale merge wording | `README.md`, `CHANGELOG.md`, new checks in `tests/cli/test_koujou.sh` | R1, R2, R3 |

One builder. Acceptance command: `env KOUJOU_CHECK=kj-07q.1 bash tests/cli/test_koujou.sh` (checks named with the task id; red today because no check carries the id).

## Checks

- The orchestrator runs `koujou accept kj-07q.1`, `koujou accept --red`, the gate (`tests/run.sh`) and reads the diff.
- One independent review of the branch.
- Validation, as the profile says for documentation: the rendered Markdown is read on the branch and every command it names is checked against `bin/koujou`.
- No demo: this changes nothing the factory does (AGENTS.md, "Test before pushing").

## Budget

10 agents (the minimum), 4 hours; expected use: 3 agents (builder, reviewer, validator).

## Waiting on you

Only the approval: `koujou approve kj-07q`.

## Left out

The opening paragraph's "You approve at the gates" and the diagram's alt text (see Non-goals).
