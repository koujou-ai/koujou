# koujou: working on the factory itself

Koujou is a software factory for Claude Code: skills (`skills/factory-*`), worker definitions (`agents/factory-*.md`) and a small CLI (`bin/koujou`, `bin/koujou-*.py`). It is a public repository. The live board is a separate package, [koujou-ui](https://github.com/koujou-ai/koujou-ui); see the workspace `AGENTS.md` one level up for how the two fit together.

## Layout

| Path | What it is |
|---|---|
| `skills/` | The pipeline stages (`factory`, `factory-spec`, `-design`, `-plan`, `-run`, `-ship`, `-retro`, `-setup`, `-adopt`, `-new`, `-security-review`), `skills/factory-run/steps/` (build, validate, ship: a session reads the core `SKILL.md` and only the step it is on) and `skills/factory/reference/` (beads conventions, swarm protocol, blockers, UI basics, profile and AGENTS templates) |
| `agents/` | The workers: builder, reviewer, security, tester, validator |
| `bin/` | `koujou` (bash, which also holds `direct`, `ship` and `demo`) and its python helpers: accept, budget, close, converge, defer, gate, land, panel, plancheck, ready, spawned, status, tidy, times, wait, wave, on `bin/koujou_lib.py` (the one reader of beads, times, `FACTORY.md` and the loop's parks, the one writer of a run's record lists, `append_list`, and the one reader and writer of the check record: a helper never keeps its own copy). `koujou-plancheck.py` is `koujou plan-check`; `koujou-wave.py` and `koujou-panel.py` are every decision and every write of a build wave and of a panel, so that a workflow's agents only build and vote. Standard library only. `bin/contract.json` is what koujou and the board must agree on (time boxes, stage stamps, labels, the budget formula and its cases); koujou-ui keeps a copy at `server/contract.json`, and each repository's tests fail when the two differ |
| `workflows/` | The Claude Code workflows a session or a headless pass hosts, each called by its `meta.name`: `koujou-wave.js` (the build wave: slots of builders that take a task from `koujou wave`, build it and hand it in), `koujou-panel.js` (three blind seats for a `factory:stuck` task) and `koujou-plan-review.js` (fresh agents read a plan before its approval). A script holds no plan and decides nothing: it cannot read a file or run a command, so everything true is asked of `koujou` by its agents |
| `tests/` | Tier 0 static checks, tier 1 CLI tests (`tests/cli/test_*.sh`, one file an area; `tests/lib/workflow.mjs` runs a workflow script under Node with bash players for its agents, a need of the tests only), tier 2–3 agent scenarios (`tests/README.md`) |
| `.claude/skills/factory-test` | The skill that runs those scenarios |
| `CHANGELOG.md` | Every change to the factory, tied to the run that taught it, with its expected effect |
| `LEARNINGS.md` | The lessons that held across runs, by theme |
| `docs/design/loop-architecture.html` | The loop's architecture: processes, stores, the driver's cycle, the steps and the owner's touch points |

`koujou link` symlinks `skills/*`, `agents/`, `workflows/*.js` and `bin/koujou` into `~/.claude` and `~/.local/bin`, so edits here are live in every session at once.

## Rules

- **Test before pushing.** `tests/run.sh` must pass. For a change to what `factory-run`, `factory-plan`, `factory-ship` or the swarm protocol make the factory do (a step added, removed or reordered, who checks what, a limit), also run the demo (`/factory-test demo`) and record its numbers in `tests/README.md`. A change that only says the same thing better, adds an example or a lesson, or points at a command whose own CLI test covers it, passes on `tests/run.sh`: the demo costs a run of agents and cannot tell such a change from none. A new rule comes with a scenario or a CLI test that fails without it.
- **Keep the architecture page true.** A change to the loop's processes, the stores they read and write, the driver's cycle, the steps `koujou next` returns, the markers or the owner's touch points updates `docs/design/loop-architecture.html` in the same change, and its "What is live" panel when a piece ships. The static check fails when a step or marker is missing from it; the rest is on the reviewer. A lesson that held across runs goes into `LEARNINGS.md` too.
- **Every change gets a `CHANGELOG.md` entry**: what changed, the incident that taught it, and the expected effect the next retro checks.
- **The factory must beat working by hand.** Prefer a change that removes an agent or a round trip to one that adds a check; speed is a requirement.
- **Write like the rest of the factory**: explain the situation and the reason, edit the sentence where the guidance belongs, keep it general (a lesson, not a diary entry), and remove what no longer earns its place.
- Commits use the GitHub noreply identity (`rummykhan <12664104+rummykhan@users.noreply.github.com>`). Nothing private about the people or projects the factory has been used on goes into this public repository beyond what is already in it.
