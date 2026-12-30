import { createHash } from 'node:crypto'
import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { resolve, extname } from 'node:path'
import { chromium } from 'playwright-core'
import { bundle } from '../scripts/build-demo.js'
import { openModel } from '../scripts/local-model.js'

const root = resolve('.local/bench/miniwob')
const release = JSON.parse(await readFile('bench/miniwob-assets.json'))
const out = resolve(process.argv[2] ?? '.local/evaluations/miniwob')
const n = Number(process.argv[3] || 100)
if (!Number.isSafeInteger(n) || n < 1 || n > 500) throw Error('1 to 500 seeds')
const files = ['bench/miniwob.js','bench/miniwob-browser.js','bench/miniwob-assets.json',
  'src/action-gate.js','src/index.js','src/versioned-task.js','src/scene.js','src/form/hit-point.js',
  'scripts/build-demo.js','scripts/local-model.js','scripts/mlx-worker.py','bench/model.json','package-lock.json']
const source = createHash('sha256')
for (const name of files) source.update(name).update(await readFile(name))
const origin = 'https://buttons.test/'
const contentTypes = {'.js':'text/javascript','.html':'text/html','.css':'text/css'}
const resources = new Map()
for (const [name,sha] of Object.entries(release.resources)) {
  const body = await readFile(resolve(root,name))
  if (createHash('sha256').update(body).digest('hex')!==sha) throw Error('Unverified file '+name)
  resources.set(origin+name,{body,contentType:contentTypes[extname(name)]+'; charset=utf-8'})
}
const script = await bundle('bench/miniwob-browser.js')
const browser = await chromium.launch({ executablePath:process.env.CUP_CHROMIUM || undefined })
const rows = []
const names = ['click-button','click-button-sequence']
const modes = ['center','interior']
const start = new Date().toISOString()
let model
const meta = { start, source:source.digest('hex'), files, release:release.release, calls:[],
  n, firstSeed:1000, node:process.version, chromium:browser.version() }
try {
  model = await openModel()
  meta.model = model.model
  const context = await browser.newContext({viewport:{width:500,height:400},serviceWorkers:'block'})
  let blocked = 0
  await context.route('**/*',route=>{
    const req = route.request(), body=resources.get(req.url())
    if (body && req.method()==='GET') return route.fulfill(body)
    blocked++
    return route.abort()
  })
  const page = await context.newPage()
  page.setDefaultTimeout(8000)
  const errors = []
  page.on('pageerror', e=>errors.push(e.name))
  let budget=0,url
  await page.exposeFunction('cupLocalClick', async (x,y)=>{
    if (page.url()!==url || budget--<=0 || !Number.isInteger(x) || !Number.isInteger(y) ||
        x<0 || y<50 || x>=160 || y>=210) throw Error('out-of-scope')
    await page.mouse.click(x,y)
  })
  async function observe(seed) {
    budget = 0
    await page.goto(url)
    await page.addScriptTag({content:script})
    const observation = await page.evaluate(seed=>{
      Math.seedrandom(seed)
      window.core.startEpisodeReal()
      const area = document.querySelector('#area')
      const controls = [...area.querySelectorAll('button,input')].map(element=>{
        const {x,y,width,height}=element.getBoundingClientRect()
        return [element.tagName,element.innerText,x,y,width,height]
      })
      return { ...window.cupButtonView(), text:area.innerText, controls }
    },seed)
    const frame = createHash('sha256').update(JSON.stringify(observation)).digest('hex')
    return {frame,prompt:observation.prompt,labels:observation.labels}
  }
  for (const [ordinal,task] of names.entries()) {
    url = origin+'miniwob/'+task+'.html'
    for (let seed=meta.firstSeed;seed<meta.firstSeed+n;seed++) {
      // Obtain one proposal from the visible task. Restart both timed arms on the same frame.
      const {frame,prompt,labels} = await observe(seed)
      const {steps,...usage} = await model.generate({kind:'buttons',instruction:prompt,labels})
      meta.calls.push({task,seed,frame,...usage})
      for (const mode of (seed + ordinal) % 2 ? modes : [...modes].reverse()) {
        if ((await observe(seed)).frame!==frame) throw Error('not paired')
        budget = Array.isArray(steps) && steps.length===ordinal+1 ? steps.length : 0
        const before=performance.now()
        const execution = await page.evaluate(plan=>window.cupButtons(plan),
          {mode,prompt,labels,steps:budget ? steps : []})
        budget = 0
        const grade = await page.evaluate(()=>({
          done:window.WOB_DONE_GLOBAL, raw:window.WOB_DONE_GLOBAL ? window.WOB_RAW_REWARD_GLOBAL : null
        }))
        if (errors.length || context.pages().length!==1 || blocked || page.url()!==url)
          throw Error('browser or network error')
        rows.push({ task,seed,mode,frame, ...execution,...grade, elapsedMs:Math.round(performance.now()-before),
          passed:grade.done && grade.raw===1 && !execution.reason && execution.observed===ordinal+1 })
      }
    }
  }
  meta.blocked = blocked
} finally {
  try { await browser.close() } finally { await model?.close() }
}
const summaries = {}
for (const task of names) for (const mode of modes) {
  const subset = rows.filter(r=>r.task===task && r.mode===mode)
  const count = f=>subset.filter(f).length
  summaries[task + '/' + mode] = { runs:subset.length, passed:count(r=>r.passed),
    negative:count(r=>r.raw<0), ambiguous:count(r=>r.reason==='ambiguous'),
    occluded:count(r=>r.reason==='occluded'), fallback:count(r=>r.fallback>0),
    unverified:count(r=>r.reason && !['occluded','ambiguous'].includes(r.reason)),
    ungraded:count(r=>!r.done && !r.reason) }
}
console.log(JSON.stringify(summaries,null,2))
await mkdir(out,{recursive:true})
await writeFile(resolve(out,'miniwob.json'),JSON.stringify({...meta,end:new Date().toISOString(),summaries,rows},null,2)+'\n')
if (rows.some(r=>r.rejected || r.raw<0 || (!r.done && !r.reason)) ||
    Object.values(summaries).some(s=>s.unverified)) process.exitCode=1
