export const meta = {
  name: 'koujou-plan-review',
  description: 'Check a plan against five fixed questions before its owner approves it: one fresh agent per question, one checker per fail; returns the fails that stand',
  whenToUse: 'factory-plan, after the graph is created and before the approval gate. args: {repo, plan, documents: [{path, what}], epic}',
  phases: [
    { title: 'Check', detail: 'one fresh agent per question' },
    { title: 'Verify', detail: 'one checker per fail' },
  ],
}

// Everything the agents read is named by the caller: this script knows no project, no path and no document.
//   repo       the project's root, which the agents read and never write
//   plan       the plan under review (the work order's plan.json)
//   documents  what the plan was made from: [{path, what}], or bare paths
//   epic       optional: the epic the plan was created under, when its tasks are already in the tracker
const input = args || {}
const documents = (Array.isArray(input.documents) ? input.documents : [])
  .map(d => (typeof d === 'string' ? { path: d, what: '' } : d))
  .filter(d => d && d.path)
if (!input.repo || !input.plan || !documents.length) {
  throw new Error('koujou-plan-review needs args {repo, plan, documents: [{path, what}]}: a plan is checked against what it was made from')
}

const READS = `Repository (read-only): ${input.repo}
The plan: ${input.plan}${input.epic ? ` (its tasks are in the tracker under ${input.epic} as well: \`bd show <id> --json\` reads one, with its lane and shares in the metadata)` : ''}
What it was made from:
${documents.map(d => `- ${d.path}${d.what ? `: ${d.what}` : ''}`).join('\n')}

In the plan a task has a description, acceptance criteria (each line says how it is checked), a design field (its lane, which is the files it may change; the contract it builds; the code to follow) and the tasks it waits for (the edges). Two tasks can run at the same time when neither waits for the other, directly or through other tasks.`

const RULES = 'Rules: read-only. Create, edit and delete nothing. Run no tests and no command that writes.'

const BASE = `You are checking a plan against one fixed question, before its owner approves it. You have no context beyond what is on disk; that is deliberate, so judge only what you can read.

${READS}

Read the plan and what it was made from in full first, and the code a task names where your question needs it. Answer only the question below. This is not a hunt for anything that could be better: an item fails only when the answer to its question is no.

${RULES}`

const TAIL = `

Return one item per thing checked: its id, "pass" or "fail", the evidence (quote the sentence or cite file:line), and for a fail the smallest change to the plan that would make it pass (leave "fix" empty for a pass). In "summary" give the count of passes and fails.`

// The questions are fixed: each found real defects in a plan that had read well to its author.
const QUESTIONS = [
  {
    key: 'coverage',
    job: `Question: is every requirement covered by a task?

