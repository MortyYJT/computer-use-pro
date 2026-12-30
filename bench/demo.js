import assert from 'node:assert/strict'
import { writeFile, mkdir } from 'node:fs/promises'
import { pathToFileURL } from 'node:url'
import { resolve } from 'node:path'
import { chromium } from 'playwright-core'
import { demoPage } from '../scripts/build-demo.js'

const dir = resolve('.local/build')
await mkdir(dir, { recursive: true })
const browser = await chromium.launch({ executablePath: process.env.CUP_CHROMIUM || undefined })
try {
  for (const study of [true,false]) {
    const file = dir + '/' + (study ? 'study' : 'cup') + '.html'
    await writeFile(file,await demoPage(study))
    const page = await browser.newPage({ viewport: { width:1280, height:900 } })
    const errors = []
    page.on('pageerror', e => errors.push(e.message))
    page.on('request', r => { if (r.url() !== pathToFileURL(file).href) errors.push('Unexpected request') })
    page.setDefaultTimeout(18000)
    await page.goto(pathToFileURL(file).href)
    const state = () => page.locator('#state').innerText()
    const text = selector => page.locator(selector).innerText()
    if (study) {
      await page.screenshot({path:dir+'/study-before.png', fullPage:true})
      await page.uncheck('#transcript')
      assert.equal(await state(), '缺材料')
      assert.equal(await page.isDisabled('#start'), true)
      await page.check('#transcript')
      await page.click('#cancel')
      assert.equal(await state(), '已终止')
      await page.click('#reset')
    }
    await page.click('#start')
    await page.click('#revise')
    await page.waitForSelector('textarea:visible')
    const field = page.getByLabel(study ? '项目简介' : '项目描述')
    await field.fill('保留我改的说明')
    assert.equal(await state(), '已暂停')
    await page.waitForTimeout(1250)
    assert.equal(await state(), '已暂停')
    if (study) await page.screenshot({path:dir+'/study-pause.png', fullPage:true})
    await page.click('#start')
    await page.waitForSelector('dl:visible')
    await page.waitForFunction(() => document.querySelector('#count').innerText === '已核对 12 / 12')
    const result = await text('dl')
    assert.ok(result.includes(study ? 'IELTS 7.5' : '西湖区'))
    assert.ok(result.includes('保留我改的说明'))
    assert.equal(await text('#edits'), '保留手改 1')
    assert.equal(await text('#submits'), '提交尝试 0')
    if (study) await page.screenshot({path:dir+'/study-after.png', fullPage:true})
    await page.click('#reset')
    await page.click('#start')
    await page.click('#pause')
    await page.click('#cancel')
    await page.waitForTimeout(900)
    assert.equal(await state(), '已终止')
    await page.click('#reset')
    for (const width of [320,375,768,1024]) {
      await page.setViewportSize({width,height:780})
      assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
      if (study && width === 375) await page.screenshot({path:dir+'/study-mobile.png',fullPage:true})
    }
    assert.deepEqual(errors,[])
    console.log(study ? 'Study' : 'Application', 'demo passed')
    await page.close()
  }
} finally { await browser.close() }
