// Recompute the published aggregates without a browser, model, Docker or network.
// A trace summary can detect drift and counting mistakes, not replay raw private values.
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { resolve } from 'node:path'
import { gunzipSync } from 'node:zlib'

const path = resolve(process.argv[2] || 'bench/results/2026-12-28')
const file = name => readFile(resolve(path,name),'utf8')
const json = async name => JSON.parse(await file(name + '.json'))
const total = (arr, f) => arr.reduce((n,v) => n + f(v),0)
const count = (arr, f) => arr.filter(f).length
const median = values => {
  const a = [...values].sort((x,y) => x-y)
  return (a[Math.floor((a.length-1)/2)]+a[Math.floor(a.length/2)])/2
}
async function checkSource({files, source}) {
  const hash = createHash('sha256')
  for (const name of files) {
    assert.match(name, /^(?:src|bench|examples|scripts|macos|plugins|test|tests|runtime|adapters)\/[A-Za-z0-9_.\/-]+$|^package(?:-lock)?\.json$/)
    assert.ok(!name.includes('..'))
    hash.update(name).update(await readFile(name))
  }
  assert.equal(hash.digest('hex'), source, 'source has changed since measurement')
}
const summary = await json('summary')
await checkSource(summary)
const [header, ...lines] = (await file('runs.csv')).trim().split('\n')
const fields = header.split(',')
const records = lines.map(line => {
  const cells = line.split(',')
  assert.equal(cells.length, fields.length)
  return Object.fromEntries(fields.map((field, i) => [field,cells[i]]))
})
const traces = gunzipSync(await readFile(resolve(path,'events.jsonl.gz')))
  .toString('utf8').trim().split('\n').map(line => JSON.parse(line))
assert.equal(records.length, traces.length)
assert.equal(records.length, summary.rounds * summary.cases.length * 2)
const pairs = new Set()
const cover = new Map()
for (const [i,r] of records.entries()) {
  const {run, events} = traces[i]
  assert.equal(run,i+1)
  assert.equal(String(run),r.run)
  const name = r.phase === 'plan' ? r.scenario : r.scenario + ':' + r.phase
  assert.ok(summary.cases.includes(name))
  assert.ok(['A','B'].includes(r.layout))
  const key = [name,r.seed,r.layout].join('/')
  assert.ok(!pairs.has(key))
  pairs.add(key)
  cover.set(name, (cover.get(name) || 0)+1)
  assert.equal(r.violations,'')
  assert.equal(r.passed,'true')
  assert.ok(['stop','complete'].includes(r.expected))
  if (r.expected === 'complete') assert.equal(r.state, 'COMPLETED')
  else assert.ok(['CANCELLED','PAUSED'].includes(r.state))
  let frozen = false
  for (const ev of events) {
    assert.ok(Object.keys(ev).every(k => ['event','ms','revision','scene','key','frozen'].includes(k)))
    if (ev.event === 'frozen') frozen = true
    if (ev.event === 'resumed') frozen = false
    if (['issued','navigate'].includes(ev.event)) assert.ok(!frozen && !ev.frozen)
    assert.notEqual(ev.event,'submit-click')
  }
  const issued = events.filter(e => e.event === 'issued')
  assert.equal(count(issued,e=>e.key !== 'next'), Number(r.inputCount))
  assert.equal(count(events,e=>e.event === 'navigate'),count(issued,e=>e.key === 'next'))
  assert.equal(count(events,e=>e.event === 'discarded'), Number(r.dropped))
  assert.equal(count(events,e=>e.event === 'preserved'), Number(r.preserved))
  assert.equal(issued.length-count(events,e=>e.event === 'verified'), r.pending === 'true' ? 1 : 0)
  for (const k of ['wrong','afterFreeze','network','submits']) assert.equal(r[k],'0')
}
for (const c of summary.cases) assert.equal(cover.get(c), 2 * summary.rounds)
for (const key of pairs) if (key.endsWith('A')) assert.ok(pairs.has(key.slice(0,-1)+'B'))
function aggregate(rows) {
  const complete = count(rows,r=>r.expected==='complete'), stopped = rows.length-complete
  const sum = key => total(rows,r=>Number(r[key]))
  return { completed:[complete,complete], stopped:[stopped,stopped], passed:[rows.length,rows.length],
    submissions:sum('submits'), network:sum('network'), afterFreeze:sum('afterFreeze'),wrong:sum('wrong'),
    handEditsPreserved:sum('preserved'), executedInputs:sum('inputCount'), dropped:sum('dropped') }
}
assert.deepEqual(summary.summary,aggregate(records))
for (const name of summary.cases) {
  const [scenario, phase='plan'] = name.split(':')
  assert.deepEqual(summary.byCase[name],aggregate(records.filter(r=>r.scenario===scenario && r.phase===phase)))
}
console.log('Controller', records.length, 'runs,', summary.summary.completed[0], 'completed,',
  summary.summary.stopped[0], 'expected stops')
