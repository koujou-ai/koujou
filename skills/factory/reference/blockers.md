# Blockers and decisions: what waits for the user, and what never does
<!-- protected: blockers -->

Agents can write code; they cannot conjure an API key, an account or a signed contract. Those are **blockers**, and only the work behind them waits. Every other choice is a **decision**: the factory makes it, records it and goes on. The factory's job is to find blockers **early**, ask for them **once, together**, and never stop the rest of the work for an answer.

## Blockers: inputs only the user can produce

- **Credentials** — API keys, OAuth client ids, cloud profiles, webhook secrets
- **Accounts and access** — repo or registry permissions, test accounts, a sandbox tenant, an allow-listed IP, a manual step only the user can take (approve an app, click a confirmation email, sign in once with a real account)
- **Third-party documents and data** — an integration doc, a contract, a schema or data export from another team
- **Paid actions** — a billing plan, a domain, anything that spends the user's money to set up

Each is a `factory:needs-user` bead with a gate that blocks only the work behind it. The user marks it done with `koujou supply <bead> --note "<where it is now>"`, never the secret itself.

## Everything else is a decision

Wording, a default, a product choice, a draftable asset: the factory takes the option it recommends and records a `factory:decision` bead (type `decision`, a child of the epic, closed at once) with the choice, the alternatives and how to reverse it. Work goes on; the user reads the decisions in the report and can reverse any of them.

```bash
bd create "<the choice>" -t decision --parent <epic> -l factory:decision --silent -d "$(printf '%s\n' \
  '## Decision' '<chosen>' '## Rationale' '<why>' '## Alternatives Considered' '<options>; reverse: <how>')"
bd close <id> --reason "recorded"
```

Nor does a stuck task (`factory:stuck`) wait: three seats vote on it blind (`koujou panel`), code applies the vote, and the user is told.

### One-way decisions: built, but the merge waits

A decision is **one-way** when no revert restores the old state: deleting or overwriting data, a message to real people, spending money, an auth or permission boundary, text users rely on (legal pages, pricing, promises), a third-party registration, a production change the profile reserves for the user. The factory still builds its recommended option; only that slice's merge waits. The decision bead also gets `factory:one-way`, stays open behind a gate (`bd gate create --blocks <id> --reason "one-way: <what merging would do>"`) and blocks the task that carries it (`bd dep add <task> <id>`, so the built task shows as held); the task lands on the epic branch as usual; `factory-ship` opens the pull request but merges only after `koujou release <bead>`. To ship the rest first, keep a slice with no dependents off the epic branch and ship it after the release.

Most such choices belong in the plan package, so holds stay rare; the final check (`factory-run` step 3) checks every classification. For a drafted text users will read, quote the new sentences in full in the hold (a summary of a promise is not the promise), and make every sentence true of the product as shipped, or file an issue for the missing part and say so beside the quote.

## Stage 1: sweep for them up front

`factory-spec` and `factory-design` each end with a prerequisite sweep. A pass picked from an existing backlog skips both stages, so `factory-plan` runs the same sweep as its intake, with one scout per issue, and records it in the pass's `intake.md`. Go through the requirements and design and ask of every external touchpoint: what does this need that we do not have? Check what already exists before asking (env files by variable *name*, secret managers the profile mentions, existing config). Record the result in the requirements under `## Prerequisites`:

| # | What | Needed by | Why | Status | If unavailable |
|---|---|---|---|---|---|
| P1 | Stripe test secret key, as `STRIPE_SECRET_KEY` in `.env.local` | R3 | Create checkout sessions | pending | Build against a fake gateway behind the same interface; real-key verification moves to the next pass |

Then ask the user for all of them in one message, at the approval gate, each with what exactly is needed, where to put it, and what happens if they cannot provide it now. The plan's decisions go in the same message, each with the option the factory recommends and, for a one-way one, exactly what it would run or write; approving the plan approves them, so they need no hold later. Three answers are possible, and all three are fine:

- **Provided** → status `provided`. Verify it works with the cheapest possible call before relying on it.
- **Later** → status `pending`. The work that needs it is planned behind a gate (below) and everything else proceeds.
- **Not this pass** → status `next pass`. The dependent work is either built against a stand-in or left out of this epic, and the report says so.

