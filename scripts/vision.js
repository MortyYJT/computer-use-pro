import { execFile } from 'node:child_process'
import { mkdir, stat } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'
import { promisify } from 'node:util'
import { comparePixels } from '../src/form/compare-pixels.js'

const source = fileURLToPath(new URL('../runtime/ReadPreview.swift', import.meta.url))
const dir = fileURLToPath(new URL('../.local/build/', import.meta.url))
const binary = dir + 'read-preview'

export async function buildVision() {
  if (process.platform !== 'darwin') throw Error('macOS Vision is required')
  await mkdir(dir, { recursive: true })
  const compiled = await stat(binary).catch(() => null)
  if (!compiled || compiled.mtimeMs < (await stat(source)).mtimeMs)
    await promisify(execFile)('swiftc', ['-O', source, '-o', binary], { timeout: 120000 })
}

function recognize(png) {
  return new Promise((resolve, reject) => {
    const child = execFile(binary, [], { timeout: 8000, maxBuffer: 512 * 1024 },
      (error, stdout) => {
        if (error) return reject(Error('vision-unavailable'))
        try { resolve(JSON.parse(stdout)) }
        catch { reject(Error('vision-invalid')) }
      })
    child.stdin.on('error', reject)
    child.stdin.end(png)
  })
}

// Called only on the isolated synthetic page. Reacquire the same crop after
// OCR so a late result cannot certify a preview that has changed in between.
export async function inspectPreview(page, rows) {
  const table = page.locator('.preview dl')
  const cells = await table.evaluate(root => {
    const frame = root.getBoundingClientRect()
    return [...root.querySelectorAll('dt, dd')].map(el => {
      const r = el.getBoundingClientRect()
      return { x: (r.left - frame.left) / frame.width, y: (r.top - frame.top) / frame.height,
        width: r.width / frame.width, height: r.height / frame.height }
    })
  })
  const capture = () => table.screenshot({ type: 'png', timeout: 3000 })
  const image = await capture()
  const boxes = await recognize(image)
  return comparePixels(rows, cells, boxes) && image.equals(await capture())
}
