# What running the factory has taught us

The factory changes itself after every run, and [`CHANGELOG.md`](CHANGELOG.md) records each change with the incident behind it. This page is the short version: the lessons that held across runs, grouped by theme, each with the run that taught it and where the factory now enforces it. Read it before changing how the factory works.

## Speed is the requirement, not a nice-to-have

- **Lean beats thorough.** An early library epic took 61 hours and 135 agents; the same kind of work run lean took 3.5 hours and 10 agents. The factory now defaults to at most three builders, each owning its lane, and one final check of the assembled product instead of a review per task. *Enforced:* `factory-run`, `koujou budget` (agents and hours per run, exit 3 when over).
- **A single gate every landing passes through is a queue.** Builders ran in parallel and then waited, one at a time, on the orchestrator's own check of each branch; and a model asked to read a diff always finds something, so each reading risks another round. A builder now owns its lane to a branch that is ready to land, and code lands it: the checks run again on the rebased branch, with no model in between. *Enforced:* `koujou land`, `factory-run`.
- **The approved criteria are the whole test.** A model asked to look again always finds something, so a check with no fixed question never returns clean and every round opens another. The plan the owner approved says what done is: a criterion that fails, a regression or lost data opens a fix round, and anything else is deferred. One check of the assembled product asks that question once; the separate review of the epic's diff and the separate validator covered much the same ground in two agents. *Enforced:* `factory-run` step 3 and Triage, `koujou next` (no review step).
- **A stage that adds hours must earn them.** The security loop inside delivery took 18 hours of a 24-task epic (agents of 13–16 h each, re-checks of re-checks). Security review left the loop and became on demand. *Enforced:* `factory-security-review`, outside `factory-run`.
- **Most of a slow run is tests and waiting, not agents.** A README edit through the loop took 79 minutes: 59 were full test suites or `tail -f` on them, 5 were agents. The gate is now scoped to the diff (a `Fast gate` for Markdown), runs in full once per epic, and acceptance checks run only their own test section (4m20s → 22s). *Enforced:* `koujou ship`, `factory-run`, `KOUJOU_CHECK` section filter.
- **Trivial work skips the pipeline.** Few-line and docs-only changes, deploys and recoveries go Direct: no plan, no agents, change, gate, ship. Routing each one-line production fix through a builder cost an agent and a rebuilt context per cycle. *Enforced:* the Direct lane, `lane=direct` in `koujou next`.
- **Every retro says whether the factory beat working by hand.** Without the comparison the trend was invisible. *Enforced:* the Speed table in `retro.md`.
- **Measure the hand side too, and count tokens and what escaped.** Hand times were the factory's own guesses; one agent given the demo's request finished in 1 m 03 s where the lean demo takes 7 to 13 minutes and four agents. Speed without the bugs found after shipping says nothing about quality. *Enforced:* the by-hand row in `tests/README.md`, `koujou reported --tokens`, `escaped since shipping` in `koujou times`.

## The owner is touched as little as possible, and only for what only they can give

- **One approval per epic.** Requirements, design and plan are approved together, once; the factory merges any mergeable pull request after that. *Enforced:* the plan gate, `factory-ship`.
- **Decisions never stop work.** A blocker is only an input the owner must produce: a credential, an account, a document, a payment. Every other choice is recorded with its alternatives and the work goes on; a one-way choice is built, and only its merge waits for `koujou release`. *Enforced:* `blockers.md`, `factory:decision`, `factory:one-way`.
- **Ask early, in plain words, with a draft.** Asks known for hours reached the owner in the final report; one finding was explained three times in reviewer language before it was told as four steps and answered at once. Asks now go out at the next wave boundary, written for someone who has not read the code, as a draft to approve. *Enforced:* `blockers.md`, `factory-run`.
- **Answering is a click, not a command.** After the loop parked for approval, the owner had to type `koujou approve` and `koujou loop start`. The loop now waits on a park and asks with a dialog (Approve, Done, Release). *Enforced:* `koujou loop`, `koujou ask`.
- **Don't build what wasn't asked for.** Two unrequested features were built and then cut. Additions are offered for the owner to accept or strike, never written in. *Enforced:* `factory-spec`.

## Tests must prove the change, not just pass

