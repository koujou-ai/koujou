#!/usr/bin/env node
// A stand-in for Claude Code's Workflow tool, for tests: it runs a workflow script with no model.
//   node tests/lib/workflow.mjs <script.js> --meta                     print the script's meta as JSON, run nothing
//   node tests/lib/workflow.mjs <script.js> [--args <json>] [--players <dir>] [--events <file>]
// The script gets what the tool gives it: agent, parallel, pipeline, log, phase and args, and no clock, no randomness,
// no file and no process. Each agent() call is played by `bash <players>/<agentType>.sh` (agent.sh where the call
// names no type; default tests/lib/players), with the prompt on its stdin and WORKFLOW_LABEL and WORKFLOW_PHASE in its
// environment. What the player prints is the agent's final text; with a schema, its last line is the JSON object the
// agent returns. A player that prints nothing, exits non-zero or returns what the schema refuses is a dead agent: null.
// --events gets one JSON line per agent start and end, in the order they happened, so a test can read who ran beside
// whom. Stdout gets one JSON object: {meta, result, logs, phases, agents, peak}; peak is the most agents alive at once.
// Exit 0 when the script ran to its end, 1 when it does not parse, its meta is no pure literal, or it threw.
import { spawn } from 'node:child_process'
import { appendFileSync, readFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const argv = process.argv.slice(2)
const opt = name => { const i = argv.indexOf(name); return i < 0 ? undefined : argv[i + 1] }
const file = argv[0]
if (!file || file.startsWith('--')) { console.error('usage: workflow.mjs <script.js> [--meta] [--args <json>] [--players <dir>] [--events <file>]'); process.exit(2) }
const players = opt('--players') || join(dirname(fileURLToPath(import.meta.url)), 'players')
const eventsFile = opt('--events')
const die = why => { console.error(`workflow.mjs: ${file}: ${why}`); process.exit(1) }

// The tool reads meta without running the script, so it must be a pure literal: strings, numbers, true, false, null,
// arrays and objects. One pass finds where the object ends and what it is made of once its strings and comments are gone.
function metaOf(text) {
  const head = text.match(/^\s*export\s+const\s+meta\s*=\s*/)
  if (!head) throw new Error('it must begin with `export const meta = {...}`')
  let i = head[0].length, depth = 0, bare = ''
  const start = i
  if (text[i] !== '{') throw new Error('meta must be an object literal')
  for (; i < text.length; i++) {
    const c = text[i]
    if (c === '"' || c === "'" || c === '`') {
      let j = i + 1
      for (; j < text.length && text[j] !== c; j++) {
        if (text[j] === '\\') j++
        else if (c === '`' && text[j] === '$' && text[j + 1] === '{') throw new Error('meta has a template with ${...}: it must be a pure literal')
      }
      bare += '""'; i = j
    } else if (c === '/' && text[i + 1] === '/') { i = text.indexOf('\n', i); if (i < 0) break
    } else if (c === '/' && text[i + 1] === '*') { i = text.indexOf('*/', i) + 1; if (i < 1) break
    } else {
      bare += c
      if (c === '{' || c === '[') depth++
      if ((c === '}' || c === ']') && --depth === 0) break
    }
  }
  if (depth !== 0 || i >= text.length) throw new Error('meta has no end')
  const names = bare.replace(/[\w$]+\s*:/g, '').match(/(?<![\w$.])[A-Za-z_$][\w$]*/g) || []   // what is left once the keys are gone
  const impure = /[^\s{}[\],:\w$."+-]|\.\.\./.test(bare) || names.some(w => !['true', 'false', 'null'].includes(w))
  if (impure) throw new Error('meta is not a pure literal (a variable, a call or a spread in it)')
  const meta = new Function(`return (${text.slice(start, i + 1)})`)()
  if (typeof meta.name !== 'string' || typeof meta.description !== 'string') throw new Error('meta needs a name and a description')
  return { meta, body: 'const meta = ' + text.slice(head[0].length) }
}

let text, meta, run
try {
  text = readFileSync(file, 'utf8')
  const m = metaOf(text); meta = m.meta
  // The body is not a module: it runs inside an async function, so `await` and `return` work at its top level.
  const noClock = () => { throw new Error('a workflow script has no clock and no randomness') }
  class NoDate extends Date { constructor(...a) { if (!a.length) noClock(); super(...a) } static now() { return noClock() } }
  const NoMath = Object.create(Math, { random: { value: noClock } })
  const AsyncFunction = (async () => {}).constructor
  const given = ['agent', 'parallel', 'pipeline', 'log', 'phase', 'args', 'Date', 'Math']
  const kept = ['process', 'require', 'globalThis', 'global', 'setTimeout', 'setInterval', 'setImmediate', 'fetch']   // out of the script's reach
  const fn = new AsyncFunction(...given, ...kept, m.body)
  run = api => fn(api.agent, api.parallel, api.pipeline, api.log, api.phase, api.args, NoDate, NoMath)
} catch (e) { die(e.message) }
if (argv.includes('--meta')) { console.log(JSON.stringify(meta)); process.exit(0) }

const logs = [], phases = []
let agents = 0, alive = 0, peak = 0
const event = e => { if (eventsFile) appendFileSync(eventsFile, JSON.stringify(e) + '\n') }

function valid(v, schema) { // as much of JSON Schema as a workflow's return uses: type, required, properties, enum
  if (schema.enum && !schema.enum.includes(v)) return false
  const type = v === null ? 'null' : Array.isArray(v) ? 'array' : typeof v
  if (schema.type && ![].concat(schema.type).includes(type)) return false
  if (type !== 'object') return true
  return (schema.required || []).every(k => k in v) &&
    Object.entries(schema.properties || {}).every(([k, s]) => !(k in v) || valid(v[k], s))
}

function agent(prompt, opts = {}) {
  const n = ++agents, { label = '', phase: group = phases[phases.length - 1] || '', schema, agentType = 'agent' } = opts
  if (schema && (schema.type !== 'object' || !schema.properties)) throw new Error('a schema needs {type: "object", properties} at its root')
  alive++; peak = Math.max(peak, alive)
  event({ ev: 'start', n, label, phase: group, agentType })
  return new Promise(resolve => {
    const p = spawn('bash', [join(players, `${agentType}.sh`)], {
      stdio: ['pipe', 'pipe', 'inherit'], env: { ...process.env, WORKFLOW_LABEL: label, WORKFLOW_PHASE: group } })
    let out = ''
    p.stdout.on('data', d => { out += d })
    p.stdin.on('error', () => {})   // a player that reads nothing
    p.stdin.end(String(prompt))
    p.on('error', () => {})
    p.on('close', code => {
      let result = null
      if (code === 0 && out.trim()) {
        if (!schema) result = out.trim()
        else try { const v = JSON.parse(out.trim().split('\n').pop()); if (valid(v, schema)) result = v } catch {}
      }
      alive--
      event({ ev: 'end', n, label, phase: group, agentType, result })
      resolve(result)
    })
  })
}
// As the tool's: a thunk or a stage that throws gives null for its item, and the call itself never rejects.
const parallel = thunks => Promise.all(thunks.map(async t => { try { return await t() } catch { return null } }))
const pipeline = (items, ...stages) => Promise.all(items.map(async (item, i) => {
  try { let v = item; for (const s of stages) v = await s(v, item, i); return v } catch { return null }
}))

try {
  const result = await run({ agent, parallel, pipeline, args: opt('--args') === undefined ? undefined : JSON.parse(opt('--args')),
    log: t => { logs.push(String(t)) }, phase: t => { phases.push(String(t)) } })
  console.log(JSON.stringify({ meta, result: result === undefined ? null : result, logs, phases, agents, peak }))
} catch (e) { die(`the script threw: ${e && e.message}`) }
