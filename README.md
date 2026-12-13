# Koujou 工場

**A software factory for Claude Code. Hand it an idea; a swarm of agents takes it to shipped, tested, validated software.**

**Platforms:** macOS, Linux

[![License](https://img.shields.io/github/license/koujou-ai/koujou)](LICENSE)
[![Stars](https://img.shields.io/github/stars/koujou-ai/koujou?style=flat)](https://github.com/koujou-ai/koujou/stargazers)
[![Last commit](https://img.shields.io/github/last-commit/koujou-ai/koujou)](https://github.com/koujou-ai/koujou/commits/main)
[![Built for Claude Code](https://img.shields.io/badge/built%20for-Claude%20Code-D97757)](https://claude.com/claude-code)
[![Tasks by beads](https://img.shields.io/badge/tasks%20by-beads-4B32C3)](https://github.com/gastownhall/beads)
[![QA with Playwright](https://img.shields.io/badge/QA%20with-Playwright-2EAD33)](https://playwright.dev)
[![PRs welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)](https://github.com/koujou-ai/koujou/pulls)

*Koujou* (工場, kōjō) is Japanese for "factory". It turns a raw request into requirements, a design and a dependency graph of tasks, then runs an orchestrated swarm of builder, reviewer and QA agents in parallel git worktrees until the work is validated. You approve at the gates; the factory does the rest, and improves itself after every run.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/flow-dark.svg">
  <img alt="Koujou pipeline: plan with your approval at each step, then a delivery loop of build, review, merge queue, validate and triage, shipped by pull request and followed by a retro" src="docs/flow-light.svg">
</picture>

## ⚡ Quick Start

```bash
# Install koujou (system-wide; also installs beads if you don't have it)
curl -fsSL https://raw.githubusercontent.com/koujou-ai/koujou/main/install.sh | bash

# Wire up YOUR project
cd your-project
koujou init
```

Restart Claude Code, open it in your project, and run:

```text
/factory-setup
```

Then give it work:

```text
/factory add CSV export to the posts page
```

**Note:** Koujou is installed once and used everywhere. You don't clone this repository into your project.

`koujou init` is instant. Beads makes one commit for its own files when it is first set up; everything koujou adds is left uncommitted for you to review. It creates `.beads/` (the task database), `FACTORY.md` (the project profile), a factory block in `AGENTS.md` (how work gets done, plus the living system design), and makes `CLAUDE.md` import `AGENTS.md`. `/factory-setup` then reads your code, proves your test gate, and fills those files in.

## 🤖 Installing with an agent

Give your agent this repository and it can do the whole thing. The steps it should run:

```bash
curl -fsSL https://raw.githubusercontent.com/koujou-ai/koujou/main/install.sh | bash
```

```bash
cd /path/to/your/project
koujou init
koujou doctor
```

Then restart Claude Code so the new skills and agent types load, and run `/factory-setup` in the project. Agents: don't commit the files `koujou init` creates unless asked; report which files changed.

Already installed? Update instead:

```bash
koujou update
```

## 🛠 Features

* **Idea to shipped:** requirements, system design, epics and tasks, build, review, QA, deploy, validation, bug triage.
* **One human gate, then shipped:** spec, design and plan run back to back and you approve them together, once. Then the factory builds, validates, opens the pull request and merges it as soon as it is mergeable, without asking again. Small work an existing pattern settles needs no gate at all.
* **A live board instead of "where are we?":** [koujou-ui](https://github.com/koujou-ai/koujou-ui) (`koujou board install`) is an always-running kanban of every project, from backlog to deployed, with live agents and anything waiting on you; runs start it and give you the link, never end a turn without something set to wake them, and send a push notification when they need you or finish.
* **Direct lane for live work:** deploys, migrations, recoveries and few-line fixes are done by the session itself, end to end, with no factory stages, because an agent would mostly wait on the live system.
* **Wide, inside a budget:** the plan is cut for width: a task is one lane that one builder builds and proves alone, and as many builders as the profile allows (three by default) work side by side, each in its own git worktree. Every run gets a budget of agents and working time (by default three agents and an hour per task); `koujou spawned` checks it on every agent and stops the run to ask you before going over. The factory has to beat you working by hand with one agent, and every retro says whether it did.
* **The plan is checked by code:** before you are asked to approve, `koujou plan-check` refuses a plan a run would later fail on (an acceptance command that does not run, a task with no lane, two lanes on one file, a criterion nobody owns, an input nobody settled), and fresh agents read it against five fixed questions.
* **The build wave is a workflow:** a Claude Code workflow keeps the builders at work, and its agents only build. `koujou wave` picks each task, claims it and makes its worktree; the builder hands it in to code, which lands and closes it. A freed slot takes the next ready task at once, and a wave that died is started again with the same command.
* **Landing by code:** each builder takes its task to a branch that is ready to land, and `koujou land` rebases it, runs its checks again and merges it, with no model in between; branches land one at a time, the others rebase onto the result, and the agent that wrote a change resolves its own conflicts.
* **Security team, on demand:** `/factory-security-review` sends several agents to read a branch or pull request, each through one lens: access, untrusted input, data exposure, each time-boxed. It is not part of the delivery loop (it made runs several times slower); findings come back as beads and you decide what to fix now. Security closes holes without changing what your product does: a fix that would remove or restrict a feature is allowed only for serious harm (data, accounts, money, trust), and then you decide.
* **A check runs once:** `koujou gate` runs one full suite at a time on the machine and remembers a pass for the tree it ran on, so the final check and `koujou ship` do not gate the same tree twice, and a Markdown-only commit after a gated tree runs the Fast gate. A builder runs the profile's Task check, the tests its own change can break, and the full gate runs once, on the assembled branch.
* **Acceptance tests close tasks:** every task's criteria name their checks before any code exists, and its tests carry the task id, so `koujou accept <task>` proves it done, in the builder's hands, at landing and again before shipping.
* **Nobody grades their own work:** `koujou land` runs every task's acceptance tests again, proves them red without the change and runs the fast gate before the branch merges; the orchestrator, which built none of it, then uses the assembled product once against the criteria you approved, and tasks labelled `security` or `review` get their own reviewer too.
* **Time-boxed agents:** every agent's brief carries a time limit (a reviewer 30 minutes, a builder or the validator 60). Past it, a reviewer reports what it verified and marks the rest unverified; a worker that has gone quiet, builder, reviewer or validator, is noticed at the next landing and replaced, instead of being waited on for hours.
* **QA department:** builders write each task's acceptance tests (a separate test engineer only for large work whose flows cross tasks); each builder uses its own slice in the running product, and one final check uses the whole of it (a validator in a real browser when there is a UI), then reads back what it stored (the database, your cloud account, GitHub) wherever it has read access, and saves evidence. Everything is validated on a local build, so you need no cloud account; a deployed test environment is optional.
* **Works out how to test your project:** setup reads the code, the tests and the infrastructure and writes a test map: how each module is exercised, where its state lives and how to read that back. You are asked only about what it could not infer, before work starts. Ask it to check one module on its own (`/factory test the billing module`) and it does.
* **Ships by pull request:** the factory pushes the branch, opens the PR, waits for CI, merges it as soon as it is mergeable, then checks the deploy and closes the issues. Production changes a normal deploy doesn't make (a new table, a migration) follow a fixed routine: diff first, apply only the expected change, verify, and check after the deploy that the shipped code is really using it.
* **Knows where the time went:** every task's build, review and queue time is recorded in beads; `koujou times` adds it up, with time spent waiting on you counted apart from work.
* **You are asked once:** API keys, access and decisions are requested up front, in one batch, including when the work comes from your existing backlog. What you can't provide is built against a fake and listed under "Waiting on you". Permission counts too: "may the factory create this table, or will you?" is asked at the start, not when the branch is finished.
* **Asks you can answer in a line:** anything that would block the merge reaches you while work continues, not in the final report. Wording and similar asks arrive as a draft to approve, and security findings are told in plain steps: who does what, and what you would lose.
* **Loops stop on evidence, not on a count:** validation and fixing go round as long as bugs are closing. A bug that hides a deeper bug waits while the deeper one is fixed first, then comes back to the top. A task the factory cannot finish (a fix that fails twice, a chain of bugs that keeps getting deeper, a branch returned three times) goes to a panel: three agents, blind to each other, vote to retry it or set it aside, code applies the vote, and you are told, not asked. The loop stops and comes to you for two rounds with no fewer bugs open, or the run's agent budget.
* **Living system design:** `AGENTS.md` holds an as-built description of your system, rewritten whenever an epic ships.
* **Self-improving:** every epic ends with a retro that edits the factory's own skills and worker instructions, logged in [`CHANGELOG.md`](CHANGELOG.md).
* **Fits your project:** `FACTORY.md` holds your commands, git and deploy policy; the skills stay generic. Two optional entries in its Commands make runs faster and safer: a `Task check` row (what a builder runs in place of the gate: the tests one task's change can break, safe beside another builder's) and a `- Gate files:` line (the files that define the gate, each in backticks: only a task whose lane names one may change it). `koujou doctor` prints a `note` for a profile without either, with what that costs.

## 📖 Commands

In your terminal:

| Command | Action |
| --- | --- |
| `koujou init` | Wire the current project: beads, `FACTORY.md`, `AGENTS.md`, `CLAUDE.md`, and a permissions allow-list in `.claude/settings.json` (merged into yours) for runs with nobody to answer prompts. |
| `koujou allowlist check` | Exit 0 when the project's settings parse and have an allow-list, 1 with the reason (headless runs ignore bad settings silently). |
| `koujou doctor` | Check the installation and the current project. Says what an older `FACTORY.md` lacks, and prints a `note` (never a failure) for a profile that names no Task check ("each builder runs the full gate, one at a time") or lists no Gate files ("a task can change what the gate runs outside its lane and still land"), with the line to add. |
| `koujou accept <task-id>` | Run a task's acceptance tests (or `--parent <epic-id>` for all of an epic's: it runs only the commands the tip's tree has no passing record for, and `--fresh` runs them all). |
| `koujou accept --red <task> --base <ref>` | Prove the task's tests fail without its change (code taken back, tests kept). Replaces the per-task reviewer's hollow-test check. |
| `koujou land [-C <epic worktree>] [--fresh] <task-id>...` | Land finished task branches on the epic branch: each is rebased, its acceptance tests, the `--red` check and the Fast gate run on the result (a check on record as passing on that tree is not run again, unless `--fresh`), and it is merged and stamped; siblings still building are told. A branch that fails is returned to its builder, unmerged (exit 1), counted in `fix_attempts` or, for a conflict, `rebases`. So is a branch that changes a file in another task's lane (unless one lists the other under `shares`), another task's test or a gate file outside its own lane, or tests alone (unless it is a `qa` task or a bug stacked on another). The Fast gate and the limits are read from the epic branch's `FACTORY.md`, never from the task's. |
| `koujou times <epic-id>` | Time per task (build, review, queue), bounces, rebases, agents used and the tokens they reported, and, once the epic has shipped, the bugs found in it since (`escaped since shipping`). |
| `koujou gate [--fast] [--who <name>] [--yield] [--fresh]` | Run the profile's gate (with `--fast`, its Fast gate) in this worktree, show its output and exit with its status, and log the run on its epic or pass (`check_log`: the kind, the tree it ran on, how long, and who ran it, from `--who`, else `KOUJOU_ROLE`, else `session`). One gate runs at a time on the machine: a second waits its turn and says who holds the lock. `--yield` (or `KOUJOU_ROLE=retro`) gives way to any gate that waits and starts again after it. A gate that passed is not run again on the same tree for 24 hours, and after Markdown-only commits the Fast gate runs in its place; `--fresh` runs it whatever the record holds. A builder's run (`KOUJOU_ROLE=builder`) runs the profile's `Task check` row instead, where it has one. A gate still running after 60 minutes (or the profile's `gate_timeout_minutes`) is killed. |
| `koujou close <task>... [--reason <text>] [--awaiting-merge]` | Close each task as the build step says (or label it `factory:awaiting-merge`), remove its worktree and branch once the branch is on the epic branch, and stamp `ready_at` on each task the close has just made ready. |
| `koujou defer <epic> \| --label factory:pass-<n>` | When nothing else of the epic is left to build, move out, as `factory:deferred`, each unbuilt task that waits only behind an open gate or a `factory:needs-user` bead; the gate stays, and the ids go on the run's `deferred`. |
| `koujou wave args <epic> [--slots N]` \| `take <epic> --wave <id> [--slot <n>]` \| `report <task> --status done\|blocked` \| `report <task> --verdict pass\|fail` | The build wave by code, for a workflow whose agents only build; each prints one JSON object. `args` starts a wave: a new id and the slots (the profile's `max_parallel_builders`, or fewer with `--slots`). `take` claims a ready task whose lane meets no lane in flight, never more than the slots, and makes its worktree and branch; or answers `wait`, `done` or `stop`. A task whose builder went with an older wave is given again, its branch as it stood. `report` runs `koujou land` and `koujou close` on a task its builder calls done, and answers `landed`, `returned` (the third time `stuck`, with the label `factory:stuck`), `hold` for a task that gets a reviewer (it lands on `--verdict pass`), or `blocked` (the claim is released and the run's `asks` gets an entry). |
| `koujou panel open <task> --question <text>` \| `vote <id> --seat <n> --choice <c> --reason <text>` \| `tally <id>` | Consensus on a `factory:stuck` task: three seats, blind to each other, each vote `retry` or `set-aside`; `tally` applies the choice two of them share (else `set-aside`) and records it on the run's `asks`. You are told, not asked. |
| `koujou ready <epic-id>` | The tasks of a run that can start now. Like `bd ready`, but a task that has landed and stays open until you merge counts as done, so the next wave shows up. Also lists what is in flight and for how long, and flags a worker that has been quiet far longer than any build so far. |
| `koujou board start\|install\|tui` | The live board of every project (a kanban by beads status, a dependency tree and a what's-next queue), from the separate package [koujou-ui](https://github.com/koujou-ai/koujou-ui). `install` keeps it always running; `koujou init` puts each project on it. |
| `koujou status [<epic-id>]` | One screen: runs in progress, tasks, budget, live agents and any past their time box, what waits on you, what is stuck, leftover processes in task worktrees. |
| `koujou tidy [--repo <code repo>] [--base <branch>]` | Beads that look stale, each with why and the exact `bd` command that would fix it; it changes nothing. Finds an open bead whose id is in a commit on the base branch (shown), an epic whose children are all closed, a claim with no lease and no live agent (and for how long), a `factory:awaiting-merge` set whose pull request merged (when `gh` works), and an issue `covered_by` a closed task. `--repo` reads the commits of a code repository apart from the tracker. |
| `koujou reported <id> --role <role> [--tokens <n>]` | That agent has reported; it is no longer live (`--all` for every agent on the issue), and `--tokens` records what its result said it used. `koujou spawned <id> --role <role> --resumed` marks a continued agent live again without counting it. |
| `koujou budget <epic-id>` | The run's agents and working hours against its budget; exits 1 when over. |
| `koujou spawned <id>... [--role <role>]` | Count one agent run against a task, or against the epic for agents no single task owns (scouts, the validator), so `koujou times` and the run's budget see every agent; checks the budget and exits 3 when the run is over it. |
| `koujou converge <epic-id>` | After a validation round: may the fix loop go on? Says continue, which bug is stuck, or stop, from the run's record. |
| `koujou next <epic-id>` | What an epic (or `--label factory:pass-<n>`) needs next, from beads and git: a Direct change (metadata `lane=direct`: no approval, no agents), approval, a build wave, the final check, a fix round, ship, retro, done, blocked behind a gate, or parked by the loop. `--queue` lists every approved or Direct epic in priority order; `--json` for the loop. |
| `koujou clean <epic-id>` | Remove the run's scratch folders under the worktree root (`_scratch/<id>` for the epic and each task), and nothing else; `--dry-run` lists them. |
| `koujou wait <epic-id> start\|end` | Mark when a run stops to wait for you and when it resumes, so `koujou times` reports waiting apart from work. |
| `koujou loop start --epic <id>\|--queue [--bypass]` / `status` / `stop` / `log` / `resume <epic>` | Run the factory without a chat: one headless `/factory-run` pass at a time, each ending with a marker the loop acts on (continue, wait on CI or a time, park on approval, a blocker or STOP, done). A parked epic is waited on and goes on once answered (`resume` lifts a STOP); the park is kept in beads (label `factory:parked`), so `koujou next` and the board see it; a day is capped at 40 passes and 80 agents, and at a dollar amount when you set one (`KOUJOU_LOOP_DAILY_USD`, or `{"daily_usd": 25}` in `~/.koujou/config.json`); survives sleep, rate limits and a dead pass; a project has one loop. Passes run with `dontAsk` and the project's allow-list; `--bypass` (or `{"permissions": "bypass"}` in `~/.koujou/config.json`) runs them with `--dangerously-skip-permissions` instead, for an owner who chooses that. |
| `koujou ask [<epic>]` | Ask again about a parked epic: a macOS dialog whose Approve, Done or Release button runs the answer (the loop shows it when an epic parks), or the command to type. An answer whose command fails, such as an approval `koujou plan-check` refuses, reaches you as a notification with the command's last lines. |
| `koujou awake start\|stop\|status` | Keep the machine from sleeping while a run lasts (`caffeinate` on macOS, `systemd-inhibit` on Linux). The delivery loop starts it for you. |
| `koujou direct start "<title>"` / `done <id> [--pr <url>]` | A bead for work done directly in the session, without factory stages: opened and claimed before the work, so the board shows it, with a branch `direct/<id>` when started on the base branch; closed with the pull request and the time. |
| `koujou ship [--branch <b>] [--title <t>] [--body-file <f>] [--bead <id>] [--deploy] [--verify '<cmd>']... [--verify-for <min>] [--no-gate] [--dry-run]` | Ship a branch in one step: a small Direct change, or an epic or pass branch (`factory/<id>`, from its worktree or with `--branch`). Runs the gate from `FACTORY.md` where the branch is checked out, through `koujou gate`, whose own lines it shows: not again on a tree it already passed on, and its `Fast gate` row when the diff against the base is Markdown only, a rename counted as the file it takes away (a red gate, or one that rewrites tracked files, stops it), pushes, opens the pull request (with `--body-file`), waits for its checks, merges by the method in `FACTORY.md` only at the commit they passed on, deletes the remote branch, then watches the deploy run the merge started when the profile's deploy is a CI run on the base (or names, or runs with `--deploy`, its deploy command), and re-runs each `--verify` check until it passes or `--verify-for` minutes (default 30) run out: a check that never passes fails the ship. Stops at the pull request where the profile says the user merges, while a required review it names is not approved, or behind an open one-way hold, and records on the run what it waits for; run again, it uses the pull request already open. |
| `koujou stamp <id> <key>...` | Set each metadata key (`built_at`, `merged_at`…) to the current UTC time: how a headless pass, which may not use `$(…)`, records when things happened. |
| `koujou plan-check <epic>` | Check a plan by code before it is approved, and refuse it (exit 1, one line a reason) for what a run would later fail on: a task whose acceptance command does not run (it is run here: it must end well, or fail only because no test carries the task's id yet) or that has no lane (`lane`, path globs); two lanes that can match the same file, unless one task depends on the other or lists it under `shares`; a criterion of the epic (`criteria`) that names no task; a `qa` task that does not say what it `covers`; a lane with no row in the profile's Test map; a prerequisite that is not provided, behind a `factory:needs-user` gate or marked for the next pass. Warns when the profile has no Task check. `koujou approve` runs it first and stamps nothing for a plan it refuses; `--label factory:pass-<n>` checks a pass. |
| `koujou approve <epic> [--note <text>]` | Approve a plan without a chat: stamps `plan_approved_at` on the epic, sets `status: approved` on its requirements, design and plan (found from the epic's `spec_id`), and resolves an approval gate on it. |
| `koujou supply <bead> [--note "<where>"]` | You have put a `factory:needs-user` input where the bead says: resolves its gate and closes it, so the work behind it goes on. Never pass the secret itself; a note that looks like one is refused. |
| `koujou release <bead>` | Let a held one-way change merge: resolves the `factory:one-way` bead's gate and closes it. Until then `koujou ship` opens the epic's pull request but does not merge it. |
| `koujou notify "<title>" "<message>"` | Tell you something: a macOS notification where one is available, and always a line in `~/.koujou/notifications.log`. Never fails the caller. |
| `koujou demo <dir> [<prefix>]` | Seed a throwaway beads project (two epics, a live agent, blocked tasks, an ask, closed work) for validating or photographing anything that reads beads. It is put on no board. |
| `koujou update [--force]` | Pull the latest koujou and relink. Refuses while any project has an epic in progress (live agents or a running loop), so an epic finishes on the factory it started on. |
| `koujou uninstall` | Remove the links. Beads and your projects are untouched. |

In Claude Code:

| Command | Action |
| --- | --- |
| `/factory-setup` | Onboard a project, existing or empty. Run once. It follows `factory-adopt` for a codebase and `factory-new` for an empty directory; you don't call those yourself. |
| `/factory <request>` | Size the work and run the pipeline. |
| `/factory-spec` | Raw request → testable requirements. |
| `/factory-design` | Requirements → system design. |
| `/factory-plan` | Design → epics and a task graph in beads. |
| `/factory-run <epic-id>` | The delivery loop: build, review, merge queue, validate, triage. |
| `/factory-security-review <branch or PR>` | On demand: security agents read the change through three lenses; findings become beads. |
| `/factory-ship` | Pull request, CI, merge once it is mergeable, deploy check, close the issues. |
| `/factory-retro` | Learn from the run and improve the factory. |

## 🔄 How a run goes

**1. You describe what you want.** The factory writes requirements with acceptance criteria and lists everything it needs from you.

```text
/factory let users export their posts as CSV
```

**2. You approve the requirements, the design (for bigger work) and the plan.** The plan is a graph of tasks in beads, each with the files it may change (its lane). Before you are asked, `koujou plan-check` has passed it and fresh agents have read it; `koujou approve` runs the check again and stamps nothing for a plan it refuses.

```bash
bd swarm validate <epic-id>
```

```text
Wave 1: 3 issues   ← built in parallel
Wave 2: 1 issues
Max parallelism: 3
```

**3. The builders build.** The build wave is a Claude Code workflow, `koujou-wave`, that the session starts with what `koujou wave args <epic>` prints (a headless pass does the same). Each of its slots, three at most by default, is a builder that asks `koujou wave take` for a ready task and its worktree, builds it with its acceptance tests (a separate QA tester only for large work), and hands it in with `koujou wave report`; `koujou land` then rebases the branch, runs its acceptance tests, the red check and the fast gate again, and merges it or returns it to its builder, and the slot asks for the next task. Branches land one at a time, and the rest rebase. Watch a wave with `/workflows` in the session that hosts it, or from any terminal with `koujou ready <epic>` and `koujou status`. There is no security stage in the loop: run `/factory-security-review` on the branch or the pull request when you want one.

**4. The final check.** The acceptance suite runs and the real product is used once, locally, against the criteria you approved and nothing else. Only a criterion that fails, a regression or lost data goes back into the loop; anything else is deferred to the next phase.

**5. It ships.** You get a report (what was built, the evidence, the time it took, what was deferred, what is waiting on you) and a pull request. The factory merges it once it is mergeable (CI passed) and checks the deploy.

See what's happening at any time:

```bash
bd epic status
```

```bash
bd list --label factory:needs-user --status open
```

## 🔁 Running without a chat

The same run needs no chat. `koujou loop` runs one headless `/factory-run` pass at a time, each with a fresh context, with its state on disk: it survives sleep, rate limits and a dead pass. Start it on one epic or on the queue of approved epics:

```bash
koujou loop start --epic <epic-id>
koujou loop start --queue
```

Decisions do not stop it: the factory takes its recommended option and records it. Three answers stay yours, each a click in a macOS dialog when an epic parks: **Approve** its plan (or open it first), **Done** once an input only you have (a key, access, a document) is where the dialog says, **Release** a held one-way change. The button runs the command; in a chat, say yes. Without a dialog, the notification names it:

```bash
koujou approve <epic>
koujou supply <bead>     # never the secret itself
koujou release <bead>
```

The loop waits on a parked epic, re-checking every minute, and goes on once you answer; with `--queue` the next epic runs meanwhile. Clicked Later? `koujou ask` brings the dialog back. A park unanswered for 24 hours ends the loop.

Notifications (always also a line in `~/.koujou/notifications.log`) and the board tell you when something waits on you or an epic stops or is done. Or look: `koujou loop status`, `koujou loop log`. `koujou loop stop` ends the loop after its pass; `--now` kills the pass too. The design is in [`docs/design/loop.md`](docs/design/loop.md).

## 🏭 The workers

| Worker | Job |
| --- | --- |
| **Orchestrator** | Your Claude Code session. Starts the build wave, makes the final check, records state in beads, talks to you. |
| `factory-builder` | Implements one task in its own worktree. |
| `factory-reviewer` | Independently reviews single tasks labelled `security` or `review`; in a wave its verdict lands the task or returns it. Read-only. |
| `factory-security` | On demand only (`/factory-security-review`): several at once, each hunting exploitable defects through one lens. Read-only. |
| `factory-tester` | QA, large work only. Writes the acceptance suite from the requirements. |
| `factory-validator` | QA. Exercises the running product like a user. |

Workers coordinate through a per-task mailbox (beads comments) and never touch each other's files. The rules are in [`skills/factory/reference/swarm.md`](skills/factory/reference/swarm.md).

## 📁 What's in this repo

| Path | What |
| --- | --- |
| [`skills/`](skills) | The pipeline stages, as Claude Code skills. |
| [`skills/factory/reference/`](skills/factory/reference) | Conventions: beads, swarm protocol, blockers, templates. |
| [`agents/`](agents) | The worker definitions. |
| [`bin/koujou`](bin/koujou) | The CLI. |
| [`workflows/`](workflows) | The Claude Code workflows: the build wave, the panel, the plan review. `koujou link` links them into `~/.claude/workflows/`. |
| [`LEARNINGS.md`](LEARNINGS.md) | The lessons that held across runs, by theme, each with the run that taught it and where it is enforced. |
| [`CHANGELOG.md`](CHANGELOG.md) | What the factory changed about itself, and why. |
| [`tests/`](tests) | The factory's own tests: static checks, CLI tests, and agent scenarios. |
| [`lab/`](lab) | Notes from the test runs the factory was developed against. |

## 🤝 Contributing

The factory is tested like software. Before opening a pull request:

```bash
tests/run.sh
```

That runs the static checks and the CLI tests in a few minutes, with no model. If you changed a skill or a worker, open Claude Code in this repository and run the scenarios for it:

```text
/factory-test
```

A new rule comes with a scenario that fails without it. [`tests/README.md`](tests/README.md) explains how the tests are designed and how to add one.

## ✅ Requirements

* [Claude Code](https://claude.com/claude-code)
* `git` and `bash`
* [beads](https://github.com/gastownhall/beads) (`bd`), installed for you by the installer

## 🧪 Status

Koujou is new. It has delivered two epics and a six-issue backlog pass end to end in a lab project (through a pull request, CI and merge), and two backlog passes on a live Next.js product: four issues, then six, the second through pull request, merge, a production deploy the factory watched, and a smoke check of the live site. Measured against one agent working by hand on its own demo request, the factory is slower (see [`tests/README.md`](tests/README.md)): it earns its place on work too large for one session, not on small features. It has also taken a new infrastructure library, [shukka](https://github.com/rummykhan/shukka), through requirements, design, planning and some 30 tasks, validated by a live acceptance suite against a real AWS account; that run is why the security review left the loop and agents got time limits (see [`CHANGELOG.md`](CHANGELOG.md)). Not yet exercised with real agents: the build wave as a workflow, the panel and the plan review (their checks run under a stand-in for the Workflow tool, and no headless pass has hosted it yet; [`tests/README.md`](tests/README.md) has the first real run to make), validation of a deployed test environment, a task marked stuck, `/factory-security-review` on its own, and a brand-new project (`/factory-setup` on an empty directory). See [`lab/README.md`](lab/README.md) for exactly what has and has not been tested.

## 📝 License

[MIT](LICENSE)
