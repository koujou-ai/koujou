export const meta = {
  name: 'koujou-wave',
  description: 'Build an epic side by side: each slot takes a task from koujou, builds it and hands it in, until koujou says nothing is left',
  whenToUse: 'At the build step of factory-run, with what `koujou wave args <epic>` printed as args',
  phases: [
    { title: 'Build', detail: 'one factory-builder a turn in each slot: koujou wave take, build, koujou wave report' },
    { title: 'Review', detail: 'a factory-reviewer for each task koujou holds for a verdict' },
  ],
}
// args is what `koujou wave args <epic>` printed: {epic, slots, wave}. This script holds no plan and believes no
// report: which task a slot builds, whether it landed and when the wave is over are koujou's answers, read from beads
// and git at each call. A wave that died is started again with new args; nothing here is resumed.
const { epic, slots, wave } = typeof args === 'string' ? JSON.parse(args) : args; if (!epic || !wave || !(slots >= 1)) throw new Error('koujou-wave needs args {epic, slots, wave}: what koujou wave args printed')
const RETURN = { type: 'object', required: ['outcome'], properties: { task: { type: ['string', 'null'] }, why: { type: ['string', 'null'] }, held: { type: ['object', 'null'] },
  outcome: { enum: ['landed', 'returned', 'blocked', 'stuck', 'hold', 'wait', 'done', 'stop'] } } }
const build = n => `You hold slot ${n} of build wave ${wave} of epic ${epic}: take one task, build it, hand it in.
1. Run \`koujou wave take ${epic} --wave ${wave} --slot ${n}\`. It prints one JSON object.
   - \`task\`: it is claimed for you, and its worktree and branch are made. Build it there, as your role file says. With \`continue: true\` a builder before you began it: go on from the branch as it stands.
   - \`wait\`, \`done\` or \`stop\`: that is your outcome, with no task; with \`stop\`, the text it printed is your \`why\`. Return it now and do nothing else.
2. Hand it in with \`koujou wave report <task id> --status done\`, or \`--status blocked --note "<why>"\` when you cannot finish it. Koujou lands and closes the task itself: never merge, close or claim by hand.
   - \`returned\`: fix what it names, commit, and report again.
   - \`landed\`, \`hold\`, \`blocked\` or \`stuck\`: that is your outcome, with the task's id. With \`hold\`, return the object koujou printed as \`held\`: it goes to the task's reviewer.`
const review = (task, h) => `Koujou holds task ${task} of epic ${epic} for your verdict, in build wave ${wave}. Review it as your role file says, from the code and not from its builder's report: \`bd show ${task}\` is the task; its worktree is ${h.worktree || 'the one `git worktree list` shows for its branch'}, on branch \`${h.branch || 'factory-task/' + task}\`; the base to diff against is \`${h.base || 'factory/' + epic}\` (\`git diff ${h.base || 'factory/' + epic}...HEAD\` in the worktree).${h.failed ? ` An earlier review failed it with: ${h.failed}` : ''}
Your last act is the verdict, which koujou acts on: \`koujou wave report ${task} --verdict pass\`, or \`koujou wave report ${task} --verdict fail --note "<the blocking findings>"\`. Your outcome is what it printed, \`landed\` or \`returned\`, with the task's id.`
const outcomes = []
let asking = slots   // the loops that are not waiting for another loop
const waiting = []   // the loops koujou told to wait
// A loop told to wait asks again once the agent of another loop has returned: nothing else can have freed a task, and
// the script has no clock to ask by. When every loop waits nothing is being built, so they all end instead (a task
// still claimed then was a dead agent's: the next wave takes it).
const wake = again => { asking += waiting.length; waiting.splice(0).forEach(f => f(again)) }
const another = () => {
  if (--asking) return new Promise(f => waiting.push(f))
  asking++; wake(false); return false
}
const turn = async (n, task, held) => { // one agent of slot n, a builder or the reviewer of `task` (held: what koujou's hold said of it): what it returned, as the script saw it
  const r = await agent(task ? review(task, held || {}) : build(n), { label: `slot ${n}: ${task ? 'review ' + task : 'build'}`,
    phase: task ? 'Review' : 'Build', schema: RETURN, agentType: task ? 'factory-reviewer' : 'factory-builder' })
  const saw = r || { task: task || null, outcome: 'died' }
  outcomes.push(saw); log(`slot ${n}: ${saw.outcome}${saw.task ? ' ' + saw.task : ''}${saw.why ? ': ' + saw.why : ''}`)
  return saw
}
async function loop(n) {
  try {
    for (let died = 0; ;) {
      const { task, outcome, held } = await turn(n)
      // A dead agent's task stays claimed in beads, and koujou gives it to this slot's next agent. Code cannot count
      // a death it never hears of, so the limit is here: a slot whose agents die twice running ends; the others go on.
      died = outcome === 'died' ? died + 1 : 0
      if (outcome === 'done' || outcome === 'stop' || died === 2) return
      if (outcome === 'wait') { if (await another()) continue; return }
      if (outcome === 'hold' && task) await turn(n, task, held)
      wake(true)
    }
  } catch (e) { log(`slot ${n}: ${e.message}`) } finally { asking--; wake(true) }
}
log(`wave ${wave} of ${epic}: ${slots} slot(s)`)
await Promise.all(Array.from({ length: slots }, (_, i) => loop(i + 1)))
return outcomes
