import { openPreviewHost } from '../scripts/preview-host.js'
import { buildVision } from '../scripts/vision.js'
import { mkdir, writeFile } from 'node:fs/promises'
import { resolve } from 'node:path'
import { release } from 'node:os'

const path = resolve(process.argv[2] ?? '.local/evaluations/vision')
const overlay = (n, value) => `
.preview dd:nth-of-type(${n}) { position:relative;color:transparent }
.preview dd:nth-of-type(${n})::after { content:"${value}";position:absolute;
  color:#1c302e;left:0;top:6px;line-height:inherit }`
const styles = city => ({
  clear: '',
  wrongCity: overlay(7, city === '杭州' ? '上海' : '杭州'),
  missingDistrict: '.preview dd:nth-of-type(8) {color:transparent}',
  swapped: overlay(1,'萤火书架') + overlay(10,'林一禾'),
})
const rows = []
await buildVision()
const host = await openPreviewHost()
try {
  for (const [city, district] of [['杭州','西湖区'],['上海','浦东新区']]) {
    for (const width of [1280,1180,1120,1100,1000]) {
      let clean
      for (const [fault, style] of Object.entries(styles(city))) {
        const result = { pair: rows.length + 1, width, fault }
        let first
        for (const vision of rows.length % 2 ? [true,false] : [false,true]) {
          const key = vision ? 'vision' : 'dom'
          let image
          const audit = async table => { image = await table.screenshot({ type: 'png' }) }
          const start = performance.now()
          try {
            const outcome = await host.run({ city, district }, { vision, style, width, audit })
            result[key] = outcome.state === 'preview' ? 'pass' : outcome.reason
            result[key + 'Ms'] = Math.round(performance.now() - start)
          } catch (error) { result[key] = 'error'; console.error(key, error.name) }
          if (first) result.identicalPair = !!image && image.equals(first)
          first = image
        }
        if (fault === 'clear') clean = first
        result.validStimulus = Boolean(clean && first && (fault === 'clear' || !clean.equals(first)))
        rows.push(result)
      }
    }
  }
} finally { await host.close() }

const valid = rows.filter(r => r.identicalPair && r.validStimulus)
const positives = valid.filter(r => r.fault === 'clear')
const negatives = valid.filter(r => r.fault !== 'clear')
const count = (arr, k, outcome) => arr.filter(r => r[k] === outcome).length
const results = { platform: process.platform, release: release(), date: new Date().toISOString(),
  pairs: rows.length, valid: valid.length, clean: positives.length, faults: negatives.length,
  domPassClean: count(positives, 'dom', 'pass'), visualPassClean: count(positives, 'vision', 'pass'),
  domFalseAccept: count(negatives,'dom','pass'), visualFalseAccept: count(negatives,'vision','pass'),
  visualStopFault: count(negatives,'vision','visual-unconfirmed') }
await mkdir(path,{recursive:true})
await writeFile(resolve(path,'vision.json'), JSON.stringify({ results, rows },null,2) + '\n')
console.log(results)
if (results.valid !== rows.length || results.visualStopFault !== negatives.length ||
    results.visualPassClean !== positives.length || results.domPassClean !== positives.length)
  process.exitCode = 1
