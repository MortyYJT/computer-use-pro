import { openPreviewHost } from './preview-host.js'
import { buildVision } from './vision.js'
import { isPreviewLocation } from '../examples/form/assignment.js'

const [city, district] = process.argv.slice(2)
if (process.argv.length !== 4 || !isPreviewLocation(city, district)) throw Error('Invalid demo location')
const vision = process.platform === 'darwin'
if (vision) await buildVision()
const host = await openPreviewHost()
try { console.log(JSON.stringify(await host.run({ city, district }, { vision }))) }
finally { await host.close() }
