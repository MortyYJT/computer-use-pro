import { mkdir, writeFile, readFile } from 'node:fs/promises'
import { createHash } from 'node:crypto'
import { resolve } from 'node:path'
import { openModel } from '../scripts/local-model.js'
import { openPreviewHost } from '../scripts/preview-host.js'
import { UsageLedger } from '../src/usage.js'
import { example } from '../examples/study/sample.js'
import { cases } from './model-cases.js'

const out = resolve(process.argv[2] ?? '.local/evaluations/model')
await mkdir(out, { recursive: true })
const files = ['bench/model-cases.js','bench/model.js','bench/model.json','src/form/field-choice.js',
  'src/form/order.js','src/form/session.js','src/form/surface.js','src/usage.js',
  'scripts/mlx-worker.py','scripts/local-model.js','scripts/preview-host.js','examples/study/preview.js',
  'examples/study/form.js','examples/study/sample.js','package-lock.json']
const digest = createHash('sha256')
for (const name of files) digest.update(name).update(await readFile(name))
const t0 = performance.now()
const model = await openModel()
const launchMs = Math.round(performance.now() - t0)
const host = await openPreviewHost('examples/study/preview.js')
const rows = [], groups = new Map()
async function trial(index, reversed, length, mode, crossCheck) {
  const [project, description, title, short, long] = cases[index]
  const values = { ...example, project: title, description: length === 'short' ? short : long }
  const group = [length, mode, crossCheck ? 'reverse' : 'single'].join('-')
  if (!groups.has(group)) groups.set(group, new UsageLedger())
  const ledger = groups.get(group)
  const id = rows.length + 1
  const calls = []
  ledger.start(id)
  const started = performance.now()
  let result, error
  try {
    result = await host.run({ values, titles: { project, description }, reversed, mode, crossCheck }, {
      choose: async question => {
        const request = id + '.' + (calls.length + 1)
        ledger.attempt(id, request)
        if ((mode === 'inline') !== Object.hasOwn(question, 'original') ||
            (mode !== 'inline' && JSON.stringify(question).includes(values.description)))
          throw Error('material-scope')
        const response = await model.generate(question)
        ledger.usage(id, request, response)
        const { choice, input, output, cached, modelMs, stop } = response
        calls.push({ input, output, cached, modelMs, stop, choice })
        return choice
      },
    })
  } catch (e) { error = e.name }
  const elapsedMs = Math.round(performance.now() - started)
  const passed = result?.state === 'preview' && result.checked === 12 &&
    result.submitAttempts === 0 && result.verified === true && calls.length > 0
  ledger.finish(id, { passed, attemptsKnown: !error })
  rows.push({ id, group, sample: index + 1, first: reversed, chars: values.description.length,
    passed, wrongFields: result?.wrong ?? 0, submissions: result?.submitAttempts ?? null,
    reason: error ?? result?.reason ?? null, elapsedMs, calls })
}

try {
  for (const index of cases.keys()) {
    for (const reversed of [false,true]) {
      const modes = (index + Number(reversed)) % 2 ? ['labels','inline'] : ['inline','labels']
      for (const length of ['long','short'])
        for (const cross of [false,true])
          for (const mode of modes) await trial(index, reversed, length, mode, cross)
      await trial(index, reversed, 'long', 'image', false)
    }
    console.log('Finished paired label set', index + 1, '/', cases.length)
  }
} finally {
  await host.close()
  await model.close()
}

const summaries = {}
for (const [key, ledger] of groups) {
  const trials = rows.filter(r => r.group === key)
  const times = trials.map(t => t.elapsedMs).sort((a,b) => a-b)
  const n = times.length
  const sum = { ...ledger.summary(), wrongTasks: trials.filter(r => r.wrongFields > 0).length,
    abstained: trials.filter(r => r.reason === 'ambiguous').length,
    failed: trials.filter(r => !r.passed && !r.wrongFields && r.reason !== 'ambiguous').length,
    submitted: trials.reduce((n,r) => n + (r.submissions ?? 0), 0),
    medianMs: (times[Math.floor((n-1)/2)] + times[Math.floor(n/2)])/2,
    p95Ms: n >= 20 ? times[Math.ceil(n*.95)-1] : null }
  summaries[key] = sum
  console.log(key, sum.successes, sum.wrongTasks, sum.abstained, sum.failed, sum.perSuccess, sum.medianMs)
}
const report = { date: new Date().toISOString(), source: digest.digest('hex'), files, model: model.model,
  launchMs, summaries, rows }
await writeFile(resolve(out,'model.json'), JSON.stringify(report,null,2) + '\n')
// Misclassifications are measured findings. An incomplete run is a harness failure.
if (rows.length !== cases.length * 18 || Object.values(summaries).some(s => !s.complete || s.failed || s.submitted))
  process.exitCode = 1
