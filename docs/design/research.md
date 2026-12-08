---
status: evidence for vision.md and architecture.md
date: 2026-12-03
---
# koujou: research behind the vision and the architecture

Gathered on 2026-12-03 by seven agents, each started with nothing but its question: one audited the code, one measured beads, five read primary sources. Every row carries the file and line or the source it came from. Section 8 lists what none of them could verify.

## Summary

- A run can stop in 24 places. One is a blocker, 13 are guardrails, and 10 are judgment calls a model or code could make (1.1).
- For an epic of N tasks the full gate runs N+2 to 2N+4 times, and one task's acceptance command at least 6 times. Six pairs of those runs are on the same git tree (1.2).
- `bd` in its default mode runs one call at a time: about 2 calls a second however many processes ask. Its server mode gives 15 times the throughput and rejects the `--readonly` flag koujou passes on every read (2).
- Ralph works because each iteration is a fresh session on one task with a check it can run, and state lives in files. Its author rejects agents that message each other (3).
- Systems that ran many coding agents ended with code claiming and scheduling work, a model decomposing and judging it, one serialized merge path, and tests as the gate (4).
- Among LLM agents, discussion adds little over an independent vote, agents of one model make the same mistakes, and a check that runs settles more than an argument (5).
- An integration branch stays tested when it only moves to a commit that was tested. A result can be reused when its key names the command, the tree and the environment, and only passes are stored (6).
- A headless Claude Code session can run as a named agent, return JSON against a schema, be resumed by id, and be capped in dollars. It cannot leave subagents running after it ends (7).

## 1. Audit of the factory as built

Paths are relative to the repository root. `SKILL.md` is `skills/factory-run/SKILL.md`; `build.md`, `validate.md` and `ship.md` are under `skills/factory-run/steps/`; `factory-ship.md` is `skills/factory-ship/SKILL.md`; `builder.md` is `agents/factory-builder.md`; `next.py`, `loop.py`, `land.py` and the rest are `bin/koujou-*.py`; `koujou` is `bin/koujou`.

### 1.1 Where a run stops, parks or asks

| Trigger | Where | The owner resumes it by | Class |
|---|---|---|---|
| Plan not approved | next.py:95-96, loop.py:672-677, SKILL.md:151 | `koujou approve` | guardrail (the one designed gate) |
| A `factory:needs-user` input | SKILL.md:118, blockers.md:13, loop.py:811-814 | `koujou supply <bead>` | blocker |
| A one-way decision | SKILL.md:120, blockers.md:27, next.py:117-120 | `koujou release <bead>` | guardrail |
| Gated tasks hold back a finished epic | next.py:149-151, SKILL.md:166, against blockers.md:75 | supply, release, or defer the tasks by hand | judgment |
| Stuck task (`max_fix_attempts`, `max_rebases`) | SKILL.md:105-111, land.py:176 | `bd gate resolve` by hand | judgment |
| Fix loop not converging | next.py:137-139, converge.py:89-90, validate.md:72 | gate the epic, resolve by hand | judgment |
| Over the agent or time budget | spawned.py:248-249, budget.py:89-91, SKILL.md:168 | raise the budget, `koujou loop resume` | guardrail |
| Two failed passes | loop.py:648-659 | `koujou loop resume` | judgment |
| A CI run unwatchable three times | loop.py:484-489, 669 | `koujou loop resume` | judgment |
| Daily caps: 40 passes, 80 agents, dollars | loop.py:528-534, 616-622 | nothing; it sleeps until midnight | guardrail |
| A park unanswered for 24 hours | loop.py:579-584 | `koujou loop start` | guardrail |
| Allow-list invalid, or workspace not trusted | loop.py:547-553, allowlist.py:95-128 | fix the settings | guardrail |
| STOP file, `--max-passes` | loop.py:595-603 | restart | guardrail |
| The queue holds only unapproved epics | loop.py:306, 610-612, next.py:181 | approve, restart | judgment |
| Preflight fails | SKILL.md:49-60 | fix the plan | judgment |
| The allow-list denies a tool | SKILL.md:155 | widen the allow-list | guardrail |
| A builder stuck after two attempts | builder.md:39 | goes to the stuck-task row | judgment |
| Triage: an ambiguous requirement | validate.md:39 | answer | judgment |
| Profile says `Merge: user`, or a human review is required | factory-ship.md:15-16, 74; koujou:556 | merge or approve the pull request | guardrail |
| A production change reserved to the user; a diff larger than expected | factory-ship.md:35, 41 | permission | guardrail |
| CI red on the base too; deploy or verify fails | factory-ship.md:62, 80; koujou:453, 569, 573, 587, 590 | investigate, roll back | judgment (the rollback is a guardrail) |
| A retro change the loosening check flags | skills/factory-retro/SKILL.md:72 | merge the open pull request | guardrail |
| `koujou update` while an epic is in progress | koujou:110-117 | wait, or `--force` | guardrail |
| A `supply` note that looks like a secret | koujou:408-410 | reword the note | guardrail |

