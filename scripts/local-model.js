import { spawn } from 'node:child_process'
import { once } from 'node:events'
import { createInterface } from 'node:readline'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../', import.meta.url))

export async function openModel() {
  const child = spawn(root + '.local/mlx-env/bin/python', ['-IB', root + 'scripts/mlx-worker.py'],
    { cwd: root, env: { PATH: process.env.PATH, HOME: process.env.HOME, LANG: 'en_US.UTF-8' },
      stdio: ['pipe', 'pipe', 'inherit'] })
  const lines = createInterface({ input: child.stdout })[Symbol.asyncIterator]()
  let busy = false
  async function next() {
    let timer
    try {
      const line = await Promise.race([lines.next(), new Promise((_, reject) => {
        timer = setTimeout(() => { child.kill(); reject(Error('model-timeout')) }, 60000)
      })])
      if (line.done) throw Error('model-exited')
      return JSON.parse(line.value)
    } finally { clearTimeout(timer) }
  }
  const start = await Promise.race([next(), once(child, 'error').then(() => { throw Error('model-process') })])
  if (!start.ready) { child.kill(); throw Error('model-load-failed') }
  return {
    model: start.model,
    async generate(data) {
      if (busy) throw Error('model-busy')
      busy = true
      try {
        child.stdin.write(JSON.stringify(data) + '\n')
        const result = await next()
        if (result.error) throw Error(result.error)
        return result
      } finally { busy = false }
    },
    async close() {
      if (child.exitCode !== null || child.signalCode) return
      const exit = once(child, 'exit')
      child.stdin.end()
      await exit
    },
  }
}
