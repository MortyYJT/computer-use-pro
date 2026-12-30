import { readFileSync } from 'node:fs'
import { openPreviewHost } from './preview-host.js'
import { buildVision } from './vision.js'
import { studyOrder } from '../examples/study/form.js'
import { openModel } from './local-model.js'

const values = JSON.parse(readFileSync(0, 'utf8'))
studyOrder(values)
const modeled = process.argv[2] === '--local-model'
const vision = process.platform === 'darwin'
if (vision) await buildVision()
const host = await openPreviewHost('examples/study/preview.js')
let model
try {
  const input = { values }
  const usage = []
  if (modeled) {
    model = await openModel()
    Object.assign(input, { titles: { project: '项目标题', description: '项目经历' },
      mode: 'labels', crossCheck: true })
  }
  const outcome = await host.run(input, { vision,
    choose: modeled && (async question => {
      if ('original' in question || 'image' in question) throw Error('unexpected-material')
      const { choice, input, output } = await model.generate(question)
      usage.push({ input, output })
      return choice
    }) })
  if (modeled && outcome.state === 'preview' && usage.length !== 2) throw Error('unchecked-choice')
  console.log(JSON.stringify({ outcome, usage, vision }))
} finally {
  await host.close()
  await model?.close()
}
