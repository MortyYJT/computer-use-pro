import test from 'node:test'
import assert from 'node:assert/strict'
import { UsageLedger } from '../src/usage.js'

test('V54 同场景按实际请求记账，迟到的失败用量也要补回，重报不重复计算', () => {
  const ledger = new UsageLedger()
  for (const [t, input, output] of [['a',2700,100],['b',5400,200],['c',1000,50]]) {
    ledger.start(t)
    ledger.attempt(t, t + '-1')
    ledger.usage(t, t + '-1', { input, output, cached: 400, reasoning: 20 })
    ledger.usage(t, t + '-1', { input, output })
    if (t === 'c') ledger.attempt(t, 'c-retry')
    ledger.finish(t, { passed: t !== 'c', attemptsKnown: true })
  }
  assert.equal(ledger.summary().knownTotal, 9450)
  assert.equal(ledger.summary().perSuccess, null)
  ledger.usage('c', 'c-retry', { input: 500, output: 50 })
  assert.deepEqual(ledger.summary(), { tasks: 3, successes: 2, requests: 4, observed: 4,
    reported: 4, input: 9600, output: 400, knownTotal: 10000, complete: true, perSuccess: 5000 })
})

test('V54 漏报、矛盾回执、重试次数不可见和跨任务 ID 冲突均不计算节省', () => {
  for (const issue of ['missing','contradiction','retries','collision','invalid']) {
    const ledger = new UsageLedger()
    ledger.start(1)
    ledger.start(2)
    ledger.attempt(1,'r')
    if (issue !== 'missing') ledger.usage(1,'r',{ input: issue === 'invalid' ? -1 : 1, output: 0 })
    if (issue === 'contradiction') ledger.usage(1,'r',{ input: 2, output: 0 })
    if (issue === 'collision') ledger.attempt(2,'r')
    ledger.finish(1, { passed: true, attemptsKnown: issue !== 'retries' })
    ledger.finish(2, { passed: false, attemptsKnown: true })
    assert.equal(ledger.summary().perSuccess, null, issue)
    assert.equal(ledger.summary().complete, false, issue)
  }
})

test('V54 确认零调用可记零，用量完整但没有成功任务时分母仍不可用', () => {
  const ledger = new UsageLedger()
  ledger.start(1)
  ledger.finish(1, { passed: false, attemptsKnown: true })
  assert.equal(ledger.summary().perSuccess, null)
  ledger.start(2)
  ledger.finish(2, { passed: true, attemptsKnown: true })
  assert.equal(ledger.summary().perSuccess, 0)
  assert.throws(() => ledger.finish(2, { passed: true, attemptsKnown: true }))
})
