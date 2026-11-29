---
status: approved
---
# README: how to run the factory without a chat (kj-07q)

Lane S: one task, one area (`README.md`, with its check and a `CHANGELOG.md` entry). The request is in `raw.md`.

## Goal

A new user who reads the README can run the factory without a chat: they know how to start the loop, what their three jobs are, where they are told, and how to stop it. And the README no longer says the factory waits for their approval to merge.

## Non-goals

- No change to the CLI, the skills or the workers; nothing the factory does changes.
- The command table rows stay as they are.
- The opening paragraph ("You approve at the gates") and the diagram's alt text are left alone: the request names the merge wording, and those are about the plan gate. Say so if you want them changed too.

## Requirements

**R1. A section on running without a chat.** `README.md` gets a short section (a `##` heading, at most 250 words, in the README's voice) that tells a new user:

- how to start: `koujou loop start --epic <id>` for one epic, `koujou loop start --queue` for every approved epic in priority order;
- their three jobs, each with its command: approve the plan (`koujou approve <epic>`), supply an external input (`koujou supply <bead>`), release a held one-way decision (`koujou release <bead>`);
- where they are told: notifications (and `~/.koujou/notifications.log`), the board, `koujou loop status` and `koujou loop log`;
- how to stop it: `koujou loop stop`;
- where the details are: a link to `docs/design/loop.md`.

Acceptance: the section exists and names each of those commands and the link; every command it names is implemented in `bin/koujou`; the link resolves (the static check).

**R2. The merge wording is true.** The 'Ships by pull request' bullet says the factory merges the pull request as soon as it is mergeable (CI passed), as the 'One human gate, then shipped' bullet does. The same claim in the `/factory-ship` row ("merge with your approval") and in step 5 of "How a run goes" ("Approve, and the factory merges it") is corrected with it (decision D1).

Acceptance: none of the three phrases remains; each place says the factory merges once the pull request is mergeable.

**R3. A CHANGELOG entry**: what changed, why (the loop's commands were only table rows; the merge wording contradicted the profile and another bullet), and the expected effect.

Acceptance: `CHANGELOG.md` has a dated entry naming kj-07q.

## Decisions

| # | Decision | Chosen (recommended) | Alternative | Reverse by |
|---|---|---|---|---|
| D1 | The request names one stale line; two more say the same thing | Fix all three: a README that is right in one bullet and wrong in a table row and a step is still wrong | Fix only the bullet | Reverting two sentences |
| D2 | Where the section goes | After "How a run goes", before "The workers": the reader has just seen a run in a chat | Under Quick Start | Moving it |

Neither is one-way.

## Prerequisites

| Need | Status |
|---|---|
| None: no credentials, accounts or outside systems | provided |

## Open questions

None.