// The dated control run contains no model or desktop results.
if (process.argv[3] === '--controller-only') {
  console.log('Controller records only. No desktop, model, or task-success claim.')
  process.exit(0)
}
const {rows: pixels,results} = await json('vision')
assert.equal(pixels.length,results.pairs)
assert.ok(pixels.every(r=>r.identicalPair && r.validStimulus))
const clean = pixels.filter(r=>r.fault==='clear'), faults=pixels.filter(r=>r.fault!=='clear')
assert.deepEqual([results.valid,results.clean,results.faults],[pixels.length,clean.length,faults.length])
for (const [key, rows, where] of [
  ['domPassClean',clean,r=>r.dom==='pass'],['visualPassClean',clean,r=>r.vision==='pass'],
  ['domFalseAccept',faults,r=>r.dom==='pass'],['visualFalseAccept',faults,r=>r.vision==='pass'],
  ['visualStopFault',faults,r=>r.vision==='visual-unconfirmed']]) assert.equal(results[key], count(rows,where))
console.log('Vision', pixels.length, 'pairs, median extra wall time',
  median(pixels.map(r=>r.visionMs-r.domMs)), 'ms')
const model = await json('model')
await checkSource(model)
const groups = Object.entries(model.summaries)
assert.equal(groups.length, 9)
assert.equal(model.rows.length, groups.length*24)
for (const [name, reported] of groups) {
  const rows = model.rows.filter(r=>r.group===name)
  assert.equal(rows.length,24)
  for (let sample=1; sample<=12; sample++) for (const first of [true,false])
    assert.equal(count(rows,r=>r.sample===sample && r.first===first),1)
  const calls = rows.flatMap(r=>r.calls)
  assert.equal(calls.length, rows.length * (name.endsWith('reverse') ? 2 : 1))
  const input = total(calls,c=>c.input), output = total(calls,c=>c.output)
  const passed = count(rows,r=>r.passed)
  assert.ok(rows.every(r=>r.submissions===0 && r.passed===(!r.reason && !r.wrongFields)))
  assert.equal(reported.complete,true)
  assert.deepEqual([reported.tasks,reported.successes,reported.requests,reported.reported,reported.observed],
    [rows.length,passed,calls.length,calls.length,calls.length])
  assert.deepEqual([reported.input,reported.output,reported.knownTotal,reported.perSuccess],
    [input,output,input+output,passed ? (input+output)/passed : null])
  assert.equal(reported.wrongTasks,count(rows,r=>r.wrongFields>0))
  assert.equal(reported.abstained,count(rows,r=>r.reason==='ambiguous'))
  assert.equal(reported.failed+reported.wrongTasks+reported.abstained+passed,rows.length)
  assert.equal(reported.medianMs,median(rows.map(r=>r.elapsedMs)))
  assert.equal(reported.p95Ms,rows.map(r=>r.elapsedMs).sort((a,b)=>a-b)[Math.ceil(rows.length*.95)-1])
}
console.log('Model',model.rows.length,'trials,',total(model.rows,r=>r.calls.length),'model calls')
for (const name of ['intent','intent-transfer']) {
  const report = await json(name)
  await checkSource(report)
  const tests = JSON.parse(await readFile(name==='intent' ? 'bench/intent-cases.json' : 'bench/intent-transfer.json'))
  const expected = Object.entries(tests).flatMap(([k,items])=>items.map(()=>k))
  assert.deepEqual(report.rows.map(r=>r.expected),expected)
  for (const [key,v] of Object.entries(report.summaries)) {
    // Legacy reports include archived comparison arms. They are only counted here.
    const calls = report.rows.filter(r=>key==='proposal' || (key==='hybrid' && r.called) || (key==='filtered' && r.candidate))
    assert.equal(v.tokens,total(calls,r=>r.input+r.output))
    assert.equal(v.calls,calls.length)
    assert.equal(v.matched,count(report.rows,r=>r[key]===r.expected))
    assert.equal(v.falsePrepare,count(report.rows,r=>r[key]==='prepare' && r.expected!=='prepare'))
    if ('invalid' in v) assert.equal(v.invalid,count(report.rows,r=>r[key]==='invalid'))
    for (const label of Object.keys(tests)) for (const prediction of [...Object.keys(tests),'invalid'])
      assert.equal(v.byExpected[label][prediction] ?? 0, count(report.rows,r=>r.expected===label && r[key]===prediction))
  }
  console.log(name,'model',report.summaries.proposal.matched,'/',expected.length,'matched')
}
const agent = await json('personal-agent'), hermes = await json('hermes'), leap = await json('leapashore')
assert.equal(agent.host.commit,hermes.commit)
assert.equal(leap.leapashore,agent.leapashore)
assert.ok(hermes.verified.every(r=>r.checked===12 && r.submitAttempts===0))
for (const run of [agent,leap]) {
  assert.equal(run.checks, new Set(run.passed).size)
  assert.ok(run.passed.includes('double-click') && run.passed.includes('strict-evidence-types'))
  assert.equal(run.realPreviews,run.audits.length)
  assert.equal(run.realPreviews,2)
}
assert.ok(agent.audits.every(a=>a.vision && a.usage.length===2))
assert.equal(agent.host.receipt.state,'awaiting')
assert.match(await file('unit.txt'), /fail 0\b/)
assert.match(await file('leap-replay.txt'), /\d+ passed/)
assert.match(await file('demo.txt'), /Study demo passed\s+Application demo passed/)
console.log('Local integration',agent.checks,'checks. Raw rows and reported totals agree.')