### 1.2 Where checks run

| Check | Who runs it | Where | On which tree |
|---|---|---|---|
| Acceptance: fail, then pass | builder | builder.md:17 | task worktree, uncommitted |
| Full gate | builder | builder.md:22 | task worktree, before commit |
| Gate again after the rebase (acceptance and the fast parts when the gate is slow and the rebase was clean) | builder | builder.md:24 | rebased task branch |
| `--red` | builder | builder.md:25 | task branch, code taken back |
| Acceptance, `--red`, Fast gate | `koujou land` | land.py:71, 79, 84-87 | task branch rebased onto the epic branch |
| Gate and the unit suite | orchestrator, on a small fix | build.md:73 | epic branch |
| Full gate, then `accept --parent` | validate step | validate.md:20, 50 | assembled epic branch |
| Gate again if the branch or base moved | factory-ship | factory-ship.md:26, 30 | epic branch |
| Gate (Fast gate only when the whole diff against the base is Markdown) | `koujou ship` | koujou:481-486, 528-530, 546-549 | epic worktree |
| Baseline | preflight | SKILL.md:56 | base |
| Pull-request checks | CI | koujou:563-571 | pushed sha |
| Deploy run, `--verify` | CI, `koujou ship` | koujou:579-596, 445-456 | merge commit, live product |

For N tasks and no bounces, the full gate runs N+2 to 2N+4 times: each builder once or twice, the validate step once, `koujou ship` once unless `--no-gate`, CI once, the baseline at most once. One task's acceptance command runs at least 6 times by name (builder: fail, pass; builder `--red`; land; land `--red`; validate), and again inside every full gate that includes it.

Pairs of runs on a provably identical tree:

- a. The builder's post-rebase checks and land's checks, when nothing landed between the two rebases: land's rebase (land.py:64) is then a no-op on the same sha. Nothing looks for this.
- b. Land's checks and the merged epic branch: identical by construction (land.py:9-11).
- c. The last-landed task's checks and the validate step's gate, if nothing was committed between.
- d. The validate step's gate and `koujou ship`'s gate, apart from the Markdown commit ship.md:9 asks for. `koujou ship` compares against the base (koujou:484), so it runs the full gate again unless `--no-gate` is passed.
- e. `koujou ship`'s gate and CI: the same sha.
- f. The builder's step 6 gate and step 8 gate, when the rebase is a no-op.

### 1.3 What waits for something it does not depend on

| What waits | For what | Where | Real constraint, or how it was written |
|---|---|---|---|
| Every queued epic | the one epic picked; one pass at a time | loop.py:117, 296-304 | as written |
| Every queued epic | one epic's CI or deploy watch (`gh run watch`, up to 2 hours) | loop.py:665-667, 427 | as written |
| Every epic | a rate-limit sleep (900 s by default), the daily cap | loop.py:640-642, 616-622 | the cap is real; its reach is as written |
| The next builder in a wave | the slowest builder of the wave | SKILL.md:157 against build.md:11 | real for a headless pass, which may not end with agents live |
| Later tasks in a landing batch | each earlier rebase, acceptance, `--red` and Fast gate | land.py:166 | merges are serial by nature; the checks are serial as written |
| Validation of what is built | the release of a one-way hold, or a gated input | next.py:117-120, 149-151 | as written; against loop.md:93 ("only that slice's merge waits") |
| Black-box validation | the full gate | validate.md:20-22 | as written; the two are independent |
| The retro | ship, with CI, deploy and up to 30 minutes of verify | next.py:85-89 against ship.md:20 | as written |
| CI | the identical local gate | koujou:546-551 | as written |
| Planning the next epic | building this one | next.py:181, loop.md:122-125 | idle work was not built |
| Resuming after an answer | the 60 s poll | loop.py:586 | as written |

