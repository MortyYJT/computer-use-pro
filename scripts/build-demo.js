import { build } from 'esbuild'
import { readFile, writeFile, mkdir } from 'node:fs/promises'
import { resolve, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../', import.meta.url))

export async function bundle(entry) {
  const result = await build({ absWorkingDir: root, entryPoints: [entry], write: false,
    format: 'iife', platform: 'browser', target: 'es2022', bundle: true })
  return result.outputFiles[0].text
}

export async function demoPage(study = false) {
  const dir = study ? 'examples/study/' : 'examples/form/'
  const html = await readFile(resolve(root, dir + 'demo.html'), 'utf8')
  const style = await readFile(resolve(root, 'examples/form/base.css'), 'utf8')
  const script = await bundle(dir + 'demo.js')
  return html.replace('/* CUP_STYLE */', () => style)
    .replace('/* CUP_BUNDLE */', () => script.replaceAll('</script', '<\\/script'))
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const file = resolve(process.argv[2] ?? 'dist/cup.html')
  await mkdir(dirname(file), { recursive: true })
  await writeFile(file, await demoPage(process.argv.includes('--study')))
  console.log(file)
}
