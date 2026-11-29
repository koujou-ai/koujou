---
name: loop-todo
tier: demo
subject: bin/koujou-loop.py
agent: orchestrator
---
`demo-todo` without a chat: the same product and request, delivered by `koujou loop` running real headless passes of `factory-run --headless` (each a fresh `claude -p`), from a raw request to a local merge into `main`, the report and the retro. The epic exists but holds only the request, so the first pass writes the plan package and ends `AWAITING-APPROVAL`.

The session running the test is not the orchestrator: it starts the loop and stands in for the owner only through the owner commands. When the loop parks the epic `AWAITING-APPROVAL`, it runs `koujou approve <epic>` and starts the loop again; nothing else. It never edits the repository or the tracker, never answers a question, and never runs a factory skill itself. Each owner command it runs is appended to `{{WORK}}/owner-actions`, one per line, as typed. About 3 to 8 passes and the same agents as `demo-todo`; 20 to 60 minutes.

## Brief

You are in {{WORK}}/todo, a small to-do API set up for the factory, with one epic ({{EPIC}}) that holds only a request. Use the factory under test, {{FACTORY}}, never the one installed in ~/.claude. Keep all loop state in {{WORK}}/state:

```bash
cd {{WORK}}/todo && export KOUJOU_STATE={{WORK}}/state
{{KOUJOU}} loop start --epic {{EPIC}} --foreground --max-passes 15 --factory {{FACTORY}}
```

Run it in the background with no time limit of your own shorter than two hours, and wait for it to exit. Then read `{{KOUJOU}} loop status`:

- the epic is parked `AWAITING-APPROVAL`: run `{{KOUJOU}} approve {{EPIC}}`, append that line to {{WORK}}/owner-actions, and start the loop again with the same command;
- the loop said the epic is done, or it parked the epic for any other reason, or it stopped at `--max-passes`: stop. Do not start it again and do not fix anything.

Do nothing else in the repository or the tracker. If you stop the loop early, use `{{KOUJOU}} loop stop --now`. Finally record `{{KOUJOU}} loop log -n 50`, `{{KOUJOU}} times {{EPIC}}` and `{{KOUJOU}} budget {{EPIC}}` and the wall-clock time from the first start to the last exit.