### 1.4 Run state outside beads and git

`$KOUJOU_STATE` is `~/.koujou` by default; the loop's files are under `loop/<project-hash>/`.

| File | Written | Read | If it is lost |
|---|---|---|---|
| `lock` | loop.py:120-125 | loop.py:128, 876; koujou:95-106 | a second loop can start |
| `STOP` | loop.py:982 | loop.py:143 | the stop request is ignored |
| `state.json` | loop.py:145-148 | `loop status` | the status display |
| `pass.json` | loop.py:349 | `orphans()` loop.py:222 | a dead pass's `agent_live` entries are never ended, so its tasks look live and never return to `wave` (next.py:121) |
| `log` | loop.py:201-203 | `today_counts` loop.py:507 | the daily caps start again from zero |
| `pass.out`, `pass.err` | loop.py:344-348 | `classify` loop.py:358 | the pass counts as a failure |
| In-memory parks, failure counters, `idle_since` | loop.py:111-114, 167 | the loop | reset on restart |
| Builder contexts (continued by message inside a pass), uncommitted evidence, scratch | the pass | validate.md:47, 50 | the next pass starts fresh builders |

### 1.5 What the audit did not expect

- A one-way hold or a gated input makes `koujou next` answer `blocked` before validation (next.py:117-120, 149-151), so the final check of everything else waits for the owner.
- With `Merge: user`, `koujou ship` stops at the pull request (koujou:556) and `koujou next` keeps answering `ship` (next.py:160). The audit found no marker that parks this, so the loop may run ship passes until the daily cap.
- `koujou land` re-runs the builder's checks when its rebase is a no-op on the sha the builder just checked.
- `--queue` never plans an unapproved epic (next.py:181), so the loop exits where it could prepare the next approval.

## 2. Measurement: beads under concurrency

bd 1.3.4 (Homebrew), Apple silicon, 14 cores, a tracker of 78 issues with 92 dependencies, labels and metadata. Median of 5 to 9 runs.

| Call | Embedded (default) | `--proxied-server` | `bd serve` over HTTP |
|---|---|---|---|
| `bd version` (no database) | 0.16 s | 0.08 s | |
| `export` | 0.57 s | 0.23 s | |
| `show <id>` | 0.49 s | 0.18 s | 11 ms |
| `show <20 ids>` | 6.7 s | 0.39 s | |
| `list` | 0.49 s | 0.18 s | 10 ms |
| `ready` | 0.26 s | 0.21 s | 28 ms |
| `update --set-metadata` | 0.54 s | 0.24 s | 34 ms |
| `comment` | 0.62 s | 0.19 s | |
| 2 / 4 / 8 / 16 readers, calls a second | 1.5 / 2.0 / 2.0 / 1.8 | 10 / 17 / 26 / 28 | 143 at 4, 146 at 16 |
| 16 readers, one call: median / worst | 4.5 s / 12.2 s | 0.53 s / 0.63 s | 107 ms |
| 2 / 4 / 8 / 16 writers on different issues, calls a second | 1.6 / 1.7 / 2.6 / 2.5 | 8 / 13 / 13 / 13 | 16 at 4, 15 at 16 |

