import { ActionGate } from '../src/action-gate.js'
import { createInterface } from 'node:readline/promises'
import assert from 'node:assert/strict'

const gate = new ActionGate()
const form = { city: '空' }
const naiveForm = { city: '空' }
let paused = false

console.log('模拟填表 · 只改内存中的两个字段，不操作真实网页。')
const old = gate.prepare()
console.log('1. 请求填写上海。旧计划还在路上。')
paused = true
gate.pause()
let city = '杭州'
if (process.stdin.isTTY) {
  const line = createInterface({ input: process.stdin, output: process.stdout })
  try {
    city = (await line.question('2. 你接管了。城市改成什么？按回车默认杭州 > ')).trim() || city
  } finally {
    line.close()
  }
} else {
  console.log('2. 暂停，城市改成杭州。')
}
assert.equal(gate.resume(), true)
paused = false
naiveForm.city = city
assert.equal(await gate.dispatch(gate.prepare(), () => { form.city = city }), 'sent')
console.log('3. 已恢复，新计划填入了%s。现在上海的旧结果才返回。', city)
if (!paused) naiveForm.city = '上海'
const status = await gate.dispatch(old, () => { form.city = '上海' })
assert.equal(status, 'stale')
assert.equal(form.city, city)
console.log('只检查当前是否暂停 → %s（旧计划被放行）', naiveForm.city)
console.log('同时检查计划是否过期 → %s（旧计划被拦截）', form.city)
