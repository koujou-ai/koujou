export const meta = {
  name: 'koujou-panel',
  description: 'Three seats, blind to each other, each cast one vote on what becomes of a stuck task',
  whenToUse: 'For a task labelled factory:stuck, with what `koujou panel open <task> --question "<text>"` printed as args; then `koujou panel tally <panel>` decides and applies',
  phases: [
    { title: 'Vote', detail: 'three seats read the same question and evidence and vote with koujou panel vote' },
  ],
}
// args is what `koujou panel open` printed: {panel, task, question, choices, evidence}. This script decides nothing
// and counts nothing: a vote is what `koujou panel vote` stored, and the decision is `koujou panel tally`'s, which
// the host runs when this returns. The choices returned here are for the host's report only.
const { panel, task, question, choices, evidence } = args

// One question and one record for all three; what differs is what each seat is asked to hold on to, so that three
// agents of one model do not make one mistake three times.
const LENSES = [
  'what would make this task pass',
  'what the record proves, and what it only suggests',
  'what the approved plan meant this task to deliver',
]

const VOTE = { type: 'object', properties: { choice: { type: 'string' } }, required: ['choice'] }

const seat = n => `You hold seat ${n} of panel ${panel}, on task ${task}. Read \`~/.claude/skills/factory-run/reference/panel-seat.md\` and do as it says.

Question: ${question}
Choices: ${choices.join(', ')}
Evidence, to read and not to change:
${evidence.map(e => `- ${e}`).join('\n')}
Hold on to: ${LENSES[n - 1]}.

Your vote: \`koujou panel vote ${panel} --seat ${n} --choice <choice> --reason "<one sentence>"\`. Return the choice you voted.`

const votes = await parallel([1, 2, 3].map(n => () => agent(seat(n), { label: `seat ${n}`, phase: 'Vote', schema: VOTE })))

// A seat that died cast no vote, or one the tally will find: either way its choice is not this script's to guess.
return { panel, task, choices: votes.map((v, i) => ({ seat: i + 1, choice: v ? v.choice : null })) }