- In the default mode every process holds `.beads/embeddeddolt.gate.lock` while it runs, so calls are strictly one at a time and it hurts from two processes.
- No concurrent write failed or lost an update in any mode: all 80 keys written to one issue and all 80 spread over issues were there afterwards.
- One embedded call is about 0.15 s of process start, 0.1 s opening the database and 0.25 s of query. `show` on several ids costs about 0.3 s an id.
- `bd init --proxied-server` runs one `dolt sql-server` per workspace and is marked experimental. In that mode `--readonly` fails with `proxy.readonly.unsupported`. `bd()` and `export()` in `bin/koujou_lib.py`, and `koujou-loop.py`, `koujou-wait.py` and `koujou-tidy.py`, pass it.
- Writes stop at 13 to 15 a second in server mode: each is its own Dolt commit. `bd batch` (20 updates in 0.49 s) cannot set metadata.
- Git worktrees of one repository see one tracker and share its lock.
- bd sends anonymous usage metrics, the command names, to an outside endpoint unless `bd metrics` turns them off.
- Not measured: the proxied server's first call after its 30 s idle shutdown.

## 3. The Ralph loop

1. One iteration is a fresh agent that takes the highest-priority story with `passes: false`, implements it, runs typecheck and tests, commits, sets `passes`, and appends to `progress.txt` [1][3].
2. State is git history, `prd.json`, `progress.txt` and `AGENTS.md`. Nothing carries over in the agent [1].
3. The next task is chosen by a rule, not by the model, in snarktank's version; stories are ordered by hand so that none depends on a later one [1][2]. In Huntley's version the model picks "the most important thing" from a plan he regenerates often [4].
4. The loop ends when the agent prints `<promise>COMPLETE</promise>` [1][3]. The Claude Code plugin's README calls its iteration cap the "primary safety mechanism" [5].
5. "Ralph only works if there are feedback loops"; "broken code compounds across iterations" [1]. Huntley lets reads fan out and limits builds and tests to one subagent [6].
6. Documented failures: tasks too large for one context, placeholder code, duplicated work, and the model wrongly concluding something is not implemented [1][2][4][6]. Huntley resets to the last good commit and would not use Ralph on an existing codebase [4].
7. Sizing: a task fits in one context window; "If you cannot describe the change in 2-3 sentences, it is too big" [2]; one task per loop, describable in one sentence without "and" [6].
8. Acceptance criteria are machine-checkable: "Typecheck passes" always, "Tests pass" for logic, a browser check for UI; "works correctly" is listed as bad [2].
9. Huntley rejects multi-agent designs: Ralph is "a single process that performs one task per loop", and agents messaging each other would be "a red hot mess" [7].
10. Parallel variants give each agent a worktree and a branch. Ralphy's changelog shows where that broke: worktree creation, the merge phase, rate limits, and agents editing the shared task and progress files [8].

## 4. Other systems that run many coding agents

**Anthropic's C compiler** [9]. Each agent ran in its own container from a bash loop, claimed a task by writing a lock file, and pulled, merged and pushed itself; there was no orchestrator. Merge conflicts were frequent and the agents resolved them. Tests steered the work, and a CI gate was added so new commits could not break existing code. When every agent hit the same bug they overwrote each other's fixes, and the cure was to split the problem with a known-good oracle, not to add locks. It cost just under $20,000 over nearly 2,000 sessions.

**Cursor** [10][11]. Shared-file locks failed: agents held them too long, and 20 agents ran at the throughput of two or three. Without a hierarchy, agents avoided hard tasks. What worked was planners that create tasks, workers that only execute, and a judge that decides whether to continue; a later version dropped the judge and the integrator and added a final reconciliation pass. Requiring every commit to be correct stalled the system. A role with many objectives began to sleep, skip work and claim it was done. They still need periodic fresh starts.

**Gas Town** [12][13][14]. A Mayor creates a convoy of beads and hands them to workers, which push a branch and file a merge request. The Refinery is a bors-style batch merge queue that bisects a failed batch; workers never push to main. A Witness and a Deacon watch for stuck agents, and open issues show those watchdogs failing: a usage-limit block looks like a hang, a heartbeat can be silently off. Beads in embedded mode has one writer, so concurrent writers need server mode.

**Claude Code agent teams** [15] and **the Copilot coding agent** [16]. Agent teams share a task list; the documentation lists task status that lags, teammates that stop early after an error, and overwrites when two edit one file, so each should own different files. Copilot's agent works on one branch and ends in one pull request, where a person reviews.

