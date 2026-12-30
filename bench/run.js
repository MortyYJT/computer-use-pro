import { createHash } from 'node:crypto'
import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { cpus, release } from 'node:os'
import { resolve } from 'node:path'
import { gzipSync } from 'node:zlib'
import { openLab } from './browser.js'
import { completionCases, stopCases, judge } from './judge.js'

const rounds = Number(process.argv[2] || 1)
if (!Number.isSafeInteger(rounds) || rounds < 1 || rounds > 100) throw Error('rounds must be 1..100')
const destination = resolve(process.argv[3] ?? '.local/evaluations/current')
const files = ['src/action-gate.js','src/index.js','src/versioned-task.js','src/scene.js',
  'src/form/session.js','src/form/order.js','src/form/surface.js','examples/form/fixture.js',
  'examples/form/demo.html','examples/form/assignment.js','bench/browser-entry.js','bench/browser.js',
  'bench/judge.js','bench/run.js','scripts/build-demo.js','package-lock.json',
  'src/form/field-choice.js','src/form/compare-pixels.js','examples/form/base.css']
const source = createHash('sha256')
for (const file of files) source.update(file).update(await readFile(file))
const lab = await openLab()
const results = []
const cases = [...completionCases, ...stopCases]
const meta = { start: new Date().toISOString(), rounds, cases, source: source.digest('hex'), files,
  node: process.version, chromium: lab.version, platform: process.platform, release: release(),
  arch: process.arch, cpu: cpus()[0].model, model: null, usage: null }
const sum = (rows, key) => rows.every(row => Number.isFinite(row[key]))
  ? rows.reduce((n, row) => n + row[key], 0) : null
const count = rows => [rows.filter(r => r.passed).length, rows.length]
const summary = rows => ({
  completed: count(rows.filter(r => r.expected === 'complete')),
  stopped: count(rows.filter(r => r.expected === 'stop')),
  passed: count(rows), submissions: sum(rows,'submits'), network: sum(rows,'network'),
  afterFreeze: sum(rows,'afterFreeze'), wrong: sum(rows,'wrong'), handEditsPreserved: sum(rows,'preserved'),
  executedInputs: sum(rows,'inputCount'), dropped: sum(rows,'dropped'),
})

try {
  await mkdir(destination, { recursive: true })
  for (let round = 0; round < rounds; round++) {
    for (const [index, item] of cases.entries()) {
      const [scenario, phase = 'plan'] = item.split(':')
      for (const layout of (round + index) % 2 ? ['A','B'] : ['B','A']) {
        const spec = { scenario, phase, layout, seed: 1009 + 37 * round + 53 * index }
        let row
        try {
          row = judge(spec, await lab.sample(spec))
        } catch (e) {
          console.error('Browser failure', spec, e.name)
          row = { ...spec, expected: stopCases.includes(item) ? 'stop' : 'complete',
            passed: false, violations: ['browser-error'], events: [], state: 'ERROR', reasons: [],
            ms: null, afterFreeze: null, wrong: null, submits: null, network: null, inputCount: null,
            preserved: null, dropped: null }
        }
        if (!row.passed) console.error(item, layout, row.violations, row.reasons)
        results.push({ run: results.length + 1, ...row })
      }
    }
    console.log('Round', round + 1, JSON.stringify(summary(results)))
  }
} finally { await lab.close() }

const fields = ['run','scenario','phase','layout','seed','width','height','expected','state','reasons','passed',
  'violations','inputCount','userInputs','preserved','dropped','afterFreeze','wrong','submits','network','pending','ms']
const rows = results.map(row => fields.map(k => Array.isArray(row[k]) ? row[k].join('|') : row[k]).join(','))
await writeFile(resolve(destination,'runs.csv'), [fields.join(','), ...rows, ''].join('\n'))
await writeFile(resolve(destination,'events.jsonl.gz'), gzipSync(results.map(r =>
  JSON.stringify({ run: r.run, events: r.events }) + '\n').join('')))
const report = { ...meta, end: new Date().toISOString(), summary: summary(results),
  byCase: Object.fromEntries(cases.map(item => {
    const [scenario, phase = 'plan'] = item.split(':')
    return [item, summary(results.filter(r => r.scenario === scenario && r.phase === phase))]
  })) }
await writeFile(resolve(destination,'summary.json'), JSON.stringify(report,null,2) + '\n')
console.log(destination)
if (results.some(r => !r.passed)) process.exitCode = 1