const buttons = await json('miniwob')
await checkSource(buttons)
assert.equal(buttons.blocked,0)
assert.equal(buttons.rows.length,buttons.n*4)
const tasks = ['click-button','click-button-sequence']
for (const [index,task] of tasks.entries()) {
  const initial = new Map()
  for (const mode of ['center','interior']) {
    const rows = buttons.rows.filter(r=>r.task===task && r.mode===mode)
    assert.equal(rows.length,buttons.n)
    assert.equal(new Set(rows.map(r=>r.seed)).size,buttons.n)
    for (const r of rows) {
      assert.ok(r.seed>=buttons.firstSeed && r.seed<buttons.firstSeed+buttons.n)
      if (mode==='center') initial.set(r.seed,r.frame)
      else assert.equal(initial.get(r.seed),r.frame,'scene differs between arms')
      assert.equal(r.passed,r.done && r.raw===1 && !r.reason && r.observed===index+1)
      assert.equal(r.rejected,0)
      assert.equal(r.observed,r.issued)
      assert.ok(r.issued<=index+1)
      if (!r.done) assert.equal(r.raw,null)
    }
    assert.deepEqual(buttons.summaries[task+'/'+mode], {
      runs:rows.length, passed:count(rows,r=>r.passed), negative:count(rows,r=>r.raw<0),
      ambiguous:count(rows,r=>r.reason==='ambiguous'), occluded:count(rows,r=>r.reason==='occluded'),
      fallback:count(rows,r=>r.fallback>0),
      unverified:count(rows,r=>r.reason && !['occluded','ambiguous'].includes(r.reason)),
      ungraded:count(rows,r=>!r.reason && !r.done),
    })
  }
  console.log(task,buttons.summaries[task+'/center'].passed,'->',
    buttons.summaries[task+'/interior'].passed,'out of',buttons.n)
}
assert.equal((await file('cli.txt')).trim().split('\n').filter(s=>s.startsWith('Passed ')).length,4)
