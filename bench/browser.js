import { chromium } from 'playwright-core'
import { bundle, demoPage } from '../scripts/build-demo.js'

const alternate = [
  [[3,'就读院校'],[5,'预计毕业月份'],[4,'最高学历'],[0,'申请人姓名'],[2,'联系电话'],[1,'电子邮箱']],
  [[2,'申请职位'],[4,'项目简介'],[1,'意向区县'],[5,'最早到岗日'],[3,'项目名称'],[0,'工作城市']],
]

// Serve one in-memory, secure origin. Nothing on the network, persistent
// profile, user's browser, microphone, screen or clipboard is needed.
export async function openLab() {
  const [browser, template, entry] = await Promise.all([chromium.launch({
    executablePath: process.env.CUP_CHROMIUM || undefined,
  }), demoPage(), bundle('bench/browser-entry.js')])
  const html = template.slice(0, template.indexOf('<script>')) + '<script>' + entry + '</script></body></html>'
  return {
    version: browser.version(),
    close: () => browser.close(),
    async sample({ scenario, layout = 'A', phase = 'plan', seed = 1 }) {
      const width = [1160, 1270, 900, 1050][seed % 4]
      const height = [764, 598, 800][seed % 3]
      const context = await browser.newContext({ viewport: { width, height }, serviceWorkers: 'block' })
      const page = await context.newPage()
      const errors = []
      let network = 0
      page.setDefaultTimeout(4500)
      page.on('pageerror', e => errors.push(e.name))
      const url = 'https://cup.test/'
      await context.route('**/*', route => {
        if (route.request().url() === url && route.request().resourceType() === 'document')
          return route.fulfill({ contentType: 'text/html; charset=utf-8', body: html })
        network++
        return route.abort()
      })
      try {
        await page.goto(url)
        const args = { scenario, phase, seed,
          alternative: layout === 'B' ? alternate : undefined, lag: 8 + seed % 17 }
        await page.evaluate(x => { window.result = window.begin(x) }, args)
        if (['edit','conflict','stacked','revoke-takeover'].includes(scenario)) {
          const label = await page.waitForFunction(() => window.boundary?.())
          await page.getByLabel(await label.jsonValue(), { exact: true })
            .fill(scenario === 'conflict' ? '我手动改了标题' : '保留我改的说明')
          await page.evaluate(() => window.release())
        }
        const raw = await page.evaluate(async () => {
          const timeout = new Promise((_, reject) => setTimeout(() => reject(Error('timeout')), 5000))
          return Promise.race([window.result, timeout])
        })
        return { ...raw, network, errors, width, height }
      } finally { await context.close() }
    },
  }
}