List what the plan must deliver from what it was made from: each requirement with its acceptance lines, each decision, and each contract, component, message or handle a design names. One item per thing, id its own id or a short name. It passes when a task's acceptance criteria cover it at the level a user meets it; it fails when no task's criteria do.`,
  },
  {
    key: 'buildable',
    job: `Question, for each task of the plan (one item per task, id the task's key or id): could a builder who has only the plan, what it was made from and the code write this task's acceptance tests so that they fail before the change and pass after it, and make the change inside the task's lane, without asking anyone anything?

Read the code each task names. A task fails when something it needs is not said and cannot be read from the code or the documents (which command, which key and shape, which file, what a criterion observes), or when the change cannot be made without editing a file outside its lane.`,
  },
  {
    key: 'lanes',
    job: `Question: can two tasks that run at the same time change one file without the plan saying so?

List every pair of tasks that can run at the same time and whose lanes name or match the same file, or whose work cannot be done without both changing one file. One item per pair, id "<task>+<task>". It passes when the plan says the two share the file and how they meet (each keeps its change local, or one lands first); it fails when it does not. If there is no such pair, return one "pass" item with id "none".`,
  },
  {
    key: 'order',
    job: `Question, for each task of the plan (one item per task, id the task's key or id): does everything this task needs exist when it starts?

A task needs commands, functions, keys, files or behaviour. It passes when each is in the code today or is made by a task it waits for, directly or through other tasks. It fails when it needs something that a later task, or a task that can run at the same time, makes, or that no task makes.`,
  },
  {
    key: 'contradictions',
    job: `Find pairs of statements, both in the plan or one in the plan and one in what it was made from, that contradict each other: two sentences that cannot both be true (a thing given to two tasks, or to none where a document asks for it; a command, key, file or actor named differently; a criterion worded as the opposite of the requirement it serves). One item per contradiction, verdict "fail", id a short name, with both sentences quoted and where each stands. If you find none, return one "pass" item with id "none". Do not report gaps, missing detail or things that could be better; only contradictions. A thing the plan adds that no document mentions is not a contradiction.`,
  },
]

const ITEMS = {
  type: 'object',
  properties: {
    items: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          id: { type: 'string' },
          verdict: { type: 'string', enum: ['pass', 'fail'] },
          evidence: { type: 'string' },
          fix: { type: 'string' },
        },
        required: ['id', 'verdict', 'evidence', 'fix'],
      },
    },
    summary: { type: 'string' },
  },
  required: ['items', 'summary'],
}

const VERDICT = {
  type: 'object',
  properties: { stands: { type: 'boolean' }, reason: { type: 'string' }, evidence: { type: 'string' } },
  required: ['stands', 'reason', 'evidence'],
}

const verifyPrompt = (question, item) => `A reviewer checked a plan against a fixed question and answered FAIL for one item. Your job is to test that answer, not to agree with it. You have no other context; judge only what you can read.

${READS}

What the reviewer was asked:
${question.job}

The item and the reviewer's answer:
${JSON.stringify(item, null, 1)}

Read the part of the plan, the documents and the code the item concerns. Answer stands=true only if the fail is right: the evidence says what the reviewer claims, the plan does not handle it elsewhere, and the answer to the question for this item really is no. For a contradiction: both sentences are there as quoted, and there is no reading under which both are true. If it is handled, or the item asks for more than the question does (a builder can read it from the code or the documents; a nicer wording; more detail than a builder needs), answer stands=false. In "evidence" quote the sentence or cite the file:line your answer rests on.

${RULES}`

// A question's checkers start as soon as its own answer is in: no question waits for another.
const results = await pipeline(
  QUESTIONS,
  question => agent(BASE + '\n\n' + question.job + TAIL, { label: `check:${question.key}`, phase: 'Check', schema: ITEMS, agentType: 'general-purpose' }),
  (answer, question) => {
    if (!answer) return { question: question.key, answered: false, passes: [], fails: [] }
    const fails = answer.items.filter(i => i.verdict === 'fail')
    const passes = answer.items.filter(i => i.verdict === 'pass').map(i => i.id)
    return parallel(fails.map((item, i) => () =>
      agent(verifyPrompt(question, item), { label: `verify:${question.key}:${i + 1}`, phase: 'Verify', schema: VERDICT, agentType: 'general-purpose' })
        // a fail whose checker died is not dropped: only a checker's answer overturns one
        .catch(() => null)
        .then(v => ({ ...item, question: question.key, stands: v ? v.stands : null, why: v ? v.reason : 'the checker did not finish' }))
    )).then(checked => ({ question: question.key, answered: true, passes, fails: checked.filter(Boolean) }))
  }
)

const done = results.filter(Boolean)
const fails = done.flatMap(r => r.fails)
const standing = fails.filter(f => f.stands !== false)
const unanswered = QUESTIONS.map(q => q.key).filter(k => !done.some(r => r.question === k && r.answered))
log(`${done.reduce((n, r) => n + r.passes.length, 0)} pass, ${standing.length} fail and stand, ${fails.length - standing.length} overturned${unanswered.length ? `, no answer to: ${unanswered.join(', ')}` : ''}`)

// What the planner acts on is `standing` (and a question in `unanswered`, which is asked again); the rest is the count.
return {
  standing,
  unanswered,
  questions: done.map(r => ({ question: r.question, answered: r.answered, passes: r.passes.length, standing: r.fails.filter(f => f.stands !== false).length, overturned: r.fails.filter(f => f.stands === false).length })),
  overturned: fails.filter(f => f.stands === false).map(f => ({ question: f.question, id: f.id, why: f.why })),
}