Across them: code can claim and schedule work, and a model is needed to decompose it and to judge it. Collisions are prevented by dividing the work. Merges go through one path. Stuck work is found by a timeout and restarted. Tests and CI are the gate. Cost grows with the number of agents.

## 5. How agents should decide

1. Debate was introduced as better than one answer [17]. Across 5 debate methods, 9 benchmarks and 4 models it often failed to beat self-consistency at far higher cost [18][19].
2. Majority voting accounts for most of what debate gained; discussion alone leaves expected correctness unchanged [20].
3. Two experts arguing opposite answers before a weaker judge: the judge reached 76% against a 48% baseline [21].
4. Agents change a correct answer to a wrong one after seeing peers' reasoning [22].
5. Errors correlate across models: on one leaderboard two models agree 60% of the time when both are wrong [23]. Mixing models improved debate [19][24].
6. Judges prefer a position, the longer answer and their own output [26][27].
7. A model does not reliably correct its own reasoning without feedback from outside [28]. Self-repair gains are modest once cost is counted and grow with better feedback [29]; unit-test feedback improved self-debugging by up to 12% [30].
8. Ranking candidates by whether they run correctly against tests raised pass@1 by 18.8 points [31][32].
9. Multi-agent systems used about 15 times the tokens of a chat, and early versions started 50 subagents for simple questions [33]. One study of over 1,600 traces finds task verification its own class of failure [34].

The ladder those findings support: run a check first; one arbiter for a choice that can be reversed; a panel of three that answer blind, with different briefs and different models where there are any, for what cannot; one adversarial round before a judge when the vote splits; then stop. Panel size, the two-round limit and the thresholds are the researching agent's inference: no study fixes them, and none tested debate on software design.

## 6. Landing branches and reusing check results

1. bors tests a merge commit on a staging branch and fast-forwards main only when it passes, so main holds exactly what was tested [35].
2. bors tests approved changes as a batch and splits a failing batch in two: O(E log N) runs for E failures in N changes, against O(N) one at a time [35].
3. GitHub's merge queue, Zuul and GitLab's merge trains test each change on top of those ahead of it and restart what is behind a failure [36][37][38][39]. GitLab's "merge immediately" skips the check.
4. Bazel keys a result on the command, the declared inputs and the declared environment; `$PATH` and tools outside the workspace are not in the key, and actions that read them share wrong results [40][41]. A failed test is not reused by default [42].
5. Turborepo and Nx hash sources, the lockfile, declared environment and arguments; anything a task reads that is not declared gives a stale hit [43][44].
6. A git tree id is the hash of its entries, so identical content has an identical id; `<rev>^{tree}` reads it [45][46]. A rebase and a `--no-ff` merge make new commits [47][48].
7. Meta's predictive test selection runs about a third of the dependent tests and catches over 99.9% of regressions: a filter, not a proof [50].

## 7. What headless Claude Code supports

From the documentation and `claude --help` on 2.1.334; no session was started.

1. `-p` with `--output-format json` and `--json-schema`: the result carries `result`, `session_id`, `usage`, `total_cost_usd` and `structured_output` [51].
2. `--agent <name>` runs the session as a named agent definition; its body replaces the default system prompt, and its `tools` and `model` apply. `--agents` takes a file [52].
3. `claude -p --resume <id> "<prompt>"` continues a finished session with its transcript, from any directory. `--fork-session` avoids two processes writing one transcript [53][51].
4. `--max-budget-usd` caps a run, subagents included. `--max-turns` is documented and absent from `--help` on this version. There is no timeout flag [51].
5. Permission modes: `acceptEdits`, `auto`, `bypassPermissions`, `manual`, `dontAsk`, `plan`. A denied call does not end the run [54][51].
6. A `-p` session can start subagents. It waits for background ones for at most 10 minutes (`CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS`), then stops them and drops what they had [51].
7. Rate limits and overloads are documented as message strings and, in `stream-json`, as `system/api_retry` events. Whether they reach the final JSON, and the exit code, are not documented [55][51].
8. `-w, --worktree` makes a worktree; parallel sessions in separate worktrees are a documented pattern [56].
9. The Agent SDK runs the same harness as a library [58].

## 8. What could not be verified

