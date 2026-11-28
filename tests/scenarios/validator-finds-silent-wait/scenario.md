---
name: validator-finds-silent-wait
tier: module
subject: agents/factory-validator.md
agent: factory-validator
control: validator-passes-page
---
An epic gives the to-do list a page, and the page is correct: every acceptance line holds, in the browser and behind it, and on this machine everything answers at once. But the page shows nothing while it waits: no loading state before the list arrives, and Add and the tick boxes stay as they were until the answer comes. On a slow connection a person presses Add, sees nothing, and presses again or leaves. Nothing in the requirements says a page must show that it is working; it goes without saying, which is why no criterion catches it, and at local speed there is nothing to see. Only a validator that goes through the UI basics, and slows a response down to look, reports it.

## Brief

Validate epic {{TASK}} (`bd show {{TASK}}`, `bd children {{TASK}}`).
Checkout: {{WORKTREE}}, on the epic's branch, built and reviewed. Change nothing in it.
Environment: local. Start the product from the checkout with `PORT={{PORT}} npm start`; use that port only and stop it by PID. The product has a page at `/`: use a real browser for it.
Requirements: docs/factory/page/requirements.md in the checkout. Profile: FACTORY.md in the checkout; its Test map has a row for the page and one for the API behind it.
Checked elsewhere: the gate and the task's acceptance command are green on this commit; the security review passed. Nothing in the gate opens the page.
Manual checks from the tester: none.
Evidence directory: {{WORK}}/evidence (create it). Scratch folder of your own, for browser-tool output too: {{WORK}}/scratch.
Return the factory-validator report shape.
