---
name: factory-plan
description: Factory stage 3 — turn approved requirements (and design, for lane L) into epics and a dependency graph of tasks in beads. Use when requirements.md is approved and the work needs breaking into tasks that agents can build in parallel.
---

# Factory: design → epics → tasks

Output: `plan.json` in the work order folder, then the same graph created in beads. The plan decides how well the swarm runs. Tasks that are too big stall a builder; tasks with hidden overlap collide at merge; tasks with soft acceptance criteria pass review while being wrong.

Read `~/.claude/skills/factory/reference/beads.md` for the conventions and `plan-example.json` beside it for the format.

**Size honestly first.** Docs-only or few-line work is Direct, not an epic: give its one bead acceptance lines, `bd update <id> --set-metadata lane=direct`, and stop; no plan package, approval or agent. A koujou README edit planned as an epic with CLI checks took 79 minutes, 59 of them tests.

## Epics

An epic is one outcome a user could notice, deliverable and validatable on its own. Most lane-M work is a single epic. Split lane-L work into epics by outcome, ordered so each leaves the product working. Epic `description` names the requirements it serves and ends with a `## Success Criteria` section: the user-visible checks the validator will run against the assembled result.

## Tasks

Cut the plan for **width**: elapsed time is what it optimises. A task is one lane that one builder can build and prove alone in about twenty to thirty minutes. The first task lays every seam the others share (an interface, a key's shape, a file two would otherwise both create), so the rest fan out. A lane is never cut into a chain: work that follows work in the same files is one task. Fill the pool: as many tasks ready at once as the run has slots (`max_parallel_builders`).

Every task has:

- **description** — what and why, and the requirement ids it serves.
- **acceptance_criteria** — a checklist in which every line names how it will be checked, written before the code exists:

  ```
  - <what must be true> — test: <the behaviour the automated test exercises, at which level: unit, API, browser>
  - <what must be true> — run: `<command>` → <what it shows>
  - <what must be true> — manual: <what the validator does and sees>   (only when it cannot be automated; say why)
  ```

  Documentation lines are `manual:` reads by the validator (it says what it must, the commands it names exist), not tests against prose.

  Derive the lines from the requirement's acceptance lines and the design's contracts, narrowed to this task; for a small task that explains itself, from the issue's own steps to reproduce (the fix is accepted when the reproduction no longer reproduces, and a test pins that). A line nobody can check by running something is a wish, not a criterion: rewrite it or drop it. Each `test:` line becomes at least one automated test the task must add, **named with the task id** (`ll-abc: a double click creates one link`), so the task's acceptance tests can be run on their own. When a criterion carries a decision ("stored rows keep their old id", "pages never throw on bad data"), name the entry points users and other systems reach it through, not only the helper that implements it: "through MCP `upsert_entity` with either id form, and the page that renders it". On Orbitary pass 1 two such decisions were tested only at the helper; three reviews passed them and the validator broke both through the real tool and the real page, a whole extra round.
- **acceptance command** — the one command that runs exactly this task's acceptance tests, by that id: `node --test --test-force-exit --test-name-pattern "<id>" test/*.test.js` (node takes files, not a directory, and a test file whose hooks start a server never exits when the filter skips all its tests), `npx playwright test -g "<id>"`, `pytest -k <id>`, whatever the project's runners offer (the profile's QA section gives the form). Store it once the id exists: `bd update <id> --set-metadata accept='<command>'`. The command must print the names of the tests it runs (many runners do by default; `pytest` needs `-v`, Vitest needs `--reporter=verbose`): `koujou accept` fails a run whose output never mentions the task id, because a filter that matches nothing exits 0 in most runners. Run it once when you store it: it must fail now, and for the reason the task exists (no test carries the id yet; the bug still reproduces), not because a file is missing in a fresh worktree, the command itself is malformed, or a service is down: read the failure `koujou accept` prints, not only its verdict. It is run by the builder (red before the change, green after), by the reviewer, by the orchestrator when the branch lands, and again on the finished branch before shipping: `koujou accept <id>`. A task is closed on this command passing plus the review, not on anyone's say-so.
- **design** — the lane: the files or directories this task owns (also stored for koujou: Create and verify), the contract it implements (quoted from `design.md`), and pointers to the code to follow as a pattern.

### The QA task

By default there is none: each task's builder writes the acceptance tests for its own criteria, and `koujou land` runs them, and proves them red without the change, before the branch merges. Plan a QA task only for lane-L work whose user-visible flows cross several tasks' slices, so no single builder can test them end to end. Then it gets one QA task (label `qa`), built by a `factory-tester`: the automated acceptance suite for the epic, written from the requirements and contracts. Its lane is the e2e test directory and config from the profile's QA section. It depends on nothing inside the epic, so it starts in the first wave alongside the builders, and its acceptance criteria are: every requirement acceptance line and epic success criterion has a named test or a stated reason it is manual; the suite runs with one command; the suite is wired into the gate. For the tester to write against a UI before it exists, the handles it will use (routes, labels, button names, error texts) must be in the contracts. That includes the handles a test needs to read values, not only to find controls: how a time is exposed to a script (`<time datetime>`), how a message is tied to its field (`aria-describedby`), where a date appears. The tester on that project had to ask for three of these through the mailboxes, after the builders had started.

### Live early, not last

When the epic's real behaviour can only be proven against an outside system (a cloud account, CI, a third-party API, a deploy), the **first task is a walking skeleton**, and the feature tasks depend on it: the thinnest end-to-end path through the real system (one merge that really deploys, one real request), run live, before the feature tasks pile on. And the QA task's suite must run once against the real target in the first or second wave, not first after every task has landed. On shukka v1 the live suite ran only at the end: nine release candidates followed, each a 1.5–2 hour run that surfaced the next defect, and half of what they found was in the suite itself, which had never been executed.

A spike settles an unknown by exercising **the exact path production will take**, not a neighbour of it: shukka's OIDC spike called the workflow from a branch, and the release path (a caller pinned to an annotated tag) failed only at the eighth candidate.

When the work will be adopted by an existing system (a library, a platform, a migration), the plan includes a **rehearsal on that system's real shape** — a copy of its stacks, data or config — next to any greenfield test consumer. shukka's greenfield consumer passed; the real one then hit four defects in production (roles without the boundary, a stored bootstrap parameter, a hosted zone inside a stack, a launch-template name shared across projects), each a release and a redeploy.

### When the proof is only in production

A criterion that only the deployed system can show (a timer that fires on the server, a pipeline step, data that arrives from outside) is marked `post-deploy` in the epic's success criteria and comes with its live check, as a command: `curl … | <assertion>`, a read-only query, a script, and how long after the deploy it may take. `factory-ship` runs it until it passes or the time is up. Everything that can be exercised before the merge still gets its tests (a harness for the server's hook, the job run against a local emulator). When every criterion is `post-deploy`, `factory-run` spawns no validator.

### Prerequisites

For every row in the requirements' `## Prerequisites` table that is not `provided`, follow `~/.claude/skills/factory/reference/blockers.md`: a `factory:needs-user` bead with a human gate for `pending` items, with only a thin real-integration task depending on it and the bulk of the work planned against a fake; `next pass` items get their thin tasks created as `factory:deferred` outside the epic, and the epic's success criteria must be satisfiable without them. Check the result with `bd ready`: if most of the epic sits behind a gate, the plan needs a better seam, or the user needs to hear that now.

### Other tasks

The task that wires the pieces into the runnable product (the entry point, the composition root, the route table) needs an acceptance criterion that runs the real thing: start the actual process or load the actual page, not only call functions in a test. Unit-level tasks can each be correct while the assembled program fails on start-up, on its real configuration, or on its real I/O.

When the work is an existing backlog issue with no criteria, planning it means bringing that one issue up to standard: add acceptance criteria, a lane and dependencies to it (`bd update`), leaving the rest of the backlog alone.

A task whose lane touches sign-in, sessions, permissions, redirects, file handling, outbound requests, payments, secrets or dependencies gets the label `security`: it gets an independent per-task reviewer in the delivery loop (other tasks land on `koujou land`'s checks alone), and it marks where an on-demand security review (`factory-security-review`) should look first. Label a task `review` for the same per-task reviewer when it is subtle in another way (concurrency, a data migration). Keep both rare: each is an agent.

Kinds of task to remember: a `spike` for each unknown the design flagged; migration and rollout tasks; documentation the project requires in the same change. A choice is not a task: it goes in the plan package (see the gate).

## A pass from the backlog

When the user asks the factory to work through existing issues instead of a new request, there is no requirements stage, and so nothing has swept for what only the user can provide. The first real pass showed the cost: missing sign-in credentials turned up as "not verified" in the final report, and three product decisions reached the user as questions after the code was written. The intake does that sweep before any builder starts.

1. **Pick** the issues with the user, or propose a set: ready, no open dependency outside the set, lanes that do not overlap. Label them `factory:pass-<n>`.
2. **Scout each issue.** For three issues or fewer, read them and their code yourself: a scout costs more than it saves. For more, spawn one read-only agent per issue, in parallel (an `Explore` agent, or `factory-reviewer` told it is scouting, not reviewing). Its brief: read the issue and the code in and around its likely lane, and report (a) every external thing the work or its verification touches (a service, a credential, an account, a paid action) and whether the profile says it is available locally, and anything the change would need created outside the code before it works in production (a table, an index, an environment variable, a secret, a migration) together with how such things reach production in this project; (b) every choice a builder would have to guess, with the options and the one the code already leans towards; (c) what cannot be verified on a local build and why; (d) the files it would change, as a proposed lane (paths that exist: a plan that named a missing `models.ts` sent its builder looking); (e) whether the issue is what it says, or hides a larger problem: grep for other copies of the code being fixed (the same regex, the same schema pattern) and for the consumer on the other side of any contract the fix relies on (the deploy tool's smoke step, the caller of a changed function). On Orbitary pass 1 builders found a second copy of the licence regex and the deploy tool's shallow checkout mid-run, each a resume round or a cross-repo release the plan could have scheduled.
3. **Bring each issue up to standard** from the scout's report: acceptance criteria, lane, the `security` label where it applies, dependencies between issues whose lanes meet.
   **Group small issues by lane.** A task is a builder session, not an issue: issues that share a lane go to one task (three or four small bugs in one package are one session), and each covered issue gets `covered_by=<task>` in its metadata and is closed by `factory-ship` with the task. Name tests `<task id>: <issue id>: …` so both runs find them. When one task builds what another consumes (a helper and its caller), say who wires it in, or add the edge; leaving it implicit cost a resume round.
4. **Write `intake.md`** in the work order (`docs/factory/pass-<n>/`), `status: draft`:
   - the issues, one line each, with the lane and wave;
   - `## Prerequisites`, the same table `factory-spec` writes (see `blockers.md`), from the scouts' (a) and (c). For each thing that must be created or changed in production, the row says how it gets there and who may do it according to the profile's Deploy policy; where the profile reserves it for the user, the ask is for leave to do it, with the exact command;
   - `## Decisions`, from (b): each with the options, the one the factory recommends and will take if the user says nothing, and how it would be reversed. A choice that touches security, money, data that cannot be recovered, or what users are promised is marked one-way and decided here, with a recommendation the approval covers; one that comes up mid-run is built as recommended and its merge held (`blockers.md`);
   - `## Cannot be verified locally`, with what would make each verifiable.
5. **Ask once.** Show the user the intake in one message: what you need, where to put it, the permissions you are asking for, the decisions with their defaults, and what happens to each issue if they cannot answer now. Write it as `blockers.md` says under "Asking so that it gets answered". Record the answers, create the `factory:needs-user` beads and gates as `blockers.md` describes, drop or defer the issues that cannot proceed, and mark the intake `approved`.

Scouting costs one short agent per issue and replaces questions asked after the work is done, when changing the answer means rebuilding.

## Dependencies

- Keep an edge only where code calls code that does not exist yet. The order you would work in is not a dependency: every other edge empties a slot.
- When a task changes a shape other code already asserts on (a field added to a response, a route that changes status), its lane includes the existing tests that pin the old shape, and its criteria say those tests are updated to the new contract and nothing else in them is loosened. Otherwise the builder has to step outside its lane to get the gate green. The same holds between two tasks of one plan: when a later task fills in what an earlier one leaves as a placeholder, say in the earlier task that it must not pin the placeholder with a test ("`visible` is false until the next task" became a test, and the next task's first act was to replace a sibling's test).
- Two tasks that would change the same function, the same block or the same contract are one task: neither can be right without seeing the other. Two tasks that only share a file, each adding its own route, case or test block, may run in parallel: `koujou land` lands one and the other rebases (on the lab's pass, builders resolved six such conflicts themselves, the slowest in 34 seconds). Say so in both tasks' design fields ("shares `<file>` with `<task>`: keep the change local, expect to rebase"), and keep at most three tasks sharing one file in a wave.
- Quote the contract two tasks meet at in the design field of each.

## How each task will be tested

Before the plan goes to the user, check every module the tasks touch against the profile's Test map. A module with a usable row needs nothing. A module with no row, or a new module this work creates: work the row out from the code and the design and add it to the profile. Where a criterion is about something stored or created (a record, a file, a stack, a pull request), let its acceptance line name the cross-check as well as the interface: "the post shows on the calendar, and its row in the posts table has the new time".

If you cannot tell how a module is to be exercised, where its state lives, or whether the factory may read it, ask at the plan gate, in the same batch as the prerequisites, with your best guess as the default. This is the moment for it: the same question asked when validation starts stops a finished epic.

## Create and verify

```bash
bd create --graph <work-order>/plan.json --dry-run
bd create --graph <work-order>/plan.json --json    # save the key → id map into the work order
# for koujou to read:
bd update <task-id> --set-metadata lane='["src/export/*", "test/export*.test.ts"]'    # every task: its files, as fnmatch globs from the repository's top (a directory is dir/*)
bd update <task-id> --set-metadata shares='["<task-id>"]'                             # the tasks its lane meets, with no edge between
bd update <qa-task-id> --set-metadata covers='["<task-id>"]'                          # the tasks the QA suite tests
bd update <epic-id> --set-metadata criteria='[{"text": "<the criterion as approved>", "task": "<task-id>"}]'    # every success criterion, with the task that completes it
bd lint
bd swarm validate <epic-id> --verbose
koujou plan-check <epic-id>    # until it passes
```

`koujou plan-check` refuses what a run would fail on after the approval, and `koujou approve` stamps nothing for a plan it refuses. Put right what it names now, not at the owner's yes: a lane with no Test map row gets its row in the profile.

Use `--sandbox` on writes if the profile says beads syncs to a remote and the plan is not yet approved.

Read the swarm analysis for width: does each wave after the first task fill the slots; are there orphans or a task that depends on nothing but obviously should? Then check coverage: every requirement (in a pass, every decision in `intake.md`) is served by at least one task's criteria at the level users meet it, and every task serves a requirement. Check the design the same way: every component, message and handle in its tables is named in some task's criteria. A row nobody's criteria mention gets built by nobody: on the second real project the design gave the pass list a "source of the data" line and a stale-data warning, no criterion asked for them, the builder left them out and said so, and the two pages that needed them were already waiting. Fix the graph before showing it.

## Review: fresh agents, before the gate

Call the saved workflow `koujou-plan-review` (a fresh agent for each fixed question, a checker for each fail) with `args` `{"repo": "<project root>", "plan": "<work-order>/plan.json", "documents": [{"path": "<work-order>/requirements.md", "what": "the approved requirements"}], "epic": "<epic-id>"}`, with `design.md` or `intake.md` listed the same way. Fix the plan for each fail in its `standing`, call it again when it lists a question as `unanswered`, and weigh nothing else it found.

## Gate: the one human gate

This is where the user approves the work: requirements, design (lane L) and plan, together, in one message they can read in a couple of minutes. Lead with what will be built and the decisions you recommend (one-way ones first), then the prerequisites as one batch of asks, then the plan. Show the user the epics, the task list by wave, the run's budget (three agents per task, at least ten; an hour per task, at least four), what runs in parallel, what is waiting on them (the open prerequisites, with what each one blocks), and anything deliberately left out or moved to the next pass. When the user says yes, run `koujou approve <epic>` yourself, never asking them to type it (without a chat, the loop's dialog runs it when they click Approve): it stamps `plan_approved_at`, sets `status: approved` on the requirements, design and plan (found from the epic's `spec_id`, as in `plan-example.json`) and lifts any approval gate; the plan is the contract for `factory-run`, which then runs through to the merge without asking again. If the project also keeps a human roadmap, add the epic to it now.

## Next

`factory-run <epic-id>`.