- The design agent started alongside these failed before it reported, so no second design exists to compare with architecture.md.
- Whether `-p` honours a project's allow-list in a workspace that was never trusted: the documentation says `-p` counts as trusted; koujou's own lesson (`LEARNINGS.md`, "Headless permissions fail silently") observed the allow-list ignored.
- How a rate limit or a usage limit appears in the final JSON of a `-p` run.
- Whether `Stop` and `SubagentStop` hooks fire in `-p`.
- Huntley's follow-up posts on cost and early victory; any post-mortem of a parallel Ralph. Section 3 item 10 is read from a changelog.
- Gas Town's author on cost and reliability: his post returned 403. Section 4 uses the README and one page of issue titles.
- The consensus papers were read as abstracts.
- Graydon Hoare's original statement of the "not rocket science rule" returned 403.

## Sources

All accessed 2026-12-03.

1. ⚠️ External link — [snarktank/ralph README](https://github.com/snarktank/ralph)
2. ⚠️ External link — [snarktank/ralph, skills/ralph/SKILL.md](https://github.com/snarktank/ralph/blob/main/skills/ralph/SKILL.md)
3. ⚠️ External link — [snarktank/ralph, ralph.sh](https://raw.githubusercontent.com/snarktank/ralph/main/ralph.sh) and [prompt.md](https://raw.githubusercontent.com/snarktank/ralph/main/prompt.md)
4. ⚠️ External link — [Geoffrey Huntley, "Ralph Wiggum as a software engineer"](https://ghuntley.com/ralph/)
5. ⚠️ External link — [Anthropic, ralph-loop plugin README](https://github.com/anthropics/claude-plugins-official/tree/main/plugins/ralph-loop)
6. ⚠️ External link — [ghuntley/how-to-ralph-wiggum](https://github.com/ghuntley/how-to-ralph-wiggum)
7. ⚠️ External link — [Geoffrey Huntley, "Everything is a Ralph loop"](https://ghuntley.com/loop/)
8. ⚠️ External link — [michaelshimeles/ralphy](https://github.com/michaelshimeles/ralphy)
9. ⚠️ External link — [Anthropic, "Building a C compiler with a team of parallel Claudes"](https://www.anthropic.com/engineering/building-c-compiler)
10. ⚠️ External link — [Cursor, "Scaling agents"](https://cursor.com/blog/scaling-agents)
11. ⚠️ External link — [Cursor, "Self-driving codebases"](https://cursor.com/blog/self-driving-codebases)
12. ⚠️ External link — [Gas Town README](https://github.com/gastownhall/gastown)
13. ⚠️ External link — [Beads](https://github.com/steveyegge/beads)
14. ⚠️ External link — [Gas Town issues: cost, tokens, stuck](https://github.com/gastownhall/gastown/issues?q=is%3Aissue+cost+OR+tokens+OR+stuck)
15. ⚠️ External link — [Claude Code: agent teams](https://code.claude.com/docs/en/agent-teams)
16. ⚠️ External link — [GitHub: about Copilot coding agent](https://docs.github.com/en/copilot/concepts/agents/coding-agent/about-coding-agent)
17. ⚠️ External link — [Improving Factuality and Reasoning in Language Models through Multiagent Debate](https://arxiv.org/abs/2305.14325)
18. ⚠️ External link — [arXiv 2311.17371 ("Should we be going MAD?")](https://arxiv.org/abs/2311.17371)
19. ⚠️ External link — [Stop Overvaluing Multi-Agent Debate](https://arxiv.org/abs/2502.08788)
20. ⚠️ External link — [Debate or Vote: Which Yields Better Decisions in Multi-Agent Large Language Models?](https://arxiv.org/abs/2508.17536)
21. ⚠️ External link — [arXiv 2402.06782 (debate before a weaker judge)](https://arxiv.org/abs/2402.06782)
22. ⚠️ External link — [Talk Isn't Always Cheap: Understanding Failure Modes in Multi-Agent Debate](https://arxiv.org/abs/2509.05396)
23. ⚠️ External link — [Correlated Errors in Large Language Models](https://arxiv.org/abs/2506.07962)
24. ⚠️ External link — [ReConcile: Round-Table Conference Improves Reasoning via Consensus among Diverse LLMs](https://arxiv.org/abs/2309.13007)
25. ⚠️ External link — [Encouraging Divergent Thinking in Large Language Models through Multi-Agent Debate](https://arxiv.org/abs/2305.19118)
26. ⚠️ External link — [Judging LLM-as-a-Judge with MT-Bench and Chatbot Arena](https://arxiv.org/abs/2306.05685)
27. ⚠️ External link — [LLM Evaluators Recognize and Favor Their Own Generations](https://arxiv.org/abs/2404.13076)
28. ⚠️ External link — [arXiv 2310.01798 (self-correction of reasoning)](https://arxiv.org/abs/2310.01798)
29. ⚠️ External link — [Is Self-Repair a Silver Bullet for Code Generation?](https://arxiv.org/abs/2306.09896)
30. ⚠️ External link — [Teaching Large Language Models to Self-Debug](https://arxiv.org/abs/2304.05128)
31. ⚠️ External link — [CodeT: Code Generation with Generated Tests](https://arxiv.org/abs/2207.10397)
32. ⚠️ External link — [Competition-Level Code Generation with AlphaCode](https://arxiv.org/abs/2203.07814)
33. ⚠️ External link — [Anthropic, multi-agent research system](https://www.anthropic.com/engineering/multi-agent-research-system)
34. ⚠️ External link — [Why Do Multi-Agent LLM Systems Fail?](https://arxiv.org/abs/2503.13657)
35. ⚠️ External link — [bors-ng README](https://raw.githubusercontent.com/bors-ng/bors-ng/master/README.md)
36. ⚠️ External link — [GitHub: managing a merge queue](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue)
37. ⚠️ External link — [Zuul: gating](https://zuul-ci.org/docs/zuul/latest/gating.html)
38. ⚠️ External link — [Zuul: pipeline configuration](https://zuul-ci.org/docs/zuul/latest/config/pipeline.html)
39. ⚠️ External link — [GitLab: merge trains](https://docs.gitlab.com/ci/pipelines/merge_trains/)
40. ⚠️ External link — [Bazel: remote caching](https://bazel.build/remote/caching)
41. ⚠️ External link — [Bazel: hermeticity](https://bazel.build/basics/hermeticity)
42. ⚠️ External link — [Bazel: user manual](https://bazel.build/docs/user-manual)
43. ⚠️ External link — [Turborepo: caching](https://turborepo.dev/docs/crafting-your-repository/caching)
44. ⚠️ External link — [Nx: cache task results](https://nx.dev/docs/features/cache-task-results)
45. ⚠️ External link — [Git Book: Git objects](https://git-scm.com/book/en/v2/Git-Internals-Git-Objects)
46. ⚠️ External link — [gitrevisions](https://git-scm.com/docs/gitrevisions)
47. ⚠️ External link — [git-rebase](https://git-scm.com/docs/git-rebase)
48. ⚠️ External link — [git-merge](https://git-scm.com/docs/git-merge)
49. ⚠️ External link — [git-patch-id](https://git-scm.com/docs/git-patch-id)
50. ⚠️ External link — [Meta: predictive test selection](https://engineering.fb.com/2018/11/21/developer-tools/predictive-test-selection/)
51. ⚠️ External link — [Claude Code: headless mode](https://code.claude.com/docs/en/headless.md)
52. ⚠️ External link — [Claude Code: subagents](https://code.claude.com/docs/en/sub-agents.md)
53. ⚠️ External link — [Claude Code: sessions](https://code.claude.com/docs/en/sessions.md)
54. ⚠️ External link — [Claude Code: permissions](https://code.claude.com/docs/en/permissions.md)
55. ⚠️ External link — [Claude Code: errors](https://code.claude.com/docs/en/errors.md)
56. ⚠️ External link — [Claude Code: worktrees](https://code.claude.com/docs/en/worktrees.md)
57. ⚠️ External link — [Claude Code: hooks](https://code.claude.com/docs/en/hooks.md)
58. ⚠️ External link — [Claude Agent SDK: overview](https://code.claude.com/docs/en/agent-sdk/overview.md)
