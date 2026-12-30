import test from 'node:test'
import assert from 'node:assert/strict'
import { ActionGate } from '../src/action-gate.js'

const forbidden = () => assert.fail('不应执行旧动作')

test('上海结果在暂停并恢复后迟到，只能填写杭州', async () => {
  const gate = new ActionGate()
  const writes = []
  const shanghai = gate.prepare()
  gate.pause()
  assert.equal(gate.prepare(), null)
  gate.resume()
  assert.equal(await gate.dispatch(gate.prepare(), () => writes.push('杭州')), 'sent')
  assert.equal(await gate.dispatch(shanghai, () => writes.push('上海')), 'stale')
  assert.deepEqual(writes, ['杭州'])
})

test('暂停期间不派发，重复暂停也不会打开开关', async () => {
  const gate = new ActionGate()
  const ticket = gate.prepare()
  gate.pause()
  gate.pause()
  assert.equal(await gate.dispatch(ticket, forbidden), 'paused')
  gate.resume()
  assert.equal(await gate.dispatch(ticket, forbidden), 'stale')
})

test('不能用其他任务的凭据，不能重复派发', async () => {
  const gate = new ActionGate()
  const ticket = gate.prepare()
  assert.equal(await gate.dispatch(new ActionGate().prepare(), forbidden), 'stale')
  assert.equal(await gate.dispatch(null, forbidden), 'stale')
  assert.equal(await gate.dispatch(ticket, () => {}), 'sent')
  assert.equal(await gate.dispatch(ticket, forbidden), 'stale')
})

test('另一个计划获准后，同一批候选中的旧动作失效', async () => {
  const gate = new ActionGate()
  const first = gate.prepare()
  const second = gate.prepare()
  assert.equal(await gate.dispatch(first, () => {}), 'sent')
  assert.equal(await gate.dispatch(second, forbidden), 'stale')
})

test('发出的动作不能撤回，回执迟到时不自动解除暂停', async () => {
  const gate = new ActionGate()
  const ticket = gate.prepare()
  const ack = Promise.withResolvers()
  let calls = 0
  const pending = gate.dispatch(ticket, () => { calls++; return ack.promise })
  assert.equal(calls, 1)
  assert.equal(gate.prepare(), null)
  assert.equal(await gate.dispatch(ticket, forbidden), 'busy')
  gate.pause()
  assert.equal(gate.resume(), false)
  ack.resolve()
  assert.equal(await pending, 'sent')
  assert.equal(gate.state, 'paused')
  assert.equal(gate.resume(), true)
  assert.equal(calls, 1)
})

test('终止是单向的，旧回执和继续按钮都无法重启', async () => {
  const gate = new ActionGate()
  const ack = Promise.withResolvers()
  const pending = gate.dispatch(gate.prepare(), () => ack.promise)
  gate.stop()
  ack.resolve()
  await pending
  gate.pause()
  assert.equal(gate.resume(), false)
  assert.equal(gate.prepare(), null)
  assert.equal(await gate.dispatch(null, forbidden), 'stopped')
})

test('回执丢失时封锁当前任务，不能盲目重试', async () => {
  const gate = new ActionGate()
  await assert.rejects(gate.dispatch(gate.prepare(), () => { throw Error('lost') }), /lost/)
  assert.equal(gate.state, 'unknown')
  gate.pause()
  assert.equal(gate.resume(), false)
  assert.equal(await gate.dispatch(null, forbidden), 'unknown')
})

test('注销后迟到的错误不能重开任务', async () => {
  const gate = new ActionGate()
  const ack = Promise.withResolvers()
  const pending = gate.dispatch(gate.prepare(), () => ack.promise)
  gate.stop()
  ack.reject(Error('late'))
  await assert.rejects(pending, /late/)
  assert.equal(gate.state, 'stopped')
})

test('刚恢复还没生成新计划，旧结果也必须失效', async () => {
  const gate = new ActionGate()
  const old = gate.prepare()
  gate.pause()
  gate.resume()
  assert.equal(await gate.dispatch(old, forbidden), 'stale')
})
