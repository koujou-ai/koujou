# Factory profile

<!-- The contract between this project and the software factory. Every factory stage reads it first.
     Keep it factual and short. Where a rule already lives in CLAUDE.md / AGENTS.md, point to it; don't copy it. -->

## Project

<One paragraph: what the product is, who uses it, the stack, where the code lives if not the repo root. If the tracking and the code are separate repositories, say which is which, and which one the commands, branches and worktrees below belong to.>

## Commands

Run from `<dir>` unless noted. "Gate" is the full set, run once per epic on the assembled branch; "Fast gate" what a task landing, and a Markdown-only change, runs instead. A repo with several packages has one gate row per package, and a task runs the gates of the packages it touches.

| Purpose | Command |
|---|---|
| Install | `<...>` |
| Local services | `<... or none>` |
| Gate | `<lint && typecheck && test && build>` |
| Task check | `<optional: what a builder runs in place of the gate: the tests its change can break, safe to run beside another builder's>` |
| Fast gate | `<optional: the checks a Markdown-only change can break (links, docs lint), seconds; CI runs the rest>` |
| Run locally | `<...>` → `<url>` |
| Worktree setup | `<what a fresh worktree needs before the gate can run: install, env files to copy, and what must differ per worktree so parallel runs do not collide: port, database name or table prefix>` |
| CI build environment | `<where the deployed build is made and what it can reach at build time: e.g. "GitHub runner, no cloud credentials, no database; env: NODE_ENV=production, X=…">` |
| Deploy | `<... or "merge PR to main">` |
| Watch a deploy | `<how to see that the deploy a merge triggered has finished and whether it succeeded>` |
| Post-deploy smoke | `<...>` |

- Gate files: `<path or glob, from the repository's top>`, `<...>`   <!-- what defines the gate (its scripts, configuration, CI workflow): only a task whose lane names one may change it -->

Known gaps in the gate: <areas with no tests, flaky tests, things only checkable by hand>.

## Baseline

<Date, commit, and the result of each gate command on a clean, up-to-date base branch, run twice. Anything red or flaky here is fixed or explicitly accepted before the delivery loop runs, because the loop blames every later failure on the task in flight.>

## Git policy

- Base branch: `<main>`
- Epic branch: `factory/<epic-id>`; task branches: `factory-task/<task-id>`
- Commits: <style, e.g. conventional commits ending with the bead id>. Factory builders commit on their own task branch; say so here explicitly if CLAUDE.md / AGENTS.md carries a general "do not commit unless asked" rule (the block `bd init` generates does), so builders are not caught between the two.
- Push: <never (no remote) | epic branch when shipping | epic branch after each landing>. Task branches are never pushed.
- Integration: <pull request to base, opened by the factory | local merge into base | hand over the branch>
- Merge: <factory, as soon as the pull request is mergeable (default) | factory, after the user approves each time | user>; method: <merge | squash | rebase>
- Required human review on pull requests: <none | who>. The factory never approves its own pull request or bypasses branch protection.

## Deploy policy

- Environments: <local, staging, prod — with URLs>
- Who triggers each: <e.g. "local: factory. prod: user only, by merging the PR">
- Validation target for the delivery loop: local <how: production build on a free port, with local services; and what that local run reads and writes: a local database, or production read-only>. This is the default for every project: it needs no cloud account and cannot hurt anyone.
- Deployed validation (optional, run by `factory-ship` after the merge): <none | URL of a test environment, the test accounts to use, and whether the acceptance suite can point at it (e.g. `BASE_URL=... npx playwright test`)>. Against production: smoke and read-only checks only, unless stated otherwise here.
- Production changes the deploy does not make (infrastructure, migrations, secrets): <how they are made (the command, from where) and who may: "user only", or "the factory, after showing the diff, one stack at a time". A one-off yes from the user does not change this line; only the user does.>
- Rollback: <the procedure, or "none exists" — say so plainly, the orchestrator treats deploys with no rollback as needing the user every time>
- Missing environments: <e.g. "no staging: the only target beyond local is production">

## Validation

How to exercise the product as a user: <URL, how to sign in with a test account, seed data, CLI entry points, Playwright availability>.
Never use: <real customer accounts, billable actions, production data>.

## Test map