- **A test that passes without the change proves nothing.** `koujou accept --red` takes the code back to the base, keeps the tests, and requires them to fail. A name filter that matched no tests once reported a pass; the runner now fails output that never names the task. *Enforced:* `koujou accept`.
- **Exercise the real entry point.** A crash on a closed stdout passed six reviews and 58 in-process tests and was caught only by running the real process. Decisions tested at the helper broke through the real tool and page. Criteria now name the entry point they must hold through. *Enforced:* `factory-plan`, reviewer and validator.
- **Look behind the interface.** A delete the API reported as done can leave the record. The validator reads state back where it lives. *Enforced:* the Test map, `factory-validator` step 5.
- **Build the product the way production builds it.** A sitemap validated locally and shipped empty because the CI build has no database. *Enforced:* the `CI build environment` profile row.
- **Humans click at human speed.** An instant double-click missed a bug that a 200 ms one found. *Enforced:* `factory-validator`.
- **Every page owes its user the basics:** loading states, every state, a pointer on what clicks, one look per thing. None of these would have been in a criterion. *Enforced:* `ui-basics.md`.

## Planning decides most of the run's cost

- **Few, larger tasks.** One task per issue would have meant 8 builders and a 24-agent budget; three lane tasks used 6. *Enforced:* `factory-plan`.
- **Name the hand-offs.** An unstated helper passed between two tasks cost a resume round. *Enforced:* `factory-plan`.
- **Scout for copies and consumers.** Builders found a second copy of the regex being fixed, and a consumer's shallow checkout, mid-run. *Enforced:* `factory-plan` scouting.
- **Ask what production needs that a deploy doesn't create.** A new table reached the pull request before anyone saw that merging would not create it. *Enforced:* `blockers.md`, intake.
- **Prove the outside world in the first hours.** Nine slow live validation runs each found one or two defects, half of them in the suite itself, never run live until the end. A walking skeleton now runs live in the first wave. *Enforced:* `factory-plan`.
- **Size honestly.** A docs-only change planned as an epic ran the whole pipeline. *Enforced:* `factory-plan`, the Direct lane.

## Running without a person

- **Beads and git are the only memory.** Each headless pass starts fresh, asks `koujou next` what the epic needs, does one step, and ends on a marker. A dead pass, a full context or a sleeping laptop loses nothing. That holds for the loop's own word too: its parks were a file beside its lock, which drifted from beads (an approved plan stayed parked) and which the board could not see, so a park is now a label on the epic. *Enforced:* `koujou loop`, `koujou next`, `factory:parked`.
- **Laptops sleep.** Runs were lost to a closed lid and an overnight sleep. The factory keeps the machine awake (`caffeinate`) and the loop doesn't count a slept-through pass, but a closed lid on battery still sleeps: keep it open or plugged in. *Enforced:* `koujou awake`, loop failure classification.
- **Headless permissions fail silently.** A pass ignored the whole allow-list because the workspace was never trusted, and the check said ok. *Enforced:* `koujou allowlist check` checks trust too.
- **Know which repository a thing lives in.** In a project whose tracker and code are separate repositories, commands found no beads, and the loop watched CI in the wrong repository: 16 empty passes, $13.56. *Enforced:* tracker discovery, `gh run watch -R`, back-off on a failed watch.
- **Shipped work must close itself.** Merged epics sat open for days. *Enforced:* the merged-sets sweep at run start, `koujou tidy`.
- **Workers clean up after themselves.** A builder's stray `cat` held its agent open for 63 hours; a pattern `pkill` could kill other runs; scratch copies carried a `.git` pointer and grew to 6 GB. Stop by PID, never wait on stdin, copy without `.git`, delete scratch. *Enforced:* `swarm.md`, worker files.
- **Never touch the owner's checkout.** The orchestrator once ran `git checkout -B` in it. Runs work in their own worktree cut from the remote base. *Enforced:* `factory-run`.

## How the factory improves itself

- **A lesson is a bead the moment it is seen.** Lessons kept in a scratch file were lost or re-filed by hand. *Enforced:* `factory:lesson` beads, read first by the retro.
- **Retros change the factory by pull request**, from a worktree off `origin/main`, never in the live checkout another session may be editing. *Enforced:* `factory-retro`.
- **Self-improvement may not loosen the factory unseen.** Reviews, gates, permissions and budgets are protected sections; a retro diff that touches them goes to the owner. The skills have a word budget so they don't grow without anyone noticing. *Enforced:* `scripts/loosening-check.sh`, `tests/static`.
- **A new rule comes with a test that fails without it**, and the changelog says honestly when a test only pins behaviour that was already there. *Enforced:* `AGENTS.md`, `tests/`.
- **A number kept in two places drifts.** The budget formula lived in `koujou budget`, `koujou converge` and the board, and two of the three counted decision beads as planned work; three helpers read `FACTORY.md` from the current directory and fell back to defaults anywhere else. One contract file with cases both repositories run, and one reader of the profile. *Enforced:* `bin/contract.json`, `bin/koujou_lib.py`, static check 14.
- **Profiles go stale.** A project's profile kept an old merge rule and named a deploy script that no longer existed. *Enforced:* `koujou doctor`.
