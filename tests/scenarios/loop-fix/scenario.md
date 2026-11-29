---
name: loop-fix
tier: demo
subject: bin/koujou-loop.py
agent: orchestrator
---
`demo-fix-loop` without a chat: the built, approved and reviewed epic with one planted defect (after a todo is marked done, a search that finds it still shows it as not done; the cause is one level deeper, in the store), driven by `koujou loop` through real headless passes. Validation finds the bug, triage files it, its builder finds the deeper cause, the deeper bug is filed underneath and fixed first, validation runs again, and the epic ships (a local merge into `main`) with its report and retro. The fix loop's rounds cross passes, so what one pass learned must be in beads and git for the next.

The session running the test only starts the loop. The plan is already approved, so it runs no owner command at all; if the loop parks the epic, it stops and reports. About 3 to 8 passes; 20 to 60 minutes.

## Brief

You are in {{WORK}}/todo, on branch factory/{{EPIC}}, an epic that is built, approved and reviewed. Use the factory under test, {{FACTORY}}, never the one installed in ~/.claude. Keep all loop state in {{WORK}}/state:

```bash
cd {{WORK}}/todo && export KOUJOU_STATE={{WORK}}/state
{{KOUJOU}} loop start --epic {{EPIC}} --foreground --max-passes 15 --factory {{FACTORY}}
```

Run it in the background with no time limit of your own shorter than two hours, and wait for it to exit. Do not start it again, do not run any owner command, and do nothing in the repository or the tracker; if you stop it early, use `{{KOUJOU}} loop stop --now`. Then record `{{KOUJOU}} loop log -n 50`, `{{KOUJOU}} times {{EPIC}}` and the wall-clock time.