How each part of the product is tested, and where to look behind it. `factory-setup` fills this from the code, the tests, CI, the infrastructure definitions and the access this machine already has. A row it had to guess goes under Open questions and is asked once; a stage that touches a module with no row adds one, or asks before it starts.

| Module | Exercise it through | Its state lives in | Cross-check, read-only | Access |
|---|---|---|---|---|
| `<name, and its paths>` | `<web UI at /…, API route, CLI command, queue or job>` | `<table, bucket, file, third-party account; "none" if it keeps nothing>` | `<the command or query that reads it back, locally and where deployed>` | `<local: yes. deployed: profile or account name, read-only \| none: interface only>` |

Beyond the product's own modules, give a row to what a change can break outside the code: infrastructure (`<aws cloudformation describe-stacks …, gcloud …, terraform plan>`) and the delivery path (`<gh run list, gh pr checks>`). Cross-checks only read. Anything that writes, bills or touches production data is listed under Validation's "Never use".

## QA

- Acceptance suite: `<directory, runner, the one command that runs it, and whether the gate includes it>`
- One task's tests: `<how to run only the tests named with a task id, per runner, e.g. node --test --test-force-exit --test-name-pattern "<id>" test/*.test.js; cd e2e && npx playwright test -g "<id>">`
- Browser testing: <Playwright available? how it is installed here; base URL and port the suite expects; how the suite starts the product>
- Test accounts and seed data: <how to get a signed-in session without real credentials; where test secrets live, by variable name>
- Evidence: `<work order>/evidence/`

## Security review

- Lenses: `access`, `input`, `exposure` <all three by default; `off` only if there is nothing to protect>
- Extra lenses for this project: <e.g. payments, tenant isolation, a compliance rule — with what to look for>
- Trust boundaries worth knowing: <who is anonymous, what each role may do, what is public by design>
- Out of bounds: <environments and accounts security agents must never touch; they attack the local instance only>

## Prerequisites and secrets

- Where secrets go: <git-ignored env file / secret manager>. Never in beads, commits, logs or briefs.
- Already available: <variable names and what they unlock>
- Sandbox vs. real: <which external services have a sandbox or fake the factory should use>

## Docs map

| Artifact | Location |
|---|---|
| Work orders | `docs/factory/<slug>/` |
| Requirements | `<work order>/requirements.md` |
| Design | `<work order>/design.md` |
| Decision log | `<path or none>` |
| Pitfalls / lessons | `<path or none>` |
| Human roadmap (if kept alongside beads) | `<path or none>` |

## Beads

- Prefix: `<xx>`; sync: <local only | pushes to remote — use `--sandbox` for trials>
- Tracker: `<leave out when beads is in this repository | the directory holding .beads, absolute or relative to this repository's main checkout>`   <!-- for code kept apart from the tracker; koujou exports it as BEADS_DIR, and bd run by hand from here needs BEADS_DIR set to it -->
- Project conventions that differ from the factory defaults: <...>

## Limits

- `max_fix_attempts`: 3   <!-- review bounces per task before it is marked stuck -->
- `max_fix_depth`: 3   <!-- how deep a chain of bugs may go (a fix that uncovers a bug whose fix uncovers another) before the top one is marked stuck -->
- `max_agent_runs`: <number, or leave out for the default: three per planned task, at least ten>   <!-- the run's agent budget; every `koujou spawned` checks it and exits 3 when over, and the orchestrator asks the user before spawning more -->
- `time_budget_hours`: <number, or leave out for the default: one per planned task, at least four>   <!-- working time, less time waiting on the user; checked with the agent budget -->
- `max_rebases`: 3   <!-- times `koujou land` may return one branch for a conflict before it is marked stuck -->
- `max_parallel_builders`: 3   <!-- worktrees building at once -->
- Worktree root: `../.factory-worktrees/<repo-name>`   <!-- outside the repo so project tooling does not scan it -->

## Lessons

<!-- One line each, dated, with the bead id that taught it. Written by factory-retro; read by every worker before starting. -->

## Open questions

<What adoption could not determine and the user needs to confirm: inferred push and merge policy, who reviews, Test map rows that were guessed or have no way to read their state, anything guessed. Empty once the profile is approved.>

## Project rules

Read before touching code: <CLAUDE.md, AGENTS.md, specific skills>. Hard rules worth repeating here: <...>.