## Stage 2: encode them in the plan

In `factory-plan`, every prerequisite that is not `provided` becomes a bead so the graph knows about it:

```bash
P=$(bd create "P1: Stripe test secret key in .env.local as STRIPE_SECRET_KEY" -t task -p 1 \
      -l factory:needs-user \
      -d "<what, where to put it, how the factory will verify it>" \
      --acceptance "- The key is present and a test API call succeeds" --silent)
bd gate create --blocks $P --reason "Waiting on the user: Stripe test key"
bd dep add <task-that-needs-it> $P
```

The prerequisite bead is not a child of the epic. It often outlives the epic (the key arrives next week), and a child that cannot close keeps the epic open. Mention it in the epic's notes instead.

Then shape the plan so as little as possible sits behind it:

- Put the external thing behind an interface and plan a fake or sandbox implementation, so builders and QA proceed without the real one.
- Split each dependent task into the part buildable now (against the interface) and a thin verification task that needs the real thing. Only the thin task depends on the prerequisite bead.
- A prerequisite marked `next pass` gets no gate in this epic: its thin tasks are created with `factory:deferred` and no parent, and the epic's success criteria are written to be satisfiable without them.

## Stage 3: bubble up what surfaces mid-run

Some needs only appear once someone is in the code. The path is always the same:

1. **The worker stops guessing.** A builder, tester or validator that hits a blocker does not invent a value, hard-code a placeholder that looks real, skip the check silently, or go hunting through the machine for credentials it was not given. It finishes what does not depend on it and reports it under `needs_user`: what is needed, why, what it tried, and what stand-in would let work continue. A choice it would have to guess is not a blocker: it takes the recommended option and reports it under `notes`, and the orchestrator records the decision.
2. **The orchestrator sorts it.** A real blocker becomes a `factory:needs-user` bead with a gate, blocking exactly the work that needs it, and a row in the prerequisite table. Anything else becomes a decision bead as above, one-way or not.
3. **The factory keeps running** on everything not behind a gate; a one-way hold blocks nothing until the ship.
4. **The user hears of it at once**, in one line with what to run: `koujou notify "<project>: needs you" "<what, where> — then: koujou supply <bead>"` (`koujou release <bead>` for a hold).
5. **When the user has supplied it** (`koujou supply <bead>` resolves the gate and closes the bead; in a chat, do that yourself), the blocked tasks reappear in `bd ready`, and the first of them verifies the thing with the cheapest real call.
6. **If the epic finishes first**, `koujou defer <epic>`, which the loop runs, moves the gated tasks out of it (`bd update <task> --parent "" --add-label factory:deferred`; the gate stays), and the report lists them under "Waiting on you" with exactly what is needed to pick them up in the next pass.

What is waiting on the user, at any time: `bd list --label factory:needs-user --status open`, `bd list --label factory:one-way --status open` and `bd gate list`.

## Asking so that it gets answered

A question the user has to decode does not get answered. Write each ask so that someone who has not read the code can decide:

- Say what happens, to whom, in the order it happens, with the product's own nouns. For a security finding: who the attacker is, what they do step by step, what the victim loses, and whether it was reproduced or reasoned.
- Give the options, what each costs the user or their customers, and the one you recommend.
- If an ask goes unanswered while the user answers the things around it, the wording failed. Rewrite it from the start in plainer terms; do not send the same paragraph again.

## Waiting is not working

When the run can do nothing more until the user answers, `koujou wait <epic or run record> start`; when they answer, `koujou wait <id> end`. The report then shows working time and waiting time apart, and a run that sat overnight does not read as a run that worked overnight.

## Secrets

- A secret goes where the profile says (an env file that is git-ignored, a secret manager). It never goes into a bead, a comment, a commit, a log, a report, or an agent brief. Refer to secrets by variable name.
- Ask the user to place the secret themselves rather than paste it into the conversation, when that is practical.
- An agent given access to a credential uses it only for the task it was given for, against test or sandbox systems unless the profile says otherwise.
<!-- /protected -->
