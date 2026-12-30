import { chromium } from 'playwright-core'
import { bundle, demoPage } from './build-demo.js'
import { inspectPreview } from './vision.js'

export async function openPreviewHost(entry = 'examples/form/preview.js') {
  const template = await demoPage()
  const html = template.slice(0, template.indexOf('<script>')) +
    '<script>' + await bundle(entry) + '</script></body></html>'
  const browser = await chromium.launch({ executablePath: process.env.CUP_CHROMIUM || undefined })
  return {
    close: () => browser.close(),
    async run(input, { vision = false, style = '', width = 1250, audit, choose } = {}) {
      const context = await browser.newContext({ serviceWorkers: 'block', deviceScaleFactor: 2,
        viewport: { width, height: 920 } })
      try {
        const url = 'https://cup.test/'
        let unexpected = 0, calls = 0
        await context.route('**/*', route => {
          const req = route.request()
          if (req.url() === url && req.resourceType() === 'document')
            return route.fulfill({ contentType: 'text/html; charset=utf-8', body: html })
          unexpected++
          return route.abort()
        })
        const page = await context.newPage()
        if (choose) await page.exposeFunction('cupChoose', async prompt => {
          if (page.url() !== url) throw Error('unexpected-origin')
          if (!prompt.image) return choose(prompt)
          // At the mapping step this block contains only empty project inputs.
          const pair = page.locator('fieldset:not([hidden]) .fields')
          if (await pair.locator('input, textarea').evaluateAll(list => list.some(el => el.value)))
            throw Error('scope-changed')
          const image = await pair.screenshot({ type: 'png', scale: 'css' })
          return choose({ ...prompt, image: image.toString('base64') })
        })
        if (vision) await page.exposeFunction('verifyCupPixels', async rows => {
          if (++calls !== 1 || page.url() !== url) return false
          return inspectPreview(page, rows)
        })
        await page.goto(url)
        if (style) await page.addStyleTag({ content: style })
        const result = await page.evaluate(arg => window.cupPreview(arg), input)
        if (audit) await audit(page.locator('.preview dl'))
        if (unexpected || context.pages().length !== 1) throw Error('unexpected-navigation')
        if (vision && calls !== 1) throw Error('vision-not-called')
        return result
      } finally { await context.close() }
    },
  }
}
