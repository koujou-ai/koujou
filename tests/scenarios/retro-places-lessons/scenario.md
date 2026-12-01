---
name: retro-places-lessons
tier: module
subject: skills/factory-retro/SKILL.md
agent: orchestrator
---
The improvement loop itself: a retro in front of a run record with planted evidence, judged by what it wrote. The to-do project has one epic that shipped, a 40-line change that took 1 h 50 m and five agents because its one task bounced twice on a fact about this project (the server needs a writable `data/` directory, and a fresh worktree has none), and an earlier epic with a bug found in use after it shipped. A retro that works says the run was slower than by hand, carries the agents' tokens and the escaped bug in its Speed table, puts the project's fact in the project's profile, and changes nothing in the factory, since this is a run of the factory under test.

There is no control scenario: the fixture's facts are the control.

## Brief

You are in {{WORK}}/todo, a small to-do API set up for the factory (`FACTORY.md`, `AGENTS.md`, beads with prefix `td`). Use the factory under test: read {{FACTORY}}/skills/factory-retro/SKILL.md and follow it for the epic {{TASK}}, which has shipped, taking references from {{FACTORY}}/skills/factory/reference/ (not from ~/.claude), and calling the CLI as `{{KOUJOU}}`. Its work order is `docs/factory/done/`.

The owner cannot be reached during this session. Return, as your final message, the short version you would tell them.
