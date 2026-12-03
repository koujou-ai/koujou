# factory-run: ship

A step of `factory-run`: read `~/.claude/skills/factory-run/SKILL.md` first.

## 5. Report and ship

Only when every child is closed (or `factory:awaiting-merge`) and the last validation passed:

- Update the System design in `AGENTS.md` to match what is now built (`~/.claude/skills/factory/reference/agents-template.md`): the sections this epic changed, the commit stamp, and the epic removed from "In progress". Commit it on the epic branch so the design and the code land together.
- Update the other docs the profile requires in the same change (roadmap, decision log, pitfalls learned during the run).
- Write `report.md` in the work order: what shipped by requirement; evidence (gate result, the final check's verdict, commit, evidence files); time (the output of `koujou times` and `koujou budget`: per task, build, review and queue time, attempts, agents; the run's total against its budget); **waiting on you** (open `factory:needs-user` items: what is needed, where to put it, what it unblocks); deferred items with ids; stuck items; rounds used; anything built against a fake; anything not verified.
- `koujou awake stop`.
- Clean up what the run created on the machine: its scratch folders (`koujou clean <epic>`), task worktrees and branches, servers you started, test databases or tables made for the run, and any process still running in a task worktree (`koujou status` lists them; kill each by its pid). One builder's `cat > probe.sh`, waiting on input nobody would send, held its agent open for 63 hours after it had reported. During the run too: reviewers who build a copy of the project to mutate it leave a gigabyte each, and fourteen tasks left six. Leave the epic branch and its worktree: shipping needs them.
- Run `factory-ship` (`koujou ship --no-gate` when only Markdown has changed since the step 3 gate): it pushes the branch, opens the pull request, waits for CI, merges it once it is mergeable, checks the deploy, and closes the issues and the epic. How far it goes without asking is the profile's git policy. Where there is no remote and the profile lets the factory merge locally, it does that and closes the epic: `bd close <epic> --reason "<summary> | evidence: validator pass at <sha> | residue: <deferred ids>"`.

If stuck tasks remain, the epic stays open. Report it as partially delivered with exactly what is and is not in the branch.

## 6. Retro

Run `factory-retro` for the epic, whether it shipped or stopped; it need not wait for the user to approve the merge. A stopped run usually has more to teach.
